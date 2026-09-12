# Application Load Balancer Setup & Verification Report

**Document Version:** 2.0.0  
**Domain:** `backend.everystore.pk`  
**Load Balancer Node (`es-alb`):** `175.41.148.90` (Ubuntu 24.04 LTS / Nginx 1.24.0)  
**Backend Worker A (`everystore-app`):** `13.251.189.247:80` (Bitnami / Apache / PHP / PostgreSQL)  
**Backend Worker B (`everystore-backend`):** `18.138.186.255:80` (Bitnami / Apache / PHP / PostgreSQL)  
**Status:** **OPERATIONAL & PRODUCTION READY**

---

## 1. Executive Summary

The production Application Load Balancer (ALB) infrastructure is active on **`es-alb`** (`175.41.148.90`) serving **`https://backend.everystore.pk`**. Traffic is distributed across two backend worker nodes: **Server A** (`13.251.189.247:80`) and **Server B** (`18.138.186.255:80`).

- **Domain Transition**: The staging subdomain `dev.everystore.pk` has been decommissioned and removed from `es-alb`.
- **Primary Domain**: `backend.everystore.pk` was pointed in Cloudflare DNS to `es-alb`, equipped with a freshly issued Let's Encrypt ECDSA certificate (with 10-day auto-renewal), and configured with sticky session routing (`ip_hash;`), Cloudflare client Real-IP preservation, and transparent failover.
- **Worker B Subdomain**: The standalone backend instance on Worker B was transitioned to `https://app-two.everystore.pk`, freeing up `backend.everystore.pk` for full load-balancing duty.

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
             ├── Let's Encrypt ECDSA TLS Termination (backend.everystore.pk)
             ├── Cloudflare CIDR Unmasking (ngx_http_realip_module)
             ├── Sticky Session Routing (ip_hash based on real client IP)
             ├── Vite Chunk Caching & Cross-Worker Failover (/build/ fallback)
             └── Transparent Upstream Failover (500/502/503/504 / timeouts)
                                      │
                       ┌──────────────┴──────────────┐
                       ▼                             ▼
       [ Server A: 13.251.189.247 ]    [ Server B: 18.138.186.255 ]
       ├── Bitnami Apache 2.4          ├── Bitnami Apache 2.4
       ├── Laravel / PHP 8.2           ├── Laravel / PHP 8.2 (app-two)
       ├── Local Redis (127.0.0.1)     ├── Local Redis (127.0.0.1)
       └── PostgreSQL Replica          └── PostgreSQL Master
```

---

## 3. Configuration Highlights on `es-alb`

### A. Upstream Pool (`backend.everystore.pk.conf`)
```nginx
upstream upstream_backend_everystore_pk_backend {
    ip_hash;
    server 13.251.189.247:80 max_fails=3 fail_timeout=10s;
    server 18.138.186.255:80 max_fails=3 fail_timeout=10s;
    keepalive 32;
}
```

### B. Client Real-IP Unmasking (Fraud Safety)
```nginx
# Cloudflare CIDR restoration in /etc/nginx/conf.d/cloudflare-realip.conf
real_ip_header CF-Connecting-IP;
real_ip_recursive on;

# Forwarded to backend workers in location /
proxy_set_header Host $host;
proxy_set_header X-Real-IP $remote_addr;
proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
proxy_set_header X-Forwarded-Proto $scheme;
proxy_set_header CF-Connecting-IP $http_cf_connecting_ip;
proxy_set_header True-Client-IP $http_cf_connecting_ip;
```

### C. Build Assets Same-Origin Rewriting & 404 Fallback
```nginx
# Same-origin asset rewrite to prevent cross-origin CORS issues
sub_filter 'https://app.everystore.pk/build/' '/build/';
sub_filter 'https://app-two.everystore.pk/build/' '/build/';
sub_filter 'https://backend.everystore.pk/build/' '/build/';
sub_filter_types text/xml text/css application/javascript application/json;
sub_filter_once off;
proxy_set_header Accept-Encoding "";

# Dedicated /build/ location with multi-node 404 fallback
location /build/ {
    proxy_pass http://upstream_backend_everystore_pk_backend;
    proxy_next_upstream error timeout http_404;
    proxy_next_upstream_tries 2;
    expires 7d;
    add_header Cache-Control "public, max-age=604800, immutable";
    add_header Access-Control-Allow-Origin "*";
}
```

---

## 4. Live Browser Verification Results

| Target Endpoint | Validation Method | Result |
| :--- | :--- | :---: |
| `https://backend.everystore.pk/` | HTTP Redirect Check | **302 -> /login** (Passed) |
| `https://backend.everystore.pk/login` | Headless Chrome Browser Subagent | **Rendered 100% OK, 0 Errors** (Passed) |
| SSL Handshake (`backend.everystore.pk`) | OpenSSL / Browser | **Valid Let's Encrypt ECDSA** (Passed) |
| `https://dev.everystore.pk` | HTTP Request Check | **Decommissioned / Removed** (Passed) |
| `https://app-two.everystore.pk/login` | Browser Subagent | **Active & Independent on Server B** (Passed) |
