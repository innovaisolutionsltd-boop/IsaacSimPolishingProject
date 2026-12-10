#!/usr/bin/env bash
#
# Isaac Sim 6.2.0 + Web Viewer setup for a fresh CloudPe Ubuntu 24.04 x86_64 GPU VM.
#
# Usage:
#   chmod +x setup-isaac-sim-6.2.0.sh
#   ./setup-isaac-sim-6.2.0.sh
#
# Prerequisites:
#   - Ubuntu 24.04 LTS, x86_64
#   - NVIDIA GPU driver already installed and working (`nvidia-smi`)
#   - A GPU VM with enough disk space (150 GB recommended)
#   - Cloud firewall rules configured separately (see final message)
#
# This installs Docker + NVIDIA Container Toolkit, clones NVIDIA's IsaacSim
# deployment repository, pulls the prebuilt Isaac Sim 6.2.0 NGC image,
# builds the Web Viewer image, and starts both services.
#
# It does NOT install the host NVIDIA driver or change CloudPe firewall rules.

set -Eeuo pipefail

ISAAC_SIM_VERSION="6.2.0"
ISAAC_SIM_IMAGE="nvcr.io/nvidia/isaac-sim:${ISAAC_SIM_VERSION}"
REPO_URL="https://github.com/isaac-sim/IsaacSim.git"
REPO_DIR="${HOME}/IsaacSim"
PROJECT_NAME="isim"
COMPOSE_FILE="tools/docker/docker-compose.yml"
HEALTH_TIMEOUT_SECONDS=900

log() {
  printf '\n[%s] %s\n' "$(date '+%H:%M:%S')" "$*"
}

die() {
  printf '\nERROR: %s\n' "$*" >&2
  exit 1
}

on_error() {
  local exit_code=$?
  printf '\nERROR: Setup failed at line %s (exit code %s).\n' "${BASH_LINENO[0]:-unknown}" "$exit_code" >&2
  printf 'You can inspect Docker with: sudo docker ps -a\n' >&2
  if [[ -d "${REPO_DIR}" ]]; then
    printf 'Repository directory: %s\n' "${REPO_DIR}" >&2
  fi
  exit "$exit_code"
}
trap on_error ERR

if [[ "${EUID}" -eq 0 ]]; then
  SUDO=""
else
  command -v sudo >/dev/null 2>&1 || die "sudo is required. Run as root or install sudo."
  SUDO="sudo"
fi

[[ -r /etc/os-release ]] || die "Cannot identify the operating system."
# shellcheck disable=SC1091
source /etc/os-release

[[ "${ID:-}" == "ubuntu" ]] || die "This script supports Ubuntu only. Detected: ${ID:-unknown}"
[[ "${VERSION_ID:-}" == "24.04" ]] || die "This script expects Ubuntu 24.04 LTS. Detected: ${VERSION_ID:-unknown}"
[[ "$(uname -m)" == "x86_64" ]] || die "This deployment expects x86_64. Detected: $(uname -m)"

if ! command -v nvidia-smi >/dev/null 2>&1; then
  die "nvidia-smi is missing. Install the CloudPe/NVIDIA host GPU driver first, reboot if required, and verify nvidia-smi before running this script."
fi

log "Checking host GPU driver"
nvidia-smi || die "The host NVIDIA driver is not working. Fix this before installing Docker."

log "Installing prerequisites"
${SUDO} apt-get update
${SUDO} apt-get install -y ca-certificates curl gnupg git

log "Installing Docker Engine from Docker's official APT repository"
${SUDO} install -m 0755 -d /etc/apt/keyrings
${SUDO} curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
  -o /etc/apt/keyrings/docker.asc
${SUDO} chmod a+r /etc/apt/keyrings/docker.asc

ARCH="$(dpkg --print-architecture)"
CODENAME="${UBUNTU_CODENAME:-${VERSION_CODENAME}}"
printf 'deb [arch=%s signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu %s stable\n' \
  "${ARCH}" "${CODENAME}" | \
  ${SUDO} tee /etc/apt/sources.list.d/docker.list >/dev/null

${SUDO} apt-get update
${SUDO} apt-get install -y \
  docker-ce \
  docker-ce-cli \
  containerd.io \
  docker-buildx-plugin \
  docker-compose-plugin

${SUDO} systemctl enable --now docker

log "Installing NVIDIA Container Toolkit"
${SUDO} install -m 0755 -d /usr/share/keyrings
curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey | \
  ${SUDO} gpg --dearmor --yes \
    -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg

curl -fsSL \
  https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list | \
  sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' | \
  ${SUDO} tee /etc/apt/sources.list.d/nvidia-container-toolkit.list >/dev/null

${SUDO} apt-get update
${SUDO} apt-get install -y nvidia-container-toolkit

${SUDO} nvidia-ctk runtime configure --runtime=docker
${SUDO} systemctl restart docker

log "Checking Docker and NVIDIA GPU access from a container"
${SUDO} docker --version
${SUDO} docker compose version
${SUDO} docker run --rm --gpus all ubuntu nvidia-smi

log "Cloning Isaac Sim deployment repository"
if [[ -d "${REPO_DIR}/.git" ]]; then
  log "Repository already exists at ${REPO_DIR}; keeping the existing checkout."
elif [[ -e "${REPO_DIR}" ]]; then
  die "${REPO_DIR} exists but is not a Git repository. Move it aside or choose another directory."
else
  git clone "${REPO_URL}" "${REPO_DIR}"
fi

cd "${REPO_DIR}"
[[ -f "${COMPOSE_FILE}" ]] || die "Compose file not found: ${REPO_DIR}/${COMPOSE_FILE}"

log "Creating persistent Isaac Sim cache and data directories"
ISAAC_DATA_DIR="${HOME}/docker/isaac-sim"
HUB_CACHE_DIR="${HOME}/.cache/ov/hub"
${SUDO} mkdir -p \
  "${ISAAC_DATA_DIR}/cache/main" \
  "${ISAAC_DATA_DIR}/cache/computecache" \
  "${ISAAC_DATA_DIR}/config" \
  "${ISAAC_DATA_DIR}/data" \
  "${ISAAC_DATA_DIR}/logs" \
  "${ISAAC_DATA_DIR}/pkg" \
  "${HUB_CACHE_DIR}"
${SUDO} chown -R 1234:1234 "${ISAAC_DATA_DIR}" "${HUB_CACHE_DIR}"

log "Detecting this VM's public IPv4 address"
PUBLIC_IP="$(curl -4 -fsS --max-time 15 https://ifconfig.me || true)"
if [[ -z "${PUBLIC_IP}" ]]; then
  read -r -p "Could not detect public IP. Enter this VM's public IPv4 address: " PUBLIC_IP
fi
[[ -n "${PUBLIC_IP}" ]] || die "A public IP address is required for the WebRTC configuration."

export ISAACSIM_HOST="${PUBLIC_IP}"
export ISAAC_SIM_IMAGE

log "Deployment settings"
printf '  Isaac Sim image: %s\n' "${ISAAC_SIM_IMAGE}"
printf '  ISAACSIM_HOST:   %s\n' "${ISAACSIM_HOST}"
printf '  Compose file:    %s\n' "${REPO_DIR}/${COMPOSE_FILE}"

log "Restarting Docker before launching Isaac Sim"
${SUDO} systemctl restart docker

log "Waiting for Docker to become ready"
for attempt in {1..30}; do
  if ${SUDO} docker info >/dev/null 2>&1; then
    break
  fi
  if [[ "${attempt}" -eq 30 ]]; then
    die "Docker did not become ready after restarting. Check: sudo systemctl status docker"
  fi
  sleep 2
done

log "Starting Isaac Sim 6.2.0 from the prebuilt NGC image"
${SUDO} env ISAACSIM_HOST="${ISAACSIM_HOST}" ISAAC_SIM_IMAGE="${ISAAC_SIM_IMAGE}" \
  docker compose -p "${PROJECT_NAME}" -f "${COMPOSE_FILE}" up -d isaac-sim

log "Waiting for Isaac Sim health check (up to ${HEALTH_TIMEOUT_SECONDS} seconds)"
elapsed=0
while (( elapsed < HEALTH_TIMEOUT_SECONDS )); do
  health="$(${SUDO} docker inspect \
    --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' \
    "${PROJECT_NAME}-isaac-sim-1" 2>/dev/null || true)"

  case "${health}" in
    healthy)
      log "Isaac Sim container is healthy."
      break
      ;;
    unhealthy)
      ${SUDO} docker logs --tail=120 "${PROJECT_NAME}-isaac-sim-1" || true
      die "Isaac Sim became unhealthy. Review the logs above before retrying."
      ;;
    exited|dead)
      ${SUDO} docker logs --tail=120 "${PROJECT_NAME}-isaac-sim-1" || true
      die "Isaac Sim container exited. Review the logs above."
      ;;
  esac

  sleep 10
  elapsed=$((elapsed + 10))
  printf '  Waiting... %s / %s seconds (status: %s)\n' \
    "${elapsed}" "${HEALTH_TIMEOUT_SECONDS}" "${health:-starting}"
done

if [[ "${health:-}" != "healthy" ]]; then
  ${SUDO} docker logs --tail=120 "${PROJECT_NAME}-isaac-sim-1" || true
  die "Timed out waiting for Isaac Sim to become healthy."
fi

log "Building and starting the Web Viewer"
${SUDO} env ISAACSIM_HOST="${ISAACSIM_HOST}" ISAAC_SIM_IMAGE="${ISAAC_SIM_IMAGE}" \
  docker compose -p "${PROJECT_NAME}" -f "${COMPOSE_FILE}" up --build -d web-viewer

log "Final container status"
${SUDO} docker compose -p "${PROJECT_NAME}" -f "${COMPOSE_FILE}" ps

cat <<EOF

============================================================
Isaac Sim ${ISAAC_SIM_VERSION} setup command sequence finished.
============================================================

VM public IP: ${PUBLIC_IP}
Web Viewer:   http://${PUBLIC_IP}:8210

If the browser cannot connect, verify CloudPe inbound rules:
  TCP 8210   from YOUR Mac public IP/32
  TCP 49100  from YOUR Mac public IP/32
  UDP 47998  from YOUR Mac public IP/32

Do NOT expose these ports to 0.0.0.0/0. The Web Viewer has no
built-in authentication or encryption by default.

Useful commands (run from ${REPO_DIR}):

  docker compose -p ${PROJECT_NAME} -f ${COMPOSE_FILE} ps
  docker compose -p ${PROJECT_NAME} -f ${COMPOSE_FILE} logs -f isaac-sim
  docker compose -p ${PROJECT_NAME} -f ${COMPOSE_FILE} logs -f web-viewer
  docker compose -p ${PROJECT_NAME} -f ${COMPOSE_FILE} stop
  docker compose -p ${PROJECT_NAME} -f ${COMPOSE_FILE} up -d

Note: This script does not install the host NVIDIA driver, change
CloudPe firewall rules, or configure a static public IP.
============================================================
EOF
