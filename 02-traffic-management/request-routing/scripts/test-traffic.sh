#!/bin/bash

# Request Routing Test Script
# Tests standard HTTP requests vs header-matched HTTP requests.

set -e

NAMESPACE="request-routing-demo"

echo "🧪 Request Routing Test for Movie Backend"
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

# Function to test request routing
test_routing() {
    local num_requests=${1:-10}
    local base_url=$(get_ingress_url)
    
    if [[ -z "$base_url" ]]; then
        echo "❌ Could not determine ingress URL"
        echo "Try running: kubectl port-forward -n istio-system service/istio-ingressgateway 8080:80"
        echo "Then test manually with:"
        echo "  curl http://localhost:8080/api/movies/all-genres?limit_per_genre=1"
        echo "  curl -H 'x-user: beta' http://localhost:8080/api/movies/all-genres?limit_per_genre=1"
        exit 1
    fi

    # Use the movies endpoint which returns different data per version
    local url="${base_url}movies/all-genres?limit_per_genre=1"
    
    echo "🔗 Testing URL: $url"
    echo ""
    echo "1️⃣ Sending $num_requests requests WITHOUT headers (Expected: V1 - Bollywood)..."
    echo "-------------------------------------------------------------------------"
    for i in $(seq 1 $num_requests); do
        res=$(curl -s "$url" --max-time 10 || true)
        if echo "$res" | grep -q '"original_language":"hi"'; then
            echo "Request $i: ✅ Routed to V1 (Bollywood)"
        elif echo "$res" | grep -q '"original_language":"en"'; then
            echo "Request $i: 🔵 Routed to V2 (Hollywood)"
        else
            echo "Request $i: ℹ️ Response received (could not determine version)"
        fi
        sleep 0.3
    done

    echo ""
    echo "2️⃣ Sending $num_requests requests WITH header '-H x-user: beta' (Expected: V2 - Hollywood)..."
    echo "-----------------------------------------------------------------------------------"
    for i in $(seq 1 $num_requests); do
        res=$(curl -s -H "x-user: beta" "$url" --max-time 10 || true)
        if echo "$res" | grep -q '"original_language":"en"'; then
            echo "Request $i: ✅ Routed to V2 (Hollywood)"
        elif echo "$res" | grep -q '"original_language":"hi"'; then
            echo "Request $i: 🔴 Routed to V1 (Bollywood)"
        else
            echo "Request $i: ℹ️ Response received (could not determine version)"
        fi
        sleep 0.3
    done
}

case "$1" in
    "test")
        NUM_REQUESTS=${2:-5}
        test_routing $NUM_REQUESTS
        ;;
    *)
        echo "Usage: $0 test [num_requests]"
        exit 1
        ;;
esac
