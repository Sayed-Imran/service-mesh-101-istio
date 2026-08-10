# Istio Mutual TLS (mTLS) Workshop Module

This module demonstrates **Istio Mutual TLS (mTLS)** capabilities, detailing how Istio automatically secures service-to-service communication with transparent encryption, SPIFFE identities, and granular `PeerAuthentication` policies (`PERMISSIVE`, `STRICT`, and `DISABLE`).

---

## 💡 Overview

In modern cloud-native architectures, securing microservices communication is mandatory (Zero-Trust Security). **Mutual TLS (mTLS)** ensures that:
- **Authentication**: Both client and server sidecars verify each other's identity using X.509 certificates.
- **Encryption**: All data in transit is encrypted with TLS 1.3/1.2.
- **Authorization Base**: Identity (SPIFFE ID) can be used as a principal in Istio `AuthorizationPolicy` rules.

Istio abstracts TLS certificate management completely:
- Istiod acts as a Certificate Authority (CA), issuing X.509 certificates via Envoy Secret Discovery Service (SDS).
- Auto mTLS automatically upgrades plaintext traffic between sidecars to mTLS.
- `PeerAuthentication` controls server-side TLS enforcement (`PERMISSIVE` vs `STRICT`).

---

## 🏗️ Architecture

```
                                  ┌──────────────────────────┐
                                  │      Istiod (CA)         │
                                  │   Issues SPIFFE X.509    │
                                  └────────────┬─────────────┘
                                               │ SDS (gRPC)
                                 ┌─────────────┴─────────────┐
                                 ▼                           ▼
                    ┌──────────────────────────┐   ┌──────────────────────────┐
                    │    sleep-mesh-client     │   │      movie-backend       │
                    │   (Sidecar Injected)     │   │    (Sidecar Injected)    │
                    │                          │   │                          │
                    │  spiffe://cluster.local/ │   │  spiffe://cluster.local/ │
                    │   ns/mtls-demo/sa/default│   │   ns/mtls-demo/sa/default│
                    └────────────┬─────────────┘   └────────────▲─────────────┘
                                 │                              │
                                 │      mTLS Encrypted Tunnel   │
                                 └──────────────────────────────┘
                                 (Certificates validated both ways)

                                 ─────────────────────────────────

                                 ┌──────────────────────────┐
                                 │ legacy-client-no-sidecar │
                                 │   (No Istio Sidecar)     │
                                 └────────────┬─────────────┘
                                              │
                                              │ Plaintext Request
                                              ▼
                                 ┌──────────────────────────┐
                                 │      movie-backend       │
                                 │  PERMISSIVE -> Allowed   │
                                 │  STRICT     -> Rejected  │
                                 └──────────────────────────┘
```

---

## 🔑 Key Configurations

### 1. PeerAuthentication PERMISSIVE Mode (`manifests/istio/peer-auth-permissive.yaml`)

Accepts **both** mTLS and plaintext traffic (ideal for mesh migration):

```yaml
apiVersion: security.istio.io/v1
kind: PeerAuthentication
metadata:
  name: default
  namespace: mtls-demo
spec:
  mtls:
    mode: PERMISSIVE
```

### 2. PeerAuthentication STRICT Mode (`manifests/istio/peer-auth-strict.yaml`)

Enforces **mTLS strictly**; plaintext calls are rejected immediately:

```yaml
apiVersion: security.istio.io/v1
kind: PeerAuthentication
metadata:
  name: default
  namespace: mtls-demo
spec:
  mtls:
    mode: STRICT
```

### 3. Workload & Port-Level PeerAuthentication (`manifests/istio/peer-auth-workload.yaml`)

Applies strict mTLS rules only to `movie-backend` on port 8000:

```yaml
apiVersion: security.istio.io/v1
kind: PeerAuthentication
metadata:
  name: backend-strict-mtls
  namespace: mtls-demo
spec:
  selector:
    matchLabels:
      app: movie-backend
  mtls:
    mode: STRICT
  portLevelMtls:
    8000:
      mode: STRICT
```

---

## 📁 Directory Structure

```
mTLS/
├── infrastructure/                   # Infrastructure configuration
│   ├── kind/
│   │   └── kind-config.yaml          # Kind cluster config (80/443 port mappings)
│   └── istio/
│       └── istio.yaml                # Istio profile configuration
├── manifests/                        # Kubernetes & Istio manifests
│   ├── base/                         # Base application workloads
│   │   ├── namespace.yaml            # mtls-demo namespace (injection enabled)
│   │   ├── deployment-v1.yaml        # Movie backend deployment
│   │   ├── service.yaml              # Movie backend service
│   │   ├── frontend.yaml             # Movie frontend deployment & service
│   │   ├── sleep-mesh-client.yaml    # Injected sleep client pod
│   │   └── legacy-client-no-sidecar.yaml # Legacy pod without sidecar proxy
│   └── istio/                        # Istio mTLS and routing policies
│       ├── gateway.yaml              # Istio Gateway configuration
│       ├── virtual-service.yaml      # Routing VirtualService
│       ├── destination-rule.yaml     # DestinationRule with ISTIO_MUTUAL
│       ├── peer-auth-permissive.yaml # PERMISSIVE mTLS policy
│       ├── peer-auth-strict.yaml     # STRICT mTLS policy
│       ├── peer-auth-disable.yaml    # DISABLE mTLS policy
│       └── peer-auth-workload.yaml   # Workload/port level policy
├── scripts/                          # Automation and validation scripts
│   ├── deploy.sh                     # Deployment and mode switcher script
│   ├── test-mtls.sh                  # Automated mTLS test verification script
│   └── cleanup.sh                    # Resource cleanup script
├── docs/                             # Deep-dive guides
│   ├── MTLS_CONCEPTS.md              # In-depth concepts & architecture guide
│   └── TROUBLESHOOTING.md           # Troubleshooting & debugging manual
└── README.md                         # Module documentation
```

---

## 🚀 Quick Start & Interactive Demo

### 1. Deploy the Complete Demo
Run the deployment script to create the Kind cluster, install Istio, deploy workloads, and set initial `PERMISSIVE` mTLS mode:

```bash
./scripts/deploy.sh deploy
```
*(Or launch the interactive CLI menu using `./scripts/deploy.sh`)*

### 2. Verify mTLS in PERMISSIVE Mode
In `PERMISSIVE` mode, both mesh clients (with sidecars) and legacy clients (without sidecars) can reach the backend:

```bash
./scripts/test-mtls.sh
```

**Expected Output:**
- **Mesh Client -> Backend**: `200 OK` (using mTLS)
- **Legacy Client -> Backend**: `200 OK` (using Plaintext)

### 3. Switch to STRICT mTLS Mode
Enforce zero-trust security across the namespace:

```bash
./scripts/deploy.sh strict
```

Now re-run verification:
```bash
./scripts/test-mtls.sh
```

**Expected Output:**
- **Mesh Client -> Backend**: `200 OK` (succeeds over mTLS)
- **Legacy Client -> Backend**: `curl: (56) Recv failure: Connection reset by peer` (rejected due to missing TLS client certificate!)

### 4. Switch to Workload-Specific mTLS Mode
Apply strict mTLS specifically to `movie-backend` on port 8000:

```bash
./scripts/deploy.sh workload
```

### 5. Inspect SPIFFE Certificates
View active X.509 TLS certificates issued by Istiod:

```bash
istioctl proxy-config secret $(kubectl get pod -n mtls-demo -l app=sleep-mesh-client -o jsonpath='{.items[0].metadata.name}').mtls-demo
```

---

## 📚 Documentation & Guides

- [Istio mTLS Concepts & Architecture](docs/MTLS_CONCEPTS.md)
- [mTLS Troubleshooting & Debugging Guide](docs/TROUBLESHOOTING.md)

---

## 🧹 Cleanup

To clean up all deployed Kubernetes resources and namespace:

```bash
./scripts/cleanup.sh
```

To also delete the Kind cluster:
```bash
./scripts/cleanup.sh all
```
