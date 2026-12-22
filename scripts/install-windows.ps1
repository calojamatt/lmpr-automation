<#
.SYNOPSIS
  Installs what the automation needs on Windows (Docker Desktop, n8n, Stirling-PDF, HTTPS), configures n8n and turns the automation on.
.DESCRIPTION
  Safe to run again: finished steps are detected and kept. Asks before installing or changing anything important.
  Run it from a normal (not administrator) PowerShell window:
    powershell -ExecutionPolicy Bypass -File scripts\install-windows.ps1
.PARAMETER FromStep
  Start at this step (1-9), for example after a reboot. Docker must be running for steps 2 to 9.
#>
[CmdletBinding()]
param([ValidateRange(1, 9)][int]$FromStep = 1)

$ErrorActionPreference = 'Stop'
$RepoUrl      = 'https://github.com/calojamatt/lmpr-automation.git'
$CertbotImage = 'certbot/dns-ovh'
$CertVolume   = 'lmpr_letsencrypt'
$DataVolume   = 'lmpr_n8n_data'
$N8nContainer = 'lmpr-n8n'

# The workflow files refer to these ids. Keeping them means no node has to be edited after the import.
$DriveCredentialId  = 'gXlT3LegVQF5TRny'
$GeminiCredentialId = 'I4ZHhx4rMAP08fPj'
$Workflows = [ordered]@{ lmprStage1Inbox0 = 'n8n_workflow_stage1.json'; lmprStage2Merge0 = 'n8n_workflow_stage2.json' }
$DriveFolders = [ordered]@{
    '01_Bandeja_Entrada'         = '1NtJrmUlyk1igbwQuBQTojqHODv9NSX78'
    '02_En_Proceso'              = '1CKy8r52wxtBrJRVQGA3WgvPmsxP8bjsE'
    '03_Facturacion_Consolidada' = '1tWhqj0fH24J1L5cdgNFfDe3h0zWChmI5'
    '04_Revision_Excepciones'    = '1PbjFCTb-P-4OVWha1sayJ-zcneiltfdg'
}

# --- Messages and questions ---------------------------------------------------
function Write-Step([int]$Number, [string]$Text) { Write-Host "`n=== Step ${Number}: $Text ===" -ForegroundColor Cyan }
function Write-Ok([string]$Text)   { Write-Host "  [ok] $Text" -ForegroundColor Green }
function Write-Info([string]$Text) { Write-Host "  $Text" }
function Write-Warn([string]$Text) { Write-Host "  [!] $Text" -ForegroundColor Yellow }

function Read-Value([string]$Question, [string]$Default, [string]$Pattern = '.+', [string]$Hint = 'A value is required.') {
    while ($true) {
        $label = $Question
        if ($Default) { $label = "$Question [$Default]" }
        $answer = Read-Host "  $label"
        if ($null -eq $answer) { throw 'No input available. Run this script in an interactive window.' }
        $answer = $answer.Trim()
        if (-not $answer) { $answer = $Default }
        if ($answer -match $Pattern) { return $answer }
        Write-Warn $Hint
    }
}

function Read-YesNo([string]$Question, [bool]$Default = $true) {
    $d = 'n'; if ($Default) { $d = 'y' }
    $answer = Read-Value "$Question (y/n)" $d '^(y|yes|s|si|n|no)$' 'Answer y or n.'
    return ($answer -match '^(y|s)')
}

function Read-Secret([string]$Question) {
    while ($true) {
        $secure = Read-Host "  $Question (hidden)" -AsSecureString
        $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
        try { $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr).Trim() }
        finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
        if ($plain -match '^\S+$') { return $plain }
        Write-Warn 'A value without spaces is required.'
    }
}

# --- Commands -----------------------------------------------------------------
# Windows PowerShell turns redirected stderr into errors, so native tools run with 'Continue'.
function Get-NativeOutput([string]$Exe, [string[]]$Arguments) {
    $ErrorActionPreference = 'Continue'
    $text = (& $Exe @Arguments 2>&1 | ForEach-Object { "$_" }) -join "`n"
    return [pscustomobject]@{ Code = $LASTEXITCODE; Text = $text }
}
function Invoke-Native([string]$Exe, [string[]]$Arguments, [string]$OnError) {
    $ErrorActionPreference = 'Continue'
    & $Exe @Arguments | Out-Host
    if ($LASTEXITCODE -ne 0) { throw $OnError }
}
function Test-Tool([string]$Name) { return [bool](Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue) }
function Update-Path {
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
}
function Test-DockerEngine {
    if (-not (Test-Tool 'docker')) { return $false }
    return ((Get-NativeOutput 'docker' @('info', '--format', '{{.ServerVersion}}')).Code -eq 0)
}
function Test-Volume([string]$Name) { return ((Get-NativeOutput 'docker' @('volume', 'inspect', $Name)).Code -eq 0) }

function Install-WithWinget([string]$Id, [string]$Name) {
    if (-not (Test-Tool 'winget')) { throw "winget is missing. Install $Name by hand and run this script again." }
    Invoke-Native 'winget' @('install', '-e', '--id', $Id, '--accept-package-agreements', '--accept-source-agreements') "$Name was not installed."
    Update-Path
}

# --- .env ---------------------------------------------------------------------
function Get-EnvValue([string]$File, [string]$Name) {
    if (-not (Test-Path -LiteralPath $File)) { return $null }
    foreach ($line in [IO.File]::ReadAllLines($File)) {
        if ($line -match "^\s*$([regex]::Escape($Name))\s*=(.*)$") { return $Matches[1].Trim() }
    }
    return $null
}
function Set-EnvValue([string]$File, [string]$Name, [string]$Value) {
    $lines = New-Object 'System.Collections.Generic.List[string]'
    if (Test-Path -LiteralPath $File) { foreach ($l in [IO.File]::ReadAllLines($File)) { $lines.Add($l) } }
    $found = $false
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match "^\s*$([regex]::Escape($Name))\s*=") { $lines[$i] = "$Name=$Value"; $found = $true }
    }
    if (-not $found) { $lines.Add("$Name=$Value") }
    [IO.File]::WriteAllLines($File, $lines, (New-Object Text.UTF8Encoding($false)))
}
function New-EncryptionKey {
    $bytes = New-Object byte[] 32
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
    return -join ($bytes | ForEach-Object { $_.ToString('x2') })
}

# --- Checks -------------------------------------------------------------------
function Get-HttpsStatus([string]$Domain, [string]$Address) {
    $r = Get-NativeOutput 'curl.exe' @('-s', '-o', 'NUL', '-m', '5', '-w', '%{http_code}', '--resolve', "${Domain}:443:$Address", "https://$Domain/healthz")
    return $r.Text.Trim()
}
function Wait-Until([scriptblock]$Condition, [int]$Seconds) {
    $limit = (Get-Date).AddSeconds($Seconds)
    while ((Get-Date) -lt $limit) {
        if (& $Condition) { return $true }
        Start-Sleep -Seconds 2
    }
    return $false
}
function Get-N8nSettings { return (Get-NativeOutput 'curl.exe' @('-s', '-m', '5', 'http://127.0.0.1:5678/rest/settings')).Text }
function Test-N8nReady {
    # /healthz says ok while n8n is still starting; the settings only answer when it is really ready
    return ((Get-N8nSettings) -match '"showSetupOnFirstLoad":')
}
function Test-OvhFile([string]$File) {
    if ((Get-EnvValue $File 'dns_ovh_endpoint') -notmatch '^\S+$') { return $false }
    foreach ($n in 'application_key', 'application_secret', 'consumer_key') {
        $v = Get-EnvValue $File "dns_ovh_$n"
        if (-not $v -or $v -match '^YOUR_|\.\.\.') { return $false }
    }
    return $true
}
function Get-LanAddress {
    # Only adapters that are connected and have a gateway: an unplugged one can keep an old address
    return @(Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway -and $_.NetAdapter.Status -eq 'Up' } |
        ForEach-Object { $_.IPv4Address.IPAddress })
}

# --- Steps --------------------------------------------------------------------
function Install-Tools {
    Write-Step 1 'Docker Desktop and Git'
    if (-not (Test-Tool 'docker') -or -not (Test-Tool 'git')) { Update-Path }

    if (Test-Tool 'git') { Write-Ok 'Git is installed.' }
    elseif (Read-YesNo 'Git is missing. Install it now?') { Install-WithWinget 'Git.Git' 'Git' }
    else { throw 'Git is required.' }

    if (Test-Tool 'docker') { Write-Ok 'Docker is installed.' }
    else {
        Write-Info 'Docker Desktop is free for companies under 250 employees and USD 10M revenue; larger ones need a paid plan.'
        if (-not (Read-YesNo 'Install WSL2 and Docker Desktop now (accepts their licence terms)?')) { throw 'Docker Desktop is required.' }
        if ((Get-NativeOutput 'wsl.exe' @('--status')).Code -ne 0) {
            Write-Info 'Windows will ask for administrator permission to install WSL.'
            $p = Start-Process 'wsl.exe' -ArgumentList '--install', '--no-distribution' -Verb RunAs -Wait -PassThru
            if ($p.ExitCode -notin 0, 3010) { throw "WSL installation failed (code $($p.ExitCode))." }
        }
        Install-WithWinget 'Docker.DockerDesktop' 'Docker Desktop'
        Write-Warn 'Restart Windows, open Docker Desktop once and accept its terms, then run this script again.'
        return $false
    }

    if (-not (Test-DockerEngine)) {
        $app = Join-Path $env:ProgramFiles 'Docker\Docker\Docker Desktop.exe'
        if (Test-Path -LiteralPath $app) { Write-Info 'Starting Docker Desktop (up to 3 minutes)...'; Start-Process $app }
        if (-not (Wait-Until { Test-DockerEngine } 180)) {
            throw 'Docker is not answering. Open Docker Desktop, wait for "Engine running" and run this script again.'
        }
    }
    Write-Ok 'Docker engine is running.'
    return $true
}

function Get-Project {
    Write-Step 2 'Project files'
    if ($PSScriptRoot) {
        $here = Split-Path $PSScriptRoot -Parent
        if ($here -and (Test-Path -LiteralPath (Join-Path $here 'docker-compose.yml'))) { Write-Ok "Using $here"; return $here }
    }
    $target = Read-Value 'Folder for the project' (Join-Path $HOME 'lmpr-automation')
    if (Test-Path -LiteralPath (Join-Path $target 'docker-compose.yml')) { Write-Ok "Using $target"; return $target }
    Write-Info 'The repository is private: sign in to GitHub if a window opens.'
    Invoke-Native 'git' @('clone', '-c', 'core.autocrlf=input', $RepoUrl, $target) 'The repository could not be cloned.'
    return $target
}

function Set-Environment([string]$Repo) {
    Write-Step 3 'Settings file (.env)'
    $file = Join-Path $Repo '.env'
    $current = Get-EnvValue $file 'N8N_HOST'
    $default = 'n8n.dytsas.cloud'
    if ($current -and $current -ne 'localhost') { $default = $current }
    $domain = (Read-Value 'Public name of n8n' $default '^(?!-)[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$' 'Write a full name such as n8n.example.com, without https://').ToLower()

    $wanted = [ordered]@{
        N8N_HOST = $domain; N8N_PROTOCOL = 'https'; WEBHOOK_URL = "https://$domain/"
        N8N_EDITOR_BASE_URL = "https://$domain/"; N8N_PROXY_HOPS = '1'; N8N_BIND = '127.0.0.1'
    }
    $changes = @($wanted.Keys | Where-Object { (Get-EnvValue $file $_) -ne $wanted[$_] })
    if ($changes.Count -and (Test-Path -LiteralPath $file)) {
        Write-Info 'These settings in the existing .env will change:'
        foreach ($k in $changes) { Write-Info "  $k = $(Get-EnvValue $file $k)  ->  $($wanted[$k])" }
        if (-not (Read-YesNo 'Apply these changes?')) { throw 'Stopped: .env was not changed.' }
    }
    foreach ($k in $changes) { Set-EnvValue $file $k $wanted[$k] }

    # The key encrypts the saved credentials: never replace one, and never invent one for existing data
    if (Get-EnvValue $file 'N8N_ENCRYPTION_KEY') { Write-Ok 'Encryption key kept.' }
    elseif (Test-Volume $DataVolume) {
        Write-Warn "n8n data already exists (volume $DataVolume), so no new key was created. n8n will use the key stored there."
        Write-Info 'If you know that key, add it to .env as N8N_ENCRYPTION_KEY.'
    }
    else {
        Set-EnvValue $file 'N8N_ENCRYPTION_KEY' (New-EncryptionKey)
        Write-Ok 'New encryption key created.'
        Write-Warn "Copy N8N_ENCRYPTION_KEY from $file to your password manager. Without it the saved credentials are lost."
        [void](Read-Host '  Press Enter when it is saved')
    }
    Write-Ok "$file is ready."
    return $domain
}

function Start-Stack([string]$Repo) {
    Write-Step 4 'Start n8n and Stirling-PDF'
    Push-Location -LiteralPath $Repo
    try { Invoke-Native 'docker' @('compose', 'up', '-d', 'stirling-pdf', 'n8n') 'The containers did not start. See the messages above.' }
    finally { Pop-Location }
    Write-Info 'Waiting for n8n (up to 2 minutes)...'
    $ready = Wait-Until { Test-N8nReady } 120
    if (-not $ready) { throw 'n8n is not answering. Check: docker logs lmpr-n8n' }
    Write-Ok 'n8n is healthy.'
    $ready = Wait-Until { (Get-NativeOutput 'docker' @('exec', 'lmpr-n8n', 'wget', '-qO-', 'http://stirling-pdf:8080/api/v1/info/status')).Code -eq 0 } 120
    if ($ready) { Write-Ok 'Stirling-PDF answers to n8n.' }
    else { Write-Warn 'Stirling-PDF is not answering yet. Check: docker logs lmpr-stirling-pdf' }
}

function Confirm-Dns([string]$Domain) {
    Write-Step 5 'DNS record'
    $found = @(Get-LanAddress)
    $suggested = ''
    if ($found.Count) { $suggested = $found[0] }
    if ($found.Count -gt 1) { Write-Info "Connected addresses: $($found -join ', ')" }
    $ip = Read-Value 'LAN address of this PC' $suggested '^((25[0-5]|2[0-4]\d|1?\d?\d)(\.|$)){4}$' 'Write an address such as 192.168.1.50'
    if ($found -notcontains $ip) { Write-Warn "$ip is not an address of a connected adapter on this PC." }
    while ($true) {
        try { Clear-DnsClientCache } catch { Write-Verbose 'DNS cache not cleared' }
        $now = @(Resolve-DnsName $Domain -Type A -DnsOnly -ErrorAction SilentlyContinue | Where-Object { $_.Type -eq 'A' } | ForEach-Object { $_.IPAddress })
        if ($now.Count -eq 1 -and $now[0] -eq $ip) { Write-Ok "$Domain points to $ip"; break }
        $shown = 'nothing'; if ($now.Count) { $shown = $now -join ', ' }
        Write-Warn "$Domain points to $shown"
        Write-Info "In OVH (Domain names > DNS zone) set the A record of $Domain to $ip, and reserve $ip in the router."
        Write-Info 'Any other server using this name stops receiving visits. The certificate does not depend on this step.'
        if (-not (Read-YesNo 'Check again now? (n = continue and do it later)' $false)) { break }
    }
    return $ip
}

function Get-SecretsFolder([string]$Repo) {
    $default = Join-Path (Split-Path $Repo -Parent) 'lmpr-secrets'
    $repoFull = [IO.Path]::GetFullPath($Repo).TrimEnd('\') + '\'
    while ($true) {
        $folder = Read-Value 'Folder for the OVH keys (ovh.ini), outside the project' $default '^[A-Za-z]:\\[^"]+$' 'Write a full path such as D:\lmpr-secrets'
        $folder = [IO.Path]::GetFullPath($folder).TrimEnd('\')
        if (-not ($folder + '\').StartsWith($repoFull, [StringComparison]::OrdinalIgnoreCase)) { break }
        Write-Warn 'Choose a folder outside the project, so the keys can never be committed.'
    }
    $file = Join-Path $folder 'ovh.ini'
    if (Test-OvhFile $file) { Write-Ok "Using the keys in $file"; return $folder }

    if ((Test-Path -LiteralPath $file) -and (Get-Item -LiteralPath $file).Length -gt 0) {
        if (-not (Read-YesNo "$file is incomplete. Replace it?" $false)) { throw "Complete $file (format: terraform/ovh.ini.example) and run this script again." }
    }
    Write-Info 'Create the keys at https://eu.api.ovh.com/createToken/ (rights: docs/HTTPS_LETSENCRYPT.md, section 2).'
    $endpoint = Read-Value 'OVH endpoint' 'ovh-eu' '^(ovh|kimsufi|soyoustart)-(eu|ca|us)$' 'For example ovh-eu'
    $lines = @(
        "dns_ovh_endpoint = $endpoint"
        "dns_ovh_application_key = $(Read-Secret 'Application key')"
        "dns_ovh_application_secret = $(Read-Secret 'Application secret')"
        "dns_ovh_consumer_key = $(Read-Secret 'Consumer key')"
    )
    [void](New-Item -ItemType Directory -Force -Path $folder)
    [IO.File]::WriteAllLines($file, [string[]]$lines, (New-Object Text.UTF8Encoding($false)))
    Write-Ok "$file saved."
    if (Read-YesNo "Allow only your Windows user to open ${folder}?" $false) {
        Invoke-Native 'icacls.exe' @($folder, '/inheritance:r', '/grant:r', "${env:USERNAME}:(OI)(CI)F") 'The folder permissions could not be changed.'
    }
    return $folder
}

function Request-Certificate([string]$Domain, [string]$Secrets) {
    $volumes = @('run', '--rm', '-v', "${Secrets}:/secrets:ro", '-v', "${CertVolume}:/etc/letsencrypt", $CertbotImage)
    $state = Get-NativeOutput 'docker' ($volumes + @('certificates', '--cert-name', $Domain))
    if ($state.Text -match 'Another instance of Certbot') { throw 'Another certbot is running. Wait for it to finish and run this script again.' }
    if ($state.Code -ne 0) { throw "The certificates could not be read:`n$($state.Text)" }
    if ($state.Text -match 'VALID: (\d+) days?' -and [int]$Matches[1] -ge 30) { Write-Ok "Certificate valid for $($Matches[1]) more days."; return }

    $request = $volumes + @('certonly', '--non-interactive', '--agree-tos', '--register-unsafely-without-email', '--keep-until-expiring',
        '--dns-ovh', '--dns-ovh-credentials', '/secrets/ovh.ini', '--dns-ovh-propagation-seconds', '90', '-d', $Domain)
    Write-Info "A certificate for $Domain will be requested from Let's Encrypt. The name becomes visible in public certificate logs."
    if (-not (Read-YesNo "Continue and accept the Let's Encrypt terms?")) { throw 'Stopped: no certificate was requested.' }
    Write-Info 'Test request first (about 2 minutes)...'
    Invoke-Native 'docker' ($request + '--dry-run') 'The test request failed. Check the OVH keys and their rights (docs/HTTPS_LETSENCRYPT.md, section 2).'
    Write-Info 'Real request (about 2 minutes)...'
    Invoke-Native 'docker' $request 'The certificate was not issued. See the messages above.'
    Write-Ok 'Certificate issued.'
}

function Start-Proxy([string]$Repo, [string]$Domain, [string]$Address) {
    $running = (Get-NativeOutput 'docker' @('ps', '-q', '--filter', 'name=^lmpr-nginx$')).Text.Trim()
    if (-not $running) {
        $busy = @(Get-NetTCPConnection -State Listen -LocalPort 80, 443 -ErrorAction SilentlyContinue)
        if ($busy.Count) {
            $who = ($busy | ForEach-Object { "$($_.LocalPort) ($((Get-Process -Id $_.OwningProcess -ErrorAction SilentlyContinue).ProcessName))" } | Sort-Object -Unique) -join ', '
            throw "Ports 80 and 443 must be free. In use: $who"
        }
    }
    $file = Join-Path $Repo '.env'
    $profiles = @("$(Get-EnvValue $file 'COMPOSE_PROFILES')" -split ',' | Where-Object { $_ })
    if ($profiles -notcontains 'https') { Set-EnvValue $file 'COMPOSE_PROFILES' (($profiles + 'https') -join ',') }
    Push-Location -LiteralPath $Repo
    try { Invoke-Native 'docker' @('compose', 'up', '-d') 'nginx did not start. See the messages above.' }
    finally { Pop-Location }
    Invoke-Native 'docker' @('exec', 'lmpr-nginx', 'nginx', '-s', 'reload') 'nginx did not accept its settings. Check: docker logs lmpr-nginx'

    if (-not (Wait-Until { (Get-HttpsStatus $Domain '127.0.0.1') -eq '200' } 60)) { throw 'HTTPS is not answering. Check: docker logs lmpr-nginx' }
    Write-Ok "https://$Domain works on this PC with a trusted certificate."
    if ((Get-HttpsStatus $Domain $Address) -eq '200') { Write-Ok "It also answers on $Address." }
    else { Write-Warn "It does not answer on $Address. Check the address given in step 5." }

    $blocked = @(Get-NetFirewallRule -DisplayName 'Docker Desktop Backend' -ErrorAction SilentlyContinue |
        Where-Object { $_.Enabled -eq 'True' -and $_.Direction -eq 'Inbound' -and $_.Action -eq 'Block' })
    if ($blocked.Count) {
        Write-Warn 'Windows Firewall blocks Docker, so other computers cannot connect.'
        Write-Info 'Open "Windows Defender Firewall > Inbound Rules" and set "Docker Desktop Backend" to Allow.'
    }
}

function Register-Renewal([string]$Repo, [string]$Secrets) {
    $name = 'LMPR certificate renewal'
    if (Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue) { Write-Ok "Scheduled task '$name' already exists."; return }
    if (-not (Read-YesNo 'Create a weekly Windows task that renews the certificate (Mondays, 12:00)?')) {
        Write-Warn 'The certificate will not renew by itself.'
        return
    }
    $script = Join-Path $Repo 'scripts\renew-certificate.ps1'
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$script`" -SecretsFolder `"$Secrets`""
    $trigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Monday -At '12:00'
    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 1)
    try {
        [void](Register-ScheduledTask -TaskName $name -Action $action -Trigger $trigger -Settings $settings -Description 'Renews the n8n HTTPS certificate and reloads nginx')
        Write-Ok "Task '$name' created. It runs while you are signed in and Docker is running."
    }
    catch { Write-Warn "The task could not be created: $($_.Exception.Message)" }
}

# --- n8n configuration (steps 7 to 9) -------------------------------------------
function Test-Autostart {
    Write-Step 7 'Start with Windows'
    $file = Join-Path $env:APPDATA 'Docker\settings-store.json'
    $auto = $false
    if (Test-Path -LiteralPath $file) {
        try { $auto = [bool]((Get-Content -LiteralPath $file -Raw | ConvertFrom-Json).AutoStart) } catch { Write-Verbose 'Docker settings not readable' }
    }
    if ($auto) { Write-Ok 'Docker Desktop starts when you sign in, and the containers start with it.' }
    else {
        Write-Warn 'Docker Desktop does not start by itself, so the automation stays off after a restart.'
        Write-Info 'In Docker Desktop: Settings > General > "Start Docker Desktop when you sign in to your computer".'
    }
}

function Test-DnsHere([string]$Domain) {
    $lan = @(Get-LanAddress)
    $now = @(Resolve-DnsName $Domain -Type A -ErrorAction SilentlyContinue | Where-Object { $_.Type -eq 'A' } | ForEach-Object { $_.IPAddress })
    return [bool]@($now | Where-Object { $lan -contains $_ }).Count
}
function Test-OwnerReady { return ((Get-N8nSettings) -match '"showSetupOnFirstLoad":false') }
function Test-N8nItem([string]$Kind, [string]$Id) {
    # Lists ids only; exported credentials stay encrypted
    $command = 'n8n list:workflow'
    if ($Kind -eq 'credential') { $command = 'n8n export:credentials --all' }
    $r = Get-NativeOutput 'docker' @('exec', $N8nContainer, 'sh', '-c', $command)
    return ($r.Text -match "(?<![A-Za-z0-9])$([regex]::Escape($Id))(?![A-Za-z0-9])")
}
function Test-DriveSignIn {
    # The credential is read inside the container; only the number of matches comes out
    $r = Get-NativeOutput 'docker' @('exec', $N8nContainer, 'sh', '-c', "n8n export:credentials --id=$DriveCredentialId --decrypted | grep -c access_token")
    return ($r.Text -match '(?m)^[1-9]\d*\s*$')
}

function Import-Credential([string]$Id, [string]$Name, [string]$Type, [hashtable]$Data) {
    $ErrorActionPreference = 'Continue'
    $OutputEncoding = New-Object Text.UTF8Encoding($false)
    $json = '[' + (@{ id = $Id; name = $Name; type = $Type; data = $Data } | ConvertTo-Json -Depth 5 -Compress) + ']'
    # Sent through standard input: the keys never reach the command line or the Windows disk
    # tr drops the invisible marker (BOM) that Windows PowerShell adds
    $command = 'umask 077; f=/tmp/lmpr-credential.json; tr -cd ''\11\12\15\40-\176'' > $f; n8n import:credentials --input=$f; r=$?; rm -f $f; exit $r'
    $out = ($json | & docker exec -i $N8nContainer sh -c $command 2>&1 | ForEach-Object { "$_" }) -join "`n"
    if ($LASTEXITCODE -ne 0) { throw "The credential '$Name' could not be saved in n8n.`n$out" }
    Write-Ok "Credential '$Name' saved in n8n."
}

function Set-Credentials([string]$Domain) {
    $name = 'Google Gemini(PaLM) Api account'
    if ((Test-N8nItem 'credential' $GeminiCredentialId) -and -not (Read-YesNo "'$name' already exists. Replace its key?" $false)) { Write-Ok 'Gemini key kept.' }
    else {
        Write-Info 'Create the Gemini key at https://aistudio.google.com/apikey (use a paid plan before processing real patients).'
        Import-Credential $GeminiCredentialId $name 'googlePalmApi' @{ host = 'https://generativelanguage.googleapis.com'; apiKey = (Read-Secret 'Gemini API key') }
    }
    $name = 'Google Drive account'
    if ((Test-N8nItem 'credential' $DriveCredentialId) -and -not (Read-YesNo "'$name' already exists. Replace it? (you will have to sign in again)" $false)) { Write-Ok 'Google Drive credential kept.' }
    else {
        Write-Info 'You need the OAuth client from Google Cloud (docs/N8N_GOOGLE_SETUP.md). Its redirect URI must be:'
        Write-Info "  https://$Domain/rest/oauth2-credential/callback"
        $id = Read-Value 'Google client ID' '' '^[\w-]+\.apps\.googleusercontent\.com$' 'It ends in .apps.googleusercontent.com'
        Import-Credential $DriveCredentialId $name 'googleDriveOAuth2Api' @{ clientId = $id; clientSecret = (Read-Secret 'Google client secret') }
    }
}

function Read-FolderIds {
    $map = [ordered]@{}
    if (Read-YesNo 'Use the current LMPR_Facturacion folders in Google Drive? (n = another Drive account or other folders)') { return $map }
    Write-Info 'Create the four folders in Google Drive, open each one and copy its address from the browser.'
    foreach ($name in $DriveFolders.Keys) {
        $link = Read-Value "Link of $name" '' '^(https://drive\.google\.com/\S*folders/)?[\w-]{20,}(\?\S*)?$' 'Paste the folder address (https://drive.google.com/drive/folders/...)'
        $map[$DriveFolders[$name]] = (($link -replace '\?.*$', '') -split '/')[-1]
    }
    if (@($map.Values | Select-Object -Unique).Count -ne $DriveFolders.Count) { throw 'The four folders must be different.' }
    return $map
}

function Import-Workflows([string]$Repo) {
    $pending = @()
    foreach ($id in $Workflows.Keys) {
        if (-not (Test-N8nItem 'workflow' $id) -or (Read-YesNo "Workflow $($Workflows[$id]) is already in n8n. Replace it? (changes made in n8n are lost and it is turned off)" $false)) { $pending += $id }
    }
    if (-not $pending.Count) { Write-Ok 'Workflows kept.'; return }
    $folders = Read-FolderIds
    foreach ($id in $pending) {
        $json = [IO.File]::ReadAllText((Join-Path $Repo $Workflows[$id]))
        foreach ($old in $folders.Keys) { $json = $json.Replace($old, $folders[$old]) }
        # A fixed id makes a second import update the workflow instead of duplicating it
        $json = ([regex]'^\s*\{').Replace($json, "{`"id`": `"$id`", `"active`": false,", 1)
        $temp = [IO.Path]::GetTempFileName()
        try {
            [IO.File]::WriteAllText($temp, $json, (New-Object Text.UTF8Encoding($false)))
            $r = Get-NativeOutput 'docker' @('cp', $temp, "${N8nContainer}:/tmp/$id.json")
            if ($r.Code -ne 0) { throw $r.Text }
        }
        finally { Remove-Item -LiteralPath $temp }
        $r = Get-NativeOutput 'docker' @('exec', $N8nContainer, 'n8n', 'import:workflow', "--input=/tmp/$id.json")
        if ($r.Code -ne 0 -or -not (Test-N8nItem 'workflow' $id)) { throw "Workflow $($Workflows[$id]) was not imported.`n$($r.Text)" }
        Write-Ok "Imported $($Workflows[$id]) (turned off)."
    }
}

function Initialize-N8n([string]$Repo, [string]$Domain) {
    Write-Step 8 'Configure n8n'
    if (-not (Test-DnsHere $Domain)) {
        throw "$Domain does not point to this PC yet, so the n8n page and the Google sign-in would reach another server. Change the DNS record (step 5), then run this script with -FromStep 8."
    }
    if (-not (Test-OwnerReady)) {
        Write-Info 'Create the owner account in the browser window that opens (and enter the licence key if you have one).'
        Start-Process "https://$Domain/setup"
        while (-not (Test-OwnerReady)) { [void](Read-Host '  Press Enter when the account is created') }
    }
    Write-Ok 'n8n has an owner account.'
    Set-Credentials $Domain
    Import-Workflows $Repo
    while (-not (Test-DriveSignIn)) {
        Write-Info "In the browser: open 'Google Drive account', click 'Sign in with Google' and accept."
        Start-Process "https://$Domain/home/credentials/$DriveCredentialId"
        if ((Read-Value 'Press Enter when you are signed in, or type skip' 'done' '^(done|skip)$' 'Press Enter or type skip.') -eq 'skip') {
            Write-Warn 'Google Drive is not connected, so the automation cannot run yet.'
            return $false
        }
    }
    Write-Ok 'Google Drive is signed in. While the Google app is in "Testing", the sign-in expires every 7 days.'
    return $true
}

function Get-ActiveWorkflows {
    $text = (Get-NativeOutput 'docker' @('exec', $N8nContainer, 'n8n', 'list:workflow', '--active=true')).Text
    return @($Workflows.Keys | Where-Object { $text -match "(?m)^$_\|" })
}
function Start-Automation {
    Write-Step 9 'Turn on the automation'
    if (@(Get-ActiveWorkflows).Count -eq $Workflows.Count) { Write-Ok 'The automation is already on.'; return }
    Write-Warn 'Once on, every PDF in 01_Bandeja_Entrada is read and MOVED, and scans are sent to Google Gemini.'
    Write-Info '- First test with invented documents, then with copies, never with originals.'
    Write-Info '- Real patient data needs a paid Gemini plan and your approval of its data terms (Law 1581).'
    Write-Info '- The workflows must be off on any other server that uses the same Drive folders.'
    if (-not (Read-YesNo 'Turn it on now?' $false)) { Write-Info 'Left off. To turn it on later, run this script with -FromStep 9.'; return }
    foreach ($id in $Workflows.Keys) {
        $r = Get-NativeOutput 'docker' @('exec', $N8nContainer, 'n8n', 'publish:workflow', "--id=$id")
        if ($r.Code -ne 0) { throw "Workflow $($Workflows[$id]) could not be turned on.`n$($r.Text)" }
    }
    Invoke-Native 'docker' @('restart', $N8nContainer) 'n8n could not be restarted.'
    if (-not (Wait-Until { Test-N8nReady } 120)) { throw 'n8n is not answering after the restart. Check: docker logs lmpr-n8n' }
    if (@(Get-ActiveWorkflows).Count -ne $Workflows.Count) { throw 'n8n does not show both workflows as on. Check them in the n8n page.' }
    Write-Ok 'The automation is on: each workflow runs every minute. Follow it in n8n > Executions.'
}

# --- Main ---------------------------------------------------------------------
try {
    Write-Host 'LMPR automation - guided install for Windows (Docker Desktop)' -ForegroundColor Cyan
    if ($FromStep -le 1) { if (-not (Install-Tools)) { exit 0 } }
    else {
        if (-not (Test-Tool 'docker')) { Update-Path }
        if (-not (Test-DockerEngine)) { throw 'Docker is not running. Start Docker Desktop, or run without -FromStep.' }
    }
    $repo = Get-Project

    $domain = $null
    if ($FromStep -gt 3) { $domain = Get-EnvValue (Join-Path $repo '.env') 'N8N_HOST' }
    if (-not $domain -or $domain -eq 'localhost') { $domain = Set-Environment $repo }

    # Compose expects this volume to exist as soon as the https profile is on
    if (-not (Test-Volume $CertVolume)) { Invoke-Native 'docker' @('volume', 'create', $CertVolume) 'The certificate volume could not be created.' }

    if ($FromStep -le 4) { Start-Stack $repo }
    elseif (-not (Wait-Until { Test-N8nReady } 30)) {
        throw 'n8n is not running. Run this script again with -FromStep 4.'
    }

    if ($FromStep -le 6) {
        if ($FromStep -le 5) { $address = Confirm-Dns $domain }
        else { $address = @(Get-LanAddress)[0]; if (-not $address) { $address = '127.0.0.1' } }
        Write-Step 6 'HTTPS'
        $secrets = Get-SecretsFolder $repo
        Request-Certificate $domain $secrets
        Start-Proxy $repo $domain $address
        Register-Renewal $repo $secrets
    }
    if ($FromStep -le 7) { Test-Autostart }
    # With -FromStep 9 an n8n that is already configured is not asked about again
    $ready = $FromStep -eq 9 -and (Test-DriveSignIn) -and -not @($Workflows.Keys | Where-Object { -not (Test-N8nItem 'workflow' $_) }).Count
    if (-not $ready -and -not (Initialize-N8n $repo $domain)) {
        Write-Host "`nAlmost done: sign in to Google Drive in n8n, then run this script with -FromStep 8." -ForegroundColor Yellow
        exit 0
    }
    Start-Automation

    Write-Host "`nInstallation finished." -ForegroundColor Green
    Write-Host "n8n: https://$domain"
    exit 0
}
catch {
    Write-Host "`nStopped: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host 'You can run this script again: finished steps are kept.'
    exit 1
}
