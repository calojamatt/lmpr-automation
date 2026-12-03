# Terraform Deployment for Proxmox VE (`192.168.10.5:8006`)

This folder contains the Terraform Infrastructure-as-Code (IaC) configuration to provision an unprivileged **Ubuntu 24.04 LXC Container** (with `nesting` enabled for Podman) on your Proxmox VE host (`https://192.168.10.5:8006/`) using a **Static IP and Gateway**, and automatically deploy the **n8n + Stirling-PDF** stack.

## Files Included

* `versions.tf` — Configures the `bpg/proxmox` provider.
* `variables.tf` — Parameterizes Proxmox node, storage pools, CPU/RAM/disk, static IP/CIDR, gateway, bridge, and credentials.
* `main.tf` — Uses the existing Ubuntu 24.04 LXC template (or downloads Debian 12 if none is set), creates the LXC container with static IP + gateway, installs `podman` and `podman-compose`, copies `docker-compose.yml` and `n8n_workflow_google_drive_lmpr.json` into `/opt/lmpr-automation`, and starts the containers.
* `outputs.tf` — Outputs the LXC VMID, static IP, and n8n URL (`http://<IP>:5678`). Stirling-PDF is not published; n8n reaches it at `http://stirling-pdf:8080`.
* `terraform.tfvars.example` — Template for your local `terraform.tfvars` file.

## Usage

1. Copy the example variables file and fill in your Proxmox credentials and desired static IP:
   ```bash
   cd terraform
   cp terraform.tfvars.example terraform.tfvars
   nano terraform.tfvars
   ```

2. Initialize Terraform and preview the deployment plan:
   ```bash
   terraform init
   terraform plan
   ```

3. Apply to create the LXC container and start `n8n` + `Stirling-PDF`:
   ```bash
   terraform apply
   ```
