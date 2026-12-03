# Change log

Newest first. Add an entry for every change.

## 2026-12-03

### n8n and Google Drive setup
- n8n license activated; API key, Google Drive and Gemini credentials created by the user.
- Imported the repo workflow (inactive). Review: it is incomplete and must be rebuilt.
- Created Drive folders `LMPR_Facturacion/01..04` with a temporary workflow.
- Git now ignores `client_secret*.json`.
- Created a Google Cloud project and enabled the Drive API (done by the user in Cloud Shell).
- Added `docs/N8N_GOOGLE_SETUP.md`.

### Fix: containers could not resolve names (n8n license activation timed out)
- Cause: `aardvark-dns` stopped when the provisioning SSH session ended, and did not start at boot.
- On the container: `loginctl enable-linger root`, added
  `/etc/systemd/system/podman-restart.service.d/dns.conf`, rebooted twice and restarted the services once.
- Same steps added to `terraform/main.tf` (validated, not re-applied).
- Verified after reboot: license server and `stirling-pdf` reachable from n8n.

### Documentation
- Committed and pushed the HTTPS changes and documentation (confirmed there is no real patient data).
- Added `docs/` (context, change log, HTTPS guide, conversation exports).
- Added `terraform/ovh.ini.example`; `ovh.ini` is ignored by git.
- Added `CLAUDE.md` with the rule to record every change here.

### HTTPS for n8n (deployed)
- Added `terraform/https.sh`, `n8n_domain` variable and `terraform_data.https`.
- n8n now listens on 127.0.0.1 behind nginx; compose takes protocol, URL, proxy and bind settings from `.env`.
- DNS record `n8n.dytsas.cloud` added in OVH; certificate issued. Local `terraform.tfvars` sets `n8n_domain`.

### Deployment to Proxmox (commit `8855614`)
- Cluster values: `pve3-thin`, CT 226, `192.168.10.226`, Ubuntu 24.04; removed `keyctl`.
- AppArmor workaround, stale forwarding rule cleanup, `restart: always`, health check.
- Stirling-PDF port 8080 no longer published; plan files ignored.
- Created the container with a temporary `root@pam` API token.

### Earlier
- `6bbf6c7` Terraform configuration for the Proxmox LXC.
- `0b75577` Initial commit: process documents, compose file, n8n workflow, TagUI script.
