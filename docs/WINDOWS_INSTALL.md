# Installing on a Windows machine (Docker or Podman)

The stack is two Linux containers (n8n and Stirling-PDF) defined in `docker-compose.yml`. On Windows they run
inside a Linux VM that the container tool manages. The Proxmox files (`terraform/`, AppArmor and netavark
fixes) do not apply. Steps marked **untested** have not been run on Windows by this project yet; the compose file
and workflows were tested on Ubuntu 24.04 with rootful Podman.

## 0. Before you start

- Windows 10/11 Pro or Windows Server 2022+, virtualization enabled in the BIOS, 8 GB RAM or more,
  40 GB free disk, administrator rights.
- Keep the repository under `C:\Users\<you>\` (the VM shares only that tree with the containers).
- The repository must contain the committed workflow files `n8n_workflow_stage1.json` and
  `n8n_workflow_stage2.json` (`git pull` after they are pushed).
- Have ready: the domain and DNS access (OVH), the n8n licence key, a Google Cloud OAuth client
  (see `N8N_GOOGLE_SETUP.md`), and a Gemini API key on a **paid** plan before real patient data is used.
- Never commit `.env`, `ovh.ini`, `client_secret*.json` or the encryption key.

## Quick way: guided script (Docker Desktop)

`scripts/install-windows.ps1` installs what n8n needs, configures n8n and turns the automation on, asking for input when
needed. From the project folder, in a normal PowerShell window:
```powershell
powershell -ExecutionPolicy Bypass -File scripts\install-windows.ps1
```
| Script step | What it does |
|---|---|
| 1 to 6 | Sections 1 to 6 below: Docker, project, `.env`, containers, DNS check, HTTPS and weekly certificate renewal |
| 7 | Checks that Docker Desktop starts with Windows |
| 8 | Owner account and Google sign-in (both in the browser), Gemini and Google Drive credentials, imports both workflows |
| 9 | Turns the workflows on, only after you confirm |

- Have ready: OVH API keys, Gemini API key, Google OAuth client ID and secret (`N8N_GOOGLE_SETUP.md`).
- On a new PC, first download the project as in section 2, or copy only this script: it will offer to clone the repository.
- It can be run again at any time; finished steps are detected and kept. `-FromStep 8` starts at a given script step.
- Step 8 needs the DNS record to point to this PC, because Google returns to the public name after the sign-in.
- Credentials are saved with the ids the workflow files already use, so no node has to be edited.
- By hand: Docker Desktop terms and restart, DNS record in OVH, address reservation in the router, and saving the
  encryption key in a password manager. Licence key: n8n, Settings, Usage and plan.
- Test first with invented documents (section 9). Podman and Hyper-V users follow the manual steps.

## 1. Choose the container tool

| Option | When | Notes |
|---|---|---|
| **Docker Desktop (WSL2)** | Fastest to set up | Free for small companies (under 250 employees and under USD 10M revenue), paid otherwise. Starts when a user logs in. |
| **Podman (machine on WSL2)** | Docker is not allowed | Free. Needs a compose provider. Start at boot needs a scheduled task. |
| **Ubuntu VM on Hyper-V** | Server host | Closest to the tested setup; then follow `HTTPS_LETSENCRYPT.md` inside the VM instead of section 6. |

### 1A. Docker Desktop
```powershell
wsl --install --no-distribution        # reboot if asked
winget install -e --id Docker.DockerDesktop
docker version ; docker compose version
```
In Docker Desktop settings enable "Use the WSL 2 based engine" and "Start Docker Desktop when you sign in".

### 1B. Podman
```powershell
wsl --install --no-distribution        # reboot if asked
winget install -e --id RedHat.Podman
podman machine init --cpus 2 --memory 4096 --disk-size 40 --rootful --now
podman info
pip install podman-compose             # needs Python 3
```
`podman-compose` can exit with code 0 even when containers fail, so always check `podman ps`.

In the rest of this guide, `compose` means `docker compose` (Docker) or `podman-compose` (Podman),
and `ctr` means `docker` or `podman`.

## 2. Get the project
```powershell
cd $HOME
git clone https://github.com/calojamatt/lmpr-automation.git
cd lmpr-automation
git config core.autocrlf input         # keep LF line endings
```
The repository is private; sign in with your GitHub account or a token when asked.

## 3. Create the `.env` file (repository root)

Terraform wrote this file on the Proxmox server; on Windows you create it by hand. It is git-ignored.
Generate the encryption key first and store it in a password manager **before** the first start:

```powershell
$b = New-Object byte[] 32
[Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b)
$key = -join ($b | ForEach-Object { $_.ToString('x2') })

@"
N8N_HOST=n8n.dytsas.cloud
N8N_PROTOCOL=https
WEBHOOK_URL=https://n8n.dytsas.cloud/
N8N_EDITOR_BASE_URL=https://n8n.dytsas.cloud/
N8N_PROXY_HOPS=1
N8N_BIND=127.0.0.1
GEMINI_API_KEY=
N8N_ENCRYPTION_KEY=$key
"@ | Set-Content -Encoding ascii .env
```
- Replace `n8n.dytsas.cloud` if the production name differs. The name must match the Google OAuth redirect URI.
- `N8N_ENCRYPTION_KEY` encrypts the saved Drive and Gemini credentials. If it is lost, they must be re-entered.
  If you restore an old data volume, use that volume's original key instead of a new one.
- `N8N_BIND=127.0.0.1` keeps n8n reachable only through the HTTPS proxy. Stirling-PDF is never published.
- To test before HTTPS is ready, use `N8N_PROTOCOL=http`, `WEBHOOK_URL=http://localhost:5678/`,
  `N8N_PROXY_HOPS=0`. Google Drive sign-in will not work over plain HTTP except on `localhost`.

## 4. Start the stack
```powershell
compose up -d
ctr ps                                 # lmpr-n8n and lmpr-stirling-pdf must be Up
ctr exec lmpr-n8n wget -qO- http://127.0.0.1:5678/healthz
ctr exec lmpr-n8n wget -qO- http://stirling-pdf:8080/api/v1/info/status
```
Expected: `{"status":"ok"}` from n8n and any HTTP answer from Stirling-PDF. These two check commands were not
verified on the server (it was unreachable when this guide was written); if `wget` is missing in an image, use
`curl` from the host against the published n8n port instead.
The first start downloads the images (a few minutes).

## 5. DNS
In the OVH DNS zone, point the `A` record of the chosen name to the Windows host's LAN address.
Only one machine can use the name: switch the old server off or remove its record first.
Check with `nslookup n8n.dytsas.cloud`.

## 6. HTTPS (tested on Windows with Docker Desktop only)

The certificate uses Let's Encrypt DNS-01 with the OVH API, so no port is opened to the internet
(token rights and `ovh.ini` format are in `HTTPS_LETSENCRYPT.md`).

1. Create `C:\lmpr-secrets\ovh.ini` (outside the repository), restrict it to your user, and fill it in using the
   format of `terraform/ovh.ini.example`:
   ```powershell
   New-Item -ItemType Directory -Force C:\lmpr-secrets
   icacls C:\lmpr-secrets /inheritance:r /grant:r "${env:USERNAME}:(OI)(CI)F"
   notepad C:\lmpr-secrets\ovh.ini
   Test-Path C:\lmpr-secrets\ovh.ini -PathType Leaf      # must print True (not ovh.ini.txt)
   ```
2. Request the certificate with the certbot container. Run it as **one line**; first with `--dry-run` (staging,
   no rate limits), then again without it:
   ```powershell
   ctr run --rm -v C:\lmpr-secrets:/secrets:ro -v lmpr_letsencrypt:/etc/letsencrypt certbot/dns-ovh certonly --non-interactive --agree-tos --register-unsafely-without-email --dns-ovh --dns-ovh-credentials /secrets/ovh.ini --dns-ovh-propagation-seconds 90 -d n8n.dytsas.cloud --dry-run
   ```
   A warning about unsafe permissions on `ovh.ini` may appear with a Windows folder mount.
3. Start nginx, which is the `nginx` service in `docker-compose.yml` (settings in `nginx/n8n.conf.template`; it
   redirects 80 to 443 and proxies to n8n). It only starts when `.env` contains this line:
   ```
   COMPOSE_PROFILES=https
   ```
   ```powershell
   compose up -d
   curl.exe --resolve n8n.dytsas.cloud:443:127.0.0.1 https://n8n.dytsas.cloud/healthz     # {"status":"ok"}
   ```
4. Schedule the renewal weekly with Windows Task Scheduler (use the folder that holds your `ovh.ini`). It waits a
   random time of several minutes; add `--dry-run --no-random-sleep-on-renew` to test it by hand:
   ```powershell
   ctr run --rm -v C:\lmpr-secrets:/secrets:ro -v lmpr_letsencrypt:/etc/letsencrypt certbot/dns-ovh renew
   ctr exec lmpr-nginx nginx -s reload
   ```

**Access from other computers on the LAN.** Docker Desktop publishes on all addresses, so no `portproxy` is needed, but
the inbound firewall rules "Docker Desktop Backend" must be Allow (a Block rule wins over an Allow rule).
In the DNS record use the address of the adapter that is really connected (`Get-NetAdapter`), and reserve it in the router.

With Podman, publish the port to Windows and open the firewall (untested):
```powershell
netsh interface portproxy add v4tov4 listenport=443 listenaddress=0.0.0.0 connectport=443 connectaddress=127.0.0.1
New-NetFirewallRule -DisplayName "n8n HTTPS" -Direction Inbound -Protocol TCP -LocalPort 443 -Action Allow
```
If this is too much for the first test, any HTTPS reverse proxy (Caddy with the OVH DNS module, win-acme,
a Cloudflare Tunnel) works as long as it proxies to `127.0.0.1:5678` with WebSocket support.

## 7. Start at boot

- **Docker Desktop:** enable start on sign-in and configure Windows auto-logon, or use WSL2 with Docker Engine
  started by a scheduled task. `restart: always` in the compose file restarts the containers once the engine is up.
- **Podman:** create a scheduled task "At startup", user account, "Run whether user is logged on or not",
  action `podman machine start`. Inside the VM enable the restart service:
  ```powershell
  podman machine ssh "sudo systemctl enable podman-restart"
  ```
- Set Windows Update active hours, and test with one real reboot: both containers and the site must come back
  without anyone signing in.

## 8. Configure n8n

1. Open `https://n8n.dytsas.cloud` and create the owner account.
2. Enter the licence key (Settings, Usage and plan). It needs internet access from the container.
3. Create the credentials (details in `N8N_GOOGLE_SETUP.md`):
   - **Google Gemini(PaLM) Api** with the API key.
   - **Google Drive OAuth2**. In Google Cloud the OAuth client must list the redirect URI
     `https://n8n.dytsas.cloud/rest/oauth2-credential/callback`. While the OAuth app is in Testing, the sign-in
     expires every 7 days and must be reconnected.
4. Create the Drive folders `LMPR_Facturacion/01_Bandeja_Entrada`, `02_En_Proceso`, `03_Facturacion_Consolidada`,
   `04_Revision_Excepciones`. If this is a different Drive account than before, the folder IDs inside the workflow
   files change and the workflows must be regenerated.
5. Import `n8n_workflow_stage1.json` and `n8n_workflow_stage2.json` (Workflows, Import from file).
   Open each Drive and Gemini node and select the new credentials (the imported files carry the IDs of the old server).
6. Optional: create an n8n API key (Settings, n8n API) for scripted tests. Keep it out of git and docs.
7. Leave both workflows inactive until the test below.

## 9. Test

1. First test with invented PDFs, never real patient data.
2. Then test with copies of a few real files (the workflows move files out of the inbox, so never use originals).
   Confirm the Gemini key is on a paid plan first.
3. Activate both workflows, watch the Drive folders and the n8n Executions list, then deactivate.
   Details of the expected outcomes are in `WORKFLOW_DIAGRAM.md` and `CHANGELOG.md`.

## 10. Operation

- **Updates:** `git pull`, then `compose pull` and `compose up -d`. Pin image versions before production
  (the compose file uses `latest`).
- **Backups:** the n8n volume and the encryption key.
  ```powershell
  ctr volume export lmpr_n8n_data -o n8n_data_backup.tar     # Podman
  ```
  With Docker Desktop, use a throwaway container that archives the volume. Export the workflows too.
  Store backups outside the host.
- **Logs:** `ctr logs lmpr-n8n`, `ctr logs lmpr-stirling-pdf`.
- **Retention:** executions are pruned after 168 hours (`EXECUTIONS_DATA_MAX_AGE`). Executions can contain
  patient names and numbers, so keep the access to n8n restricted.

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| `compose up` finishes but nothing runs | `podman-compose` exits 0 on failure; run `podman ps -a` and `podman logs` |
| n8n shows "Mismatching encryption keys" | `.env` key differs from the key in the data volume; use the volume's original key |
| Licence activation: Connection Error | The container cannot resolve DNS; check the VM's network and the host firewall |
| Google sign-in refuses the redirect | The redirect URI in Google Cloud does not match the public HTTPS name |
| Site unreachable from other computers | Missing `netsh portproxy` or firewall rule, or the A record points elsewhere |
| Containers gone after reboot | The VM or Docker engine did not start; revisit section 7 |
| "Certbot doesn't know how to automatically configure the web server" | certbot ran without `certonly`: the command was split across lines. Run it as one line (section 6, step 2) |
| Scripts fail with `\r` errors | CRLF line endings; use `core.autocrlf input` and re-clone |
