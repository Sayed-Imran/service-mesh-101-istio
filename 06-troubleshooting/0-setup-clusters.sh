#!/bin/bash
set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

log_info()    { echo -e "${BLUE}ℹ${NC} $1"; }
log_success() { echo -e "${GREEN}✓${NC} $1"; }
log_warning() { echo -e "${YELLOW}⚠${NC} $1"; }
log_error()   { echo -e "${RED}✗${NC} $1"; }
log_step()    { echo -e "\n${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"; echo -e "${CYAN}  $1${NC}"; echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}\n"; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

CTX_CLUSTER1="kind-cluster1"
CTX_CLUSTER2="kind-cluster2"

echo ""
echo "╔════════════════════════════════════════════════════════════╗"
echo "║   Istio Troubleshooting Workshop — Environment Setup      ║"
echo "╚════════════════════════════════════════════════════════════╝"
echo ""

# ─────────────────────────────────────────────
# Step 1: Create Kind Clusters
# ─────────────────────────────────────────────
log_step "Step 1/6 — Creating Kind Clusters"

if kind get clusters 2>/dev/null | grep -q "cluster1"; then
    log_warning "cluster1 already exists, skipping creation"
else
    kind create cluster --config configs/kind/cluster1-config.yaml &
fi

if kind get clusters 2>/dev/null | grep -q "cluster2"; then
    log_warning "cluster2 already exists, skipping creation"
else
    kind create cluster --config configs/kind/cluster2-config.yaml &
fi
wait
log_info "Waiting for cluster nodes to be ready..."
kubectl wait --for=condition=Ready nodes --all --timeout=60s --context $CTX_CLUSTER1
kubectl wait --for=condition=Ready nodes --all --timeout=60s --context $CTX_CLUSTER2
log_success "Kind clusters ready"

# ─────────────────────────────────────────────
# Step 2: Install MetalLB
# ─────────────────────────────────────────────
log_step "Step 2/6 — Installing MetalLB"

# Detect kind network
KIND_NETWORK=$(docker network inspect kind | jq -r '.[0].IPAM.Config[] | select(.Subnet | contains(":") | not) | .Subnet' | head -n1)
if [ -z "$KIND_NETWORK" ] || [ "$KIND_NETWORK" == "null" ]; then
    log_error "Could not detect kind network. Make sure clusters are created."
    exit 1
fi
FIRST_TWO_OCTETS=$(echo "$KIND_NETWORK" | cut -d'.' -f1-2)
CLUSTER1_START="${FIRST_TWO_OCTETS}.255.1"
CLUSTER1_END="${FIRST_TWO_OCTETS}.255.100"
CLUSTER2_START="${FIRST_TWO_OCTETS}.255.101"
CLUSTER2_END="${FIRST_TWO_OCTETS}.255.200"

# Update MetalLB IP ranges
sed -i '/^    - [0-9]/d' configs/metallb/metallb-cluster1.yaml
sed -i "/addresses:/a\\    - ${CLUSTER1_START}-${CLUSTER1_END}" configs/metallb/metallb-cluster1.yaml
sed -i '/^    - [0-9]/d' configs/metallb/metallb-cluster2.yaml
sed -i "/addresses:/a\\    - ${CLUSTER2_START}-${CLUSTER2_END}" configs/metallb/metallb-cluster2.yaml

kubectl apply -f https://raw.githubusercontent.com/metallb/metallb/v0.14.9/config/manifests/metallb-native.yaml --context $CTX_CLUSTER1
kubectl apply -f https://raw.githubusercontent.com/metallb/metallb/v0.14.9/config/manifests/metallb-native.yaml --context $CTX_CLUSTER2

log_info "Waiting for MetalLB controller & speaker on cluster1..."
kubectl rollout status deployment/controller -n metallb-system --timeout=120s --context $CTX_CLUSTER1
kubectl rollout status daemonset/speaker -n metallb-system --timeout=120s --context $CTX_CLUSTER1
sleep 5
kubectl apply -f configs/metallb/metallb-cluster1.yaml --context $CTX_CLUSTER1

log_info "Waiting for MetalLB controller & speaker on cluster2..."
kubectl rollout status deployment/controller -n metallb-system --timeout=120s --context $CTX_CLUSTER2
kubectl rollout status daemonset/speaker -n metallb-system --timeout=120s --context $CTX_CLUSTER2
sleep 5
kubectl apply -f configs/metallb/metallb-cluster2.yaml --context $CTX_CLUSTER2
log_success "MetalLB installed (Cluster1: ${CLUSTER1_START}-${CLUSTER1_END}, Cluster2: ${CLUSTER2_START}-${CLUSTER2_END})"

# ─────────────────────────────────────────────
# Step 3: Install Istio Multi-Cluster
# ─────────────────────────────────────────────
log_step "Step 3/6 — Installing Istio Multi-Cluster"

istioctl install --context="${CTX_CLUSTER1}" -f configs/istio/cluster1.yaml -y
istioctl --context="${CTX_CLUSTER1}" install -y -f configs/istio/eastwest-gateway-cluster1.yaml
kubectl --context="${CTX_CLUSTER1}" apply -n istio-system -f configs/istio/expose-services.yaml

# Extract CA secrets from cluster1
kubectl get secrets --context="${CTX_CLUSTER1}" -n istio-system \
    istio-ca-secret -oyaml > configs/istio/istio-ca-secrets.yaml

# Apply CA on cluster2 and install Istio
kubectl create ns istio-system --context="${CTX_CLUSTER2}" 2>/dev/null || true
kubectl apply -f configs/istio/istio-ca-secrets.yaml --context="${CTX_CLUSTER2}"
istioctl install --context="${CTX_CLUSTER2}" -f configs/istio/cluster2.yaml -y
istioctl --context="${CTX_CLUSTER2}" install -y -f configs/istio/eastwest-gateway-cluster2.yaml
kubectl --context="${CTX_CLUSTER2}" apply -n istio-system -f configs/istio/expose-services.yaml
log_success "Istio multi-cluster installed"

# ─────────────────────────────────────────────
# Step 4: Configure Remote Secrets
# ─────────────────────────────────────────────
log_step "Step 4/6 — Configuring Remote Secrets"

CLUSTER1_IP=$(docker inspect cluster1-control-plane --format='{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}')
CLUSTER2_IP=$(docker inspect cluster2-control-plane --format='{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}')

istioctl create-remote-secret \
  --context="${CTX_CLUSTER1}" \
  --name=cluster1 \
  --server=https://${CLUSTER1_IP}:6443 | \
  kubectl apply -f - --context="${CTX_CLUSTER2}"

istioctl create-remote-secret \
  --context="${CTX_CLUSTER2}" \
  --name=cluster2 \
  --server=https://${CLUSTER2_IP}:6443 | \
  kubectl apply -f - --context="${CTX_CLUSTER1}"

log_success "Remote secrets configured"

# ─────────────────────────────────────────────
# Step 5: Deploy App to Cluster 1
# ─────────────────────────────────────────────
log_step "Step 5/6 — Deploying App to Cluster 1"

kubectl apply -k sample-app/ --context=$CTX_CLUSTER1 || {
    log_error "Failed to deploy application to cluster1"
    exit 1
}
log_success "Application deployed to cluster1"

# ─────────────────────────────────────────────
# Step 6: Deploy Product Service to Cluster 2
# ─────────────────────────────────────────────
log_step "Step 6/6 — Deploying Product Service to Cluster 2"

kubectl apply -k sample-app/cluster2-manifests/ --context=$CTX_CLUSTER2 || {
    log_error "Failed to deploy product service to cluster2"
    exit 1
}
log_success "Product service deployed to cluster2"

# ─────────────────────────────────────────────
# Summary
# ─────────────────────────────────────────────
echo ""
echo "╔════════════════════════════════════════════════════════════╗"
echo "║   ✅ Environment Ready for Troubleshooting Workshop       ║"
echo "╚════════════════════════════════════════════════════════════╝"
echo ""
log_info "Cluster 1 pods:"
kubectl get pods -n simple-buy --context=$CTX_CLUSTER1 2>/dev/null || true
echo ""
log_info "Cluster 2 pods:"
kubectl get pods -n simple-buy --context=$CTX_CLUSTER2 2>/dev/null || true
echo ""
log_info "Istio proxy status:"
istioctl proxy-status --context=$CTX_CLUSTER1 2>/dev/null || true
echo ""
echo "You can now proceed with the troubleshooting exercises!"
echo ""
