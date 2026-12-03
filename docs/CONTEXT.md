# Context (as of 2026-12-03)

## Goal
Automate billing document preparation for Laboratorio Clínico M.P.R. (about 4,200 patients/month).
The 8 branches collect medical orders and ID copies. The main branch registers patients in Winsislab,
scans, uploads to Google Drive, downloads results, reconciles, merges and renames.

Focus: no manual renaming/merging, automated order-vs-result reconciliation, no filename collisions.

## Design
- n8n (orchestration) + Stirling-PDF (PDF API) + an AI model for OCR/extraction (Gemini proposed).
- Winsislab results: bulk export **or** TagUI macro. Neither is confirmed.
- Google Drive: inbox -> staging by date/patient -> billing output / exceptions.

## Deployment
| Item | Value |
|---|---|
| Proxmox | node `pve`, `192.168.10.5:8006` |
| Container | LXC `226` `lmpr-automation`, Ubuntu 24.04, 2 cores, 4 GB, 32 GB on `pve3-thin` |
| Address | `192.168.10.226/24`, gateway `192.168.10.1` |
| URL | https://n8n.dytsas.cloud (DNS at OVH, A record to the private IP) |
| Services | rootful Podman: `lmpr-n8n` (127.0.0.1:5678 behind nginx), `lmpr-stirling-pdf` (internal only) |
| Code on the container | `/opt/lmpr-automation` |

## Decisions and workarounds
- No `keyctl` feature: Proxmox does not let an API token set it, and the stack runs without it.
- `podman` and `crun` AppArmor profiles (flags=unconfined) are unloaded inside the LXC; they denied sockets.
- netavark leaves stale port-forward rules after `podman-compose down`; provisioning flushes them.
  After a manual down/up, reboot the container if port 5678 stops responding.
- `podman-compose` exits 0 on failure, so provisioning checks n8n's health endpoint.
- Stirling-PDF login is disabled, so its port is not published.

- Podman's DNS needs `loginctl enable-linger root` and the `podman-restart.service.d/dns.conf` drop-in.
  If containers get `EAI_AGAIN`, check `pgrep aardvark-dns`.

## Secrets (never in git)
- `terraform/terraform.tfvars`, `terraform.tfstate*`, `tfplan`
- `/root/.secrets/ovh.ini` on the container
- The temporary Proxmox token `root@pam!lmpr-terraform` no longer authenticates. A full
  `terraform plan/apply` needs a new one.

## Google Drive folders (inside `LMPR_Facturacion`)
| Folder | ID |
|---|---|
| `01_Bandeja_Entrada` | `1NtJrmUlyk1igbwQuBQTojqHODv9NSX78` |
| `02_En_Proceso` | `1CKy8r52wxtBrJRVQGA3WgvPmsxP8bjsE` |
| `03_Facturacion_Consolidada` | `1tWhqj0fH24J1L5cdgNFfDe3h0zWChmI5` |
| `04_Revision_Excepciones` | `1PbjFCTb-P-4OVWha1sayJ-zcneiltfdg` |

n8n credentials: `Google Drive account`, `Google Gemini(PaLM) Api account`.

## Open items
- The imported workflow never creates date/patient folders, builds the reconciliation request,
  downloads files to merge, moves processed files or splits batches.
- Workflow imported but inactive and untested. Next: rebuild in stages (stage 1: inbox -> extract -> file
  by date/patient) with fake test documents. Awaiting user go-ahead.
- Google OAuth app is in Testing: reconnect every 7 days.
- Gemini credential added (use dummy data only). Check the current model name. Do not send real patient data to an AI service before checking data terms and Law 1581.
- n8n editor live-update connection over HTTPS not verified.
- TagUI script untested; Winsislab export method unknown.
- Time and cost savings in the reports are estimates, not measurements.
- Container images use `latest`; consider pinning versions.

## Corrections to the history
The exports in `history/` keep original statements, some later superseded: storage `local-lvm`,
VMID 210, IP .50, Debian 12, `keyctl`, published port 8080, and logging in over plain HTTP.
This file and the code are current.
