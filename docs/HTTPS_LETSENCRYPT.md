# HTTPS for n8n with Let's Encrypt and certbot

Implemented 2026-12-03 for `n8n.dytsas.cloud`.

```
Browser --443--> nginx (LXC 226) --HTTP--> n8n (127.0.0.1:5678)
```

Let's Encrypt cannot certify a private IP, so a domain is required. DNS-01 validation is used,
so nothing is exposed to the internet.

## 1. DNS record (OVH panel: Domain names -> dytsas.cloud -> DNS zone)
Add `A`, subdomain `n8n`, target `192.168.10.226`. Existing records are not touched.

Check: `dig +short A n8n.dytsas.cloud`

## 2. OVH API token
https://eu.api.ovh.com/createToken/ (Spain/Europe, endpoint `ovh-eu`), unlimited validity, rights:

```
GET     /domain/zone/
GET     /domain/zone/dytsas.cloud/*
PUT     /domain/zone/dytsas.cloud/*
POST    /domain/zone/dytsas.cloud/*
DELETE  /domain/zone/dytsas.cloud/*
```

## 3. Credentials file on the container
```sh
ssh root@192.168.10.226
install -d -m 700 /root/.secrets
(umask 077; nano /root/.secrets/ovh.ini)   # format: terraform/ovh.ini.example
```

## 4. Terraform
In `terraform/terraform.tfvars`:
```hcl
n8n_domain = "n8n.dytsas.cloud"
```
```sh
cd terraform
terraform plan -out=tfplan
terraform apply tfplan
```
On 2026-12-03 the Proxmox token no longer worked, so `terraform plan -refresh=false` was used after
confirming that only `terraform_data` (in-container) resources changed.

## What the code does
- `terraform/https.sh`: installs `nginx`, `certbot`, `python3-certbot-dns-ovh`; if no certificate exists,
  runs a staging dry run and then requests it (no email registered); writes the nginx site
  (80 -> 443 redirect, WebSocket headers, 200 MB uploads); tests the health endpoint.
- `terraform/main.tf`: writes `.env` (`N8N_HOST`, `N8N_PROTOCOL`, `WEBHOOK_URL`, `N8N_EDITOR_BASE_URL`,
  `N8N_PROXY_HOPS`, `N8N_BIND=127.0.0.1`) and runs the script.
- `docker-compose.yml`: reads those variables.

## 5. Verify
```sh
curl https://n8n.dytsas.cloud/healthz
curl -I http://n8n.dytsas.cloud/                       # 301 to https
ssh root@192.168.10.226 'certbot renew --dry-run; systemctl is-enabled certbot.timer'
```
Result: trusted certificate (expires 2027-03-03, renewed automatically), redirect OK,
port 5678 closed to the LAN, renewal dry run successful.

## Notes
- A rebuilt container needs `ovh.ini` again, and issues a new certificate (mind rate limits).
- The hostname is public in certificate transparency logs.
