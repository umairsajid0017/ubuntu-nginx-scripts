#!/bin/bash

###############################################################################
# Ubuntu Nginx Configuration Cleanup Script
# This script cleans Nginx configuration back to a pristine default state:
# - Removes all custom domain virtual hosts from sites-available and sites-enabled
# - Resets to default Port 80 host serving /var/www/html
# - Cleans custom certificate storage directories
# - Removes backup files
# - Keeps /var/www/ domain storage directories intact
#
# Usage:
#   sudo ./clean_nginx.sh
#
# Requirements:
#   - Run with sudo or as root on Ubuntu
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
CERTS_DIR="/etc/nginx/certs"

print_success() {
    echo -e "${GREEN}âœ“ $1${NC}"
}

print_error() {
    echo -e "${RED}âœ— $1${NC}"
}

print_info() {
    echo -e "${YELLOW}â†’ $1${NC}"
}

print_warning() {
    echo -e "${YELLOW}âš  $1${NC}"
}

# Function to test Nginx configuration
test_nginx_config() {
    print_info "Testing Nginx configuration (nginx -t)"
    if nginx -t 2>&1; then
        print_success "Nginx configuration syntax is OK"
        return 0
    else
        print_error "Nginx configuration has errors:"
        nginx -t
        return 1
    fi
}

# Function to restart Nginx
restart_nginx() {
    print_info "Restarting Nginx service"
    if systemctl restart nginx 2>/dev/null; then
        print_success "Nginx restarted successfully"
        return 0
    else
        print_error "Failed to restart Nginx."
        return 1
    fi
}

# Function to remove all domain virtual hosts except default
remove_domain_vhosts() {
    print_info "Scanning for domain virtual host configurations to remove..."
    
    # Remove from sites-enabled
    for link in "${NGINX_SITES_ENABLED}"/*; do
        if [[ -e "$link" || -L "$link" ]]; then
            local filename=$(basename "$link")
            if [[ "$filename" != "default" ]]; then
                print_info "Disabling: $filename"
                rm -f "$link"
            fi
        fi
    done
    
    # Remove from sites-available
    local removed_count=0
    for conf in "${NGINX_SITES_AVAILABLE}"/*; do
        if [[ -f "$conf" ]]; then
            local filename=$(basename "$conf")
            if [[ "$filename" != "default" ]]; then
                print_info "Removing configuration: $filename"
                rm -f "$conf"
                ((removed_count++))
            fi
        fi
    done
    
    print_success "Removed $removed_count domain virtual host configuration(s)"
}

# Function to clean custom certificate directory
clean_certificate_directories() {
    if [[ -d "$CERTS_DIR" ]]; then
        print_info "Cleaning custom certificate storage: $CERTS_DIR"
        rm -rf "$CERTS_DIR"/*
        print_success "Cleaned certificate storage directory"
    fi
}

# Function to remove temporary and backup files
remove_backup_files() {
    print_info "Cleaning backup and temporary files from /etc/nginx..."
    find /etc/nginx -name "*.bak" -o -name "*.backup" -o -name "*.save" -o -name "*~" | while read -r f; do
        print_info "Removing backup: $(basename "$f")"
        rm -f "$f"
    done
    print_success "Backup files removed"
}

# Function to restore clean default virtual host
restore_default_vhost() {
    print_info "Restoring default Nginx virtual host..."
    
    mkdir -p /var/www/html
    if [[ ! -f /var/www/html/index.nginx-debian.html && ! -f /var/www/html/index.html ]]; then
        cat > /var/www/html/index.html << 'EOF'
<!DOCTYPE html>
<html>
<head>
<title>Welcome to Nginx!</title>
<style>
    body { width: 35em; margin: 0 auto; font-family: Tahoma, Verdana, Arial, sans-serif; }
</style>
</head>
<body>
<h1>Welcome to Nginx!</h1>
<p>If you see this page, the nginx web server is successfully installed and working.</p>
</body>
</html>
EOF
        chown -R www-data:www-data /var/www/html
    fi

    cat > "${NGINX_SITES_AVAILABLE}/default" << 'EOF'
##
# Default Nginx HTTP Server Configuration
##

server {
    listen 80 default_server;
    listen [::]:80 default_server;

    root /var/www/html;
    index index.html index.htm index.nginx-debian.html;

    server_name _;

    location / {
        try_files $uri $uri/ =404;
    }

    location ^~ /.well-known/acme-challenge/ {
        default_type "text/plain";
        allow all;
    }
}
EOF

    # Ensure symlink in sites-enabled exists
    ln -sf "${NGINX_SITES_AVAILABLE}/default" "${NGINX_SITES_ENABLED}/default"
    print_success "Default Nginx configuration restored and enabled"
}

# Main execution
main() {
    echo ""
    echo "=========================================="
    echo "   Ubuntu Nginx Configuration Cleanup"
    echo "=========================================="
    echo ""
    
    # Require root / sudo
    if [[ $EUID -ne 0 ]]; then
        print_error "This script must be run as root (or with sudo)."
        exit 1
    fi
    
    print_warning "This will remove all custom domain configurations in Nginx!"
    print_warning "Domain files in /var/www/ will remain intact."
    read -p "Are you sure you want to clean all Nginx configurations? (y/N): " CONFIRM
    
    if [[ ! "$CONFIRM" =~ ^[Yy]$ ]]; then
        print_info "Cleanup operation cancelled by user."
        exit 0
    fi
    
    echo ""
    print_info "Beginning Nginx cleanup..."
    echo ""
    
    remove_domain_vhosts
    clean_certificate_directories
    remove_backup_files
    restore_default_vhost
    
    echo ""
    if ! test_nginx_config; then
        print_error "Nginx configuration syntax test failed!"
        exit 1
    fi
    
    restart_nginx
    
    echo ""
    print_success "Nginx has been reset to clean default state!"
    echo "  âœ“ All custom domain virtual hosts removed"
    echo "  âœ“ Default port 80 catch-all server restored"
    echo "  âœ“ Web storage directories in /var/www/ preserved"
    echo ""
}

main "$@"