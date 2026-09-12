#!/bin/bash
set -euo pipefail

# Configure a domain's Let's Encrypt certificate renewal period to 10 days before expiry.
#
# Usage:
#   sudo ./configure_auto_renew.sh example.com

DOMAIN="${1:-}"

if [[ -z "$DOMAIN" ]]; then
  echo "Usage: sudo $0 example.com"
  exit 1
fi

CONF_FILE="/etc/letsencrypt/renewal/${DOMAIN}.conf"

if [[ ! -f "$CONF_FILE" ]]; then
  echo "ERROR: Renewal config file not found for domain: $DOMAIN" >&2
  exit 1
fi

echo "Configuring 10 days auto-renewal for: $DOMAIN"

# Check if renew_before_expiry is already configured in the file (uncommented)
if grep -q "^[[:space:]]*renew_before_expiry[[:space:]]*=" "$CONF_FILE"; then
  # Replace existing value
  sed -i 's/^[[:space:]]*renew_before_expiry[[:space:]]*=.*/renew_before_expiry = 10 days/' "$CONF_FILE"
else
  # Insert under [renewalparams]
  sed -i '/^\[renewalparams\]/a renew_before_expiry = 10 days' "$CONF_FILE"
fi

echo "✓ Configuration updated in $CONF_FILE"