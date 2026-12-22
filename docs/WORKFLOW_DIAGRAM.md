# Workflow diagram

How a file moves through the Google Drive folders and the two n8n workflows (as tested on 2026-12-15).
Stage 1 and stage 2 each run every minute and handle one file per run. Dates in folder names are the
system date (America/Bogota), not dates printed on the documents.

Tool legend (shown in brackets on each step):
- **n8n**: the workflow engine (Schedule Trigger, HTTP Request, Code, Extract From File, Compression nodes).
- **Drive API**: Google Drive REST API v3, called from n8n HTTP Request nodes with the saved Google Drive OAuth credential.
- **Stirling**: Stirling-PDF container, internal only (`convert/pdf/html`, `merge-pdfs`).
- **Gemini**: Google Gemini API `gemini-3.5-flash`, called from an n8n HTTP Request node with the saved Gemini credential.

## Folders and stages

```mermaid
flowchart TD
    IN["01_Bandeja_Entrada<br/>(scans and results dropped here)<br/>[Google Drive folder]"]

    subgraph S1["Stage 1 - classify and file (one file per run) [n8n workflow, Schedule Trigger every 1 min]"]
        direction TB
        A["Pick file with fewest attempts and count the attempt<br/>[n8n Code + Drive API list/PATCH appProperties]"]
        Q{"More than<br/>10 attempts?<br/>[n8n IF]"}
        DL["Download the PDF<br/>[Drive API]"]
        T{"PDF has readable text?<br/>[n8n Extract From File + IF]"}
        R["RESULT (Winsislab / portal)<br/>PDF to HTML, unzip, read name, document, codigo<br/>[Stirling convert/pdf/html + n8n Compression + n8n Code parser, no AI]"]
        G["SCAN (order + ID photocopy)<br/>read page 1: type, number, name<br/>[Gemini API via n8n HTTP Request + n8n Code parser]"]
        D{"Data complete and valid?<br/>[n8n Code + IF]"}
        A --> Q
        Q -- no --> DL --> T
        T -- yes --> R
        T -- no --> G
        R --> D
        G --> D
    end

    IN --> A
    Q -- yes --> EX
    D -- no --> EX

    PROC["02_En_Proceso / date / document number /<br/>01_ORDEN_Y_DOCUMENTO.pdf (scan)<br/>03_RESULTADO_codigo.pdf (result)<br/>[Drive API: find/create folders, PATCH move + appProperties]"]
    D -- yes --> PROC

    subgraph S2["Stage 2 - pair, check, merge (one pair per run) [n8n workflow, Schedule Trigger every 1 min]"]
        direction TB
        L["List pending scans and results<br/>[Drive API query on appProperties]"]
        P["Group by document number<br/>[n8n Code]"]
        C{"1 scan + 1 result, same name,<br/>valid type, codigo 5 to 12 digits?<br/>[n8n Code + IF]"}
        X{"Output for this codigo exists?<br/>[Drive API query + n8n IF]"}
        DL2["Download both PDFs<br/>[Drive API]"]
        M["Merge: scan pages 1-2, then result<br/>[Stirling merge-pdfs via n8n HTTP Request multipart]"]
        N["Name: NAME_TYPE_NUMBER.pdf, or<br/>NAME_TYPE_NUMBER_codigo.pdf if taken<br/>[n8n Code]"]
        L --> P --> C
        C -- yes --> X
        X -- no --> DL2 --> M --> N
    end

    PROC --> L
    C -- "no (name mismatch, 2+ scans or results)" --> NOTE["MOTIVO_REVISION note, both files marked used=review<br/>[Drive API create + PATCH appProperties]"]
    NOTE --> EX
    X -- yes --> SKIP["Only mark both files as used<br/>[Drive API PATCH appProperties]"]
    N --> OUT["03_Facturacion_Consolidada / date /<br/>NAME_TYPE_NUMBER.pdf<br/>[Drive API: find/create folder, create file, upload content]"]

    EX["04_Revision_Excepciones<br/>(unreadable, invalid, quarantined,<br/>MOTIVO_REVISION notes)<br/>[Google Drive folder]"]
    WAIT["A result or scan with no pair<br/>stays in 02_En_Proceso, waiting"]
    PROC -.-> WAIT
```

## What uses AI

```mermaid
flowchart LR
    F["PDF in inbox"] --> K{"Has text?<br/>[n8n Extract From File]"}
    K -- "yes (result)" --> L["Stirling PDF to HTML + n8n parser<br/>no AI, no cost"]
    K -- "no (scan)" --> M["Gemini 3.5 Flash [Gemini API]<br/>page 1 only (planned),<br/>about 0.006 USD per scan"]
```

## Where the tools run

```mermaid
flowchart LR
    U["Lab staff<br/>(drop PDFs in Drive)"] --> GD["Google Drive<br/>labresults.lmpr account"]
    subgraph HOST["Server (Proxmox LXC now; Windows + Podman planned)"]
        NG["HTTPS proxy<br/>(nginx + certbot, DNS-01 OVH)"] --> N8["n8n<br/>(container lmpr-n8n)"]
        N8 --> ST["Stirling-PDF<br/>(container, internal only)"]
    end
    N8 <--> GD
    N8 --> GM["Gemini API<br/>(scans only)"]
    U2["Admin browser"] --> NG
```

Notes:
- Sending only page 1 to Gemini is planned but not implemented; stage 1 currently sends the whole scan.
- The stage 1 Gemini node's retry settings are in the wrong place and are ignored by n8n (see CHANGELOG, 2026-12-19).
- Exams are not compared; the checks are name, document number, document type and codigo.
- The Download step in stage 1 runs before the text check; scans are downloaded again for the Gemini request.
