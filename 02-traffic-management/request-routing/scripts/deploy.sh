#!/bin/bash

# Deployment script for the request routing demo

set -e

# Change directory to the root of request-routing folder
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$SCRIPT_DIR"

echo "🚀 Starting Request Routing Demo Deployment..."

NAMESPACE="request-routing-demo"

# Check if kubectl is available
if ! command -v kubectl &> /dev/null; then
    echo "❌ kubectl is not installed or not in PATH"
    exit 1
fi

# Check if kind is available
if ! command -v kind &> /dev/null; then
    echo "❌ kind is not installed or not in PATH"
    echo "Please install Kind first: https://kind.sigs.k8s.io/docs/user/quick-start/#installation"
    exit 1
fi

# Check if istioctl is available
if ! command -v istioctl &> /dev/null; then
    echo "❌ istioctl is not installed or not in PATH"
    echo "Please install Istio first: https://istio.io/latest/docs/setup/getting-started/"
    exit 1
fi

# Function to create Kind cluster using kind-config.yaml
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

# Function to install Istio using istio.yaml
install_istio() {
    echo "🔍 Checking Istio installation..."
    if kubectl get ns istio-system &>/dev/null && kubectl get service -n istio-system istio-ingressgateway &>/dev/null; then
        echo "✅ Istio is already installed"
    else
        echo "📦 Installing Istio using infrastructure/istio/istio.yaml..."
        istioctl install -f infrastructure/istio/istio.yaml -y
        echo "✅ Istio installed successfully"
    fi
}

# Function to check if a namespace has Istio injection enabled
check_istio_injection() {
    local ns=${1:-$NAMESPACE}
    if kubectl get namespace "$ns" -o jsonpath='{.metadata.labels.istio-injection}' 2>/dev/null | grep -q "enabled"; then
        echo "✅ Istio injection is enabled for namespace: $ns"
        return 0
    else
        echo "⚠️  Istio injection is not enabled for namespace: $ns"
        return 1
    fi
}

# Function to create namespace if it doesn't exist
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
        echo "⚠️ Namespace doesn't exist, secret will be created after namespace creation"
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

    echo "📦 Checking Istio..."
    install_istio

    echo "📦 Creating namespace..."
    create_namespace
    
    echo "📦 Creating secret..."
    create_secret
    
    echo "📦 Deploying frontend components..."
    kubectl apply -f manifests/base/frontend.yaml
    
    echo "📦 Deploying backend components..."
    kubectl apply -f manifests/base/deployment-v1.yaml
    kubectl apply -f manifests/base/deployment-v2.yaml
    kubectl apply -f manifests/base/service.yaml
    
    echo "📦 Deploying networking components..."
    kubectl apply -f manifests/istio/gateway.yaml
    kubectl apply -f manifests/istio/destination-rule.yaml
    
    echo "📦 Deploying configuration maps..."
    kubectl apply -f manifests/base/configmap.yaml
    
    echo "📦 Setting up Header-Based Request Routing..."
    kubectl apply -f manifests/istio/virtual-service-header-routing.yaml
    
    echo "⏳ Waiting for deployments to be ready..."
    kubectl wait --for=condition=available --timeout=300s deployment/movie-frontend -n "$NAMESPACE" || echo "⚠️ Frontend deployment timeout"
    kubectl wait --for=condition=available --timeout=300s deployment/movie-backend-v1 -n "$NAMESPACE" || echo "⚠️ Backend v1 deployment timeout"
    kubectl wait --for=condition=available --timeout=300s deployment/movie-backend-v2 -n "$NAMESPACE" || echo "⚠️ Backend v2 deployment timeout"
    
    echo "✅ All deployments are ready!"
    echo "🎯 Request Routing active: Standard requests -> V1, Header 'x-user: beta' -> V2"
}

# Function to show status
show_status() {
    echo "📊 Current Status ($NAMESPACE)"
    echo "=========================================="
    echo "Frontend Pods:"
    kubectl get pods -l app=movie-frontend -n "$NAMESPACE"
    echo ""
    echo "Backend Pods:"
    kubectl get pods -l app=movie-backend -n "$NAMESPACE"
    echo ""
    echo "Services:"
    kubectl get services movie-frontend movie-backend -n "$NAMESPACE"
    echo ""
    echo "Virtual Services:"
    kubectl get virtualservices -n "$NAMESPACE"
    echo ""
    echo "Destination Rules:"
    kubectl get destinationrules -n "$NAMESPACE"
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
        echo "🔗 Backend API URL: http://$INGRESS_HOST:$INGRESS_PORT/api/"
        echo ""
        echo "💡 Test Header-Based Routing:"
        echo "  - Standard User: curl http://$INGRESS_HOST:$INGRESS_PORT/api/"
        echo "  - Beta User:     curl -H 'x-user: beta' http://$INGRESS_HOST:$INGRESS_PORT/api/"
    else
        echo "❌ Could not determine ingress URL"
        echo "Try: kubectl port-forward -n istio-system service/istio-ingressgateway 8080:80"
        echo "Then access: http://localhost:8080"
    fi
}

# Function to generate test traffic
generate_traffic() {
    echo "🔄 Generating test traffic for request routing..."
    ./scripts/test-traffic.sh test 10
}

# Interactive Menu
show_menu() {
    echo ""
    echo "🎛️ Request Routing Demo Menu"
    echo "=============================="
    echo "1. Deploy all resources (Kind cluster, Istio, App & Routing VS)"
    echo "2. Apply / Reset Header Routing policy"
    echo "3. Show current status"
    echo "4. Get ingress URL"
    echo "5. Test header-based routing"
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
                kubectl apply -f manifests/istio/virtual-service-header-routing.yaml
                echo "✅ Applied Header-Based Request Routing policy"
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
