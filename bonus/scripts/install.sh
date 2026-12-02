#!/usr/bin/env bash
# Bonus – installs everything needed to run K3d + Argo CD + GitLab on a fresh Debian VM:
# Docker (required by K3d), kubectl (talks to the cluster), k3d (creates the cluster)
# and the argocd CLI (optional, handy to inspect Argo CD from the terminal).
# Usage: sudo ./install.sh
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
  echo "Run this script with sudo: sudo $0" >&2
  exit 1
fi

# The user who called sudo: they will be allowed to run docker without sudo.
TARGET_USER="${SUDO_USER:-root}"

echo "==> Base packages"
apt-get update
apt-get install -y ca-certificates curl gnupg git openssl

echo "==> Docker (official repository)"
if ! command -v docker >/dev/null; then
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] \
https://download.docker.com/linux/debian $(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
    > /etc/apt/sources.list.d/docker.list
  apt-get update
  apt-get install -y docker-ce docker-ce-cli containerd.io
fi
systemctl enable --now docker
usermod -aG docker "$TARGET_USER"

echo "==> kubectl"
if ! command -v kubectl >/dev/null; then
  version="$(curl -fsSL https://dl.k8s.io/release/stable.txt)"
  curl -fsSLo /tmp/kubectl "https://dl.k8s.io/release/${version}/bin/linux/amd64/kubectl"
  install -o root -g root -m 0755 /tmp/kubectl /usr/local/bin/kubectl
  rm /tmp/kubectl
fi

echo "==> k3d"
if ! command -v k3d >/dev/null; then
  curl -fsSL https://raw.githubusercontent.com/k3d-io/k3d/main/install.sh | bash
fi

echo "==> argocd CLI"
if ! command -v argocd >/dev/null; then
  curl -fsSLo /usr/local/bin/argocd \
    https://github.com/argoproj/argo-cd/releases/latest/download/argocd-linux-amd64
  chmod 0755 /usr/local/bin/argocd
fi

echo
echo "Installed:"
docker --version
kubectl version --client
k3d version
argocd version --client --short
echo
echo "Log out and back in (or run 'newgrp docker') so '$TARGET_USER' can use docker without sudo."
