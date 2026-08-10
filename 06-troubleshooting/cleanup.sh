#!/bin/bash
set -e

echo ""
echo "╔════════════════════════════════════════════════════════════╗"
echo "║   Cleaning Up Troubleshooting Workshop Environment        ║"
echo "╚════════════════════════════════════════════════════════════╝"
echo ""

echo "Deleting Kind clusters..."
kind delete cluster --name cluster1 2>/dev/null || true
kind delete cluster --name cluster2 2>/dev/null || true

echo ""
echo "✅ Cleanup complete! All clusters have been removed."
echo ""
