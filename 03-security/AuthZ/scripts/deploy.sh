#!/bin/bash

# Deployment script for Istio External Authorization (AuthZ) demo

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$SCRIPT_DIR"

echo "🚀 Starting Istio External Authorization (AuthZ) Demo Deployment..."

NAMESPACE="authz-demo"

# Check if kubectl is available
if ! command -v kubectl &> /dev/null; then
    echo "❌ kubectl is not installed or not in PATH"
    exit 1
fi

# Check if kind is available
if ! command -v kind &> /dev/null; then
    echo "❌ kind is not installed or not in PATH"
    exit 1
fi

# Check if istioctl is available
if ! command -v istioctl &> /dev/null; then
    echo "❌ istioctl is not installed or not in PATH"
    exit 1
fi

# Function to create Kind cluster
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

# Function to install Istio with ExtensionProvider (ext-authz)
install_istio() {
    echo "🔍 Installing / Updating Istio with External Authz Provider..."
    istioctl install -f infrastructure/istio/istio.yaml -y
    echo "✅ Istio with ext-authz extension provider configured successfully"
}

# Function to create namespace
create_namespace() {
    if kubectl get namespace "$NAMESPACE" &>/dev/null; then
        echo "✅ Namespace $NAMESPACE already exists"
    else
        echo "📦 Creating namespace $NAMESPACE..."
        kubectl apply -f manifests/base/namespace.yaml
        echo "✅ Created namespace $NAMESPACE"
    fi
    echo "🏷️  Enabling Istio injection for namespace: $NAMESPACE..."
    kubectl label namespace "$NAMESPACE" istio-injection=enabled --overwrite
}

# Function to create TMDB API key secret
create_secret() {
    if ! kubectl get namespace "$NAMESPACE" &>/dev/null; then
        echo "⚠️ Namespace doesn't exist yet"
        return 0
    fi
    
    if kubectl get secret tmdb-api-key -n "$NAMESPACE" &>/dev/null; then
        echo "✅ TMDB API key secret already exists"
    else
        read -p "Enter your TMDB API key (or press Enter to use a dummy key): " api_key
        api_key=${api_key:-"dummy_api_key_for_demo"}
        kubectl create secret generic tmdb-api-key \
            --from-literal=TMDB_API_KEY="$api_key" \
            -n "$NAMESPACE"
        echo "✅ Created TMDB API key secret"
    fi
}

# Function to deploy resources
deploy_resources() {
    echo "📦 Checking Kind cluster..."
    create_kind_cluster

    echo "📦 Installing Istio with ext-authz mesh configuration..."
    install_istio

    echo "📦 Creating namespace..."
    create_namespace
    
    echo "📦 Creating secret..."
    create_secret

    echo "📦 Deploying External Authorization Server (FastAPI)..."
    kubectl apply -f ext-auth-server/deploy.yaml
    
    echo "📦 Deploying frontend & backend workloads..."
    kubectl apply -f manifests/base/frontend.yaml
    kubectl apply -f manifests/base/deployment-v1.yaml
    kubectl apply -f manifests/base/service.yaml
    
    echo "📦 Deploying Istio networking components..."
    kubectl apply -f manifests/istio/gateway.yaml
    kubectl apply -f manifests/istio/destination-rule.yaml
    kubectl apply -f manifests/istio/virtual-service.yaml

    echo "📦 Deploying Istio AuthorizationPolicy (CUSTOM action -> ext-authz)..."
    kubectl apply -f manifests/istio/authz-policy.yaml
    
    echo "📦 Deploying configuration maps..."
    kubectl apply -f manifests/base/configmap.yaml
    
    echo "⏳ Waiting for deployments to be ready..."
    kubectl wait --for=condition=available --timeout=300s deployment/ext-auth-server -n "$NAMESPACE" || echo "⚠️ ext-auth-server timeout"
    kubectl wait --for=condition=available --timeout=300s deployment/movie-frontend -n "$NAMESPACE" || echo "⚠️ Frontend deployment timeout"
    kubectl wait --for=condition=available --timeout=300s deployment/movie-backend-v1 -n "$NAMESPACE" || echo "⚠️ Backend v1 deployment timeout"
    
    echo "✅ All deployments are ready!"
    echo "🔒 External Authorization Active: Requests to /api/ require 'role: admin' header!"
}

# Function to show status
show_status() {
    echo "📊 Current Status ($NAMESPACE)"
    echo "=========================================="
    echo "External Auth Pods:"
    kubectl get pods -l app=ext-auth-server -n "$NAMESPACE"
    echo ""
    echo "Workload Pods:"
    kubectl get pods -l app=movie-backend,app=movie-frontend -n "$NAMESPACE"
    echo ""
    echo "Authorization Policies:"
    kubectl get authorizationpolicies -n "$NAMESPACE"
}

# Function to get ingress URL
get_ingress_url() {
    echo "🌐 Getting Ingress URL..."
    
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
        echo "🔗 Frontend URL: http://$INGRESS_HOST:$INGRESS_PORT"
        echo "🔗 Protected API URL: http://$INGRESS_HOST:$INGRESS_PORT/api/"
        echo ""
        echo "🔒 Test Authorization Commands:"
        echo "  - Unauthorized (401): curl -i http://$INGRESS_HOST:$INGRESS_PORT/api/"
        echo "  - Authorized (200):   curl -i -H 'role: admin' http://$INGRESS_HOST:$INGRESS_PORT/api/"
    else
        echo "❌ Could not determine ingress URL"
        echo "Try: kubectl port-forward -n istio-system service/istio-ingressgateway 8080:80"
    fi
}

# Function to generate test traffic
generate_traffic() {
    echo "🔄 Testing External Authorization logic..."
    ./scripts/test-traffic.sh test 5
}

# Interactive Menu
show_menu() {
    echo ""
    echo "🎛️ External AuthZ Demo Menu"
    echo "=============================="
    echo "1. Deploy all resources (Kind, Istio, FastAPI Auth Server, App & AuthZ Policy)"
    echo "2. Apply / Reset Authorization Policy"
    echo "3. Show current status"
    echo "4. Get ingress URL & curl commands"
    echo "5. Run test traffic (200 OK vs 401 Unauthorized)"
    echo "6. Cleanup resources"
    echo "0. Exit"
    echo ""
}

# Process options
if [ "$#" -gt 0 ]; then
    case "$1" in
        deploy)
            deploy_resources
            ;;
        status)
            show_status
            ;;
        url)
            get_ingress_url
            ;;
        test)
            generate_traffic
            ;;
        cleanup)
            ./scripts/cleanup.sh
            ;;
        *)
            echo "Usage: $0 [deploy|status|url|test|cleanup]"
            exit 1
            ;;
    esac
else
    while true; do
        show_menu
        read -p "Choose an option (0-6): " choice
        case $choice in
            1)
                deploy_resources
                ;;
            2)
                kubectl apply -f manifests/istio/authz-policy.yaml
                echo "✅ Applied Authorization Policy"
                ;;
            3)
                show_status
                ;;
            4)
                get_ingress_url
                ;;
            5)
                generate_traffic
                ;;
            6)
                ./scripts/cleanup.sh
                ;;
            0)
                echo "Goodbye! 👋"
                exit 0
                ;;
            *)
                echo "❌ Invalid option"
                ;;
        esac
    done
fi
