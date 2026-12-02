#!/usr/bin/env bash
# Bonus – changes the app image tag in the GitLab repo (v1 <-> v2) and pushes it,
# so Argo CD redeploys the app. Usage: ./version.sh v2
set -euo pipefail

VERSION="${1:-}"
if [[ "$VERSION" != v1 && "$VERSION" != v2 ]]; then
  echo "Usage: $0 v1|v2" >&2
  exit 1
fi

PASSWORD="$(kubectl -n gitlab get secret gitlab-root -o jsonpath='{.data.password}' | base64 -d)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

git clone -q "http://root:${PASSWORD}@localhost:8181/root/iot-app.git" "$tmp"
sed -i -E "s#(wil42/playground:)v[0-9]+#\1$VERSION#" "$tmp/manifests/deployment.yaml"

if git -C "$tmp" diff --quiet; then
  echo "The repo already uses $VERSION."
  exit 0
fi
git -C "$tmp" -c user.name=root -c user.email=root@localhost commit -qam "wil-playground $VERSION"
git -C "$tmp" push -q origin main
echo "Pushed $VERSION to GitLab."

# Ask Argo CD to check the repo now instead of waiting for its ~3 minute poll.
kubectl -n argocd annotate application wil-playground argocd.argoproj.io/refresh=hard --overwrite >/dev/null
echo "Argo CD is syncing. Check with: curl http://localhost:8888"
