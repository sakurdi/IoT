#!/usr/bin/env bash
# Exposes the Argo CD UI on port 8080 of the VM (forwarded to the host by VirtualBox).
# Leave it running; stop with Ctrl+C.
set -euo pipefail
kubectl -n argocd port-forward svc/argocd-server 8080:443 --address 0.0.0.0
