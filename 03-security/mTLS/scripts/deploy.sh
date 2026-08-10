#!/bin/bash

# Deployment script for Istio Mutual TLS (mTLS) demo

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$SCRIPT_DIR"

echo "🚀 Starting Istio Mutual TLS (mTLS) Demo Deployment..."

NAMESPACE="mtls-demo"

# Check required binaries
check_prerequisites() {
    for cmd in kubectl kind istioctl; do
        if ! command -v "$cmd" &> /dev/null; then
            echo "❌ $cmd is not installed or not in PATH"
            exit 1
        fi
    done
    echo "✅ Prerequisites check passed (kubectl, kind, istioctl available)"
}

# Create Kind cluster if missing
create_kind_cluster() {
    echo "🔍 Checking for Kind cluster 'cluster1'..."
    if kind get clusters 2>/dev/null | grep -q "^cluster1$"; then
        echo "✅ Kind cluster 'cluster1' already exists"
    else
        echo "📦 Creating Kind cluster 'cluster1' using infrastructure/kind/kind-config.yaml..."
        kind create cluster --config infrastructure/kind/kind-config.yaml
        echo "✅ Kind cluster 'cluster1' created"
    fi
    kubectl config use-context kind-cluster1 &>/dev/null || true
}

# Install Istio with auto mTLS enabled
install_istio() {
    echo "🔍 Installing / Updating Istio..."
    istioctl install -f infrastructure/istio/istio.yaml -y
    echo "✅ Istio installed successfully"
}

# Create target namespace
create_namespace() {
    if kubectl get namespace "$NAMESPACE" &>/dev/null; then
        echo "✅ Namespace $NAMESPACE already exists"
    else
        echo "📦 Creating namespace $NAMESPACE..."
        kubectl apply -f manifests/base/namespace.yaml
        echo "✅ Created namespace $NAMESPACE"
    fi
    echo "🏷️ Enabling Istio injection for namespace: $NAMESPACE..."
    kubectl label namespace "$NAMESPACE" istio-injection=enabled --overwrite
}

# Create secret for backend
create_secret() {
    if ! kubectl get namespace "$NAMESPACE" &>/dev/null; then
        echo "⚠️ Namespace $NAMESPACE doesn't exist yet"
        return 0
    fi

    if kubectl get secret tmdb-api-key -n "$NAMESPACE" &>/dev/null; then
        echo "✅ TMDB API key secret already exists"
    else
        echo "🔑 Creating secret tmdb-api-key..."
        kubectl create secret generic tmdb-api-key \
            --from-literal=TMDB_API_KEY="dummy_api_key_for_demo" \
            -n "$NAMESPACE"
        echo "✅ Created secret tmdb-api-key"
    fi
}

# Deploy workloads (Backend, Frontend, Injected Sleep Client, Legacy Non-injected Client)
deploy_base_workloads() {
    echo "📦 Deploying base workloads..."
    kubectl apply -f manifests/base/deployment-v1.yaml
    kubectl apply -f manifests/base/service.yaml
    kubectl apply -f manifests/base/frontend.yaml
    kubectl apply -f manifests/base/sleep-mesh-client.yaml
    kubectl apply -f manifests/base/legacy-client-no-sidecar.yaml
    echo "✅ Base workloads deployed"
}

# Deploy Istio networking rules
deploy_istio_rules() {
    echo "📦 Deploying Gateway, DestinationRule, and VirtualService..."
    kubectl apply -f manifests/istio/gateway.yaml
    kubectl apply -f manifests/istio/destination-rule.yaml
    kubectl apply -f manifests/istio/virtual-service.yaml
    echo "✅ Istio networking rules applied"
}

# Set PeerAuthentication mode
set_mtls_mode() {
    local mode="$1"
    case "$mode" in
        "permissive")
            echo "🔒 Applying PeerAuthentication: PERMISSIVE..."
            kubectl apply -f manifests/istio/peer-auth-permissive.yaml
            ;;
        "strict")
            echo "🔒 Applying PeerAuthentication: STRICT..."
            kubectl apply -f manifests/istio/peer-auth-strict.yaml
            ;;
        "disable")
            echo "🔓 Applying PeerAuthentication: DISABLE..."
            kubectl apply -f manifests/istio/peer-auth-disable.yaml
            ;;
        "workload")
            echo "🎯 Applying Workload-specific PeerAuthentication (STRICT on movie-backend:8000)..."
            kubectl apply -f manifests/istio/peer-auth-workload.yaml
            ;;
        *)
            echo "❌ Invalid mTLS mode specified: $mode"
            exit 1
            ;;
    esac
}

# Wait for deployments to be ready
wait_for_deployments() {
    echo "⏳ Waiting for pods to become ready in namespace '$NAMESPACE'..."
    kubectl rollout status deployment/movie-backend-v1 -n "$NAMESPACE" --timeout=120s
    kubectl rollout status deployment/movie-frontend -n "$NAMESPACE" --timeout=120s
    kubectl rollout status deployment/sleep-mesh-client -n "$NAMESPACE" --timeout=120s
    kubectl rollout status deployment/legacy-client-no-sidecar -n "$NAMESPACE" --timeout=120s
    echo "✅ All deployments are ready!"
}

# Complete setup workflow
deploy_all() {
    check_prerequisites
    create_kind_cluster
    install_istio
    create_namespace
    create_secret
    deploy_base_workloads
    deploy_istio_rules
    set_mtls_mode "permissive"
    wait_for_deployments

    echo ""
    echo "🎉 Istio mTLS Demo Deployment Completed Successfully!"
    echo "📌 Default mTLS mode set to: PERMISSIVE"
    echo "💡 Run ./scripts/test-mtls.sh to test traffic from Mesh vs Legacy clients!"
}

# Interactive CLI menu
show_menu() {
    echo "=========================================="
    echo "    Istio mTLS Demo Management Menu       "
    echo "=========================================="
    echo "1) Full Deploy (Kind + Istio + Workloads + PERMISSIVE mode)"
    echo "2) Switch PeerAuthentication to PERMISSIVE mode"
    echo "3) Switch PeerAuthentication to STRICT mode"
    echo "4) Switch PeerAuthentication to DISABLE mode"
    echo "5) Apply Workload-Specific mTLS Policy"
    echo "6) Run mTLS Verification Tests"
    echo "7) Check Pod & Policy Status"
    echo "8) Exit"
    echo "=========================================="
    read -p "Select an option [1-8]: " choice

    case $choice in
        1) deploy_all ;;
        2) set_mtls_mode "permissive" ;;
        3) set_mtls_mode "strict" ;;
        4) set_mtls_mode "disable" ;;
        5) set_mtls_mode "workload" ;;
        6) ./scripts/test-mtls.sh ;;
        7)
            echo "📋 Current PeerAuthentication policies:"
            kubectl get peerauthentication -n "$NAMESPACE"
            echo ""
            echo "📋 Pods in $NAMESPACE:"
            kubectl get pods -n "$NAMESPACE" -o wide
            ;;
        8) exit 0 ;;
        *) echo "Invalid option"; show_menu ;;
    esac
}

case "$1" in
    "deploy") deploy_all ;;
    "permissive") set_mtls_mode "permissive" ;;
    "strict") set_mtls_mode "strict" ;;
    "disable") set_mtls_mode "disable" ;;
    "workload") set_mtls_mode "workload" ;;
    "status")
        kubectl get peerauthentication,destinationrule,virtualservice,pods -n "$NAMESPACE"
        ;;
    "menu"|"")
        if [ -t 0 ]; then
            show_menu
        else
            deploy_all
        fi
        ;;
    *)
        echo "Usage: $0 {deploy|permissive|strict|disable|workload|status|menu}"
        exit 1
        ;;
esac
