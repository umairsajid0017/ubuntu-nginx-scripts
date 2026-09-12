# ðŸš€ Ubuntu Nginx Domain Management Scripts

A production-ready suite of bash scripts to manage Nginx virtual hosts (server blocks), SSL certificates via Let's Encrypt (Certbot), and database services on Ubuntu (24.04 LTS Noble, 22.04 LTS Jammy, 20.04 LTS Focal).

![Nginx](https://img.shields.io/badge/Nginx-1.24+-009639?style=flat&logo=nginx&logoColor=white)
![Ubuntu](https://img.shields.io/badge/Ubuntu-24.04%20LTS-E95420?style=flat&logo=ubuntu&logoColor=white)
![Certbot](https://img.shields.io/badge/Certbot-Let's%20Encrypt-003A70?style=flat&logo=letsencrypt&logoColor=white)
![Shell Script](https://img.shields.io/badge/Shell-Bash-4EAA25?style=flat&logo=gnu-bash&logoColor=white)
![License](https://img.shields.io/badge/License-MIT-blue?style=flat)

---

## ðŸ“‹ Table of Contents

- [Features](#-features)
- [Prerequisites](#-prerequisites)
- [Directory Structure](#-directory-structure)
- [Installation](#-installation)
- [Scripts Overview](#-scripts-overview)
  - [1. `add_domain.sh`](#1-add_domainsh---add-domain-virtual-host)
  - [2. `remove_domain.sh`](#2-remove_domainsh---remove-domain-configuration)
  - [3. `clean_nginx.sh`](#3-clean_nginxsh---reset-nginx-to-clean-state)
  - [4. `create_ssl_domain.sh`](#4-create_ssl_domainsh---issue-ssl-certificate)
  - [5. `renew_ssl_domain.sh`](#5-renew_ssl_domainsh---renew-ssl-certificate)
  - [6. `configure_auto_renew.sh`](#6-configure_auto_renewsh---configure-auto-renewal)
  - [7. `install_postgress.sh`](#7-install_postgresssh---install-postgresql--pgadmin4)
  - [8. `uninstall_postgress.sh`](#8-uninstall_postgresssh---remove-postgresql--pgadmin4)
- [Usage Examples](#-usage-examples)
  - [Example: Setting up `dev.everystore.pk`](#example-setting-up-deveverystorepk)
- [Troubleshooting](#-troubleshooting)

---

## âœ¨ Features

- âœ… **Native Ubuntu Nginx Structure**: Uses standard `sites-available` and `sites-enabled` symlinks.
- âœ… **Subdomain & Apex Support**: Handles subdomains (e.g. `dev.everystore.pk`) cleanly without forcing `www.` aliases; apex domains automatically get `www.` support.
- âœ… **Automated SSL Management**: Seamless Let's Encrypt certificates using Certbot's non-disruptive `webroot` method.
- âœ… **Modern TLS & HTTP/2**: Includes modern ciphers, TLS 1.2/1.3, `http2 on;` (Nginx 1.24+ standard), and security headers.
- âœ… **Zero-Downtime Safe Reloads**: Validates syntax (`nginx -t`) before issuing `systemctl reload nginx`.
- âœ… **Organized Certificate Store**: Structured at `/etc/nginx/certs/<domain>/server.crt` and `server.key`.
- âœ… **Safe Removal & Cleanup**: Confirmation prompts protect your site files and certificate lineages.

---

## ðŸ“¦ Prerequisites

1. Ubuntu 20.04 / 22.04 / 24.04 LTS with `sudo` or `root` privileges.
2. Inbound ports **80 (HTTP)** and **443 (HTTPS)** open in AWS Security Groups and UFW.
3. Domain DNS records (A/AAAA) pointing to the server's public IP address.
4. `certbot` and `python3-certbot-nginx` (automatically installed by scripts if missing).

---

## ðŸ“ Directory Structure

```
/etc/nginx/
â”œâ”€â”€ sites-available/
â”‚   â”œâ”€â”€ default                         # Default catch-all port 80 host
â”‚   â””â”€â”€ dev.everystore.pk.conf          # Domain server blocks
â”œâ”€â”€ sites-enabled/
â”‚   â”œâ”€â”€ default -> /etc/nginx/sites-available/default
â”‚   â””â”€â”€ dev.everystore.pk.conf -> /etc/nginx/sites-available/dev.everystore.pk.conf
â”œâ”€â”€ certs/
â”‚   â””â”€â”€ dev.everystore.pk/
â”‚       â”œâ”€â”€ server.crt                  # Full certificate chain
â”‚       â””â”€â”€ server.key                  # Private key
â””â”€â”€ snippets/
    â””â”€â”€ pgadmin4.conf                   # (Optional) Reverse proxy snippet

/var/www/
â”œâ”€â”€ html/                               # Default catch-all root
â””â”€â”€ dev.everystore.pk/                  # Domain web root
    â”œâ”€â”€ index.html
    â””â”€â”€ .well-known/acme-challenge/     # ACME HTTP-01 challenge folder
```

---

## ðŸ› ï¸ Installation

Clone or copy this folder to your Ubuntu server:

```bash
cd ~
git clone <repository-url> ubuntu-nginx-scripts
cd ubuntu-nginx-scripts
chmod +x *.sh
```

---

## ðŸ“œ Scripts Overview

### 1. `add_domain.sh` - Add Domain Virtual Host

Creates web directory, configures Nginx server block, and optionally provisions Let's Encrypt SSL.

```bash
# Interactive mode
sudo ./add_domain.sh

# Direct argument mode
sudo ./add_domain.sh dev.everystore.pk
```

**Actions Performed:**
1. Validates domain syntax.
2. Creates `/var/www/<domain>/` with a modern landing page, owned by `www-data:www-data`.
3. Creates `/etc/nginx/sites-available/<domain>.conf` with HTTP-01 challenge support.
4. Symlinks configuration into `/etc/nginx/sites-enabled/`.
5. Runs `nginx -t` and reloads Nginx.
6. Prompts for SSL installation (default email: `umair.umair1735@gmail.com`).

---

### 2. `remove_domain.sh` - Remove Domain Configuration

Disables and deletes virtual host configuration, with optional cleanup of domain files and certificates.

```bash
sudo ./remove_domain.sh dev.everystore.pk
```

**Actions Performed:**
1. Removes symlink from `sites-enabled` and config from `sites-available`.
2. Tests and reloads Nginx.
3. Prompts whether to remove `/var/www/<domain>`.
4. Prompts whether to delete SSL certificates (`/etc/nginx/certs/<domain>` and Certbot lineage).

---

### 3. `clean_nginx.sh` - Reset Nginx to Clean State

Cleans all custom virtual hosts and restores default port 80 catch-all without touching `/var/www` web files.

```bash
sudo ./clean_nginx.sh
```

---

### 4. `create_ssl_domain.sh` - Issue SSL Certificate

Requests a Let's Encrypt certificate via Certbot's webroot challenge and attaches it to Nginx.

```bash
sudo ./create_ssl_domain.sh dev.everystore.pk
```

---

### 5. `renew_ssl_domain.sh` - Renew SSL Certificate

Renews an existing certificate in place, copies updated certs to `/etc/nginx/certs/`, reloads Nginx, and prints served validity dates.

```bash
sudo ./renew_ssl_domain.sh dev.everystore.pk
```

---

### 6. `configure_auto_renew.sh` - Configure Auto Renewal

Configures Certbot to renew the domain certificate 10 days before expiry in `/etc/letsencrypt/renewal/<domain>.conf`.

```bash
sudo ./configure_auto_renew.sh dev.everystore.pk
```

---

### 7. `install_postgress.sh` - Install PostgreSQL & pgAdmin4

Installs PostgreSQL 16 and pgAdmin4, sets up a dedicated systemd daemon for pgAdmin, and proxies it through Nginx at `/pgadmin4/`.

```bash
sudo ./install_postgress.sh
```

---

### 8. `uninstall_postgress.sh` - Remove PostgreSQL & pgAdmin4

Completely purges PostgreSQL, databases, and pgAdmin4, cleaning up Nginx configuration.

```bash
sudo ./uninstall_postgress.sh
```

---

### 9. `setup_load_balancer.sh` - Application Load Balancer with Real-IP

Configures Nginx as an Application Load Balancer across multiple backend worker servers with:
- **Weighted distribution** (e.g. 50/50 round-robin).
- **Cloudflare Real-IP unmasking** (passes genuine visitor IP in `X-Real-IP`, `X-Forwarded-For`, `CF-Connecting-IP` for fraud safety).
- **Automated seamless failover** on 500/502/503/504 errors or connection timeouts (`max_fails=3 fail_timeout=10s`).
- **Connection pooling** (`keepalive 32`) for high performance.
- **SSL Termination** with modern TLS ciphers, HTTP/2, and ACME HTTP-01 renewal support.

```bash
# Example: Balance dev.everystore.pk across Server A and Server B (50/50 ratio)
sudo ./setup_load_balancer.sh dev.everystore.pk 13.251.189.247:80:1 18.138.186.255:80:1

# Interactive mode
sudo ./setup_load_balancer.sh
```

---

## ðŸš€ Usage Examples

### Example: Setting up `dev.everystore.pk`

1. Run the script:
   ```bash
   sudo ./add_domain.sh dev.everystore.pk
   ```
2. When prompted:
   ```text
   Do you want to install Let's Encrypt SSL certificate now? (y/N): y
   Enter email for SSL renewal notifications [umair.umair1735@gmail.com]: <Press Enter>
   ```
3. The domain will be live with full HTTPS redirect:
   - Web Root: `/var/www/dev.everystore.pk`
   - Access: `https://dev.everystore.pk`

---

## ðŸ”§ Troubleshooting

### Check Nginx Configuration Syntax
```bash
sudo nginx -t
```

### View Live Nginx Logs
```bash
sudo tail -f /var/log/nginx/dev.everystore.pk_access.log
sudo tail -f /var/log/nginx/dev.everystore.pk_error.log
```

### Inspect Certificate Status
```bash
sudo certbot certificates
```