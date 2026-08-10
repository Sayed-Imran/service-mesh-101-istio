# Istio Traffic Mirroring (Shadowing) Demo

This demo showcases Istio's traffic mirroring capabilities by duplicating live incoming traffic from Version 1 (V1) of a movie backend application to Version 2 (V2) without impacting the production response or latency.

## Overview

Traffic mirroring (shadowing) allows organizations to send a copy of live production traffic to a mirrored service. Key benefits include:

- **Zero Production Impact**: Mirrored requests occur out-of-band; responses from the mirrored service are discarded and errors in V2 do not affect live users.
- **Production Validation**: Test new versions against real production workloads, headers, and traffic patterns before cutover.
- **Performance & Load Testing**: Evaluate memory, CPU, and throughput requirements of upcoming software releases under real conditions.

## Architecture

```
┌─────────────────┐    ┌──────────────────┐    ┌─────────────────┐
│                 │    │                  │    │                 │
│   Istio Gateway │────┤  VirtualService  │────┤ DestinationRule │
│                 │    │                  │    │                 │
└─────────────────┘    └──────────────────┘    └─────────────────┘
                                │
                        ┌───────┴───────┐
             100% Live  │               │ Mirrored Copy (Shadowed)
             Traffic    ▼               ▼
             ┌───────────────┐       ┌───────────────┐
             │  Backend V1   │       │  Backend V2   │
             │ (Bollywood)   │       │ (Hollywood)   │
             └───────────────┘       └───────────────┘
```

## Key Configuration

### DestinationRule (`manifests/istio/destination-rule.yaml`)

Defines the `v1` and `v2` subsets for host `movie-backend`:

```yaml
apiVersion: networking.istio.io/v1
kind: DestinationRule
metadata:
  name: movie-backend
  namespace: traffic-mirroring-demo
spec:
  host: movie-backend
  subsets:
    - name: v1
      labels:
        version: v1
    - name: v2
      labels:
        version: v2
```

### VirtualService (`manifests/istio/virtual-service-mirror.yaml`)

Routes 100% of live traffic to `v1` and mirrors 100% of the traffic to `v2`:

```yaml
apiVersion: networking.istio.io/v1
kind: VirtualService
metadata:
  name: movie-backend
  namespace: traffic-mirroring-demo
spec:
  hosts:
    - "*"
  gateways:
    - istio-gateway
  http:
    - match:
        - uri:
            prefix: /api/
      rewrite:
        uri: /
      route:
        - destination:
            host: movie-backend
            subset: v1
          weight: 100
      mirror:
        host: movie-backend
        subset: v2
      mirrorPercentage:
        value: 100.0
```

## Directory Structure

```
traffic-mirroring/
├── manifests/                        # All Kubernetes & Istio YAML resources
│   ├── base/                         # Core Kubernetes workloads & services
│   │   ├── namespace.yaml            # Target namespace definition (traffic-mirroring-demo)
│   │   ├── frontend.yaml             # Frontend UI deployment & service
│   │   ├── deployment-v1.yaml        # Backend V1 deployment (Bollywood)
│   │   ├── deployment-v2.yaml        # Backend V2 deployment (Hollywood)
│   │   └── service.yaml              # Backend Kubernetes service
│   └── istio/                        # Istio Traffic Management resources
│       ├── gateway.yaml              # Istio Gateway definition
│       ├── destination-rule.yaml     # DestinationRule defining v1 & v2 subsets
│       └── virtual-service-mirror.yaml # Traffic mirroring VirtualService configuration
├── infrastructure/                   # Cluster & Mesh setup configurations
│   ├── kind/
│   │   └── kind-config.yaml          # Kind cluster topology config
│   └── istio/
│       └── istio.yaml                # IstioOperator installation profile
├── scripts/                          # Operational & testing scripts
│   ├── deploy.sh                     # Interactive deployment & management script
│   ├── cleanup.sh                    # Resource cleanup script
│   └── test-traffic.sh               # Traffic mirroring test script
└── README.md                         # Project documentation
```

## Quick Start

1. **Deploy the Environment & Resources**:
   ```bash
   ./scripts/deploy.sh deploy
   # Or run interactive menu:
   ./scripts/deploy.sh
   ```

2. **Verify Traffic Mirroring**:
   ```bash
   ./scripts/test-traffic.sh test 10
   ```

3. **Cleanup**:
   ```bash
   ./scripts/cleanup.sh
   ```
