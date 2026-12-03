#!/bin/sh
# nginx + Let's Encrypt (DNS-01 via OVH) in front of n8n. Safe to re-run.
# Usage: https.sh <domain>
# Needs /root/.secrets/ovh.ini (chmod 600), created by hand and never committed.
set -eu
domain=$1
creds=/root/.secrets/ovh.ini
[ -f "$creds" ] || { echo "missing $creds"; exit 1; }

export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y -q nginx certbot python3-certbot-dns-ovh

issue() {
  certbot certonly --non-interactive --agree-tos --register-unsafely-without-email \
    --dns-ovh --dns-ovh-credentials "$creds" --dns-ovh-propagation-seconds 90 \
    --deploy-hook "systemctl reload nginx" -d "$domain" "$@"
}
if [ ! -f "/etc/letsencrypt/live/$domain/fullchain.pem" ]; then
  issue --dry-run   # staging test first, to avoid production rate limits
  issue
fi

cat > /etc/nginx/sites-available/n8n <<NGINX
map \$http_upgrade \$connection_upgrade { default upgrade; '' close; }
server {
    listen 80;
    server_name $domain;
    return 301 https://\$host\$request_uri;
}
server {
    listen 443 ssl http2;
    server_name $domain;
    ssl_certificate     /etc/letsencrypt/live/$domain/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/$domain/privkey.pem;
    ssl_protocols TLSv1.2 TLSv1.3;
    client_max_body_size 200m;
    location / {
        proxy_pass http://127.0.0.1:5678;
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection \$connection_upgrade;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Host \$host;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_buffering off;
        proxy_read_timeout 3600s;
    }
}
NGINX
ln -sf /etc/nginx/sites-available/n8n /etc/nginx/sites-enabled/n8n
rm -f /etc/nginx/sites-enabled/default
nginx -t
systemctl enable nginx
systemctl reload-or-restart nginx
curl -sf -m 20 --resolve "$domain:443:127.0.0.1" "https://$domain/healthz"
