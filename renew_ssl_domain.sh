#!/bin/bash
set -euo pipefail

###############################################################################
# Ubuntu Nginx SSL Domain Renewal Script
# Renews a Let's Encrypt certificate and updates Nginx certificates
#
# Usage:
#   sudo ./renew_ssl_domain.sh example.com [extra.example.com ...]
###############################################################################

PRIMARY_DOMAIN="${1:-}"

if [[ -z "$PRIMARY_DOMAIN" ]]; then
  echo "Usage: sudo $0 example.com [extra.example.com ...]"
  exit 1
fi

DOMAIN_DIR="/var/www/$PRIMARY_DOMAIN"
CERTS_DIR="/etc/nginx/certs/$PRIMARY_DOMAIN"
LE_DIR="/etc/letsencrypt/live/$PRIMARY_DOMAIN"

if [[ ! -d "$DOMAIN_DIR" ]]; then
  echo "ERROR: webroot '$DOMAIN_DIR' does not exist." >&2
  exit 1
fi

# Build the -d flags from all provided domains.
DOMAIN_ARGS=()
for d in "$@"; do
  DOMAIN_ARGS+=(-d "$d")
done

echo "Renewing SSL for: $*"

certbot certonly \
  --webroot \
  --webroot-path="$DOMAIN_DIR" \
  --cert-name "$PRIMARY_DOMAIN" \
  "${DOMAIN_ARGS[@]}" \
  --non-interactive \
  --keep-until-expiring

if [[ ! -f "$LE_DIR/fullchain.pem" || ! -f "$LE_DIR/privkey.pem" ]]; then
  echo "ERROR: expected cert files not found in '$LE_DIR'." >&2
  exit 1
fi

mkdir -p "$CERTS_DIR"

cp "$LE_DIR/fullchain.pem" "$CERTS_DIR/server.crt"
cp "$LE_DIR/privkey.pem" "$CERTS_DIR/server.key"

chmod 644 "$CERTS_DIR/server.crt"
chmod 600 "$CERTS_DIR/server.key"

# Reload Nginx
nginx -t
systemctl reload nginx

echo "✓ SSL updated successfully for $PRIMARY_DOMAIN"

# Verify what is actually being served now.
echo "Served certificate validity:"
echo | openssl s_client -servername "$PRIMARY_DOMAIN" -connect "$PRIMARY_DOMAIN:443" 2>/dev/null \
  | openssl x509 -noout -dates || true