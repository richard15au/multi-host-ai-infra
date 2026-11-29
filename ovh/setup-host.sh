#!/usr/bin/env bash
set -euo pipefail

# OVH VPS-3 (Ubuntu 24.04 amd64) Host Bootstrap Script
# Configures timezone, 4 GB swap, Docker Engine + JSON log rotation,
# native Tailscale, UFW firewall, fail2ban, and /opt/docker structure.

if [[ "${EUID}" -ne 0 ]]; then
  echo "ERROR: Please run this script as root (e.g. sudo bash setup-host.sh)." >&2
  exit 1
fi

TARGET_USER="${SUDO_USER:-root}"
TARGET_GROUP="$(id -gn "${TARGET_USER}")"
DOCKER_ROOT="/opt/docker"

echo "==> [1/8] Setting timezone to Australia/Sydney..."
timedatectl set-timezone Australia/Sydney

echo "==> [2/8] Updating apt packages and installing base utilities..."
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends \
  ca-certificates \
  cron \
  curl \
  fail2ban \
  gnupg \
  jq \
  lsb-release \
  rclone \
  sqlite3 \
  ufw \
  unattended-upgrades

echo "==> [3/8] Configuring 4 GB swapfile..."
if ! swapon --show | grep -q '/swapfile'; then
  if [[ ! -f /swapfile ]]; then
    fallocate -l 4G /swapfile || dd if=/dev/zero of=/swapfile bs=1M count=4096 status=progress
    chmod 600 /swapfile
    mkswap /swapfile
  fi
  swapon /swapfile
fi

if ! grep -qE '^/swapfile\s' /etc/fstab; then
  echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi

cat <<'EOF' > /etc/sysctl.d/99-swap.conf
vm.swappiness=10
EOF
sysctl -p /etc/sysctl.d/99-swap.conf >/dev/null

echo "==> [4/8] Installing Docker Engine and Docker Compose plugin..."
if ! command -v docker >/dev/null 2>&1; then
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc

  # shellcheck source=/dev/null
  source /etc/os-release
  echo \
    "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu ${VERSION_CODENAME} stable" \
    > /etc/apt/sources.list.d/docker.list

  apt-get update
  apt-get install -y --no-install-recommends \
    docker-ce \
    docker-ce-cli \
    containerd.io \
    docker-buildx-plugin \
    docker-compose-plugin
fi

echo "==> [5/8] Configuring Docker JSON log rotation (10m x 3 files)..."
mkdir -p /etc/docker
cat <<'EOF' > /etc/docker/daemon.json
{
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "10m",
    "max-file": "3"
  }
}
EOF
systemctl enable docker
systemctl restart docker

if [[ "${TARGET_USER}" != "root" ]] && id -u "${TARGET_USER}" >/dev/null 2>&1; then
  usermod -aG docker "${TARGET_USER}"
fi

echo "==> [6/8] Installing Tailscale natively on host OS..."
if ! command -v tailscale >/dev/null 2>&1; then
  curl -fsSL https://tailscale.com/install.sh | sh
fi
systemctl enable --now tailscaled

echo "==> [7/8] Creating ${DOCKER_ROOT} directory layout..."
mkdir -p \
  "${DOCKER_ROOT}/arcane/data" \
  "${DOCKER_ROOT}/main-stack/caddy" \
  "${DOCKER_ROOT}/main-stack/data/caddy/data" \
  "${DOCKER_ROOT}/main-stack/data/caddy/config" \
  "${DOCKER_ROOT}/main-stack/data/omniroute" \
  "${DOCKER_ROOT}/main-stack/data/hermes" \
  "${DOCKER_ROOT}/main-stack/data/n8n" \
  "${DOCKER_ROOT}/main-stack/data/vaultwarden" \
  "${DOCKER_ROOT}/main-stack/data/beszel" \
  "${DOCKER_ROOT}/main-stack/data/beszel-agent" \
  "${DOCKER_ROOT}/main-stack/data/uptime-kuma"

chown -R "${TARGET_USER}:${TARGET_GROUP}" "${DOCKER_ROOT}"
chmod 750 "${DOCKER_ROOT}"

echo "==> [8/8] Configuring fail2ban and UFW firewall..."
cat <<'EOF' > /etc/fail2ban/jail.d/sshd.local
[sshd]
enabled = true
backend = systemd
maxretry = 5
bantime = 1h
EOF
systemctl enable --now fail2ban
systemctl restart fail2ban

ufw default deny incoming
ufw default allow outgoing
ufw allow in on tailscale0 comment 'Allow all private Tailscale traffic'
ufw allow 80/tcp comment 'Caddy HTTP'
ufw allow 443/tcp comment 'Caddy HTTPS'
ufw allow 443/udp comment 'Caddy HTTP/3 QUIC'
# Keep public SSH open during initial provisioning; delete once Tailscale SSH/access is verified:
#   sudo ufw delete allow 22/tcp
ufw allow 22/tcp comment 'Initial SSH - remove after verifying Tailscale access'
ufw --force enable

echo ""
echo "=================================================================="
echo "OVH host bootstrap complete!"
echo "Next steps:"
echo "  1. Authenticate Tailscale: sudo tailscale up"
echo "  2. Record Tailscale IP:    tailscale ip -4"
echo "  3. Copy backup script:     sudo install -m 750 backup-stack.sh /usr/local/bin/backup-stack.sh"
echo "  4. Configure nightly cron: 0 3 * * * root /usr/local/bin/backup-stack.sh >> /var/log/backup-stack.log 2>&1"
echo "  5. Once Tailscale SSH is verified, close public port 22: sudo ufw delete allow 22/tcp"
echo "=================================================================="
