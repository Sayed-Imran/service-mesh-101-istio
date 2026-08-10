#!/bin/bash

# Deployment script for Istio Observability Demo

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$SCRIPT_DIR"

echo "🚀 Starting Istio Observability Demo Deployment..."

# Colors for output formatting
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

info()  { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error() { echo -e "${RED}[ERROR]${NC} $*"; exit 1; }

# Check required binaries
check_prerequisites() {
    info "Checking prerequisites..."
    for cmd in kubectl kind istioctl; do
        if ! command -v "$cmd" &> /dev/null; then
            error "'$cmd' is not installed or not in PATH."
        fi
    done
    info "✅ Prerequisites check passed (kubectl, kind, istioctl available)"
}

# Create Kind cluster if missing
create_kind_cluster() {
    info "Checking for Kind cluster 'cluster1'..."
    if kind get clusters 2>/dev/null | grep -q "^cluster1$"; then
        info "✅ Kind cluster 'cluster1' already exists"
    else
        info "📦 Creating Kind cluster 'cluster1' using infrastructure/kind/kind-config.yaml..."
        kind create cluster --config infrastructure/kind/kind-config.yaml
        info "✅ Kind cluster 'cluster1' created"
    fi
    kubectl config use-context kind-cluster1 &>/dev/null || true
    
    info "Waiting for cluster nodes to be Ready..."
    kubectl wait --for=condition=Ready nodes --all --timeout=120s
}

# Install Istio
install_istio() {
    info "Installing / Updating Istio with infrastructure/istio/istio.yaml..."
    istioctl install -f infrastructure/istio/istio.yaml -y
    info "✅ Istio installed successfully"

}

# Install Prometheus addon
install_prometheus() {
    info "Installing Prometheus addon from Istio release-1.30 samples..."
    kubectl apply -f https://raw.githubusercontent.com/istio/istio/release-1.30/samples/addons/prometheus.yaml
    info "✅ Prometheus addon applied"

    info "✅ Prometheus installation finished"
}

# Install Grafana addon and patch to NodePort
install_grafana() {
    info "Installing Grafana addon from Istio release-1.30 samples..."
    kubectl apply -f https://raw.githubusercontent.com/istio/istio/release-1.30/samples/addons/grafana.yaml
    info "✅ Grafana addon applied"

    info "Exposing Grafana service over NodePort 30002 (mapped to host port 3000)..."
    kubectl patch service grafana -n istio-system --type='json' -p='[
      {"op": "replace", "path": "/spec/type", "value": "NodePort"},
      {"op": "replace", "path": "/spec/ports/0/nodePort", "value": 30002}
    ]' || kubectl patch service grafana -n istio-system -p '{"spec": {"type": "NodePort", "ports": [{"name": "service", "port": 3000, "nodePort": 30002}]}}'
    info "✅ Grafana service exposed on NodePort 30002"
    info "✅ Grafana installation finished"
}

# Install Kiali addon and patch to NodePort
install_kiali() {
    info "Installing Kiali addon from Istio release-1.30 samples..."
    kubectl apply -f https://raw.githubusercontent.com/istio/istio/release-1.30/samples/addons/kiali.yaml
    info "✅ Kiali addon applied"

    info "Exposing Kiali service over NodePort 30001 (mapped to host port 20001)..."
    kubectl patch service kiali -n istio-system --type='json' -p='[
      {"op": "replace", "path": "/spec/type", "value": "NodePort"},
      {"op": "replace", "path": "/spec/ports/0/nodePort", "value": 30001}
    ]' || kubectl patch service kiali -n istio-system -p '{"spec": {"type": "NodePort", "ports": [{"name": "http", "port": 20001, "nodePort": 30001}]}}'
    info "✅ Kiali service exposed on NodePort 30001"
    info "✅ Kiali installation finished"
}

# Deploy sample application (simple-buy)
deploy_sample_app() {
    info "Deploying sample application (simple-buy) via Kustomize..."
    kubectl apply -k sample-app/
    info "✅ Sample app manifests applied"
    info "✅ Sample application deployment finished"
}

# Complete setup workflow
deploy_all() {
    check_prerequisites
    create_kind_cluster
    install_istio
    install_prometheus
    install_grafana
    install_kiali
    deploy_sample_app

    echo ""
    info "🎉 Istio Observability Deployment Completed Successfully!"
    info "🔗 Kiali Dashboard:   http://localhost:20001"
    info "🔗 Grafana Dashboard: http://localhost:3000"
    info "🔗 Sample App:        http://localhost"
    info "💡 Alternative: Run 'istioctl dashboard kiali' or 'istioctl dashboard grafana'"
}

# Show status of observability components and sample app
show_status() {
    echo "📊 Current Observability Status (istio-system)"
    echo "=================================================="
    kubectl get pods,services -n istio-system
    echo ""
    echo "📊 Current Sample App Status (simple-buy)"
    echo "=================================================="
    kubectl get pods,services -n simple-buy 2>/dev/null || echo "Namespace simple-buy not found"
}

# Open Kiali dashboard helper
launch_kiali_dashboard() {
    info "Opening Kiali dashboard..."
    istioctl dashboard kiali
}

# Interactive CLI menu
show_menu() {
    echo "=========================================="
    echo "    Istio Observability Demo Menu        "
    echo "=========================================="
    echo "1) Full Deploy (Kind + Istio + Addons + Sample App)"
    echo "2) Deploy Sample App (simple-buy)"
    echo "3) Install / Update Prometheus Addon"
    echo "4) Install / Update Grafana Addon"
    echo "5) Install / Update Kiali Addon"
    echo "6) Open Kiali Dashboard"
    echo "7) Check Status"
    echo "8) Exit"
    echo "=========================================="
    read -p "Select an option [1-8]: " choice

    case $choice in
        1) deploy_all ;;
        2) deploy_sample_app ;;
        3) install_prometheus ;;
        4) install_grafana ;;
        5) install_kiali ;;
        6) launch_kiali_dashboard ;;
        7) show_status ;;
        8) exit 0 ;;
        *) warn "Invalid option"; show_menu ;;
    esac
}

case "${1:-}" in
    "deploy")
        deploy_all
        ;;
    "app")
        deploy_sample_app
        ;;
    "prometheus")
        install_prometheus
        ;;
    "grafana")
        install_grafana
        ;;
    "kiali")
        install_kiali
        ;;
    "dashboard")
        launch_kiali_dashboard
        ;;
    "status")
        show_status
        ;;
    "menu"|"")
        if [ -t 0 ]; then
            show_menu
        else
            deploy_all
        fi
        ;;
    *)
        echo "Usage: $0 {deploy|app|prometheus|grafana|kiali|dashboard|status|menu}"
        exit 1
        ;;
esac
