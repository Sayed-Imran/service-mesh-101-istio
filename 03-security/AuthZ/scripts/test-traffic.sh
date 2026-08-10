#!/bin/bash

# AuthZ Test Script
# Verifies 401 Unauthorized for unauthenticated requests and 200 OK for admin requests.

set -e

NAMESPACE="authz-demo"

echo "🧪 Istio External Authorization Test"
echo "=============================================="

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

test_authz() {
    local num_requests=${1:-5}
    local url=$(get_ingress_url)
    
    if [[ -z "$url" ]]; then
        echo "❌ Could not determine ingress URL"
        echo "Try running: kubectl port-forward -n istio-system service/istio-ingressgateway 8080:80"
        echo "Then test manually with:"
        echo "  curl -i http://localhost:8080/api/"
        echo "  curl -i -H 'role: admin' http://localhost:8080/api/"
        exit 1
    fi
    
    echo "🔗 Testing URL: $url"
    echo ""
    echo "1️⃣ Testing WITHOUT 'role: admin' header (Expected: 401 Unauthorized)..."
    echo "------------------------------------------------------------------------"
    for i in $(seq 1 $num_requests); do
        status_code=$(curl -s -o /dev/null -w "%{http_code}" "$url" --max-time 5 || true)
        if [[ "$status_code" == "401" || "$status_code" == "403" ]]; then
            echo "Request $i: ✅ Denied as expected (HTTP $status_code)"
        else
            echo "Request $i: 🔴 Unexpected status code (HTTP $status_code)"
        fi
        sleep 0.3
    done

    echo ""
    echo "2️⃣ Testing WITH header '-H role: admin' (Expected: 200 OK)..."
    echo "------------------------------------------------------------------------"
    for i in $(seq 1 $num_requests); do
        status_code=$(curl -s -o /dev/null -w "%{http_code}" -H "role: admin" "$url" --max-time 5 || true)
        if [[ "$status_code" == "200" ]]; then
            echo "Request $i: ✅ Allowed by Ext Auth Server (HTTP $status_code)"
        else
            echo "Request $i: 🔴 Denied unexpectedly (HTTP $status_code)"
        fi
        sleep 0.3
    done
}

case "$1" in
    "test")
        NUM_REQUESTS=${2:-5}
        test_authz $NUM_REQUESTS
        ;;
    *)
        echo "Usage: $0 test [num_requests]"
        exit 1
        ;;
esac
