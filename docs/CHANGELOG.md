# Change log

Newest first. Add an entry for every change.

## 2026-12-03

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
