#!/bin/bash

###############################################################################
# Ubuntu Nginx Domain Setup Script
# This script adds a new domain, creates its folder, and installs SSL
#
# Usage:
#   sudo ./add_domain.sh [domain.com]
#
# Example:
#   sudo ./add_domain.sh dev.everystore.pk
#
# Requirements:
#   - Run with sudo or as root on Ubuntu
#   - Domain DNS must point to this server
#   - Ports 80 and 443 must be open
###############################################################################

set -e  # Exit on error

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Configuration paths
NGINX_SITES_AVAILABLE="/etc/nginx/sites-available"
NGINX_SITES_ENABLED="/etc/nginx/sites-enabled"
DOMAIN_BASE_DIR="/var/www"
CERTS_BASE_DIR="/etc/nginx/certs"
DEFAULT_EMAIL="umair.umair1735@gmail.com"

# Function to print colored messages
print_success() {
    echo -e "${GREEN}âœ“ $1${NC}"
}

print_error() {
    echo -e "${RED}âœ— $1${NC}"
}

print_info() {
    echo -e "${YELLOW}â†’ $1${NC}"
}

print_header() {
    echo -e "${BLUE}==> $1${NC}"
}

print_warning() {
    echo -e "${YELLOW}âš  $1${NC}"
}

# Function to validate domain format (supports domains and subdomains)
validate_domain() {
    local domain="$1"
    if [[ ! "$domain" =~ ^([a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)+[a-zA-Z]{2,}$ ]]; then
        print_error "Invalid domain format: $domain"
        print_info "Valid examples: example.com, dev.everystore.pk, sub.domain.com"
        return 1
    fi
    return 0
}

# Function to check if domain already exists in Nginx
check_domain_exists() {
    local domain="$1"
    if [[ -f "${NGINX_SITES_AVAILABLE}/${domain}.conf" ]] || \
       [[ -L "${NGINX_SITES_ENABLED}/${domain}.conf" ]] || \
       [[ -f "${NGINX_SITES_ENABLED}/${domain}.conf" ]]; then
        print_error "Nginx configuration already exists for: $domain"
        return 1
    fi
    return 0
}

# Function to create domain directory
create_domain_directory() {
    local domain="$1"
    local domain_path="${DOMAIN_BASE_DIR}/${domain}"
    local acme_path="${domain_path}/.well-known/acme-challenge"
    
    if [[ -d "$domain_path" ]]; then
        print_info "Domain directory already exists: $domain_path"
    else
        print_info "Creating domain directory: $domain_path"
        mkdir -p "$domain_path"
    fi

    mkdir -p "$acme_path"
    chown -R www-data:www-data "$domain_path"
    chmod -R 755 "$domain_path"
    print_success "Domain directory prepared with www-data permissions"
    
    # Create a modern default index.html file if not present
    if [[ ! -f "${domain_path}/index.html" ]]; then
        cat > "${domain_path}/index.html" << EOF
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Welcome to ${domain}</title>
    <style>
        body {
            font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
            background: linear-gradient(135deg, #0f172a 0%, #1e293b 100%);
            color: #f8fafc;
            min-height: 100vh;
            margin: 0;
            display: flex;
            align-items: center;
            justify-content: center;
        }
        .card {
            background: rgba(30, 41, 59, 0.85);
            border: 1px solid rgba(255, 255, 255, 0.1);
            border-radius: 16px;
            padding: 40px;
            max-width: 540px;
            box-shadow: 0 20px 25px -5px rgba(0, 0, 0, 0.5), 0 8px 10px -6px rgba(0, 0, 0, 0.5);
            text-align: center;
        }
        .badge {
            display: inline-block;
            background: #10b981;
            color: #ffffff;
            font-size: 0.85rem;
            font-weight: 600;
            padding: 4px 12px;
            border-radius: 9999px;
            margin-bottom: 16px;
        }
        h1 {
            font-size: 1.875rem;
            margin: 0 0 12px 0;
            letter-spacing: -0.025em;
        }
        p {
            color: #94a3b8;
            line-height: 1.6;
            margin: 0 0 24px 0;
        }
        .footer {
            font-size: 0.85rem;
            color: #64748b;
            border-top: 1px solid rgba(255, 255, 255, 0.08);
            padding-top: 16px;
        }
    </style>
</head>
<body>
    <div class="card">
        <span class="badge">Nginx Server Online</span>
        <h1>${domain}</h1>
        <p>This domain has been successfully configured on Ubuntu Nginx. Replace this file with your application files in <code>${domain_path}</code>.</p>
        <div class="footer">Configured via Ubuntu Nginx Management Suite</div>
    </div>
</body>
</html>
EOF
        chown www-data:www-data "${domain_path}/index.html"
        chmod 644 "${domain_path}/index.html"
        print_success "Created default index.html"
    fi
}

# Function to generate Nginx virtual host configuration
generate_nginx_vhost() {
    local domain="$1"
    local has_ssl="$2"
    local domain_path="${DOMAIN_BASE_DIR}/${domain}"
    local vhost_file="${NGINX_SITES_AVAILABLE}/${domain}.conf"
    local enabled_link="${NGINX_SITES_ENABLED}/${domain}.conf"
    local cert_file="${CERTS_BASE_DIR}/${domain}/server.crt"
    local key_file="${CERTS_BASE_DIR}/${domain}/server.key"
    
    # Add www alias only for main apex domains (e.g. example.com -> www.example.com)
    # Do not add www alias for subdomains (e.g. dev.everystore.pk, api.site.com)
    local server_names="$domain"
    if [[ ! "$domain" =~ ^www\. ]] && [[ "$domain" =~ ^[^.]+\.([a-zA-Z]{2,})$ ]]; then
        server_names="${domain} www.${domain}"
    fi
    
    if [[ "$has_ssl" == "1" ]]; then
        cat > "$vhost_file" << EOF
# ==============================================================================
# Nginx Configuration for ${domain} (HTTPS Active)
# ==============================================================================

# HTTP - Redirect all traffic to HTTPS (preserving ACME challenge)
server {
    listen 80;
    listen [::]:80;
    server_name ${server_names};

    # Let's Encrypt / Certbot ACME challenge
    location ^~ /.well-known/acme-challenge/ {
        root ${domain_path};
        default_type "text/plain";
        allow all;
    }

    # Redirect all HTTP traffic to HTTPS
    location / {
        return 301 https://\$host\$request_uri;
    }

    access_log /var/log/nginx/${domain}_access.log;
    error_log /var/log/nginx/${domain}_error.log;
}

# HTTPS - SSL Server Block
server {
    listen 443 ssl http2;
    listen [::]:443 ssl http2;

    server_name ${server_names};
    root ${domain_path};
    index index.html index.htm index.php;

    # SSL Certificates
    ssl_certificate ${cert_file};
    ssl_certificate_key ${key_file};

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
        root ${domain_path};
        default_type "text/plain";
        allow all;
    }

    access_log /var/log/nginx/${domain}_ssl_access.log;
    error_log /var/log/nginx/${domain}_ssl_error.log;
}
EOF
    else
        cat > "$vhost_file" << EOF
# ==============================================================================
# Nginx Configuration for ${domain} (Initial HTTP Setup)
# ==============================================================================

server {
    listen 80;
    listen [::]:80;
    server_name ${server_names};

    root ${domain_path};
    index index.html index.htm index.php;

    # Let's Encrypt / Certbot ACME challenge
    location ^~ /.well-known/acme-challenge/ {
        root ${domain_path};
        default_type "text/plain";
        allow all;
    }

    location / {
        try_files \$uri \$uri/ /index.html =404;
    }

    access_log /var/log/nginx/${domain}_access.log;
    error_log /var/log/nginx/${domain}_error.log;
}
EOF
    fi

    # Create symlink in sites-enabled
    ln -sf "$vhost_file" "$enabled_link"
    print_success "Nginx virtual host written: $vhost_file"
}

# Function to test Nginx configuration
test_nginx_config() {
    print_info "Testing Nginx configuration (nginx -t)"
    if nginx -t 2>&1; then
        print_success "Nginx configuration syntax is OK"
        return 0
    else
        print_error "Nginx configuration test failed!"
        return 1
    fi
}

# Function to reload Nginx
reload_nginx() {
    print_info "Reloading Nginx service"
    if systemctl reload nginx 2>/dev/null; then
        print_success "Nginx reloaded successfully"
        return 0
    else
        print_warning "Reload failed, attempting restart..."
        systemctl restart nginx
        print_success "Nginx restarted successfully"
        return 0
    fi
}

# Function to install SSL certificate via Certbot
install_ssl() {
    local domain="$1"
    local domain_path="${DOMAIN_BASE_DIR}/${domain}"
    local certs_dir="${CERTS_BASE_DIR}/${domain}"
    local le_dir="/etc/letsencrypt/live/${domain}"
    local email="${CERTBOT_EMAIL:-$DEFAULT_EMAIL}"
    
    print_header "Setting up SSL Certificate for ${domain}"
    
    # Check if certbot is installed
    if ! command -v certbot >/dev/null 2>&1; then
        print_info "Certbot not found. Installing certbot & python3-certbot-nginx..."
        apt-get update -y
        apt-get install -y certbot python3-certbot-nginx
    fi
    
    # Determine domain list
    local cert_domains=("$domain")
    if [[ ! "$domain" =~ ^www\. ]] && [[ "$domain" =~ ^[^.]+\.([a-zA-Z]{2,})$ ]]; then
        cert_domains+=("www.$domain")
    fi
    
    print_info "Requesting certificate for: ${cert_domains[*]}"
    print_info "Using notification email: ${email}"
    
    local certbot_args=(
        certonly
        --webroot
        --webroot-path="$domain_path"
        --cert-name "$domain"
        --non-interactive
        --agree-tos
        --email "$email"
        --keep-until-expiring
    )
    
    for d in "${cert_domains[@]}"; do
        certbot_args+=(-d "$d")
    done
    
    if certbot "${certbot_args[@]}"; then
        print_success "Certbot certificate acquisition succeeded"
    else
        print_error "Certbot failed with non-interactive mode. Trying interactive mode..."
        local certbot_interactive=(
            certonly
            --webroot
            --webroot-path="$domain_path"
            --cert-name "$domain"
        )
        for d in "${cert_domains[@]}"; do
            certbot_interactive+=(-d "$d")
        done
        certbot "${certbot_interactive[@]}" || {
            print_error "SSL certificate acquisition failed. Ensure DNS points to this server IP and ports 80/443 are open."
            return 1
        }
    fi
    
    # Verify cert files exist
    if [[ ! -f "${le_dir}/fullchain.pem" || ! -f "${le_dir}/privkey.pem" ]]; then
        print_error "Expected certificates not found in ${le_dir}"
        return 1
    fi
    
    # Store certs in /etc/nginx/certs/$domain/
    mkdir -p "$certs_dir"
    cp "${le_dir}/fullchain.pem" "${certs_dir}/server.crt"
    cp "${le_dir}/privkey.pem" "${certs_dir}/server.key"
    chmod 644 "${certs_dir}/server.crt"
    chmod 600 "${certs_dir}/server.key"
    print_success "Certificates organized in ${certs_dir}"
    
    # Configure auto-renew (10 days before expiry)
    local script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    if [[ -f "${script_dir}/configure_auto_renew.sh" ]]; then
        bash "${script_dir}/configure_auto_renew.sh" "$domain"
    fi
    
    # Re-generate Nginx vhost with HTTPS active
    print_info "Regenerating Nginx virtual host with full HTTPS & SSL configuration..."
    generate_nginx_vhost "$domain" "1"
    
    # Test and reload Nginx
    test_nginx_config
    reload_nginx
    
    print_success "SSL enabled and active on HTTPS (Port 443)!"
    
    # Verify certificate served
    echo ""
    print_info "Testing served SSL certificate:"
    echo | openssl s_client -servername "$domain" -connect "$domain:443" 2>/dev/null \
      | openssl x509 -noout -dates || true
}

# Main execution
main() {
    echo ""
    echo "=========================================="
    echo "   Ubuntu Nginx Domain Setup Suite"
    echo "=========================================="
    echo ""
    
    # Require root / sudo
    if [[ $EUID -ne 0 ]]; then
        print_error "This script must be run as root (or with sudo)."
        exit 1
    fi
    
    # Get domain name
    if [[ -z "${1:-}" ]]; then
        read -p "Enter domain name (e.g., dev.everystore.pk): " DOMAIN
    else
        DOMAIN="$1"
    fi
    
    # Validate domain
    if ! validate_domain "$DOMAIN"; then
        exit 1
    fi
    
    # Check if domain already exists
    if ! check_domain_exists "$DOMAIN"; then
        read -p "Do you want to overwrite existing configuration? (y/N): " OVERWRITE
        if [[ ! "$OVERWRITE" =~ ^[Yy]$ ]]; then
            print_info "Operation cancelled by user."
            exit 1
        fi
    fi
    
    echo ""
    print_info "Configuring domain: $DOMAIN"
    echo ""
    
    # 1. Create domain storage directory
    create_domain_directory "$DOMAIN"
    
    # Check if certs already exist
    local cert_file="${CERTS_BASE_DIR}/${DOMAIN}/server.crt"
    local key_file="${CERTS_BASE_DIR}/${DOMAIN}/server.key"
    local has_ssl=0
    if [[ -f "$cert_file" && -f "$key_file" ]]; then
        has_ssl=1
    fi

    # 2. Create Nginx virtual host configuration
    generate_nginx_vhost "$DOMAIN" "$has_ssl"
    
    # 3. Test Nginx configuration
    if ! test_nginx_config; then
        print_error "Nginx configuration syntax test failed. Aborting."
        exit 1
    fi
    
    # 4. Reload Nginx
    reload_nginx
    
    echo ""
    print_success "Domain virtual host initialized successfully!"
    echo ""
    print_info "Web root path: ${DOMAIN_BASE_DIR}/${DOMAIN}"
    print_info "Nginx config:  ${NGINX_SITES_AVAILABLE}/${DOMAIN}.conf"
    echo ""
    
    # 5. Prompt for SSL installation if not already having SSL
    if [[ $has_ssl -eq 0 ]]; then
        read -p "Do you want to install Let's Encrypt SSL certificate now? (y/N): " INSTALL_SSL
        if [[ "$INSTALL_SSL" =~ ^[Yy]$ ]]; then
            echo ""
            read -p "Enter email for SSL renewal notifications [${DEFAULT_EMAIL}]: " USER_EMAIL
            export CERTBOT_EMAIL="${USER_EMAIL:-$DEFAULT_EMAIL}"
            install_ssl "$DOMAIN"
            echo ""
            print_success "Domain setup with SSL completed!"
            print_info "Visit: https://${DOMAIN}"
        else
            print_info "SSL installation skipped."
            print_info "When ready, you can install SSL anytime by running:"
            echo "  sudo ./create_ssl_domain.sh ${DOMAIN}"
        fi
    else
        print_success "Existing SSL certificate is already linked and active!"
    fi
    
    echo ""
    print_success "All tasks completed!"
    echo ""
}

main "$@"