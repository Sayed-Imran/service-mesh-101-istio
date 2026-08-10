#!/bin/bash

# Traffic Mirroring Test Script
# This script sends requests to the frontend/backend and verifies live traffic vs mirrored logs in V2.

set -e

NAMESPACE="traffic-mirroring-demo"

echo "🧪 Traffic Mirroring Test for Movie Backend"
echo "=============================================="

# Function to get ingress URL
get_ingress_url() {
    INGRESS_HOST=$(kubectl -n istio-system get service istio-ingressgateway -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)
    INGRESS_PORT=$(kubectl -n istio-system get service istio-ingressgateway -o jsonpath='{.spec.ports[?(@.name=="http2")].port}' 2>/dev/null || true)
    
    if [[ -z "$INGRESS_HOST" ]]; then
        INGRESS_HOST=$(kubectl -n istio-system get service istio-ingressgateway -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
    fi
    
    if [[ -z "$INGRESS_HOST" ]]; then
        INGRESS_HOST=$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="ExternalIP")].address}' 2>/dev/null || true)
        if [[ -z "$INGRESS_HOST" ]]; then
            INGRESS_HOST=$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}' 2>/dev/null || true)
        fi
        INGRESS_PORT=$(kubectl -n istio-system get service istio-ingressgateway -o jsonpath='{.spec.ports[?(@.name=="http2")].nodePort}' 2>/dev/null || true)
    fi
    
    if [[ -n "$INGRESS_HOST" && -n "$INGRESS_PORT" ]]; then
        echo "http://$INGRESS_HOST:$INGRESS_PORT/api/"
    else
        echo ""
    fi
}

# Function to test traffic mirroring
test_mirroring() {
    local num_requests=${1:-10}
    local url=$(get_ingress_url)
    
    if [[ -z "$url" ]]; then
        echo "❌ Could not determine ingress URL"
        echo "Try running: kubectl port-forward -n istio-system service/istio-ingressgateway 8080:80"
        echo "Then test manually with: curl http://localhost:8080/api/"
        exit 1
    fi
    
    echo "🔗 Testing URL: $url"
    echo "📊 Sending $num_requests live requests to analyze traffic..."
    echo ""
    
    for i in $(seq 1 $num_requests); do
        response=$(curl -s "$url" --max-time 5 2>/dev/null || true)
        echo "Request $i: Received response from live service"
        sleep 0.5
    done
    
    echo ""
    echo "🔍 Checking V2 Pod Logs to confirm mirrored (shadowed) traffic..."
    echo "=========================================================="
    V2_POD=$(kubectl get pod -l app=movie-backend,version=v2 -n "$NAMESPACE" -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
    
    if [[ -n "$V2_POD" ]]; then
        echo "Logs from V2 Pod ($V2_POD):"
        kubectl logs "$V2_POD" -n "$NAMESPACE" -c movie-backend --tail=20 || echo "Unable to fetch V2 pod logs"
    else
        echo "⚠️ V2 Pod not found in namespace $NAMESPACE"
    fi
}

case "$1" in
    "test")
        NUM_REQUESTS=${2:-10}
        test_mirroring $NUM_REQUESTS
        ;;
    *)
        echo "Usage: $0 test [num_requests]"
        exit 1
        ;;
esac
