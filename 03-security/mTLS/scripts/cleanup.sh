#!/bin/bash

# Cleanup script for Istio mTLS demo

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$SCRIPT_DIR"

NAMESPACE="mtls-demo"

echo "🧹 Cleaning up Istio Mutual TLS (mTLS) Demo Resources..."

cleanup_resources() {
    echo "Removing Kubernetes resources in $NAMESPACE..."

    kubectl delete -f manifests/istio/peer-auth-workload.yaml --ignore-not-found=true
    kubectl delete -f manifests/istio/peer-auth-disable.yaml --ignore-not-found=true
    kubectl delete -f manifests/istio/peer-auth-strict.yaml --ignore-not-found=true
    kubectl delete -f manifests/istio/peer-auth-permissive.yaml --ignore-not-found=true
    kubectl delete -f manifests/istio/virtual-service.yaml --ignore-not-found=true
    kubectl delete -f manifests/istio/destination-rule.yaml --ignore-not-found=true
    kubectl delete -f manifests/istio/gateway.yaml --ignore-not-found=true

    kubectl delete -f manifests/base/legacy-client-no-sidecar.yaml --ignore-not-found=true
    kubectl delete -f manifests/base/sleep-mesh-client.yaml --ignore-not-found=true
    kubectl delete -f manifests/base/frontend.yaml --ignore-not-found=true
    kubectl delete -f manifests/base/deployment-v1.yaml --ignore-not-found=true
    kubectl delete -f manifests/base/service.yaml --ignore-not-found=true

    kubectl delete secret tmdb-api-key -n "$NAMESPACE" --ignore-not-found=true
    kubectl delete namespace "$NAMESPACE" --ignore-not-found=true

    echo "✅ All resources in $NAMESPACE cleaned up successfully!"
}

delete_kind_cluster() {
    if command -v kind &>/dev/null && kind get clusters 2>/dev/null | grep -q "^cluster1$"; then
        echo "🔥 Deleting Kind cluster 'cluster1'..."
        kind delete cluster --name cluster1
        echo "✅ Kind cluster deleted"
    else
        echo "ℹ️  Kind cluster 'cluster1' does not exist."
    fi
}

verify_cleanup() {
    echo "🔍 Verifying cleanup..."
    if kubectl get namespace "$NAMESPACE" &>/dev/null; then
        echo "⚠️ Namespace $NAMESPACE still exists"
    else
        echo "✅ Namespace $NAMESPACE successfully removed"
    fi
}

case "$1" in
    "verify"|"check")
        verify_cleanup
        ;;
    "cluster")
        delete_kind_cluster
        ;;
    "all")
        cleanup_resources
        delete_kind_cluster
        verify_cleanup
        ;;
    "force")
        echo "🚨 Force cleanup - removing all resources"
        cleanup_resources
        verify_cleanup
        ;;
    *)
        echo "This will remove all mTLS demo resources."
        read -p "Are you sure you want to continue? (y/N): " -n 1 -r
        echo
        if [[ $REPLY =~ ^[Yy]$ ]]; then
            cleanup_resources
            verify_cleanup
            read -p "Do you also want to delete the Kind cluster 'cluster1'? (y/N): " -n 1 -r
            echo
            if [[ $REPLY =~ ^[Yy]$ ]]; then
                delete_kind_cluster
            fi
        else
            echo "Cleanup cancelled."
        fi
        ;;
esac

echo "🏁 Cleanup process completed!"
