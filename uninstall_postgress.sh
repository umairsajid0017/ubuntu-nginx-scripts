#!/usr/bin/env bash
set -euo pipefail

###############################################################################
# PostgreSQL 16 & pgAdmin4 Uninstaller for Ubuntu Nginx
###############################################################################

if [ "$(id -u)" -ne 0 ]; then
  echo "This script must be run as root"
  echo "Run: sudo bash $0"
  exit 1
fi

log() { echo "[uninstall] $*"; }

echo ""
echo "=============================================="
echo "WARNING: This will completely remove:"
echo "  - PostgreSQL 16"
echo "  - All databases and users"
echo "  - pgAdmin4 Web"
echo "  - Related Nginx reverse proxy configs"
echo "=============================================="
echo ""
read -p "Type YES to continue: " CONFIRM

if [ "$CONFIRM" != "YES" ]; then
  echo "Aborted."
  exit 1
fi

############################################
# STOP SERVICES
############################################
log "Stopping services"
systemctl stop postgresql pgadmin4 apache2 2>/dev/null || true
systemctl disable pgadmin4 2>/dev/null || true
rm -f /etc/systemd/system/pgadmin4.service
systemctl daemon-reload

############################################
# REMOVE PACKAGES
############################################
log "Purging PostgreSQL and pgAdmin packages"
apt-get remove --purge -y postgresql* pgadmin4* || true
apt-get autoremove -y || true
apt-get autoclean || true

############################################
# REMOVE DATA DIRECTORIES
############################################
log "Removing data directories"
rm -rf /var/lib/postgresql /etc/postgresql /var/log/postgresql
rm -rf /var/lib/pgadmin /var/log/pgadmin /usr/pgadmin4

############################################
# REMOVE REPOSITORIES
############################################
log "Removing apt repositories and keys"
rm -f /etc/apt/sources.list.d/pgdg.list
rm -f /etc/apt/sources.list.d/pgadmin4.list
rm -f /usr/share/keyrings/postgresql.gpg
rm -f /usr/share/keyrings/pgadmin4.gpg
apt-get update -y || true

############################################
# REMOVE NGINX CONFIGURATION
############################################
log "Removing Nginx pgAdmin proxy configuration"
rm -f /etc/nginx/conf.d/pgadmin4-proxy.conf
rm -f /etc/nginx/snippets/pgadmin4.conf

DEFAULT_SITE="/etc/nginx/sites-available/default"
if [ -f "$DEFAULT_SITE" ]; then
  sed -i '/include snippets\/pgadmin4\.conf;/d' "$DEFAULT_SITE" || true
fi

nginx -t 2>/dev/null && systemctl reload nginx || true

echo ""
echo "=============================================="
echo "UNINSTALL COMPLETE"
echo ""
echo "PostgreSQL and pgAdmin4 fully removed."
echo "=============================================="