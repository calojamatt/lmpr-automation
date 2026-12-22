locals {
  container_ip = split("/", var.container_ip_cidr)[0]
  https        = var.n8n_domain != ""
  n8n_url      = local.https ? "https://${var.n8n_domain}/" : "http://${local.container_ip}:5678/"
  n8n_health   = "http://${local.https ? "127.0.0.1" : local.container_ip}:5678/healthz"
  template_id  = var.lxc_template_file_id != "" ? var.lxc_template_file_id : proxmox_virtual_environment_download_file.debian_12_lxc[0].id
}

# Optional: Auto-download Debian 12 LXC template to Proxmox if lxc_template_file_id is not specified
resource "proxmox_virtual_environment_download_file" "debian_12_lxc" {
  count        = var.lxc_template_file_id == "" ? 1 : 0
  content_type = "vztmpl"
  datastore_id = var.template_datastore_id
  node_name    = var.proxmox_node_name
  url          = var.lxc_template_url
  overwrite    = false
}

# LXC Container on Proxmox VE (192.168.10.5:8006) configured for Podman + n8n + Stirling-PDF
resource "proxmox_virtual_environment_container" "lmpr_automation" {
  node_name     = var.proxmox_node_name
  vm_id         = var.container_vm_id
  description   = var.container_description
  tags          = ["lmpr", "automation", "n8n", "podman"]
  started       = true
  start_on_boot = true
  unprivileged  = true

  # Nesting is needed for Podman. keyctl is omitted: API tokens may not set it.
  features {
    nesting = true
  }

  operating_system {
    template_file_id = local.template_id
    type             = var.container_os_type
  }

  cpu {
    cores = var.container_cores
  }

  memory {
    dedicated = var.container_memory_mb
    swap      = var.container_swap_mb
  }

  disk {
    datastore_id = var.datastore_id
    size         = var.container_disk_gb
  }

  network_interface {
    name   = "eth0"
    bridge = var.network_bridge
  }

  initialization {
    hostname = var.container_hostname

    dns {
      servers = var.dns_servers
    }

    ip_config {
      ipv4 {
        address = var.container_ip_cidr
        gateway = var.container_gateway
      }
    }

    user_account {
      password = var.container_root_password
      keys     = var.ssh_public_keys
    }
  }
}

# Automatically install Podman + podman-compose and deploy n8n + Stirling-PDF
resource "terraform_data" "provision_podman_stack" {
  count      = var.auto_provision_stack ? 1 : 0
  depends_on = [proxmox_virtual_environment_container.lmpr_automation]

  triggers_replace = [
    proxmox_virtual_environment_container.lmpr_automation.id,
    filesha256("${path.module}/../docker-compose.yml"),
    var.n8n_domain
  ]

  connection {
    type        = "ssh"
    host        = local.container_ip
    user        = "root"
    password    = var.container_root_password
    private_key = fileexists(pathexpand(var.ssh_private_key_path)) ? file(pathexpand(var.ssh_private_key_path)) : null
    timeout     = "5m"
  }

  provisioner "remote-exec" {
    inline = [
      "export DEBIAN_FRONTEND=noninteractive",
      "apt-get update -y",
      "apt-get install -y podman podman-compose curl ca-certificates fuse-overlayfs slirp4netns",
      "mkdir -p /opt/lmpr-automation/shared_workspace",
      # Ubuntu 24.04's name-only (flags=unconfined) AppArmor profiles for podman/crun
      # deny sockets inside an LXC container, so unload them.
      "for p in podman crun; do ln -sf /etc/apparmor.d/$p /etc/apparmor.d/disable/; apparmor_parser -R /etc/apparmor.d/$p 2>/dev/null || true; done"
    ]
  }

  provisioner "file" {
    source      = "${path.module}/../docker-compose.yml"
    destination = "/opt/lmpr-automation/docker-compose.yml"
  }

  provisioner "file" {
    source      = "${path.module}/../n8n_workflow_google_drive_lmpr.json"
    destination = "/opt/lmpr-automation/n8n_workflow_google_drive_lmpr.json"
  }

  provisioner "remote-exec" {
    inline = [
      "cat <<EOF > /opt/lmpr-automation/.env",
      "N8N_HOST=${local.https ? var.n8n_domain : local.container_ip}",
      "WEBHOOK_URL=${local.n8n_url}",
      "N8N_EDITOR_BASE_URL=${local.n8n_url}",
      "N8N_PROTOCOL=${local.https ? "https" : "http"}",
      "N8N_PROXY_HOPS=${local.https ? 1 : 0}",
      "N8N_BIND=${local.https ? "127.0.0.1" : "0.0.0.0"}",
      "GEMINI_API_KEY=${var.gemini_api_key}",
      "N8N_ENCRYPTION_KEY=${var.n8n_encryption_key}",
      "EOF",
      "chmod 600 /opt/lmpr-automation/.env",
      # Keep Podman's DNS server (aardvark-dns) alive after SSH logout and start it at boot.
      "loginctl enable-linger root",
      "mkdir -p /etc/systemd/system/podman-restart.service.d",
      "printf '[Unit]\\nWants=user@0.service\\nAfter=user@0.service\\n[Service]\\nEnvironment=XDG_RUNTIME_DIR=/run/user/0\\n' > /etc/systemd/system/podman-restart.service.d/dns.conf",
      "systemctl daemon-reload",
      "cd /opt/lmpr-automation && { podman-compose down || true; }",
      # netavark leaves old port-forward rules behind on 'down'; flush them so they
      # do not shadow the new container address. This LXC runs only this stack.
      "for c in $(iptables -t nat -S | awk '/^-N NETAVARK-DN-/{print $2}'); do iptables -t nat -F $c; done",
      "cd /opt/lmpr-automation && podman-compose up -d"
    ]
  }

  # Separate step so its output is not hidden by the sensitive .env values.
  # podman-compose exits 0 even when containers fail, so check health here.
  provisioner "remote-exec" {
    inline = [
      "for i in $(seq 1 30); do curl -sf -m 5 ${local.n8n_health} && exit 0; sleep 10; done; podman ps -a; exit 1"
    ]
  }
}

# nginx + Let's Encrypt for var.n8n_domain (skipped when the domain is empty)
resource "terraform_data" "https" {
  count      = var.auto_provision_stack && local.https ? 1 : 0
  depends_on = [terraform_data.provision_podman_stack]

  triggers_replace = [
    proxmox_virtual_environment_container.lmpr_automation.id,
    var.n8n_domain,
    filesha256("${path.module}/https.sh")
  ]

  connection {
    type        = "ssh"
    host        = local.container_ip
    user        = "root"
    password    = var.container_root_password
    private_key = fileexists(pathexpand(var.ssh_private_key_path)) ? file(pathexpand(var.ssh_private_key_path)) : null
    timeout     = "5m"
  }

  provisioner "file" {
    source      = "${path.module}/https.sh"
    destination = "/opt/lmpr-automation/https.sh"
  }

  provisioner "remote-exec" {
    inline = ["sh /opt/lmpr-automation/https.sh '${var.n8n_domain}'"]
  }
}
