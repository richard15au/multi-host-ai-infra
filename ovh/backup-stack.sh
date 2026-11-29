#!/usr/bin/env bash
set -euo pipefail

# Nightly OVH Stack Backup Script
# Schedule via cron at 03:00 Australia/Sydney:
#   0 3 * * * root /usr/local/bin/backup-stack.sh >> /var/log/backup-stack.log 2>&1

export TZ="Australia/Sydney"

# Optional environment overrides (e.g., BACKUP_WATCHDOG_URL, R2_REMOTE, GDRIVE_REMOTE)
if [[ -f /etc/backup-stack.env ]]; then
  set -a
  # shellcheck source=/dev/null
  source /etc/backup-stack.env
  set +a
fi

DOCKER_ROOT="${DOCKER_ROOT:-/opt/docker}"
VW_DB="${VW_DB:-${DOCKER_ROOT}/main-stack/data/vaultwarden/db.sqlite3}"
N8N_DB="${N8N_DB:-${DOCKER_ROOT}/main-stack/data/n8n/database.sqlite}"
R2_REMOTE="${R2_REMOTE:-r2-crypt:ovh-backups}"
GDRIVE_REMOTE="${GDRIVE_REMOTE:-gdrive-crypt:ovh-backups}"
RETENTION_DAYS="${RETENTION_DAYS:-14}"
WATCHDOG_WEBHOOK_URL="${BACKUP_WATCHDOG_URL:-}"
RCLONE_CONFIG="${RCLONE_CONFIG:-/root/.config/rclone/rclone.conf}"

for cmd in sqlite3 tar rclone curl; do
  if ! command -v "${cmd}" >/dev/null 2>&1; then
    echo "[ERROR] Required command '${cmd}' not found." >&2
    exit 1
  fi
done

if [[ ! -d "${DOCKER_ROOT}" ]]; then
  echo "[ERROR] Docker root directory '${DOCKER_ROOT}' does not exist." >&2
  exit 1
fi

if [[ ! -f "${RCLONE_CONFIG}" ]]; then
  echo "[ERROR] rclone config '${RCLONE_CONFIG}' not found." >&2
  exit 1
fi

TIMESTAMP="$(date '+%Y%m%d-%H%M%S')"
ARCHIVE_NAME="ovh-stack-${TIMESTAMP}.tar.gz"
STAGING_DIR="$(mktemp -d /tmp/ovh-backup.XXXXXX)"

cleanup() {
  rm -rf "${STAGING_DIR}"
}
trap cleanup EXIT

SNAPSHOT_DIR="${STAGING_DIR}/sqlite-snapshots"
mkdir -p "${SNAPSHOT_DIR}"

echo "[$(date -Is)] Starting OVH stack backup (${ARCHIVE_NAME})..."

if [[ -f "${VW_DB}" ]]; then
  echo "[$(date -Is)] Taking atomic SQLite snapshot of Vaultwarden DB..."
  sqlite3 "${VW_DB}" ".backup '${SNAPSHOT_DIR}/vaultwarden-db.sqlite3'"
else
  echo "[$(date -Is)] WARNING: Vaultwarden DB not found at ${VW_DB}; skipping snapshot." >&2
fi

if [[ -f "${N8N_DB}" ]]; then
  echo "[$(date -Is)] Taking atomic SQLite snapshot of n8n DB..."
  sqlite3 "${N8N_DB}" ".backup '${SNAPSHOT_DIR}/n8n-database.sqlite'"
else
  echo "[$(date -Is)] WARNING: n8n DB not found at ${N8N_DB}; skipping snapshot." >&2
fi

ARCHIVE_PATH="${STAGING_DIR}/${ARCHIVE_NAME}"
echo "[$(date -Is)] Creating compressed archive of ${DOCKER_ROOT}..."
tar_rc=0
tar -czf "${ARCHIVE_PATH}" \
  --warning=no-file-changed \
  --exclude='*.sock' \
  --exclude='*.sqlite3' \
  --exclude='*.sqlite3-wal' \
  --exclude='*.sqlite3-shm' \
  --exclude='*.sqlite' \
  --exclude='*.sqlite-wal' \
  --exclude='*.sqlite-shm' \
  -C / opt/docker \
  -C "${STAGING_DIR}" sqlite-snapshots || tar_rc=$?

if [[ "${tar_rc}" -eq 1 ]]; then
  echo "[$(date -Is)] WARNING: Live container files changed while archiving (tar exit 1); continuing upload." >&2
elif [[ "${tar_rc}" -ne 0 ]]; then
  echo "[ERROR] tar failed with exit code ${tar_rc}." >&2
  exit "${tar_rc}"
fi

echo "[$(date -Is)] Uploading archive to Cloudflare R2 (${R2_REMOTE})..."
rclone --config "${RCLONE_CONFIG}" copyto "${ARCHIVE_PATH}" "${R2_REMOTE}/${ARCHIVE_NAME}"

echo "[$(date -Is)] Uploading archive to Google Drive (${GDRIVE_REMOTE})..."
rclone --config "${RCLONE_CONFIG}" copyto "${ARCHIVE_PATH}" "${GDRIVE_REMOTE}/${ARCHIVE_NAME}"

echo "[$(date -Is)] Pruning backups older than ${RETENTION_DAYS} days..."
rclone --config "${RCLONE_CONFIG}" delete --min-age "${RETENTION_DAYS}d" "${R2_REMOTE}"
rclone --config "${RCLONE_CONFIG}" delete --min-age "${RETENTION_DAYS}d" "${GDRIVE_REMOTE}"

if [[ -n "${WATCHDOG_WEBHOOK_URL}" ]]; then
  echo "[$(date -Is)] Pinging n8n backup watchdog webhook..."
  curl -fsS --max-time 15 -X POST \
    -H "Content-Type: application/json" \
    -d "{\"status\":\"ok\",\"archive\":\"${ARCHIVE_NAME}\",\"timestamp\":\"${TIMESTAMP}\"}" \
    "${WATCHDOG_WEBHOOK_URL}" >/dev/null
else
  echo "[$(date -Is)] WARNING: BACKUP_WATCHDOG_URL is unset; skipping watchdog ping." >&2
fi

echo "[$(date -Is)] Backup completed successfully: ${ARCHIVE_NAME}"
