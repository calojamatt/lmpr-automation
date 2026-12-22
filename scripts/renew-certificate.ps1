<#
.SYNOPSIS
  Renews the n8n HTTPS certificate if it is due and reloads nginx. Run weekly by the task that install-windows.ps1 creates.
.PARAMETER SecretsFolder
  Folder that contains ovh.ini. The log (renewal.log) is written there too.
.PARAMETER DryRun
  Test only: nothing is replaced.
#>
[CmdletBinding()]
param([Parameter(Mandatory = $true)][string]$SecretsFolder, [switch]$DryRun)

$ErrorActionPreference = 'Continue'
$env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
$log = Join-Path $SecretsFolder 'renewal.log'
function Write-Log([string]$Text) {
    $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $Text"
    Write-Host $line
    Add-Content -LiteralPath $log -Value $line -Encoding UTF8
}

if (-not (Test-Path -LiteralPath (Join-Path $SecretsFolder 'ovh.ini'))) { Write-Error "ovh.ini not found in $SecretsFolder"; exit 1 }

$arguments = @('run', '--rm', '-v', "${SecretsFolder}:/secrets:ro", '-v', 'lmpr_letsencrypt:/etc/letsencrypt', 'certbot/dns-ovh', 'renew')
if ($DryRun) { $arguments += @('--dry-run', '--no-random-sleep-on-renew') }
Write-Log 'Renewal started'
& docker @arguments 2>&1 | ForEach-Object { Write-Log "$_" }
if ($LASTEXITCODE -ne 0) { Write-Log "FAILED: certbot exit code $LASTEXITCODE"; exit 1 }

& docker exec lmpr-nginx nginx -s reload 2>&1 | ForEach-Object { Write-Log "$_" }
if ($LASTEXITCODE -ne 0) { Write-Log 'FAILED: nginx was not reloaded'; exit 1 }
Write-Log 'Finished'
exit 0
