#!/bin/bash

# Verification script for Istio mTLS demo

set -e

NAMESPACE="mtls-demo"

echo "🧪 Starting Istio Mutual TLS (mTLS) Verification Tests..."
echo "==========================================================="

# Check namespace
if ! kubectl get namespace "$NAMESPACE" &>/dev/null; then
    echo "❌ Namespace '$NAMESPACE' does not exist. Please run ./scripts/deploy.sh first."
    exit 1
fi

# Find client pods
SLEEP_POD=$(kubectl get pod -n "$NAMESPACE" -l app=sleep-mesh-client -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
LEGACY_POD=$(kubectl get pod -n "$NAMESPACE" -l app=legacy-client-no-sidecar -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
BACKEND_POD=$(kubectl get pod -n "$NAMESPACE" -l app=movie-backend -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)

if [ -z "$SLEEP_POD" ] || [ -z "$LEGACY_POD" ] || [ -z "$BACKEND_POD" ]; then
    echo "❌ One or more required pods (sleep-mesh-client, legacy-client-no-sidecar, movie-backend) are not running."
    exit 1
fi

echo "📌 Active Pods:"
echo "   • Mesh Client (with sidecar):    $SLEEP_POD"
echo "   • Legacy Client (no sidecar):   $LEGACY_POD"
echo "   • Target Backend (with sidecar): $BACKEND_POD"
echo ""

echo "📋 Active PeerAuthentication Configuration:"
kubectl get peerauthentication -n "$NAMESPACE" 2>/dev/null || echo "   (No custom PeerAuthentication resource found; defaulting to PERMISSIVE)"
echo ""

echo "==========================================================="
echo "TEST 1: Injected Mesh Client -> Target Backend (mTLS)"
echo "==========================================================="
echo "Executing: kubectl exec $SLEEP_POD -n $NAMESPACE -c sleep -- curl -s -i http://movie-backend:8000/api"
echo "--- Output ---"
SLEEP_OUTPUT=$(kubectl exec "$SLEEP_POD" -n "$NAMESPACE" -c sleep -- curl -s -i http://movie-backend:8000/api || true)
echo "$SLEEP_OUTPUT" | head -n 12
echo "--------------"
if echo "$SLEEP_OUTPUT" | grep -q "200 OK"; then
    echo "✅ SUCCESS: Mesh Client reached backend over mTLS!"
else
    echo "❌ FAILURE: Mesh Client could not reach backend."
fi
echo ""

echo "==========================================================="
echo "TEST 2: Legacy Client (No Sidecar) -> Target Backend (Plaintext)"
echo "==========================================================="
echo "Executing: kubectl exec $LEGACY_POD -n $NAMESPACE -c legacy-client -- curl -s -i --connect-timeout 5 http://movie-backend:8000/api"
echo "--- Output ---"
LEGACY_OUTPUT=$(kubectl exec "$LEGACY_POD" -n "$NAMESPACE" -c legacy-client -- curl -s -i --connect-timeout 5 http://movie-backend:8000/api 2>&1 || true)
echo "$LEGACY_OUTPUT" | head -n 12
echo "--------------"

if echo "$LEGACY_OUTPUT" | grep -q "200 OK"; then
    echo "ℹ️  RESULT: Legacy Plaintext Request SUCCEEDED (PeerAuthentication is in PERMISSIVE mode)."
else
    echo "🔒 RESULT: Legacy Plaintext Request REJECTED (PeerAuthentication is in STRICT mode)."
fi
echo ""

echo "==========================================================="
echo "TEST 3: TLS Certificate & SPIFFE Identity Verification"
echo "==========================================================="
if command -v istioctl &>/dev/null; then
    echo "🔍 Checking Istio TLS status for movie-backend service:"
    istioctl authn tls-check "$BACKEND_POD.$NAMESPACE" 2>/dev/null || true
    echo ""
    echo "📜 Active SPIFFE X.509 Certificate on Mesh Client ($SLEEP_POD):"
    istioctl proxy-config secret "$SLEEP_POD.$NAMESPACE" 2>/dev/null || echo "   (Unable to fetch secrets via istioctl)"
else
    echo "ℹ️ istioctl is not installed. Skipping CLI tls-check."
fi

echo ""
echo "==========================================================="
echo "🎓 Summary of mTLS Modes:"
echo "   • PERMISSIVE: Accepts BOTH mTLS (from sidecars) & Plaintext (from legacy non-sidecar clients)."
echo "   • STRICT:     Enforces mTLS ONLY. Rejects plaintext connections immediately."
echo "   • DISABLE:    Disables mTLS on sidecar listener; expects plaintext."
echo "==========================================================="
