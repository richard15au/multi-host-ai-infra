# Multi-Host AI & Automation Infrastructure (OVH + Oracle)

Deployment-ready Docker Compose infrastructure across an **OVH VPS-3** (`amd64`, 12 GB RAM) and an **Oracle Cloud Always Free VM** (`arm64`, 12 GB RAM), interconnected over host-level **Tailscale**. Only Caddy exposes public ports (`80`/`443`) on OVH; every internal/admin service binds strictly to its host Tailscale IP.

---

## Architecture & Port Matrix

```mermaid
flowchart LR
    Internet["Public Internet"] -->|"HTTPS 80/443"| Caddy["Caddy Reverse Proxy (OVH)"]
    subgraph OVH["OVH VPS-3 (amd64, 12 GB RAM)"]
        Caddy -->|"ai_net"| n8n["n8n (:5678)"]
        Caddy -->|"ai_net"| Vault["Vaultwarden (:80)"]
        ArcaneMgr["Arcane Manager (:3552)"]
        OmniRoute["OmniRoute (:3000)"]
        Hermes["Hermes Gateway/UI (:8642 / :9119)"]
        BeszelHub["Beszel Hub (:8090)"]
        Kuma["Uptime Kuma (:3001)"]
        Hermes -->|"http://omniroute:3000/v1"| OmniRoute
    end
    subgraph Oracle["Oracle Always Free VM (arm64, 12 GB RAM)"]
        ArcaneAg["Arcane Agent"]
        BeszelAg["Beszel Agent (:45876)"]
        Firecrawl["Firecrawl API (:3002) + nuq-postgres + Redis + Playwright"]
        Crawl4AI["Crawl4AI (:11235)"]
    end
    OVH <-->|"Tailscale WireGuard Mesh (Private)"| Oracle
    OVH -->|"03:00 AEST/AEDT rclone crypt"| Backups["Cloudflare R2 & Google Drive"]
```

### OVH VPS-3 (`<OVH_TAILSCALE_IP>`, `amd64`)

| Stack | Service | Image | Bind Address & Port | Memory Limit |
| :--- | :--- | :--- | :--- | :--- |
| `/opt/docker/arcane` | `arcane-manager` | `ghcr.io/getarcaneapp/manager:latest` | `<OVH_TAILSCALE_IP>:3552` | `512m` |
| `/opt/docker/main-stack` | `caddy` | `caddy:alpine` | `0.0.0.0:80`, `0.0.0.0:443` (TCP/UDP) | `256m` |
| `/opt/docker/main-stack` | `omniroute` | `diegosouzapw/omniroute:latest` | `<OVH_TAILSCALE_IP>:3000` (and `http://omniroute:3000/v1` on `ai_net`) | `1024m` |
| `/opt/docker/main-stack` | `hermes-gateway` | `nousresearch/hermes-agent:latest` | `<OVH_TAILSCALE_IP>:8642` | `2560m` |
| `/opt/docker/main-stack` | `hermes-dashboard` | `nousresearch/hermes-agent:latest` | `<OVH_TAILSCALE_IP>:9119` | `512m` |
| `/opt/docker/main-stack` | `n8n` | `n8nio/n8n:latest` | `<OVH_TAILSCALE_IP>:5678` (public via `n8n.<DOMAIN>`) | `1536m` |
| `/opt/docker/main-stack` | `vaultwarden` | `vaultwarden/server:latest` | Internal `ai_net` only (public via `vault.<DOMAIN>`) | `512m` |
| `/opt/docker/main-stack` | `beszel` | `henrygd/beszel:latest` | `<OVH_TAILSCALE_IP>:8090` | `384m` |
| `/opt/docker/main-stack` | `beszel-agent` | `henrygd/beszel-agent:latest` | `<OVH_TAILSCALE_IP>:45876` (`network_mode: host`) | `128m` |
| `/opt/docker/main-stack` | `uptime-kuma` | `louislam/uptime-kuma:2` | `<OVH_TAILSCALE_IP>:3001` | `512m` |

- **Total OVH `mem_limit` ceiling:** **7,936 MB (~7.75 GB)** out of 12 GB physical RAM (+ 4 GB swap).

### Oracle Cloud Always Free VM (`<ORACLE_TAILSCALE_IP>`, `arm64`)

| Stack | Service | Image | Bind Address & Port | Memory Limit |
| :--- | :--- | :--- | :--- | :--- |
| `/opt/docker/crawlers` | `firecrawl-redis` | `redis:7-alpine` | Internal `crawler_net` only | `512m` |
| `/opt/docker/crawlers` | `nuq-postgres` | `ghcr.io/firecrawl/nuq-postgres:latest` | Internal `crawler_net` only | `512m` |
| `/opt/docker/crawlers` | `firecrawl-playwright` | `ghcr.io/firecrawl/playwright-service:latest` | Internal `crawler_net` only (`shm_size: 1gb`) | `2560m` |
| `/opt/docker/crawlers` | `firecrawl-api` | `ghcr.io/firecrawl/firecrawl:latest` | `<ORACLE_TAILSCALE_IP>:3002` | `2048m` |
| `/opt/docker/crawlers` | `crawl4ai` | `unclecode/crawl4ai:latest` | `<ORACLE_TAILSCALE_IP>:11235` (`shm_size: 1gb`) | `3072m` |
| `/opt/docker/agents` | `arcane-agent` | `ghcr.io/getarcaneapp/agent:latest` | Outbound to `<OVH_TAILSCALE_IP>:3552` | `256m` |
| `/opt/docker/agents` | `beszel-agent` | `henrygd/beszel-agent:latest` | `<ORACLE_TAILSCALE_IP>:45876` (`network_mode: host`) | `128m` |

- **Total Oracle `mem_limit` ceiling:** **9,088 MB (~8.88 GB)** out of 12 GB physical RAM (+ 4 GB swap).

---

## Live Deployment Screenshots

### Control Plane & Multi-Host Telemetry (Over Tailscale)
| Arcane Manager (`2/2` Agents Online) | All 17 Containers Across OVH & Oracle |
| :---: | :---: |
| ![Arcane Dashboard](docs/screenshots/01-arcane-dashboard.png) | ![Arcane Containers](docs/screenshots/02-arcane-containers.png) |

| Beszel Multi-Host Overview | Beszel Container & Host Telemetry |
| :---: | :---: |
| ![Beszel Systems](docs/screenshots/03-beszel-systems.png) | ![Beszel Telemetry](docs/screenshots/04-beszel-telemetry.png) |

### AI Gateway, LLM Router, Automation & Vault
| Hermes Agent (`Running` & `api_server` Connected) | OmniRoute Unified LLM Router |
| :---: | :---: |
| ![Hermes Dashboard](docs/screenshots/05-hermes-dashboard.png) | ![OmniRoute Dashboard](docs/screenshots/06-omniroute-dashboard.png) |

| n8n Task Processor Workflow (HTTPS via Caddy) | Vaultwarden (HTTPS via Caddy, Signups Locked) |
| :---: | :---: |
| ![n8n Workflow](docs/screenshots/07-n8n-workflow.jpg) | ![Vaultwarden Login](docs/screenshots/08-vaultwarden-login.png) |

### Monitoring, Firewall Lockdown & Encrypted Backups
| Uptime Kuma (`8/8` Services Up) | OVH UFW & `rclone crypt` Backup Proof |
| :---: | :---: |
| ![Uptime Kuma](docs/screenshots/10-uptime-kuma.png) | ![OVH UFW & rclone crypt Backup Proof](docs/screenshots/09-ovh-firewall-and-backups.png) |

---

## Repository Layout

```text
.
├── .gitattributes
├── .gitignore
├── GEMINI.md
├── README.md
├── docs/
│   └── screenshots/
├── ovh/
│   ├── setup-host.sh
│   ├── backup-stack.sh
│   ├── arcane/
│   │   ├── compose.yaml
│   │   └── .env.example
│   └── main-stack/
│       ├── compose.yaml
│       ├── .env.example
│       └── caddy/
│           └── Caddyfile
└── oracle/
    ├── setup-host.sh
    ├── crawlers/
    │   ├── compose.yaml
    │   └── .env.example
    └── agents/
        ├── compose.yaml
        └── .env.example
```

---

## Deployment Order (Zero to Live)

### 1. Configure Public DNS
Create `A` (and optionally `AAAA`) DNS records pointing to your **OVH VPS public IP**:
- `n8n.<DOMAIN>` → `<OVH_PUBLIC_IP>`
- `vault.<DOMAIN>` → `<OVH_PUBLIC_IP>`

Wait for DNS propagation before starting Caddy so Let's Encrypt ACME validation succeeds immediately.

---

### 2. Bootstrap OVH VPS (`amd64`)
Copy the `ovh/` directory to the OVH server and run the bootstrap script:

```bash
chmod +x ovh/setup-host.sh ovh/backup-stack.sh
sudo bash ovh/setup-host.sh
```

Authenticate Tailscale on the host and capture `<OVH_TAILSCALE_IP>`:

```bash
sudo tailscale up
tailscale ip -4
```

Log out and log back in (or run `newgrp docker`) so your non-root user inherits `docker` group membership.

---

### 3. Deploy OVH Arcane Manager (`/opt/docker/arcane`)
Copy the Arcane compose files into `/opt/docker/arcane/`:

```bash
cp ovh/arcane/compose.yaml /opt/docker/arcane/compose.yaml
cp ovh/arcane/.env.example /opt/docker/arcane/.env
```

Generate the 32-byte encryption key and edit `/opt/docker/arcane/.env`:

```bash
docker run --rm ghcr.io/getarcaneapp/manager:latest /app/arcane generate secret
# Set OVH_TAILSCALE_IP, ARCANE_ENCRYPTION_KEY, PUID, and PGID in /opt/docker/arcane/.env
```

Start Arcane Manager:

```bash
cd /opt/docker/arcane
docker compose up -d
```

Open `http://<OVH_TAILSCALE_IP>:3552` over Tailscale and create your admin account.

---

### 4. Deploy OVH Main Stack (`/opt/docker/main-stack`)
Copy the main stack files into `/opt/docker/main-stack/`:

```bash
cp ovh/main-stack/compose.yaml /opt/docker/main-stack/compose.yaml
cp ovh/main-stack/.env.example /opt/docker/main-stack/.env
cp ovh/main-stack/caddy/Caddyfile /opt/docker/main-stack/caddy/Caddyfile
```

Populate required secrets in `/opt/docker/main-stack/.env`:
- `DOMAIN`, `ACME_EMAIL`
- `OVH_TAILSCALE_IP` (leave `ORACLE_TAILSCALE_IP` placeholder until Step 5, then update)
- `OMNIROUTE_STORAGE_ENCRYPTION_KEY` (`openssl rand -hex 32`)
- `N8N_ENCRYPTION_KEY` (`openssl rand -hex 32`)
- `VAULTWARDEN_ADMIN_TOKEN` (`openssl rand -base64 48`)

Start the stack:

```bash
cd /opt/docker/main-stack
docker compose up -d
```

Complete initial UI pairing on OVH (over Tailscale):
1. Open **OmniRoute** at `http://<OVH_TAILSCALE_IP>:3000`, configure providers, create an API key, and set `OMNIROUTE_API_KEY` in `/opt/docker/main-stack/.env`.
2. Open **Beszel Hub** at `http://<OVH_TAILSCALE_IP>:8090`, click **Add System** for OVH (`Host/IP`: `<OVH_TAILSCALE_IP>`, `Port`: `45876`), and copy `BESZEL_AGENT_KEY` and `BESZEL_AGENT_TOKEN` into `/opt/docker/main-stack/.env`.
3. Recreate containers to apply the new keys:
   ```bash
   cd /opt/docker/main-stack && docker compose up -d
   ```
4. If creating initial Vaultwarden users, temporarily set `VAULTWARDEN_SIGNUPS_ALLOWED=true`, restart `vaultwarden`, sign up at `https://vault.<DOMAIN>`, then switch `VAULTWARDEN_SIGNUPS_ALLOWED=false` and re-apply `docker compose up -d`.

---

### 5. Bootstrap Oracle Cloud Always Free VM (`arm64`)
Copy the `oracle/` directory to the Oracle VM and run the bootstrap script:

```bash
chmod +x oracle/setup-host.sh
sudo bash oracle/setup-host.sh
```

Authenticate Tailscale and capture `<ORACLE_TAILSCALE_IP>`:

```bash
sudo tailscale up
tailscale ip -4
```

Now update `ORACLE_TAILSCALE_IP` in OVH's `/opt/docker/main-stack/.env` and run `docker compose up -d` on OVH so `hermes-gateway` points to the live Oracle Tailscale IP.

---

### 6. Deploy Oracle Agents (`/opt/docker/agents`)
Generate enrollment credentials on OVH first:
- **Arcane Manager** (`http://<OVH_TAILSCALE_IP>:3552` → **Agents** → **Add Agent**): copy `ARCANE_AGENT_TOKEN`.
- **Beszel Hub** (`http://<OVH_TAILSCALE_IP>:8090` → **Add System** with `<ORACLE_TAILSCALE_IP>:45876`): copy `BESZEL_AGENT_KEY` and `BESZEL_AGENT_TOKEN`.

On Oracle:

```bash
cp oracle/agents/compose.yaml /opt/docker/agents/compose.yaml
cp oracle/agents/.env.example /opt/docker/agents/.env
# Edit /opt/docker/agents/.env with ORACLE_TAILSCALE_IP, OVH_TAILSCALE_IP, ARCANE_AGENT_TOKEN, BESZEL_AGENT_KEY, BESZEL_AGENT_TOKEN
cd /opt/docker/agents
docker compose up -d
```

---

### 7. Deploy Oracle Crawlers (`/opt/docker/crawlers`)
On Oracle:

```bash
cp oracle/crawlers/compose.yaml /opt/docker/crawlers/compose.yaml
cp oracle/crawlers/.env.example /opt/docker/crawlers/.env
# Set ORACLE_TAILSCALE_IP, OVH_TAILSCALE_IP, FIRECRAWL_BULL_AUTH_KEY (openssl rand -hex 24),
# and optionally OMNIROUTE_API_KEY and CRAWL4AI_API_TOKEN
cd /opt/docker/crawlers
docker compose up -d
```

---

### 8. Configure Encrypted Nightly Backups (`rclone crypt` + `cron`)
On OVH, install the backup script:

```bash
sudo install -m 750 ovh/backup-stack.sh /usr/local/bin/backup-stack.sh
```

Configure `rclone` as `root` (`sudo rclone config`) with:
1. Base remotes `r2` (Cloudflare R2 S3-compatible; add `no_check_bucket = true` under `[r2]` when using an object-scoped bucket token) and `gdrive` (Google Drive).
2. Encrypted `crypt` wrapper remotes named exactly **`r2-crypt`** (pointing to `r2:<bucket>` or `r2:<bucket>/ovh-backups`) and **`gdrive-crypt`** (pointing to `gdrive:myserver-backups`).

Create `/etc/backup-stack.env` with your n8n watchdog webhook URL (configured with a Webhook trigger node in n8n):

```bash
sudo tee /etc/backup-stack.env >/dev/null <<'EOF'
BACKUP_WATCHDOG_URL="https://n8n.<DOMAIN>/webhook/backup-watchdog"
EOF
sudo chmod 600 /etc/backup-stack.env
```

Schedule the nightly `03:00` (`Australia/Sydney`) cron job:

```bash
sudo tee /etc/cron.d/backup-stack >/dev/null <<'EOF'
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/sbin:/bin:/usr/sbin:/usr/bin
CRON_TZ=Australia/Sydney
0 3 * * * root /usr/local/bin/backup-stack.sh >> /var/log/backup-stack.log 2>&1
EOF
sudo chmod 644 /etc/cron.d/backup-stack
```

Run an immediate manual backup test:

```bash
sudo /usr/local/bin/backup-stack.sh
sudo rclone ls r2-crypt:ovh-backups
sudo rclone ls gdrive-crypt:ovh-backups
```

---

## Post-Deploy Verification Commands

### 1. Verify Containers & Health
On **OVH**:
```bash
cd /opt/docker/arcane && docker compose ps
cd /opt/docker/main-stack && docker compose ps
docker stats --no-stream
```

On **Oracle**:
```bash
cd /opt/docker/agents && docker compose ps
cd /opt/docker/crawlers && docker compose ps
docker stats --no-stream
```

### 2. Audit Socket Bindings (No Accidental `0.0.0.0` Admin Ports)
On **OVH** (only ports `80` and `443` from Caddy—and temporary `22` if not yet locked down—should bind `0.0.0.0` / `::`):
```bash
sudo ss -tulpn | grep -E ':(80|443|3000|3001|3552|5678|8090|8642|9119|45876)\b'
```

On **Oracle** (every crawler/agent port must show `<ORACLE_TAILSCALE_IP>`):
```bash
sudo ss -tulpn | grep -E ':(3002|11235|45876)\b'
```

### 3. Verify Public HTTPS & Cross-Host Tailscale Connectivity
From **OVH** or any Tailscale-connected workstation:
```bash
# Public HTTPS endpoints via Caddy
curl -I https://n8n.<DOMAIN>
curl -I https://vault.<DOMAIN>

# OVH internal services over Tailscale
curl -sSf http://<OVH_TAILSCALE_IP>:3000/v1/models >/dev/null && echo "OmniRoute OK"
curl -sSf http://<OVH_TAILSCALE_IP>:8642/health && echo ""

# Oracle crawlers reachable from OVH over Tailscale
curl -sSf http://<ORACLE_TAILSCALE_IP>:11235/health && echo ""
curl -sSf -X POST http://<ORACLE_TAILSCALE_IP>:3002/v2/scrape \
  -H "Content-Type: application/json" \
  -d '{"url":"https://example.com","formats":["markdown"]}' | head -c 300
```

### 4. Lock Down Public SSH (Recommended After Tailscale SSH Verification)
Once you have confirmed SSH access works reliably over `<OVH_TAILSCALE_IP>` and `<ORACLE_TAILSCALE_IP>`, close public port `22` on both hosts:
```bash
sudo ufw delete allow 22/tcp
sudo ufw status verbose
```
