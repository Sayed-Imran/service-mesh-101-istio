# 01 — Introduction to Istio

Set up a local Kubernetes cluster with Istio installed — everything you need to start experimenting with the service mesh.

## What's Inside

```
01-intro/
├── infrastructure/
│   ├── kind/kind-config.yaml    # Kind cluster (single control-plane node, port 80 → 30000)
│   └── istio/istio.yaml         # IstioOperator — ingress gateway as NodePort
├── manifests/
│   └── ns.yaml                  # Creates the "workshop" namespace
└── scripts/
    └── run.sh                   # One-command setup script
```

## Prerequisites

| Tool | Purpose |
|------|---------|
| [kind](https://kind.sigs.k8s.io/) | Local Kubernetes cluster |
| [kubectl](https://kubernetes.io/docs/tasks/tools/) | Kubernetes CLI |
| [istioctl](https://istio.io/latest/docs/setup/getting-started/#download) | Istio CLI |

## Quick Start

```bash
./scripts/run.sh
```

The script will:
1. Create a Kind cluster named **cluster1**
2. Install Istio with a **NodePort** ingress gateway (accessible on `localhost:80`)
3. Apply the workshop manifests (namespace)

## Sidecar Injection

Label the namespace to automatically inject the Istio sidecar proxy into every new pod:

```bash
kubectl label namespace <namespace> istio-injection=enabled
```

Restart existing deployments to pick up the sidecar:

```bash
kubectl rollout restart deployment <deployment-name> -n <namespace>
```

## Cleanup

```bash
kind delete cluster --name cluster1
```
