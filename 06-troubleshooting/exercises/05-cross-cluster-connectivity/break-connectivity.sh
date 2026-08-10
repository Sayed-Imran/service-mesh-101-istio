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
log_warning() { echo -e "${YELLOW}⚠${NC} $1"; }
log_error()   { echo -e "${RED}✗${NC} $1"; }

CTX_CLUSTER1="kind-cluster1"
CTX_CLUSTER2="kind-cluster2"

echo ""
echo "╔════════════════════════════════════════════════════════════╗"
echo "║   Exercise 5: Breaking Cross-Cluster Connectivity         ║"
echo "╚════════════════════════════════════════════════════════════╝"
echo ""
echo "This script intentionally breaks cross-cluster communication"
echo "by removing the local product deployment from cluster1 and"
echo "then deleting the remote secret so cluster2's product"
echo "service becomes unreachable."
echo ""

# Step 1: Delete the local product deployment on cluster1
# so the ONLY product service is on cluster2 (cross-cluster)
log_warning "Deleting local product deployment from cluster1..."
kubectl delete deployment product -n simple-buy --context=$CTX_CLUSTER1 2>/dev/null || true
kubectl delete service product -n simple-buy --context=$CTX_CLUSTER1 2>/dev/null || true
log_success "Local product deployment removed from cluster1"

echo ""
log_info "Waiting for Istio to update endpoints (5s)..."
sleep 5

# Verify that product endpoints now come only from cluster2
log_info "Product endpoints should now be from cluster2 only:"
CART_POD=$(kubectl get pods -n simple-buy -l app=cart --context=$CTX_CLUSTER1 -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
if [ -n "$CART_POD" ]; then
    istioctl proxy-config endpoints "$CART_POD" -n simple-buy --context=$CTX_CLUSTER1 2>/dev/null | grep product || echo "  (no product endpoints found)"
fi

echo ""
log_info "Testing cross-cluster product access before breaking..."
if [ -n "$CART_POD" ]; then
    kubectl exec -n simple-buy $CART_POD --context=$CTX_CLUSTER1 -c cart -- wget -qO- --timeout=5 http://product.simple-buy:8082/health 2>/dev/null && echo "" || echo "  (product already unreachable)"
fi

# Step 2: Delete the remote secret
echo ""
log_warning "Deleting remote secret for cluster2 from cluster1..."
kubectl delete secret istio-remote-secret-cluster2 -n istio-system --context=$CTX_CLUSTER1 2>/dev/null || true
log_success "Remote secret deleted — cross-cluster communication is now broken!"

echo ""
log_info "Waiting for Istio to remove remote endpoints (10s)..."
sleep 10

echo ""
log_info "Now try accessing the product service from cluster1:"
echo ""
echo "  CART_POD=\$(kubectl get pods -n simple-buy -l app=cart --context=$CTX_CLUSTER1 -o jsonpath='{.items[0].metadata.name}')"
echo ""
echo "  # This should fail — no product endpoints available"
echo "  kubectl exec -n simple-buy \$CART_POD --context=$CTX_CLUSTER1 -c cart -- wget -qO- --timeout=5 http://product.simple-buy:8082/health"
echo ""
echo "  # Check endpoint discovery — product should have NO endpoints"
echo "  istioctl proxy-config endpoints \$CART_POD -n simple-buy --context=$CTX_CLUSTER1 | grep product"
echo ""
log_info "To diagnose, follow the steps in the README."
echo ""
