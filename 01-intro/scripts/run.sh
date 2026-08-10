#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE_DIR="${SCRIPT_DIR}/.."

CLUSTER_NAME="cluster1"
KIND_CONFIG="${BASE_DIR}/infrastructure/kind/kind-config.yaml"
ISTIO_CONFIG="${BASE_DIR}/infrastructure/istio/istio.yaml"
MANIFESTS_DIR="${BASE_DIR}/manifests"

# --- Colors ---
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

info()  { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error() { echo -e "${RED}[ERROR]${NC} $*"; exit 1; }

# --- Pre-flight checks ---
for cmd in kind kubectl istioctl; do
  command -v "$cmd" &>/dev/null || error "'$cmd' is not installed. Please install it first."
done

# --- Create Kind cluster ---
if kind get clusters 2>/dev/null | grep -q "^${CLUSTER_NAME}$"; then
  warn "Kind cluster '${CLUSTER_NAME}' already exists — skipping creation."
else
  info "Creating Kind cluster '${CLUSTER_NAME}'..."
  kind create cluster --config "${KIND_CONFIG}"
fi

# --- Wait for the cluster to be ready ---
info "Waiting for cluster nodes to be Ready..."
kubectl wait --for=condition=Ready nodes --all --timeout=120s

# --- Install Istio ---
info "Installing Istio with custom IstioOperator profile..."
istioctl install -f "${ISTIO_CONFIG}" -y

# --- Wait for Istio components ---
info "Waiting for Istio pods in 'istio-system' to be ready..."
kubectl -n istio-system wait --for=condition=Ready pods --all --timeout=180s

# --- Apply workshop manifests ---
info "Applying workshop manifests from ${MANIFESTS_DIR}..."
kubectl apply -f "${MANIFESTS_DIR}/"

info "Done! Kind cluster '${CLUSTER_NAME}' is running with Istio installed."
