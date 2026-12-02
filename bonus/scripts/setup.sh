#!/usr/bin/env bash
# Bonus – same lab as part 3, but Argo CD deploys the app from a local GitLab:
#   1. K3d cluster + namespaces argocd, dev and gitlab
#   2. Argo CD and GitLab (gitlab/gitlab-ce, latest version)
#   3. the app repo (confs/app, image v1) pushed to GitLab as root/iot-app
#   4. Argo CD pointed at that GitLab repo
# Run as the normal user (no sudo) after install.sh.
set -euo pipefail

CLUSTER=iot-bonus
BONUS="$(cd "$(dirname "$0")/.." && pwd)"
CONFS="$BONUS/confs"
GITLAB_URL=http://localhost:8181
REPO_PATH=root/iot-app.git

# Part 3's cluster also publishes port 8888: both cannot run at the same time.
if k3d cluster list iot >/dev/null 2>&1; then
  echo "The part 3 cluster 'iot' is running. Delete it first: k3d cluster delete iot" >&2
  exit 1
fi

echo "==> K3d cluster '$CLUSTER'"
if ! k3d cluster list "$CLUSTER" >/dev/null 2>&1; then
  # 8888 -> the app (as in part 3), 8181 -> GitLab's web UI and Git over HTTP.
  k3d cluster create "$CLUSTER" \
    --port "8888:8888@loadbalancer" \
    --port "8181:8181@loadbalancer" \
    --wait
fi
kubectl config use-context "k3d-$CLUSTER"

echo "==> Namespaces"
for ns in argocd dev gitlab; do
  kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f -
done

echo "==> GitLab root password"
if ! kubectl -n gitlab get secret gitlab-root >/dev/null 2>&1; then
  password="$(openssl rand -base64 32 | tr -dc 'A-Za-z0-9' | cut -c1-20)"
  kubectl -n gitlab create secret generic gitlab-root --from-literal=password="$password"
fi
PASSWORD="$(kubectl -n gitlab get secret gitlab-root -o jsonpath='{.data.password}' | base64 -d)"

echo "==> GitLab (first start takes 5-10 minutes)"
kubectl apply -f "$CONFS/gitlab.yaml"

echo "==> Argo CD"
kubectl apply -n argocd --server-side --force-conflicts \
  -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl -n argocd rollout status deployment/argocd-server --timeout=300s
kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=300s

echo "==> Waiting for GitLab to be ready"
kubectl -n gitlab rollout status deployment/gitlab --timeout=1200s
until curl -fs "$GITLAB_URL/users/sign_in" >/dev/null; do sleep 5; done

echo "==> App repo on GitLab ($GITLAB_URL/${REPO_PATH%.git})"
AUTH_URL="http://root:${PASSWORD}@localhost:8181/$REPO_PATH"
# --exit-code: succeeds only if the repo exists AND already has a main branch
# (a failed first push can leave an empty project behind).
if git ls-remote --exit-code "$AUTH_URL" main >/dev/null 2>&1; then
  echo "Repo already has a main branch, keeping its current content."
else
  tmp="$(mktemp -d)"
  mkdir "$tmp/manifests"
  cp "$CONFS"/app/*.yaml "$tmp/manifests/"
  git -C "$tmp" init -q -b main
  git -C "$tmp" add .
  git -C "$tmp" -c user.name=root -c user.email=root@localhost commit -q -m "wil-playground v1"
  # GitLab creates the project on the first push ("push to create").
  # Right after startup some internal services may still answer 50x: retry.
  for attempt in $(seq 1 20); do
    if git -C "$tmp" push -q "$AUTH_URL" main; then
      break
    fi
    if [ "$attempt" -eq 20 ]; then
      echo "Push to GitLab still failing, see: kubectl -n gitlab logs deploy/gitlab --tail=50" >&2
      exit 1
    fi
    echo "GitLab not fully ready yet, retrying in 15s ($attempt/20)..."
    sleep 15
  done
  rm -rf "$tmp"
fi

echo "==> Argo CD access to the GitLab repo"
kubectl -n argocd create secret generic gitlab-iot-app \
  --from-literal=type=git \
  --from-literal=url="http://gitlab.gitlab.svc.cluster.local:8181/$REPO_PATH" \
  --from-literal=username=root \
  --from-literal=password="$PASSWORD" \
  --dry-run=client -o yaml \
  | kubectl label --local -f - -o yaml argocd.argoproj.io/secret-type=repository \
  | kubectl apply -f -

echo "==> Argo CD Application"
kubectl apply -n argocd -f "$CONFS/application.yaml"

echo
echo "GitLab:  $GITLAB_URL  (user: root, password: $PASSWORD)"
echo "Argo CD admin password:"
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d
echo
echo
echo "Argo CD UI:  ./ui.sh   then https://localhost:8080 (user: admin)"
echo "App:         curl http://localhost:8888"
echo "Switch app version through GitLab:  ./version.sh v2   (or v1)"
