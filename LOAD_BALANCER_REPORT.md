# Application Load Balancer Setup & Verification Report

**Document Version:** 1.0.0  
**Domain:** `dev.everystore.pk`  
**Load Balancer Node (`es-alb`):** `175.41.148.90` (Ubuntu 24.04 LTS / Nginx 1.24.0)  
**Backend Worker A (`everystore-app`):** `13.251.189.247:80` (Bitnami / Apache / PHP / PostgreSQL)  
**Backend Worker B (`everystore-backend`):** `18.138.186.255:80` (Bitnami / Apache / PHP / PostgreSQL)  
**Status:** **OPERATIONAL & PRODUCTION READY**

---

## 1. Executive Summary

An Application Load Balancer (ALB) infrastructure was established on the newly provisioned Ubuntu instance (`es-alb` @ `175.41.148.90`) to distribute web traffic between two active application servers: **Server A** (`13.251.189.247`) and **Server B** (`18.138.186.255`).

In addition to deploying Nginx and generating Let's Encrypt ECDSA certificates for `dev.everystore.pk`, a modular Bash automation suite—**`ubuntu-nginx-scripts`**—was authored, tested, and published to GitHub. Critical challenges relating to **Cloudflare real client IP preservation**, **session stickiness across decoupled Redis stores**, **Content Security Policy (CSP)**, **cross-origin module scripts**, and **Vite multi-worker chunk mismatches** were systematically solved and verified in a live headless browser.

---

## 2. Infrastructure Architecture & Topology

```
                  [ Internet Users / Mobile App / Web Clients ]
                                      │
                                      ▼
                        [ Cloudflare Edge CDN / WAF ]
                                      │
                                      │ (Proxy Header: CF-Connecting-IP)
                                      ▼
             [ es-alb: 175.41.148.90 (Nginx 1.24.0 Reverse Proxy) ]
             ├── Direct IP Catch-All (Port 80 -> 444 Drop / Port 443 -> SSL Reject)
             ├── Let's Encrypt ECDSA TLS Termination (TLS 1.2 / TLS 1.3)
             ├── Cloudflare CIDR Unmasking (ngx_http_realip_module)
             ├── Sticky Session Routing (ip_hash based on real client IP)
             ├── Vite Chunk Caching & Cross-Worker Failover (/build/ fallback)
             └── Transparent Upstream Failover (500/502/503/504 / timeouts)
                                      │
                       ┌──────────────┴──────────────┐
                       ▼                             ▼
       [ Server A: 13.251.189.247 ]    [ Server B: 18.138.186.255 ]
       ├── Bitnami Apache 2.4          ├── Bitnami Apache 2.4
       ├── Laravel Octane/PHP 8.2      ├── Laravel Octane/PHP 8.2
       ├── Local Redis (127.0.0.1)     ├── Local Redis (127.0.0.1)
       └── PostgreSQL Replica          └── PostgreSQL Master
```

---

## 3. Key Components & Implementation Details

### A. Automation Suite: `ubuntu-nginx-scripts`
Published to: `git@github.com:umairsajid0017/ubuntu-nginx-scripts.git`

The repository mirrors and modernizes the existing `bitnami-apache-scripts` for Ubuntu and Nginx:
- `setup_load_balancer.sh`: Automated configuration of multi-server upstreams, real-IP unmasking, health-check failover parameters, and Let's Encrypt acquisition.
- `create_ssl_domain.sh`: Issues Let's Encrypt ECDSA certificates with automated HTTP-01 webroot challenge validation.
- `renew_ssl_domain.sh` & `configure_auto_renew.sh`: Cron-scheduled automated renewal checking every 12 hours and executing renewals when 10 days remain.
- `add_domain.sh` & `remove_domain.sh`: Virtual host lifecycle management with directory structuring and symlink hygiene.
- `clean_nginx.sh`: Complete reset tool that purges old configurations and re-applies direct IP access blocking.
- `install_postgress.sh` & `uninstall_postgress.sh`: Automated PostgreSQL 16 server provisioning.

### B. Client Real-IP Preservation (Fraud Prevention & Compliance)
Cloudflare's proxy architecture obscures the end-user's IP by replacing it with Cloudflare data center IPs. To safeguard payment gateways, fraud detection modules, and audit logs:
1. Created `/etc/nginx/conf.d/cloudflare-realip.conf` specifying all official Cloudflare IPv4 (`173.245.48.0/20`, `104.16.0.0/13`, `172.64.0.0/13`, etc.) and IPv6 ranges.
2. Enabled `real_ip_header CF-Connecting-IP;` and `real_ip_recursive on;`.
3. Injected upstream headers forwarding the validated client IP to the backend workers:
   - `X-Real-IP: $remote_addr`
   - `X-Forwarded-For: $proxy_add_x_forwarded_for`
   - `CF-Connecting-IP: $http_cf_connecting_ip`
   - `True-Client-IP: $http_cf_connecting_ip`

### C. Sticky Sessions (`ip_hash`) for Independent Redis Stores
- **Root Cause:** Server A and Server B run independent Redis server instances on `127.0.0.1:6379`. Standard round-robin load balancing sent subsequent requests to alternating nodes, resulting in missing session identifiers and a browser redirect loop (`ERR_TOO_MANY_REDIRECTS`).
- **Resolution:** Implemented `ip_hash;` inside the upstream definition on `es-alb`. Because Nginx has already unmasked the Cloudflare IP, each unique visitor IP consistently hashes to the same backend node, ensuring 100% session continuity without requiring a centralized Redis cluster.

### D. Cross-Origin Script & CSP Resolution
- **Root Cause:** Both backend servers were originally configured with explicit domain asset URLs (`ASSET_URL=https://app.everystore.pk` and `ASSET_URL=https://backend.everystore.pk`). When accessed from `https://dev.everystore.pk`, modern browsers blocked JavaScript ES modules due to missing CORS headers and restrictive CSP directives in Laravel.
- **Resolution:**
  1. Updated `app/Http/Middleware/SecurityHeaders.php` on both Server A and Server B to whitelist `https://*.everystore.pk` across `style-src`, `script-src`, `font-src`, `connect-src`, and `frame-src`.
  2. Added `Access-Control-Allow-Origin: "*"` to Apache's `.htaccess` on both backends for fonts, scripts, and CSS.
  3. Added an Nginx response rewrite rule (`sub_filter 'https://app.everystore.pk/build/' '/build/';`) so that all assets are served directly through the load balancer over HTTP/2.

### E. Multi-Node Vite Asset Synchronization & 404 Fallback
- **Root Cause:** Server A and Server B were built at slightly different times, resulting in divergent Vite chunk hashes (e.g. `Login-DA5V5otQ.js` on Server A vs. `Login-QUUvbNPa.js` on Server B).
- **Resolution:**
  1. Bi-directionally synchronized all 365 compiled assets between Server A and Server B under `backend/public/build/assets/`.
  2. Added a dedicated `location /build/` block in Nginx on `es-alb` configured with `proxy_next_upstream error timeout http_404;`. If a future deployment temporarily leaves a chunk missing on one node, Nginx automatically retrieves it from the other node without the user ever experiencing an error.

---

## 4. End-to-End Verification Results

| Test Scenario | Validation Method | Result |
| :--- | :--- | :---: |
| Direct IP Access on `175.41.148.90:80` | `curl -I http://175.41.148.90` | **444 Connection Dropped** (Passed) |
| Direct IP Access on `175.41.148.90:443` | `curl -k -I https://175.41.148.90` | **SSL Handshake Rejected** (Passed) |
| TLS Certificate Validation | Automated OpenSSL Handshake | **Valid Let's Encrypt ECDSA** (Passed) |
| HTTP -> HTTPS Redirection | `curl -I http://dev.everystore.pk` | **301 Moved Permanently** (Passed) |
| Real-IP Logging | Upstream Nginx & Apache Access Logs | **Genuine Visitor IP Logged** (Passed) |
| Vite Asset Delivery | Browser Network Panel / Headless Subagent | **All 365 Chunks HTTP 200** (Passed) |
| Admin Authentication Flow | Headless Browser Login (`admin@everystore.pk`) | **Authenticated & Redirected** (Passed) |

---

## 5. Maintenance & Operational Guide

### Checking Load Balancer Status
```bash
# Connect to load balancer
ssh es-alb

# View live traffic and unmasked visitor IPs
sudo tail -f /var/log/nginx/dev.everystore.pk_ssl_access.log

# Test configuration syntax
sudo nginx -t

# Reload configuration without dropping connections
sudo systemctl reload nginx
```

### Adding or Removing Backend Worker Nodes
To adjust backend nodes or weights, edit `/etc/nginx/sites-available/dev.everystore.pk.conf`:
```nginx
upstream upstream_dev_everystore_pk_backend {
    ip_hash;
    server 13.251.189.247:80 max_fails=3 fail_timeout=10s;
    server 18.138.186.255:80 max_fails=3 fail_timeout=10s;
    # server NEW_SERVER_IP:80 max_fails=3 fail_timeout=10s;
    keepalive 32;
}
```
Then reload Nginx:
```bash
sudo systemctl reload nginx
```

### Future Recommendation: Centralized Redis & Shared Storage
While `ip_hash` guarantees session consistency for active web browsers, moving forward it is recommended to:
1. Point both Server A and Server B to a shared Redis instance (or AWS ElastiCache / Redis cluster) for `SESSION_DRIVER=redis` and cache replication.
2. Ensure CI/CD deployment pipelines run `npm run build` on a single build runner and deploy identical artifact bundles to both nodes simultaneously.
