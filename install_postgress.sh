#!/usr/bin/env bash
set -euo pipefail

###############################################################################
# PostgreSQL 16 & pgAdmin4 Installer for Ubuntu Nginx
# Configures PostgreSQL, creates user, and proxies pgAdmin4 through Nginx
###############################################################################

if [ "$(id -u)" -ne 0 ]; then
  echo "This script must be run as root"
  echo "Run: sudo bash $0"
  exit 1
fi

export DEBIAN_FRONTEND=noninteractive

log() { echo "[install] $*"; }

############################################
# VARIABLES
############################################
PG_VERSION=16
PGADMIN_EMAIL="admin@example.com"
PGADMIN_PASS="Alpha##77"
POSTGRES_PASS="Alpha##77"
SERVER_IP="${SERVER_IP:-$(curl -4 -s ifconfig.me 2>/dev/null || hostname -I | awk '{print $1}')}"
PGADMIN_URL="http://${SERVER_IP}/pgadmin4/"
DISTRO_CODENAME="$(lsb_release -cs 2>/dev/null || echo "noble")"
NGINX_CONF_D="/etc/nginx/conf.d"

############################################
# CLEAN OLD INSTALLS
############################################
log "Removing old PostgreSQL & pgAdmin (if any)"
systemctl stop postgresql pgadmin4 apache2 2>/dev/null || true
apt-get remove --purge -y postgresql* pgadmin4* || true
rm -rf /var/lib/postgresql /etc/postgresql /var/lib/pgadmin /var/log/pgadmin /etc/systemd/system/pgadmin4.service || true
apt-get autoremove -y || true

############################################
# INSTALL REQUIRED PREREQUISITES
############################################
log "Installing required packages"
apt-get update -y
apt-get install -y curl gnupg ca-certificates lsb-release nginx

############################################
# ADD POSTGRESQL REPOSITORY
############################################
log "Adding PostgreSQL repository for Ubuntu ($DISTRO_CODENAME)"
curl -fsSL https://www.postgresql.org/media/keys/ACCC4CF8.asc | gpg --batch --yes --dearmor -o /usr/share/keyrings/postgresql.gpg
echo "deb [signed-by=/usr/share/keyrings/postgresql.gpg] http://apt.postgresql.org/pub/repos/apt ${DISTRO_CODENAME}-pgdg main" > /etc/apt/sources.list.d/pgdg.list

############################################
# INSTALL POSTGRESQL
############################################
log "Installing PostgreSQL $PG_VERSION"
apt-get update -y
apt-get install -y postgresql-$PG_VERSION postgresql-client-$PG_VERSION postgresql-contrib-$PG_VERSION
systemctl enable --now postgresql

############################################
# CONFIGURE POSTGRESQL ROOT USER
############################################
log "Setting PostgreSQL root user credentials"
sudo -u postgres psql <<EOF
DO \$\$
BEGIN
   IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'root') THEN
      CREATE ROLE root WITH LOGIN PASSWORD '$POSTGRES_PASS' SUPERUSER CREATEDB CREATEROLE;
   ELSE
      ALTER ROLE root WITH PASSWORD '$POSTGRES_PASS' SUPERUSER;
   END IF;
END
\$\$;
EOF

############################################
# ADD PGADMIN REPOSITORY
############################################
log "Adding pgAdmin4 repository"
curl -fsSL https://www.pgadmin.org/static/packages_pgadmin_org.pub | gpg --batch --yes --dearmor -o /usr/share/keyrings/pgadmin4.gpg
echo "deb [signed-by=/usr/share/keyrings/pgadmin4.gpg] https://ftp.postgresql.org/pub/pgadmin/pgadmin4/apt/${DISTRO_CODENAME} pgadmin4 main" > /etc/apt/sources.list.d/pgadmin4.list

apt-get update -y

############################################
# INSTALL PGADMIN WEB
############################################
log "Installing pgAdmin4 Web"
apt-get install -y pgadmin4-web

# Stop and disable system apache2 if pgadmin pulled it in as dependency
if systemctl is-active apache2 >/dev/null 2>&1 || systemctl is-enabled apache2 >/dev/null 2>&1; then
  log "Disabling apache2 so Nginx controls ports 80 & 443"
  systemctl stop apache2 2>/dev/null || true
  systemctl disable apache2 2>/dev/null || true
fi

############################################
# CONFIGURE PGADMIN WEB
############################################
log "Configuring pgAdmin database & initial account"
mkdir -p /var/lib/pgadmin /var/log/pgadmin
chown -R www-data:www-data /var/lib/pgadmin /var/log/pgadmin
chmod -R 755 /var/lib/pgadmin /var/log/pgadmin

if [ ! -f /var/lib/pgadmin/pgadmin4.db ]; then
  PGADMIN_SETUP_EMAIL="$PGADMIN_EMAIL" \
  PGADMIN_SETUP_PASSWORD="$PGADMIN_PASS" \
  /usr/pgadmin4/bin/setup-web.sh --yes || true
fi

# Ensure apache2 is stopped again after setup-web.sh
systemctl stop apache2 2>/dev/null || true
systemctl disable apache2 2>/dev/null || true

############################################
# CREATE PGADMIN SYSTEMD SERVICE (GUNICORN)
############################################
log "Setting up dedicated pgAdmin4 systemd service on 127.0.0.1:5050"

cat > /etc/systemd/system/pgadmin4.service << 'EOF'
[Unit]
Description=pgAdmin4 Web Application
After=network.target

[Service]
User=www-data
Group=www-data
WorkingDirectory=/usr/pgadmin4/web
Environment="PYTHONPATH=/usr/pgadmin4/web"
ExecStart=/usr/pgadmin4/venv/bin/gunicorn --bind 127.0.0.1:5050 --workers=1 --threads=10 --chdir /usr/pgadmin4/web pgAdmin4:app
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now pgadmin4

############################################
# CONFIGURE NGINX REVERSE PROXY
############################################
log "Configuring Nginx reverse proxy for pgAdmin4"

mkdir -p "$NGINX_CONF_D"
cat > "${NGINX_CONF_D}/pgadmin4-proxy.conf" << 'EOF'
# Proxy settings for pgAdmin4
proxy_buffers 16 16k;
proxy_buffer_size 32k;
client_max_body_size 50M;
EOF

# Include proxy location snippet
mkdir -p /etc/nginx/snippets
cat > /etc/nginx/snippets/pgadmin4.conf << 'EOF'
location /pgadmin4/ {
    proxy_pass http://127.0.0.1:5050/;
    proxy_http_version 1.1;
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_set_header X-Script-Name /pgadmin4;
    proxy_redirect off;
}
EOF

# Insert snippet into default site if not already present
DEFAULT_SITE="/etc/nginx/sites-available/default"
if [ -f "$DEFAULT_SITE" ]; then
  if ! grep -q "snippets/pgadmin4.conf" "$DEFAULT_SITE"; then
    sed -i '/server_name _;/a \    include snippets/pgadmin4.conf;' "$DEFAULT_SITE"
  fi
fi

nginx -t
systemctl reload nginx

############################################
# FINAL STATUS & VERIFICATION
############################################
log "PostgreSQL version:"
psql --version || true

log "Services:"
systemctl is-active postgresql || true
systemctl is-active pgadmin4 || true
systemctl is-active nginx || true

echo ""
echo "=============================================="
echo "INSTALLATION COMPLETE"
echo ""
echo "PostgreSQL Superuser:"
echo "  Username: root (and postgres)"
echo "  Password: $POSTGRES_PASS"
echo ""
echo "pgAdmin Login:"
echo "  Email:    $PGADMIN_EMAIL"
echo "  Password: $PGADMIN_PASS"
echo ""
echo "Access pgAdmin at:"
echo "  $PGADMIN_URL"
echo "=============================================="

# Test local PostgreSQL
if sudo -u postgres psql -tAc "SELECT 1" >/dev/null 2>&1; then
  echo "[OK] PostgreSQL: local connection works"
else
  echo "[FAIL] PostgreSQL: local connection failed"
fi

# Test pgAdmin endpoint
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" --connect-timeout 5 "$PGADMIN_URL" 2>/dev/null || echo "000")
if [ "$HTTP_CODE" = "200" ] || [ "$HTTP_CODE" = "301" ] || [ "$HTTP_CODE" = "302" ]; then
  echo "[OK] pgAdmin: $PGADMIN_URL returned HTTP $HTTP_CODE"
else
  echo "[INFO] pgAdmin: $PGADMIN_URL returned HTTP $HTTP_CODE"
fi