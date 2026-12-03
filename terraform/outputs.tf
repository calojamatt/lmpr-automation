output "container_vm_id" {
  description = "Proxmox LXC Container ID (VMID)"
  value       = proxmox_virtual_environment_container.lmpr_automation.vm_id
}

output "container_ip" {
  description = "Static IPv4 address of the LXC container"
  value       = local.container_ip
}

output "n8n_url" {
  description = "URL to access the n8n Web UI"
  value       = "http://${local.container_ip}:5678"
}

output "stirling_pdf_url" {
  description = "URL to access the Stirling-PDF Web UI & API"
  value       = "http://${local.container_ip}:8080"
}
