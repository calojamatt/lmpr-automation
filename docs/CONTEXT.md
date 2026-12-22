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
| URL | https://n8n.dytsas.cloud (until 2026-12-23; the name now points to the Windows host below) |
| Services | rootful Podman: `lmpr-n8n` (127.0.0.1:5678 behind nginx), `lmpr-stirling-pdf` (internal only) |
| Code on the container | `/opt/lmpr-automation` |

**Windows host, TEST MACHINE, not production (2026-12-23, configured, automation off):** Docker Desktop, code in `D:\Desarrollos\lmpr-automation`, `ovh.ini` in
`D:\Desarrollos\lmpr-secrets`. Runs n8n, Stirling-PDF and nginx with its own certificate (expires 2027-03-22).
The public name points here since 2026-12-23 (Wi-Fi `192.168.10.54`, DHCP), no longer to the Proxmox container.
Credentials and both workflows are in n8n, off. Pending: test with invented documents.
Left out on purpose (user decision, test machine): scheduled certificate renewal and Docker start at sign-in.

- One `docker-compose.yml` for both hosts (user decision). Its `nginx` service has the `https` profile, enabled by
  `COMPOSE_PROFILES=https` in `.env` on Windows only; Proxmox has its own nginx on 80/443. Not yet checked that the
  server's `podman-compose` version honours profiles: check before deploying this file there.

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

## Real sample findings (2026-12-15, from `original_docs/`, 2 visits)
- Today's file naming: scan `<code>.pdf`, Winsislab result `<code>-1.pdf`, final
  `<LASTNAMES FIRSTNAMES>_<TYPE>_<NUMBER>.pdf`.
- **Scan**: 2 image-only pages (no text), about 0.7 MB: the medical order and the ID copy. They come as one
  file per patient, so the To-Be "separate ID document" is page 2 of the same scan.
- **Winsislab result**: 1 page, made by "Microsoft: Print To PDF", with real text. Same layout as the
  portal PDF below (`Nombre`, `Documento`, `Codigo`, `Entidad`, `Fecha Ingreso`, exams with values).
  `Codigo` equals the file code, so it is the consecutivo. It has the name and number but **no document type**.
- **Final** = scan pages 1-2 (same images) + the result page (same text), no changes. A plain merge.
- The document type (CC, TI...) therefore comes only from the scanned ID copy or order (needs OCR/AI).
- **Scan page 1** is a printed "ORDENES EXTERNAS" form from the provider system, small on a mostly blank
  A4 and slightly skewed. It has "INFORMACION DEL PACIENTE" (name, `<TYPE>: <number>` next to the name, birth
  date, sex, order date, diagnoses, contract), a procedure number, and a table of ordered exams with a CUPS code,
  description and quantity. The consecutivo is **handwritten** (rotated) at the top right.
- Document types: the user says CC, RC, TI, PA and CE occur; others may exist.
- **Decisions (user, 2026-12-15):** folder and file dates use the **system date** (America/Bogota), not dates
  printed on documents. The handwritten consecutivo is not always in the same place, so it is **not** read from
  the scan. Checks are only: name, document number, document type, codigo. **Exams are not compared.**
- Pairing key (older note): the user's decision is to name scans temporarily by **document number** (read from page 1) and
  take the consecutivo from the result's `Codigo`. The result's `Fecha Ingreso` is **not** the order date (they
  differ), so dates cannot be used to pair. Repeat patients (same number) need another tie-breaker, e.g. the
  handwritten consecutivo or the closest date; ambiguous cases go to exceptions.
- OCR risk: the scanned number must be cross-checked against the result's `Documento`.
- The user thinks the ID copy is page 2 of the same file; scans with more pages are unlikely but possible.
- Ordered exams carry CUPS codes and long descriptions, results use Winsislab names: matching needs the AI/synonym step.
- Consequences: results can be parsed for free; scans are the only AI cost; pair by consecutivo or
  document number, not by type.

## Patient portal result PDF layout
Source: a separate app where patients download their results, **not** Winsislab. Whether Winsislab's own
export has the same layout, and whether billing may use the portal, is not confirmed.
JasperReports, real text (no OCR needed). Every page analysed has a header: `Nombre`, `Documento`, `Codigo`
(8 digits, not confirmed to be the consecutivo), `Medico`, `Entidad`, `Edad / Sexo`, `Fecha Ingreso`,
`Fecha Impresion`. No document type was found. Exam lines look like `name....: value unit`, under section headings.
Results are served by a web portal (`resultados.laboratoriompr.com.co`).

## Open items
- Result text: header labels and values are stored in separate blocks, so n8n's "Extract From File" and
  Stirling's text conversion return scrambled text. Use Stirling `convert/pdf/html` (rebuilds the layout) and
  parse label/value cells. Verified on 2 real results. Winsislab exports from other sources may differ.
- Google Drive credential must be reconnected (7-day expiry while the OAuth app is in Testing). Publishing the
  app ("In production") should stop the expiry, at the cost of the "unverified app" warning. Not done.
- Stage 1/2 (new design) passed an end-to-end test with invented documents on 2026-12-15 (pairs merged,
  name mismatch and ambiguity sent to review, result without scan waits, invalid type to `04`, broken file
  retried). Quarantine after 10 attempts and repeat-visit naming (`_<codigo>`) also passed in a second run.
  Real scans have never been read by the AI; accuracy is unknown.
- Stage 1 requires `tipo_doc`, so real results would go to exceptions. Match by document + consecutivo
  and take the type from the scan.
- The imported workflow never creates date/patient folders, builds the reconciliation request,
  downloads files to merge, moves processed files or splits batches.
- Stage 1 (`n8n_workflow_stage1.json`) tested, inactive. Takes one PDF per minute. Files lacking date,
  document, consecutivo or type, or with several patients, go to exceptions.
- Not covered by the test: second visit, same file name twice, scanned images, multi-page scans, batches.
- Stage 2 (`n8n_workflow_stage2.json`) tested, inactive. Merges order + ID + result into
  `03_Facturacion_Consolidada/<date>/`. Exam matching is not validated on real documents.
- Stage 2 now checks exams before merging. A visit that already has an output is not re-merged. Documents
  of an exception stay in `02_En_Proceso`; filing a corrected result re-evaluates it.
- Gemini free tier: 20 requests per day per model; a visit needs 4. Real use needs a paid tier or a
  local model (4,200 patients/month is about 560 requests/day).
- Pending tests: approved synonym case (visit 99000004), quarantine. Next: stage 4 (split batches).
- The first imported workflow is incomplete; do not activate it.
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
- n8n encryption key: now also set explicitly via `N8N_ENCRYPTION_KEY` (same value as the volume `config` file).
  Back it up in a password manager; losing it makes the saved credentials unreadable. `/root/n8n-config.bak`
  on the container is a copy of the original config and should be deleted once the key is stored elsewhere.
- Gemini is needed for scans: on 2 real scans local OCR read 1 and Gemini 3.5 Flash read 2 (2026-12-19). Estimated
  cost about USD 26/month (page 1 only, 4,200 scans, 3.5 Flash), see CHANGELOG. To do: send only page 1,
  test Flash-Lite and lower thinking on a larger real sample, fix the Gemini node retry settings (they are in
  `parameters`, where n8n ignores them), confirm the paid tier before processing real data at volume.
