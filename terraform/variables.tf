# =============================================================================
# Proxmox Connection Variables
# =============================================================================

variable "proxmox_endpoint" {
  description = "Proxmox VE API URL"
  type        = string
  default     = "https://192.168.10.5:8006/"
}

variable "proxmox_insecure" {
  description = "Skip TLS verification for self-signed Proxmox certificates"
  type        = bool
  default     = true
}

variable "proxmox_api_token" {
  description = "Proxmox API Token in format 'USER@REALM!TOKENID=UUID' (recommended)"
  type        = string
  default     = ""
  sensitive   = true
}

variable "proxmox_username" {
  description = "Proxmox username (e.g. root@pam) if not using api_token"
  type        = string
  default     = "root@pam"
}

variable "proxmox_password" {
  description = "Proxmox password if not using api_token"
  type        = string
  default     = ""
  sensitive   = true
}

variable "proxmox_ssh_user" {
  description = "SSH user on Proxmox host for container template operations"
  type        = string
  default     = "root"
}

variable "proxmox_node_name" {
  description = "Target Proxmox node name"
  type        = string
  default     = "pve"
}

# =============================================================================
# Storage & Template Variables
# =============================================================================

variable "datastore_id" {
  description = "Proxmox storage pool for container rootfs (e.g. local-lvm, local-zfs)"
  type        = string
  default     = "pve3-thin"
}

variable "template_datastore_id" {
  description = "Proxmox storage pool where LXC templates are stored (usually 'local')"
  type        = string
  default     = "local"
}

variable "lxc_template_file_id" {
  description = "Existing LXC template volume ID (e.g. 'local:vztmpl/debian-12-standard_12.7-1_amd64.tar.zst'). Leave empty to auto-download Debian 12 template."
  type        = string
  default     = "local:vztmpl/ubuntu-24.04-standard_24.04-2_amd64.tar.zst"
}

variable "container_os_type" {
  description = "OS type of the LXC template (ubuntu, debian, ...)"
  type        = string
  default     = "ubuntu"
}

variable "lxc_template_url" {
  description = "URL to download Debian 12 LXC template if lxc_template_file_id is empty"
  type        = string
  default     = "http://download.proxmox.com/images/system/debian-12-standard_12.7-1_amd64.tar.zst"
}

# =============================================================================
# LXC Container Resource & Network Variables (Static IP + Gateway)
# =============================================================================

variable "container_vm_id" {
  description = "Proxmox CT ID (VMID) for the LXC container"
  type        = number
  default     = 226
}

variable "container_hostname" {
  description = "Hostname for the LXC container"
  type        = string
  default     = "lmpr-automation"
}

variable "container_description" {
  description = "Description shown in Proxmox UI"
  type        = string
  default     = "Laboratorio Clinico M.P.R. - AI-ETL Automation (n8n + Stirling-PDF)"
}

variable "container_cores" {
  description = "Number of CPU cores allocated to the LXC container"
  type        = number
  default     = 2
}

variable "container_memory_mb" {
  description = "RAM in MB allocated to the LXC container"
  type        = number
  default     = 4096
}

variable "container_swap_mb" {
  description = "Swap in MB allocated to the LXC container"
  type        = number
  default     = 1024
}

variable "container_disk_gb" {
  description = "Root disk size in GB"
  type        = number
  default     = 32
}

variable "network_bridge" {
  description = "Proxmox network bridge name"
  type        = string
  default     = "vmbr0"
}

variable "container_ip_cidr" {
  description = "Static IPv4 address with CIDR mask for the container (e.g. 192.168.10.50/24)"
  type        = string
  default     = "192.168.10.226/24"
}

variable "container_gateway" {
  description = "Default gateway IPv4 address"
  type        = string
  default     = "192.168.10.1"
}

variable "dns_servers" {
  description = "List of DNS servers for the container"
  type        = list(string)
  default     = ["1.1.1.1", "8.8.8.8"]
}

# =============================================================================
# Container Access & Application Variables
# =============================================================================

variable "container_root_password" {
  description = "Root password for the LXC container"
  type        = string
  sensitive   = true
}

variable "ssh_public_keys" {
  description = "List of SSH public keys authorized for root in the LXC container"
  type        = list(string)
  default     = []
}

variable "ssh_private_key_path" {
  description = "Path to local SSH private key used by Terraform provisioner (optional if using password)"
  type        = string
  default     = "~/.ssh/id_ed25519"
}

variable "auto_provision_stack" {
  description = "Automatically install Podman inside the LXC container and start docker-compose.yml via SSH"
  type        = bool
  default     = true
}

variable "gemini_api_key" {
  description = "Google Gemini API Key injected into the container .env file"
  type        = string
  default     = ""
  sensitive   = true
}

variable "n8n_domain" {
  description = "Hostname for HTTPS access to n8n (Let's Encrypt, OVH DNS-01). Empty = plain HTTP."
  type        = string
  default     = ""
}

variable "n8n_encryption_key" {
  description = "n8n credential encryption key written to the container .env. Leave empty to let n8n keep the key in its data volume. Must match the existing key when the volume already has one."
  type        = string
  default     = ""
  sensitive   = true
}
