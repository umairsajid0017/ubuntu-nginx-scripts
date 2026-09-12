#!/bin/bash

###############################################################################
# Ubuntu Nginx Load Balancer Setup Script
# Configures Nginx as an Application Load Balancer with:
# - Weighted distribution across backend worker servers
# - Cloudflare Real-IP restoration (true visitor IP for fraud safety)
# - Seamless 5xx failover and connection pooling
# - SSL termination (using existing or new Let's Encrypt certificates)
#
# Usage:
#   sudo ./setup_load_balancer.sh [domain] [server1:port:weight server2:port:weight ...]
#
# Example:
#   sudo ./setup_load_balancer.sh dev.everystore.pk 13.251.189.247:80:1 18.138.186.255:80:1
###############################################################################

set -euo pipefail

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

print_success() { echo -e "${GREEN}ÃƒÆ’Ã‚Â¢Ãƒâ€¦Ã¢â‚¬Å“ÃƒÂ¢Ã¢â€šÂ¬Ã…â€œ $1${NC}"; }
print_error() { echo -e "${RED}ÃƒÆ’Ã‚Â¢Ãƒâ€¦Ã¢â‚¬Å“ÃƒÂ¢Ã¢â€šÂ¬Ã¢â‚¬Â $1${NC}"; }
print_info() { echo -e "${YELLOW}ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ $1${NC}"; }
print_header() { echo -e "${BLUE}==> $1${NC}"; }

# Paths
NGINX_CONF_D="/etc/nginx/conf.d"
NGINX_SITES_AVAILABLE="/etc/nginx/sites-available"
NGINX_SITES_ENABLED="/etc/nginx/sites-enabled"
CERTS_BASE_DIR="/etc/nginx/certs"
DOMAIN_BASE_DIR="/var/www"
DEFAULT_EMAIL="umair.umair1735@gmail.com"

# Check root
if [[ $EUID -ne 0 ]]; then
    print_error "This script must be run as root (or with sudo)."
    exit 1
fi

# Step 1: Configure Cloudflare Real-IP restoration
configure_cloudflare_realip() {
    print_header "Configuring Cloudflare Real-IP Restoration Module"
    
    local realip_conf="${NGINX_CONF_D}/cloudflare-realip.conf"
    mkdir -p "$NGINX_CONF_D"
    
    cat > "$realip_conf" << 'EOF'
# ==============================================================================
# Cloudflare Real-IP Restoration
# Unmasks the visitor's genuine IP address from Cloudflare proxy headers
# ==============================================================================

# Official Cloudflare IPv4 CIDRs
set_real_ip_from 173.245.48.0/20;
set_real_ip_from 103.21.244.0/22;
set_real_ip_from 103.22.200.0/22;
set_real_ip_from 103.31.4.0/22;
set_real_ip_from 141.101.64.0/18;
set_real_ip_from 108.162.192.0/18;
set_real_ip_from 190.93.240.0/20;
set_real_ip_from 188.114.96.0/20;
set_real_ip_from 197.234.240.0/22;
set_real_ip_from 198.41.128.0/17;
set_real_ip_from 162.158.0.0/15;
set_real_ip_from 104.16.0.0/13;
set_real_ip_from 104.24.0.0/14;
set_real_ip_from 172.64.0.0/13;
set_real_ip_from 131.0.72.0/22;

# Official Cloudflare IPv6 CIDRs
set_real_ip_from 2400:cb00::/32;
set_real_ip_from 2606:4700::/32;
set_real_ip_from 2803:f800::/32;
set_real_ip_from 2405:b500::/32;
set_real_ip_from 2405:8100::/32;
set_real_ip_from 2a06:98c0::/29;
set_real_ip_from 2c0f:f248::/32;

# Use CF-Connecting-IP header sent by Cloudflare
real_ip_header CF-Connecting-IP;
real_ip_recursive on;
EOF

    print_success "Cloudflare Real-IP rules installed: $realip_conf"
}

# Domain & Backends
DOMAIN="${1:-}"
if [[ -z "$DOMAIN" ]]; then
    read -p "Enter load balanced domain (e.g. dev.everystore.pk): " DOMAIN
fi

shift 1 || true

BACKENDS=("$@")
if [[ ${#BACKENDS[@]} -eq 0 ]]; then
    print_info "No backends supplied via arguments. Using interactive prompt."
    echo "Enter backend servers in format <ip_or_host:port:weight> (e.g., 13.251.189.247:80:1)"
    echo "Leave empty when finished."
    while true; do
        read -p "Backend $(( ${#BACKENDS[@]} + 1 )): " backend_input
        [[ -z "$backend_input" ]] && break
        BACKENDS+=("$backend_input")
    done
fi

if [[ ${#BACKENDS[@]} -eq 0 ]]; then
    print_error "At least one backend server is required."
    exit 1
fi

print_header "Setting Up Load Balancer for ${DOMAIN}"
print_info "Backends configured (${#BACKENDS[@]} servers):"
for b in "${BACKENDS[@]}"; do
    echo "   - $b"
done

# Ensure webroot exists for ACME challenges
mkdir -p "${DOMAIN_BASE_DIR}/${DOMAIN}/.well-known/acme-challenge"
chown -R www-data:www-data "${DOMAIN_BASE_DIR}/${DOMAIN}"
chmod -R 755 "${DOMAIN_BASE_DIR}/${DOMAIN}"

# Step 2: Ensure SSL Certificates Exist
CERT_FILE="${CERTS_BASE_DIR}/${DOMAIN}/server.crt"
KEY_FILE="${CERTS_BASE_DIR}/${DOMAIN}/server.key"
LE_DIR="/etc/letsencrypt/live/${DOMAIN}"

if [[ ! -f "$CERT_FILE" || ! -f "$KEY_FILE" ]]; then
    if [[ -f "${LE_DIR}/fullchain.pem" && -f "${LE_DIR}/privkey.pem" ]]; then
        print_info "Found Let's Encrypt certificates. Copying to ${CERTS_BASE_DIR}/${DOMAIN}/..."
        mkdir -p "${CERTS_BASE_DIR}/${DOMAIN}"
        cp "${LE_DIR}/fullchain.pem" "$CERT_FILE"
        cp "${LE_DIR}/privkey.pem" "$KEY_FILE"
        chmod 644 "$CERT_FILE"
        chmod 600 "$KEY_FILE"
        print_success "Certificates organized"
    else
        print_info "SSL certificates not found for ${DOMAIN}. Launching certificate acquisition..."
        SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
        if [[ -f "${SCRIPT_DIR}/create_ssl_domain.sh" ]]; then
            bash "${SCRIPT_DIR}/create_ssl_domain.sh" "$DOMAIN"
        else
            print_error "create_ssl_domain.sh script not found. Please obtain certificate first."
            exit 1
        fi
    fi
fi

# Step 3: Configure Cloudflare Real IP
configure_cloudflare_realip

# Step 4: Write Load Balancer Virtual Host Configuration
UPSTREAM_NAME="upstream_$(echo "$DOMAIN" | tr '.-' '__')_backend"
VHOST_FILE="${NGINX_SITES_AVAILABLE}/${DOMAIN}.conf"
ENABLED_LINK="${NGINX_SITES_ENABLED}/${DOMAIN}.conf"

# Handle server names (apex www alias vs subdomain)
SERVER_NAMES="$DOMAIN"
if [[ ! "$DOMAIN" =~ ^www\. ]] && [[ "$DOMAIN" =~ ^[^.]+\.([a-zA-Z]{2,})$ ]]; then
    SERVER_NAMES="${DOMAIN} www.${DOMAIN}"
fi

print_header "Generating Nginx Load Balancer Virtual Host: ${VHOST_FILE}"

# Build upstream server directives
UPSTREAM_SERVERS=""
for item in "${BACKENDS[@]}"; do
    IFS=':' read -r b_host b_port b_weight <<< "$item"
    b_port="${b_port:-80}"
    b_weight="${b_weight:-1}"
    UPSTREAM_SERVERS+="    server ${b_host}:${b_port} weight=${b_weight} max_fails=3 fail_timeout=10s;\n"
done

cat > "$VHOST_FILE" << EOF
# ==============================================================================
# Nginx Application Load Balancer: ${DOMAIN}
# Upstream cluster with Real-IP preservation & instant failover
# ==============================================================================

upstream ${UPSTREAM_NAME} {
$(printf "$UPSTREAM_SERVERS")
    # Connection pooling for low latency
    keepalive 32;
}

# HTTP (Port 80) - Allow ACME challenge & redirect all application traffic to HTTPS
server {
    listen 80;
    listen [::]:80;
    server_name ${SERVER_NAMES};

    # Let's Encrypt / Certbot renewal ACME challenge
    location ^~ /.well-known/acme-challenge/ {
        root ${DOMAIN_BASE_DIR}/${DOMAIN};
        default_type "text/plain";
        allow all;
    }

    # Redirect all HTTP requests to HTTPS
    location / {
        return 301 https://\$host\$request_uri;
    }

    access_log /var/log/nginx/${DOMAIN}_access.log;
    error_log /var/log/nginx/${DOMAIN}_error.log;
}

# HTTPS (Port 443) - SSL Termination & Load Balanced Reverse Proxy
server {
    listen 443 ssl http2;
    listen [::]:443 ssl http2;
    server_name ${SERVER_NAMES};

    # SSL Certificates
    ssl_certificate ${CERT_FILE};
    ssl_certificate_key ${KEY_FILE};

    # Modern TLS Security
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

    # Let's Encrypt renewal fallback
    location ^~ /.well-known/acme-challenge/ {
        root ${DOMAIN_BASE_DIR}/${DOMAIN};
        default_type "text/plain";
        allow all;
    }

    # Static build assets with cross-worker fallback and browser caching
    location /build/ {
        proxy_pass http://${UPSTREAM_NAME};
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header Connection "";

        # If a newly deployed build chunk isn't on one worker, seamlessly fetch from the other
        proxy_next_upstream error timeout http_404;
        proxy_next_upstream_tries 2;

        expires 7d;
        add_header Cache-Control "public, max-age=604800, immutable";
        add_header Access-Control-Allow-Origin "*";
    }

    # Reverse Proxy to Upstream Workers
    location / {
        proxy_pass http://${UPSTREAM_NAME};
        proxy_http_version 1.1;

        # Same-origin asset rewrite to prevent cross-origin CORS issues
        sub_filter 'https://app.everystore.pk/build/' '/build/';
        sub_filter 'https://backend.everystore.pk/build/' '/build/';
        sub_filter_types text/xml text/css application/javascript application/json;
        sub_filter_once off;
        proxy_set_header Accept-Encoding "";

        # Real Client IP Unmasking & Forwarding (Fraud Safety)
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header X-Forwarded-Host \$host;
        proxy_set_header X-Forwarded-Port \$server_port;
        proxy_set_header CF-Connecting-IP \$http_cf_connecting_ip;
        proxy_set_header True-Client-IP \$http_cf_connecting_ip;

        # Connection pooling
        proxy_set_header Connection "";

        # Failover policy: seamlessly retry next worker on 5xx or timeout
        proxy_next_upstream error timeout invalid_header http_500 http_502 http_503 http_504;
        proxy_next_upstream_tries 3;
        proxy_next_upstream_timeout 10s;
        proxy_connect_timeout 5s;
        proxy_send_timeout 60s;
        proxy_read_timeout 60s;

        # Proxy buffering
        proxy_buffering on;
        proxy_buffer_size 16k;
        proxy_buffers 16 32k;
        proxy_busy_buffers_size 64k;
    }

    access_log /var/log/nginx/${DOMAIN}_ssl_access.log;
    error_log /var/log/nginx/${DOMAIN}_ssl_error.log;
}
EOF

ln -sf "$VHOST_FILE" "$ENABLED_LINK"
print_success "Virtual host linked in sites-enabled"

# Step 5: Test and reload Nginx
print_header "Validating Nginx Configuration"
nginx -t
systemctl reload nginx
print_success "Nginx reloaded with Load Balancer configuration!"

echo ""
print_success "==============================================================="
print_success "  Application Load Balancer is LIVE for ${DOMAIN}"
print_success "==============================================================="
echo "  ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ Algorithm:       Weighted Round-Robin"
echo "  ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ Upstream Pool:   ${UPSTREAM_NAME}"
echo "  ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ Cloudflare IP:   Restored genuine client IP passed to workers"
echo "  ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ Failover:        Automated retry on 500/502/503/504 / timeout"
echo "  ÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â€šÂ¬Ã‚Â ÃƒÂ¢Ã¢â€šÂ¬Ã¢â€žÂ¢ URL:             https://${DOMAIN}"
echo ""