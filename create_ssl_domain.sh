#!/bin/bash
set -euo pipefail

###############################################################################
# Ubuntu Nginx SSL Domain Creation Script
# Obtains Let's Encrypt certificate and configures Nginx virtual host
#
# Usage:
#   sudo ./create_ssl_domain.sh example.com [extra.example.com ...]
###############################################################################

PRIMARY_DOMAIN="${1:-}"
CERTBOT_EMAIL="${CERTBOT_EMAIL:-umair.umair1735@gmail.com}"

if [[ -z "$PRIMARY_DOMAIN" ]]; then
  echo "Usage: sudo $0 example.com [extra.example.com ...]"
  exit 1
fi

DOMAIN_DIR="/var/www/$PRIMARY_DOMAIN"
CERTS_DIR="/etc/nginx/certs/$PRIMARY_DOMAIN"
LE_DIR="/etc/letsencrypt/live/$PRIMARY_DOMAIN"
VHOST_FILE="/etc/nginx/sites-available/${PRIMARY_DOMAIN}.conf"
ENABLED_LINK="/etc/nginx/sites-enabled/${PRIMARY_DOMAIN}.conf"

# Ensure webroot challenge directory exists with appropriate permissions
mkdir -p "$DOMAIN_DIR/.well-known/acme-challenge"
chown -R www-data:www-data "$DOMAIN_DIR"
chmod -R 755 "$DOMAIN_DIR"

# Ensure certbot is installed
if ! command -v certbot >/dev/null 2>&1; then
  echo "Certbot not found. Installing certbot & python3-certbot-nginx..."
  apt-get update -y
  apt-get install -y certbot python3-certbot-nginx
fi

# Build domain arguments
DOMAIN_ARGS=()
for d in "$@"; do
  DOMAIN_ARGS+=(-d "$d")
done

echo "Obtaining SSL certificate for: $*"

# Run certbot to obtain certificate using webroot
certbot certonly \
  --webroot \
  --webroot-path="$DOMAIN_DIR" \
  --cert-name "$PRIMARY_DOMAIN" \
  "${DOMAIN_ARGS[@]}" \
  --non-interactive \
  --agree-tos \
  -m "$CERTBOT_EMAIL" \
  --keep-until-expiring

# Configure 10 days auto-renewal
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ -f "$SCRIPT_DIR/configure_auto_renew.sh" ]]; then
  bash "$SCRIPT_DIR/configure_auto_renew.sh" "$PRIMARY_DOMAIN"
fi

# Create nginx certs directory
mkdir -p "$CERTS_DIR"

# Copy certs
cp "$LE_DIR/fullchain.pem" "$CERTS_DIR/server.crt"
cp "$LE_DIR/privkey.pem" "$CERTS_DIR/server.key"

# Set permissions
chmod 644 "$CERTS_DIR/server.crt"
chmod 600 "$CERTS_DIR/server.key"

# Determine server names for vhost
SERVER_NAMES="$*"

echo "Writing full HTTPS configuration for $PRIMARY_DOMAIN..."

cat > "$VHOST_FILE" << EOF
# ==============================================================================
# Nginx Configuration for ${PRIMARY_DOMAIN} (HTTPS Active)
# ==============================================================================

# HTTP - Redirect all traffic to HTTPS (preserving ACME challenge)
server {
    listen 80;
    listen [::]:80;
    server_name ${SERVER_NAMES};

    # Let's Encrypt / Certbot ACME challenge
    location ^~ /.well-known/acme-challenge/ {
        root ${DOMAIN_DIR};
        default_type "text/plain";
        allow all;
    }

    # Redirect all HTTP requests to HTTPS
    location / {
        return 301 https://\$host\$request_uri;
    }

    access_log /var/log/nginx/${PRIMARY_DOMAIN}_access.log;
    error_log /var/log/nginx/${PRIMARY_DOMAIN}_error.log;
}

# HTTPS - SSL Server Block
server {
    listen 443 ssl http2;
    listen [::]:443 ssl http2;

    server_name ${SERVER_NAMES};
    root ${DOMAIN_DIR};
    index index.html index.htm index.php;

    # SSL Certificates
    ssl_certificate ${CERTS_DIR}/server.crt;
    ssl_certificate_key ${CERTS_DIR}/server.key;

    # Modern TLS protocols & ciphers
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_ciphers ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384:ECDHE-ECDSA-CHACHA20-POLY1305:ECDHE-RSA-CHACHA20-POLY1305:DHE-RSA-AES128-GCM-SHA256:DHE-RSA-AES256-GCM-SHA384;
    ssl_prefer_server_ciphers off;
    ssl_session_timeout 1d;
    ssl_session_cache shared:SSL:10m;
    ssl_session_tickets off;

    # Security Headers
    add_header X-Frame-Options "SAMEORIGIN" always;
    add_header X-Content-Type-Options "nosniff" always;
    add_header X-XSS-Protection "1; mode=block" always;
    add_header Referrer-Policy "no-referrer-when-downgrade" always;

    location / {
        try_files \$uri \$uri/ /index.html =404;
    }

    # Let's Encrypt / Certbot renewal fallback
    location ^~ /.well-known/acme-challenge/ {
        root ${DOMAIN_DIR};
        default_type "text/plain";
        allow all;
    }

    access_log /var/log/nginx/${PRIMARY_DOMAIN}_ssl_access.log;
    error_log /var/log/nginx/${PRIMARY_DOMAIN}_ssl_error.log;
}
EOF

ln -sf "$VHOST_FILE" "$ENABLED_LINK"

# Test nginx configuration
nginx -t

# Reload nginx
systemctl reload nginx

echo "âœ“ SSL created successfully for $PRIMARY_DOMAIN"

# Verify served certificate validity
echo "Served certificate validity:"
echo | openssl s_client -servername "$PRIMARY_DOMAIN" -connect "$PRIMARY_DOMAIN:443" 2>/dev/null \
  | openssl x509 -noout -dates || true