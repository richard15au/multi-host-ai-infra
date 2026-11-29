# Infrastructure Architecture & Rules

## Servers & Private Network
- **OVH VPS-3:** 6 vCPU, 12 GB RAM, 100 GB NVMe (Ubuntu 24.04, `amd64`).
- **Oracle Cloud Always Free VM:** 2 OCPU, 12 GB RAM, 100 GB Boot Volume (Ubuntu 24.04, `arm64`).
- **Networking:** Tailscale is installed **directly on the host OS** of both machines (`<OVH_TAILSCALE_IP>` and `<ORACLE_TAILSCALE_IP>`). All internal/admin container ports must bind strictly to the host Tailscale IP, never `0.0.0.0`. Only Caddy binds public ports `80` and `443` on OVH.
- **Project Directory Standard:** All Docker Compose stacks live under `/opt/docker/<project-name>/compose.yaml` on both hosts so Arcane Manager paths align identically (`/opt/docker:/opt/docker`).
- **Timezone:** `Australia/Sydney`.

## OVH VPS Stack (`/opt/docker/`)
- **Caddy** (`caddy:alpine`): Reverse proxy with automatic HTTPS (`80`/`443`) for public domains (`n8n.<DOMAIN>`, `vault.<DOMAIN>`).
- **Arcane Manager** (`ghcr.io/getarcaneapp/manager:latest`, port `3552`): Docker Compose UI and multi-host manager (`/opt/docker:/opt/docker`).
- **OmniRoute** (`diegosouzapw/omniroute:latest`, port `3000`): Unified OpenAI-compatible LLM API router on internal bridge `ai_net` (`http://omniroute:3000/v1`).
- **Hermes Agent** (`nousresearch/hermes-agent:latest`, ports `8642`, `9119`): Sandboxed autonomous AI agent gateway & dashboard.
- **n8n** (`n8nio/n8n:latest`, port `5678`): Workflow automation using SQLite (`DB_SQLITE_VACUUM_ON_STARTUP=true`, `EXECUTIONS_DATA_PRUNE=true`, `EXECUTIONS_DATA_MAX_AGE=168`).
- **Vaultwarden** (`vaultwarden/server:latest`): Self-hosted Bitwarden server (`WEBSOCKET_ENABLED=true`, `SIGNUPS_ALLOWED` controlled via `.env`).
- **Beszel Hub + Agent** (`henrygd/beszel` + `henrygd/beszel-agent`, hub port `8090`, agent `LISTEN=<OVH_TAILSCALE_IP>:45876`): Host & container telemetry dashboard.
- **Uptime Kuma** (`louislam/uptime-kuma:2`, port `3001`): Service, TCP port, SSL, and backup-heartbeat monitor.

## Oracle VM Stack (`/opt/docker/`)
- **Firecrawl** (self-hosted stack, port `3002`, `NUM_WORKERS_PER_QUEUE=2`): Full-site crawls, `/map`, PDF/DOCX extraction.
- **Crawl4AI** (`unclecode/crawl4ai:latest`, port `11235`, `shm_size: "1gb"`, `PLAYWRIGHT_MAX_CONCURRENCY=2`): Markdown & CSS/XPath extraction.
- **Arcane Agent** (`ghcr.io/getarcaneapp/agent:latest`): Paired to OVH Arcane Manager over Tailscale.
- **Beszel Agent** (`henrygd/beszel-agent`, `LISTEN=<ORACLE_TAILSCALE_IP>:45876`): Reports Oracle host/container metrics to OVH Beszel Hub over Tailscale.

## Backups & Resource Constraints
- Nightly host script `/usr/local/bin/backup-stack.sh` runs at `03:00` (`Australia/Sydney`) via `cron`, takes atomic `sqlite3 .backup` snapshots for Vaultwarden and n8n, archives `/opt/docker`, uploads client-side encrypted (`rclone crypt`) archives to **Cloudflare R2** (`r2-crypt:`) and **Google Drive** (`gdrive-crypt:`) with 14-day retention, and pings an n8n watchdog webhook.
- Total OVH container `mem_limit` ceilings must stay safely under 12 GB with a 4 GB host swap file and Docker JSON log rotation (`max-size: 10m`, `max-file: 3`).
