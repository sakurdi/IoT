#!/usr/bin/env bash
# Part 3 – creates the K3d cluster, the two namespaces, installs Argo CD and
# (when p3/confs/application.yaml exists) registers the app Argo CD must deploy.
# Run as the normal user (no sudo) after install.sh.
set -euo pipefail

CLUSTER=iot
CONFS="$(cd "$(dirname "$0")/../confs" && pwd)"

echo "==> K3d cluster '$CLUSTER'"
if ! k3d cluster list "$CLUSTER" >/dev/null 2>&1; then
  # Port 8888 of the VM goes to the cluster load balancer, where the app's
  # LoadBalancer Service listens on 8888 (Wil's playground uses port 8888).
  k3d cluster create "$CLUSTER" --port "8888:8888@loadbalancer" --wait
fi
kubectl config use-context "k3d-$CLUSTER"

echo "==> Namespaces"
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl create namespace dev    --dry-run=client -o yaml | kubectl apply -f -

echo "==> Argo CD"
kubectl apply -n argocd --server-side --force-conflicts \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl -n argocd rollout status deployment/argocd-server --timeout=300s
kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=300s

if [ -f "$CONFS/application.yaml" ]; then
  echo "==> Argo CD Application"
  kubectl apply -n argocd -f "$CONFS/application.yaml"
fi

echo
echo "Argo CD admin password:"
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d
echo
echo
echo "Open the Argo CD UI with:  ./ui.sh   then https://localhost:8080 on the host (user: admin)"
