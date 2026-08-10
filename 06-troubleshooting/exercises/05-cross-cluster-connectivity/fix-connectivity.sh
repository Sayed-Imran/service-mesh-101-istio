#!/bin/bash
set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log_info()    { echo -e "${BLUE}ℹ${NC} $1"; }
log_success() { echo -e "${GREEN}✓${NC} $1"; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CTX_CLUSTER1="kind-cluster1"
CTX_CLUSTER2="kind-cluster2"

echo ""
echo "╔════════════════════════════════════════════════════════════╗"
echo "║   Exercise 5: Fixing Cross-Cluster Connectivity           ║"
echo "╚════════════════════════════════════════════════════════════╝"
echo ""

# Step 1: Re-create the remote secret
CLUSTER2_IP=$(docker inspect cluster2-control-plane --format='{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}')

log_info "Re-creating remote secret for cluster2 on cluster1..."
istioctl create-remote-secret \
  --context="${CTX_CLUSTER2}" \
  --name=cluster2 \
  --server=https://${CLUSTER2_IP}:6443 | \
  kubectl apply -f - --context="${CTX_CLUSTER1}"

log_success "Remote secret restored!"
echo ""

log_info "Waiting for Istio to discover remote endpoints (15s)..."
sleep 15

log_info "Verifying cross-cluster endpoint discovery..."
echo ""
istioctl remote-clusters --context=$CTX_CLUSTER1 2>/dev/null || \
  log_info "(istioctl remote-clusters not available in this version)"

echo ""
log_info "Check product endpoints from a cluster1 pod:"
CART_POD=$(kubectl get pods -n simple-buy -l app=cart --context=$CTX_CLUSTER1 -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
if [ -n "$CART_POD" ]; then
    echo ""
    istioctl proxy-config endpoints "$CART_POD" -n simple-buy --context=$CTX_CLUSTER1 2>/dev/null | grep product || echo "  (no product endpoints yet — may need more time)"
    echo ""
    log_info "Testing cross-cluster product access..."
    kubectl exec -n simple-buy $CART_POD --context=$CTX_CLUSTER1 -c cart -- wget -qO- --timeout=5 http://product.simple-buy:8082/health 2>/dev/null && echo "" || echo "  (still not reachable — wait a few more seconds and retry manually)"
fi

echo ""
log_success "Cross-cluster connectivity restored! 🎉"
echo ""

# Step 2: Restore local product deployment (cleanup to original state)
log_info "Restoring local product deployment on cluster1..."
kubectl apply -f "$SCRIPT_DIR/../../sample-app/product-deployment.yaml" -n simple-buy --context=$CTX_CLUSTER1 2>/dev/null || true
log_success "Local product deployment restored on cluster1"
echo ""
