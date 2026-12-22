# Change log

Newest first. Add an entry for every change.

## 2026-12-23

### Invented test documents (outside the repository)
- Five invented PDFs in `D:\Desarrollos\lmpr-test-docs`: a matching pair, a pair with different names, and a result without
  a scan. Results are text PDFs; scans are image-only with 2 pages.
- Checked with the real Stirling-PDF and the stage 1 parser: all results read correctly, scans detected as scans.
  Not yet sent to Gemini or Google Drive.

### Windows host configured
- DNS: the user changed the `n8n.dytsas.cloud` A record in OVH from `192.168.10.226` to `192.168.10.54` (Windows host).
  Checked at the OVH name server; the site opens by name over HTTPS.
- n8n on the Windows host: owner account created, Gemini and Google Drive credentials saved, Google sign-in done, both
  workflows imported with the install script. Both are off; nothing has been processed.
- This is a test machine (user, 2026-12-23), so the weekly certificate renewal task and Docker start at sign-in are left
  out on purpose. Not done yet: test with invented documents.

## 2026-12-22

### Install script extended to n8n configuration and activation
- `scripts/install-windows.ps1` now has 9 steps. New: start-with-Windows check, credentials and workflow import with fixed
  ids, optional other Drive folders, Google sign-in check, and activation after an explicit confirmation (default no).
- It stops at step 8 while the DNS record does not point to this PC.
- Tested in a throwaway n8n 3.7.4 without network and with invented keys: credentials, sign-in link, import, repeated import
  and activation. The real script was run up to step 8, where it stopped as expected because of the DNS record.
- Not tested: a real Google sign-in, and steps 8 and 9 on the real n8n. Nothing was imported or turned on there.
- Still open: the Gemini retry settings in stage 1 are ignored by n8n (see 2026-12-15), so a busy Gemini fails the run and
  uses one of the file's 10 attempts.

### Guided install script for Windows
- New `scripts/install-windows.ps1`: steps 1 to 6 of the Windows guide for Docker Desktop, asking for input when needed.
  Keeps an existing `.env`, encryption key, `ovh.ini` and valid certificate; asks before changing existing settings.
- New `scripts/renew-certificate.ps1`: renews the certificate and reloads nginx; run by an optional weekly task.
- Tested on the Windows host: functions with simulated answers in a temporary folder, a full run on the existing
  installation (nothing changed), and renewal and first-time certificate requests as dry runs.
- Not tested: installing Git, WSL and Docker Desktop, cloning, and creating the scheduled task (declined in the test).

### HTTPS running on the Windows host
- Certificate for `n8n.dytsas.cloud` issued on the Windows host (volume `lmpr_letsencrypt`, expires 2027-03-22).
- `docker-compose.yml`: new `nginx` service with the `https` profile, plus `nginx/n8n.conf.template`. Off by default,
  because Proxmox uses the same file and has its own nginx on 80/443. Not deployed or tested on Proxmox.
- Manual step: added `COMPOSE_PROFILES=https` to the Windows `.env`.
- Verified on the host itself: health check over HTTPS (127.0.0.1 and Wi-Fi address) with a trusted certificate, editor
  page 200, WebSocket 101, HTTP to HTTPS redirect, renewal dry run, nginx reload.
- Not done: access from another computer, DNS switch, scheduled renewal, start at boot.
- `docs/WINDOWS_INSTALL.md` section 6 updated (nginx, renewal, LAN access) and `docs/CONTEXT.md` (Windows host).

### Windows guide: certbot step fixed
- Section 6 step 2 failed on the Windows host ("Certbot doesn't know how to automatically configure the web server").
  Reproduced: certbot prints this when started with no arguments, so the multi-line command was most likely split.
- `docs/WINDOWS_INSTALL.md`: one-line command, dry run first, 90 s DNS propagation wait, no email needed, commands to
  create `ovh.ini`, and a troubleshooting row. The corrected command was then run successfully (see above).
- State seen on the Windows host: Docker Desktop, n8n and Stirling-PDF containers up; no certificate issued at that point;
  DNS still points to `192.168.10.226`.

## 2026-12-15

### Server unreachable (2026-12-22)
- `192.168.10.226` and `https://n8n.dytsas.cloud` did not answer (gateway did), as in the earlier outage. Not investigated;
  likely power or the Proxmox host. The health-check commands in the Windows guide could not be verified because of it.

### Windows install guide added
- New `docs/WINDOWS_INSTALL.md`: Docker Desktop, Podman machine and Hyper-V options, `.env` creation (with encryption key
  generation), start, DNS, HTTPS with certbot/nginx containers (marked untested), start at boot, n8n configuration,
  tests, operation and troubleshooting. Nothing in it has been run on Windows yet.

### Workflow diagram added
- New `docs/WORKFLOW_DIAGRAM.md` (three Mermaid diagrams: folders and stages with the tool used at each step, where AI is used, and where the tools run); indexed in `docs/README.md`.

### Real-scan test: is Gemini needed? (2026-12-19, no repo change)
- On user instruction, page 1 only of the 2 real scans in `original_docs/` was read two ways. Only match results
  and token counts were printed; no patient values were recorded. Temporary copies were deleted (local and on
  the container); the temporary n8n workflow was deleted with its runs.
- Local OCR (Stirling `misc/ocr-pdf`, English only; Spanish is not installed in the tessdata volume):
  1 of 2 scans fully correct (name, type, number); the other scan was not readable.
- Gemini `gemini-3.5-flash` through the n8n credential, same prompt as stage 1: 2 of 2 fully correct (type,
  number, full name) including the scan local OCR failed. Tokens per scan: prompt 648 (page 1 incl. image),
  output 52, thinking 514 (thinking tokens are billed as output).
- Cost estimate for one scan per patient, 4,200 per month, prices unverified (3.5 Flash USD 1.50 in / 9 out per
  1M tokens; 3.1 Flash-Lite 0.25 / 1.50): about USD 26/month on 3.5 Flash (about 13 with batch), about USD 4 on
  Flash-Lite if its token use is similar (untested). Add a 10-20% margin for retries. Only page 1 is needed, so
  the ID photocopy page should be removed before sending (not yet implemented in stage 1).
- Caveat: sample size is 2. The Gemini tier (free or paid) of the key was not confirmed in the session.
- Found: in `n8n_workflow_stage1.json` the Gemini node's `retryOnFail`, `maxTries`, `waitBetweenTries` and
  `onError` sit inside `parameters`, so n8n ignores them (the live workflow shows none at node level). Retry on
  429/503 and the "Service problem?" path are therefore not active. Not fixed yet.

### n8n encryption key made explicit
- Finding: `N8N_ENCRYPTION_KEY` was never set; n8n generated one on first start and keeps it only in the data
  volume (`/home/node/.n8n/config`, on the server under `/var/lib/containers/storage/volumes/lmpr_n8n_data/_data/`).
- `docker-compose.yml` now passes `N8N_ENCRYPTION_KEY=${N8N_ENCRYPTION_KEY:-}` (empty = use the volume key).
- Terraform: new sensitive variable `n8n_encryption_key` (default empty), written to the server `.env`;
  documented in `terraform.tfvars.example`.
- Manual server steps: copied the existing key from the volume `config` file into `/opt/lmpr-automation/.env`
  (never displayed) and into the local ignored `terraform.tfvars`; backed up `config` to `/root/n8n-config.bak`
  (mode 600) on the container; copied the new compose file and recreated the containers.
- Verified: n8n healthy over HTTP and HTTPS, API answers, a Drive call through the saved credential still works.
- The key must be stored in a password manager (not in git or `docs/`) and backed up with the data volume.

### Second test: repeat visit and quarantine (passed)
- Repeat visit: same patient (CC 1000000001) with a new codigo produced `PRUEBA FICTICIA JUAN_CC_1000000001_99000011.pdf`
  next to the first output; the first output was not touched and the old pair was not reused.
- Quarantine: both broken files (one pre-set to 10 attempts, one retried to 11) were moved to `04_Revision_Excepciones`
  and the inbox ended empty. Took about 13 minutes.
- Both workflows deactivated again. Workflow JSON files are ready to commit.

### End-to-end test of the redesign with invented documents (passed, one path still untested)
- 13 invented files uploaded to the inbox with opaque names; both workflows active, 1 file/min per stage.
  All real files were filed in about 13 minutes, merges finished about 1 minute later.
- Results: two valid pairs (CC and TI) merged into `03_Facturacion_Consolidada/<date>/NAME_TYPE_NUMBER.pdf`;
  name mismatch and ambiguous (2 scans + 1 result) cases got a `MOTIVO_REVISION_*.txt` in `04` and both files
  were marked `used=review`; a result without a scan stayed waiting in `02_En_Proceso`; a scan with an invalid
  document type went to `04`.
- Errors during the test: only 4 runs of stage 1 failed at "Read text" (the deliberately broken file, attempts
  counted). Stage 2 had no errors. Older errors in the execution list belong to earlier tests.
- Quarantine and repeat-visit naming were not reached in this run; covered by the second test above.
- `run_full.py` (outside the repo) crashed when printing its summary (execution list shape); workflows were
  already deactivated. Reporting bug only.

### Redesign deployed to n8n, inactive, not yet run end to end
- Server is back (it had lost power); n8n, Stirling and DNS recovered by themselves after the reboot.
- The Google Drive credential expired (OAuth app in Testing status, 7-day limit) and must be reconnected.
- Result text problem solved: the PDFs store header labels and values in separate blocks, so plain text
  (n8n "Extract From File", Stirling text) is scrambled. Stirling `convert/pdf/html` rebuilds the table layout;
  the parser reads label/value cells (tabs or cells). Tested on both real results and an invented one: name,
  document and codigo correct, only match results printed.
- Stage 1 now: text PDF -> Stirling HTML -> parse (no AI); image PDF -> Gemini (type, number, name).
  Files go to `02_En_Proceso/<system date>/<document number>/`. Stage 2 pairs scan and result by document number.
- Both workflows were PUT over the previous versions in n8n (same ids); the old 16-node import is untouched.

### Redesign for the real documents (prepared offline)
- Server outage: Proxmox (`192.168.10.5`) and the container (`.226`) did not answer ping at the time; the
  gateway did. Nothing could be deployed or tested.
- Prepared `~/.cache/lmpr-n8n/build2.py` (outside the repo) which generates new stage 1 and stage 2 workflow
  files; the generated `n8n_workflow_stage1.json` / `n8n_workflow_stage2.json` now hold the new design with
  placeholder credential ids (`OFFLINE`). They are untested and not in n8n yet.
- Result parser tested locally on the two real results: correct on layout-ordered text, fails on raw-ordered text.

### Real samples analysed (no code change)
- `original_docs/` (real patient files: 2 visits, scan + result + final output) analysed locally; only
  structure was read. Folder is ignored by git (`.gitignore` and `.git/info/exclude`), as is `document.pdf`.
- Findings are in `docs/CONTEXT.md` ("Real sample findings").
- At the user's request, page 1 of one scan was viewed once (this sends it to the AI service); no values were
  recorded and the temporary image was deleted.

## 2026-12-03

### Patient portal result layout analysed (no code change)
- Local, masked analysis of a real result PDF; it was not uploaded to Drive or Gemini. Excluded via
  `.git/info/exclude` (local only). No patient values recorded here.

### Volume limit, stuck files and exam check (not committed)
- Stage 1: counts attempts per file, takes the least-tried first, moves a file to exceptions after 10;
  quota/overload errors give the attempt back.
- Stage 2 renamed "Check, merge and name": queries only unprocessed result files (paginated) instead of
  listing all Drive; checks document, consecutivo, name and exams; mismatches get a
  `MOTIVO_REVISION_*.txt` in `04_Revision_Excepciones`; a newly filed result is re-evaluated.
- Tested: broken file did not block others; missing TSH rejected; quota error did not use an attempt.
- Not tested (Gemini daily quota exhausted): approval of synonym exam names, quarantine after 10 attempts.
- Both workflows left inactive. Test files `x_roto.pdf`, `x_cuarentena.pdf` remain in the inbox.

### Stage 2 workflow built and tested (not committed)
- Added `n8n_workflow_stage2.json`; in n8n as "LMPR Stage 2 - Merge and name" (inactive).
- Fixed during testing: Code node could not send the multipart body (now HTTP Request nodes);
  expression syntax error in "Mark merged" caused repeated merges (three duplicate test outputs, trashed);
  visits that already have an output are now skipped.
- Test: two fake visits of one patient on one date produced `NAME_CC_NUM.pdf` and `NAME_CC_NUM_CONSEC.pdf`.

### Stage 1 workflow built and tested (not committed)
- Added `n8n_workflow_stage1.json`; created in n8n as "LMPR Stage 1 - Inbox to date/patient folders" (left inactive).
- Model `gemini-3.5-flash` (`gemini-3.8-flash` returned "high demand" on every try); 5 retries.
- Test with 3 fake PDFs: order and result filed in `02_En_Proceso/2026-12-03/CC_1000000001_99000001/`;
  incomplete file sent to `04_Revision_Excepciones`.
- The fake files remain in Drive.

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
