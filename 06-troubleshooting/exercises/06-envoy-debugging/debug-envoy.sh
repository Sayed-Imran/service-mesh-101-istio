#!/bin/bash
# ─────────────────────────────────────────────────────────────────
# Envoy Proxy Debugging Toolkit
# A comprehensive set of istioctl proxy-config commands for
# deep-diving into Envoy proxy behavior.
# ─────────────────────────────────────────────────────────────────

set -e

BLUE='\033[0;34m'
CYAN='\033[0;36m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

CTX="kind-cluster1"
NAMESPACE="simple-buy"

# Get a target pod
TARGET_POD="${1:-}"
if [ -z "$TARGET_POD" ]; then
    echo -e "${YELLOW}Usage: ./debug-envoy.sh <pod-name>${NC}"
    echo ""
    echo "Available pods:"
    kubectl get pods -n $NAMESPACE --context=$CTX -o name | sed 's/pod\//  /'
    echo ""
    echo "Example:"
    echo "  ./debug-envoy.sh \$(kubectl get pods -n $NAMESPACE -l app=cart --context=$CTX -o jsonpath='{.items[0].metadata.name}')"
    exit 1
fi

section() {
    echo ""
    echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "${CYAN}  $1${NC}"
    echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo ""
}

echo ""
echo "╔════════════════════════════════════════════════════════════╗"
echo "║   Envoy Proxy Debug — $TARGET_POD"
echo "╚════════════════════════════════════════════════════════════╝"
echo ""

# ── 1. Proxy Status ──────────────────────────────────────────────
section "1. Proxy Sync Status"
echo -e "${BLUE}Command:${NC} istioctl proxy-status --context=$CTX"
echo ""
istioctl proxy-status --context=$CTX 2>/dev/null || echo "(proxy-status failed)"

# ── 2. Bootstrap Config ──────────────────────────────────────────
section "2. Bootstrap Configuration"
echo -e "${BLUE}Command:${NC} istioctl proxy-config bootstrap $TARGET_POD -n $NAMESPACE --context=$CTX"
echo ""
echo -e "${YELLOW}(Showing first 30 lines — full output is very long)${NC}"
istioctl proxy-config bootstrap "$TARGET_POD" -n $NAMESPACE --context=$CTX 2>/dev/null | head -30 || echo "(bootstrap failed)"

# ── 3. Listeners ─────────────────────────────────────────────────
section "3. Listeners (What ports is Envoy listening on?)"
echo -e "${BLUE}Command:${NC} istioctl proxy-config listeners $TARGET_POD -n $NAMESPACE --context=$CTX"
echo ""
istioctl proxy-config listeners "$TARGET_POD" -n $NAMESPACE --context=$CTX 2>/dev/null || echo "(listeners failed)"

# ── 4. Routes ────────────────────────────────────────────────────
section "4. Routes (How is traffic being routed?)"
echo -e "${BLUE}Command:${NC} istioctl proxy-config routes $TARGET_POD -n $NAMESPACE --context=$CTX"
echo ""
istioctl proxy-config routes "$TARGET_POD" -n $NAMESPACE --context=$CTX 2>/dev/null || echo "(routes failed)"

# ── 5. Clusters ──────────────────────────────────────────────────
section "5. Clusters (What upstream services does Envoy know about?)"
echo -e "${BLUE}Command:${NC} istioctl proxy-config clusters $TARGET_POD -n $NAMESPACE --context=$CTX"
echo ""
istioctl proxy-config clusters "$TARGET_POD" -n $NAMESPACE --context=$CTX 2>/dev/null || echo "(clusters failed)"

# ── 6. Endpoints ─────────────────────────────────────────────────
section "6. Endpoints (What are the actual backend IPs?)"
echo -e "${BLUE}Command:${NC} istioctl proxy-config endpoints $TARGET_POD -n $NAMESPACE --context=$CTX"
echo ""
echo -e "${YELLOW}(Filtering for simple-buy services)${NC}"
istioctl proxy-config endpoints "$TARGET_POD" -n $NAMESPACE --context=$CTX 2>/dev/null | grep "simple-buy" || echo "(no simple-buy endpoints found)"

# ── 7. Envoy Logs ────────────────────────────────────────────────
section "7. Envoy Access Logs"
echo -e "${BLUE}Command:${NC} kubectl logs $TARGET_POD -n $NAMESPACE -c istio-proxy --context=$CTX --tail=20"
echo ""
kubectl logs "$TARGET_POD" -n $NAMESPACE -c istio-proxy --context=$CTX --tail=20 2>/dev/null || echo "(logs failed)"

# ── 8. Change Log Level ──────────────────────────────────────────
section "8. Change Envoy Log Level (Reference)"
echo -e "${GREEN}To enable debug logging on a specific pod:${NC}"
echo ""
echo "  # Set to debug (very verbose)"
echo "  istioctl proxy-config log $TARGET_POD -n $NAMESPACE --context=$CTX --level debug"
echo ""
echo "  # Set specific component to debug"
echo "  istioctl proxy-config log $TARGET_POD -n $NAMESPACE --context=$CTX --level connection:debug,router:debug"
echo ""
echo "  # Reset to warning"
echo "  istioctl proxy-config log $TARGET_POD -n $NAMESPACE --context=$CTX --level warning"
echo ""

# ── 9. Config Dump ───────────────────────────────────────────────
section "9. Full Envoy Config Dump (Reference)"
echo -e "${GREEN}To get the complete Envoy configuration:${NC}"
echo ""
echo "  # Full config dump (very large output, redirect to file)"
echo "  kubectl exec $TARGET_POD -n $NAMESPACE -c istio-proxy --context=$CTX -- pilot-agent request GET config_dump > envoy-config-dump.json"
echo ""
echo "  # Specific sections"
echo "  kubectl exec $TARGET_POD -n $NAMESPACE -c istio-proxy --context=$CTX -- pilot-agent request GET config_dump?resource=dynamic_listeners"
echo "  kubectl exec $TARGET_POD -n $NAMESPACE -c istio-proxy --context=$CTX -- pilot-agent request GET config_dump?resource=dynamic_route_configs"
echo ""

# ── 10. Stats ────────────────────────────────────────────────────
section "10. Envoy Stats (Reference)"
echo -e "${GREEN}To inspect Envoy internal metrics:${NC}"
echo ""
echo "  # All stats"
echo "  kubectl exec $TARGET_POD -n $NAMESPACE -c istio-proxy --context=$CTX -- pilot-agent request GET stats"
echo ""
echo "  # Filtered stats (e.g., upstream connection failures)"
echo "  kubectl exec $TARGET_POD -n $NAMESPACE -c istio-proxy --context=$CTX -- pilot-agent request GET stats | grep upstream_cx"
echo ""
echo "  # Cluster-specific stats"
echo "  kubectl exec $TARGET_POD -n $NAMESPACE -c istio-proxy --context=$CTX -- pilot-agent request GET stats | grep cluster.outbound"
echo ""

echo ""
echo -e "${GREEN}✅ Debug inspection complete!${NC}"
echo ""
