#!/bin/bash

###############################################################################
# Ubuntu Nginx Domain Removal Script
# This script removes a domain configuration and optionally its directory and SSL
#
# Usage:
#   sudo ./remove_domain.sh [domain.com]
#
# Example:
#   sudo ./remove_domain.sh dev.everystore.pk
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
DOMAIN_BASE_DIR="/var/www"
CERTS_BASE_DIR="/etc/nginx/certs"

# Function to print colored messages
print_success() {
    echo -e "${GREEN}✓ $1${NC}"
}

print_error() {
    echo -e "${RED}✗ $1${NC}"
}

print_info() {
    echo -e "${YELLOW}→ $1${NC}"
}

print_warning() {
    echo -e "${YELLOW}⚠ $1${NC}"
}

# Function to validate domain format
validate_domain() {
    local domain="$1"
    if [[ ! "$domain" =~ ^([a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)+[a-zA-Z]{2,}$ ]]; then
        print_error "Invalid domain format: $domain"
        return 1
    fi
    return 0
}

# Function to check if domain configuration exists
check_domain_exists() {
    local domain="$1"
    local available_conf="${NGINX_SITES_AVAILABLE}/${domain}.conf"
    local enabled_conf="${NGINX_SITES_ENABLED}/${domain}.conf"
    
    if [[ -f "$available_conf" ]] || [[ -L "$enabled_conf" ]] || [[ -f "$enabled_conf" ]]; then
        return 0
    else
        print_error "Domain configuration not found for: $domain"
        return 1
    fi
}

# Function to remove Nginx configuration
remove_nginx_vhost() {
    local domain="$1"
    local available_conf="${NGINX_SITES_AVAILABLE}/${domain}.conf"
    local enabled_conf="${NGINX_SITES_ENABLED}/${domain}.conf"
    
    if [[ -L "$enabled_conf" ]] || [[ -f "$enabled_conf" ]]; then
        print_info "Disabling site (removing from sites-enabled): $enabled_conf"
        rm -f "$enabled_conf"
        print_success "Site disabled in Nginx"
    fi
    
    if [[ -f "$available_conf" ]]; then
        print_info "Removing site configuration (sites-available): $available_conf"
        rm -f "$available_conf"
        print_success "Nginx site configuration file removed"
    fi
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

# Function to remove domain directory
remove_domain_directory() {
    local domain="$1"
    local domain_path="${DOMAIN_BASE_DIR}/${domain}"
    
    if [[ -d "$domain_path" ]]; then
        print_warning "Domain directory exists: $domain_path"
        read -p "Do you want to delete the domain directory and all its contents? (y/N): " DELETE_DIR
        if [[ "$DELETE_DIR" =~ ^[Yy]$ ]]; then
            print_info "Removing domain directory: $domain_path"
            rm -rf "$domain_path"
            print_success "Domain directory removed"
        else
            print_info "Domain directory preserved: $domain_path"
        fi
    else
        print_info "Domain directory not found (skipping)"
    fi
}

# Function to remove SSL certificates
remove_ssl_certificates() {
    local domain="$1"
    local cert_dir="${CERTS_BASE_DIR}/${domain}"
    local le_live_dir="/etc/letsencrypt/live/${domain}"
    
    local has_certs=0
    if [[ -d "$cert_dir" ]] || [[ -d "$le_live_dir" ]]; then
        has_certs=1
    fi
    
    if [[ $has_certs -eq 1 ]]; then
        print_warning "SSL certificates found for: $domain"
        read -p "Do you want to remove the SSL certificates? (y/N): " DELETE_CERTS
        if [[ "$DELETE_CERTS" =~ ^[Yy]$ ]]; then
            if [[ -d "$cert_dir" ]]; then
                print_info "Removing Nginx certificate directory: $cert_dir"
                rm -rf "$cert_dir"
                print_success "Nginx cert directory removed"
            fi
            
            # Remove from certbot if installed and certificate exists
            if command -v certbot >/dev/null 2>&1; then
                if certbot certificates 2>/dev/null | grep -q "Certificate Name: ${domain}"; then
                    print_info "Deleting Let's Encrypt lineage with Certbot..."
                    certbot delete --cert-name "${domain}" --non-interactive 2>/dev/null || true
                    print_success "Certbot certificate lineage deleted"
                fi
            fi
        else
            print_info "SSL certificates preserved"
        fi
    fi
}

# Main execution
main() {
    echo ""
    echo "=========================================="
    echo "  Ubuntu Nginx Domain Removal Suite"
    echo "=========================================="
    echo ""
    
    # Require root / sudo
    if [[ $EUID -ne 0 ]]; then
        print_error "This script must be run as root (or with sudo)."
        exit 1
    fi
    
    # Get domain name
    if [[ -z "${1:-}" ]]; then
        read -p "Enter domain name to remove (e.g., dev.everystore.pk): " DOMAIN
    else
        DOMAIN="$1"
    fi
    
    # Validate domain
    if ! validate_domain "$DOMAIN"; then
        exit 1
    fi
    
    # Check if domain configuration exists
    if ! check_domain_exists "$DOMAIN"; then
        exit 1
    fi
    
    echo ""
    print_warning "You are about to remove Nginx configuration for: $DOMAIN"
    read -p "Are you sure you want to continue? (y/N): " CONFIRM
    if [[ ! "$CONFIRM" =~ ^[Yy]$ ]]; then
        print_info "Operation cancelled by user."
        exit 0
    fi
    
    echo ""
    print_info "Removing domain configuration: $DOMAIN"
    
    # 1. Remove Nginx vhost config
    remove_nginx_vhost "$DOMAIN"
    
    # 2. Test Nginx config
    if ! test_nginx_config; then
        print_error "Nginx configuration test failed after removing vhost. Please inspect /etc/nginx."
        exit 1
    fi
    
    # 3. Reload Nginx
    reload_nginx
    
    echo ""
    print_success "Nginx virtual host configuration removed successfully!"
    echo ""
    
    # 4. Optionally remove web files
    remove_domain_directory "$DOMAIN"
    
    # 5. Optionally remove SSL certificates
    remove_ssl_certificates "$DOMAIN"
    
    echo ""
    print_success "Domain removal process completed!"
    echo ""
}

main "$@"