# n8n, Gemini and Google Drive setup

Done 2026-12-03. Google account for the project: `labresults.lmpr@gmail.com`.
No keys or secrets are stored in this repository.

## n8n
- Open https://n8n.dytsas.cloud, create the owner account, activate the license.
- Credentials page: https://n8n.dytsas.cloud/home/credentials
- API key: Settings -> n8n API. Stored on the workstation in `~/.n8n-lmpr.header` (chmod 600) as
  `X-N8N-API-KEY: <key>`. Revoke it when no longer needed.

## Gemini
1. Create a key at https://aistudio.google.com/apikey
2. In n8n create a **Google Gemini(PaLM) Api** credential.

Use dummy data only on the free tier.

## Google Cloud project
Console creation initially failed; Cloud Shell commands:
```sh
gcloud projects list
gcloud projects create <PROJECT_ID> --name="LMPR Automation"
gcloud config set project <PROJECT_ID>
gcloud services enable drive.googleapis.com
gcloud services list --enabled | grep drive
```
Cloud Console also requires 2-Step Verification on the account.

## OAuth (browser only)
1. https://console.cloud.google.com/auth/overview - consent screen, audience **External**.
2. Audience -> Test users: add the account that owns the Drive folders.
3. Clients -> **Web application**, redirect URI:
   `https://n8n.dytsas.cloud/rest/oauth2-credential/callback`
4. In n8n create a **Google Drive OAuth2 API** credential and sign in.

While the app is in **Testing**, the sign-in expires after 7 days.
Keep the downloaded `client_secret*.json` outside the project folder.

## Drive folders
`LMPR_Facturacion/` with `01_Bandeja_Entrada` (upload PDFs here, not in subfolders), `02_En_Proceso`,
`03_Facturacion_Consolidada`, `04_Revision_Excepciones`. IDs are in [CONTEXT.md](CONTEXT.md).

They were created with a temporary webhook workflow calling the Drive API with the n8n credential;
the workflow was deleted afterwards.
