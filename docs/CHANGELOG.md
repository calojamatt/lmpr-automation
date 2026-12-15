# Change log

Newest first. Add an entry for every change.

## 2026-12-15

### End-to-end test of the redesign with invented documents (passed, one path still untested)
- 13 invented files uploaded to the inbox with opaque names; both workflows active, 1 file/min per stage.
  All real files were filed in about 13 minutes, merges finished about 1 minute later.
- Results: two valid pairs (CC and TI) merged into `03_Facturacion_Consolidada/<date>/NAME_TYPE_NUMBER.pdf`;
  name mismatch and ambiguous (2 scans + 1 result) cases got a `MOTIVO_REVISION_*.txt` in `04` and both files
  were marked `used=review`; a result without a scan stayed waiting in `02_En_Proceso`; a scan with an invalid
  document type went to `04`.
- Errors during the test: only 4 runs of stage 1 failed at "Read text" (the deliberately broken file, attempts
  counted). Stage 2 had no errors. Older errors in the execution list belong to earlier tests.
- Not exercised: quarantine after 10 attempts (the runner stopped before the broken file reached it, because
  files with fewer attempts go first) and the `_<codigo>` name for a repeat visit. Both still to test.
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
