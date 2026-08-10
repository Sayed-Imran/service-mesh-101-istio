# Istio Troubleshooting Workshop

Master the art of diagnosing and fixing Istio service mesh configuration issues. This workshop uses the same multi-cluster environment as the [Multi-Cluster Workshop](../05-multi-cluster/) and provides **6 hands-on exercises** covering the most common Istio misconfigurations you'll encounter in production.

## Workshop Overview

Learn how to:
- Diagnose sidecar injection failures
- Fix VirtualService misconfigurations
- Troubleshoot mTLS and PeerAuthentication issues
- Resolve DestinationRule conflicts
- Debug cross-cluster connectivity problems
- Deep-dive into Envoy proxy internals using `istioctl`

## Architecture

This workshop runs on the same **multi-cluster** setup from `05-multi-cluster`:

```
┌─────────────── Cluster 1 (Primary) ───────────────┐     ┌──── Cluster 2 (Remote) ────┐
│                                                    │     │                             │
│  ┌──────────┐ ┌──────────┐ ┌──────────────────┐   │     │  ┌──────────────────────┐   │
│  │   Auth   │ │   Cart   │ │   Notification   │   │     │  │   Product Service    │   │
│  │ Service  │ │ Service  │ │     Service      │   │     │  │   (Remote)           │   │
│  └──────────┘ └──────────┘ └──────────────────┘   │     │  └──────────────────────┘   │
│  ┌──────────┐ ┌──────────┐                         │     │                             │
│  │  Order   │ │ Frontend │                         │     │                             │
│  │ Service  │ │ (Next.js)│                         │     │                             │
│  └──────────┘ └──────────┘                         │     │                             │
│                                                    │     │                             │
│  ┌────────────────────────────────────────────┐    │     │                             │
│  │  Infrastructure: PostgreSQL, Redis, RabbitMQ│    │     │                             │
│  └────────────────────────────────────────────┘    │     │                             │
│                                                    │     │                             │
│  ←─── East-West Gateway ──── mTLS tunnel ──────────┼─────┤── East-West Gateway ────→   │
└────────────────────────────────────────────────────┘     └─────────────────────────────┘
```

## Prerequisites

- Docker installed and running
- `kubectl` CLI tool
- `istioctl` CLI tool
- `kind` installed
- 8GB+ RAM available
- Completed environment setup (Step 0)

## Step 0: Environment Setup

Deploy the full multi-cluster environment with a single script:

```bash
./0-setup-clusters.sh
```

This sets up:
- Two Kind clusters with custom networking
- MetalLB for LoadBalancer support
- Istio in multi-primary mode with east-west gateways
- Remote secrets for cross-cluster discovery
- The Simple Buy application deployed across both clusters

> **⏱ Estimated time: 5-10 minutes** depending on image pull speed.

### Verify the Setup

```bash
# Check Cluster 1 pods
kubectl get pods -n simple-buy --context=kind-cluster1

# Check Cluster 2 pods
kubectl get pods -n simple-buy --context=kind-cluster2

# Check Istio proxy sync status
istioctl proxy-status --context=kind-cluster1
```

---

## Exercise 1: Sidecar Injection Issues

**Scenario**: A team deploys a new service but it can't communicate with other services in the mesh. The Envoy sidecar proxy isn't being injected.

### What's Broken

Two problems:
1. Namespace missing the `istio-injection: enabled` label
2. Deployment has `sidecar.istio.io/inject: "false"` annotation overriding namespace-level injection

### Step 1 — Apply the Broken Configuration

```bash
kubectl apply -f exercises/01-sidecar-injection/broken-namespace.yaml --context=kind-cluster1
kubectl apply -f exercises/01-sidecar-injection/broken-deployment.yaml --context=kind-cluster1
```

### Step 2 — Observe the Problem

```bash
# Check the pod — notice it has only 1 container (no sidecar)
kubectl get pods -n troubleshoot-ns --context=kind-cluster1

# The READY column should show 1/1 instead of 2/2
# (A pod WITH sidecar shows 2/2)
```

### Step 3 — Diagnose

```bash
# Check namespace labels
kubectl get namespace troubleshoot-ns --show-labels --context=kind-cluster1

# Use istioctl analyze to detect injection issues
istioctl analyze -n troubleshoot-ns --context=kind-cluster1

# Check pod annotations
kubectl get pod -n troubleshoot-ns -o jsonpath='{.items[0].metadata.annotations}' --context=kind-cluster1 | jq .
```

**What `istioctl analyze` tells you:**
- `IST0102`: Namespace not enabled for Istio injection
- The pod annotation `sidecar.istio.io/inject: "false"` also blocks injection

### Step 4 — Fix

```bash
# Fix 1: Add istio-injection label to namespace
kubectl apply -f exercises/01-sidecar-injection/fixed-namespace.yaml --context=kind-cluster1

# Fix 2: Remove the injection-disabling annotation from the deployment
kubectl apply -f exercises/01-sidecar-injection/fixed-deployment.yaml --context=kind-cluster1

# Restart the pod to trigger injection
kubectl rollout restart deployment test-app -n troubleshoot-ns --context=kind-cluster1
```

### Step 5 — Verify

```bash
# Pod should now show 2/2 READY (app container + istio-proxy)
kubectl get pods -n troubleshoot-ns --context=kind-cluster1

# Confirm sidecar is present
kubectl describe pod -n troubleshoot-ns -l app=test-app --context=kind-cluster1 | grep "istio-proxy"
```

### Key Takeaways

| Injection Level | Mechanism | Override Priority |
|---|---|---|
| Namespace | `istio-injection: enabled` label | Lowest |
| Pod | `sidecar.istio.io/inject` annotation | Highest |
| Global | `IstioOperator` values | Lowest |

> **💡 Tip**: Pod-level annotations always override namespace-level labels. Use `istioctl analyze` as your first diagnostic tool.

### Cleanup

```bash
kubectl delete namespace troubleshoot-ns --context=kind-cluster1
```

---

## Exercise 2: VirtualService Misconfigurations

**Scenario**: After deploying a routing change, the application returns 404 errors for all API routes. Traffic isn't reaching the backend services.

### What's Broken

Three problems in the VirtualService:
1. References a **non-existent gateway** (`non-existent-gateway`)
2. Uses **wrong service host names** (`authentication` instead of `auth`)
3. Uses **wrong port numbers** (`8080` instead of `8081`)

### Step 1 — Apply the Broken Configuration

```bash
# First, delete the working VirtualService
kubectl delete virtualservice simple-buy-routes -n simple-buy --context=kind-cluster1 2>/dev/null || true

# Apply the broken one
kubectl apply -f exercises/02-virtualservice-misconfig/broken-virtualservice.yaml --context=kind-cluster1
```

### Step 2 — Observe the Problem

```bash
# Try to access the auth endpoint — should get 404 or no response
curl -s http://localhost/api/auth/health 2>/dev/null || echo "Connection failed or 404"
```

### Step 3 — Diagnose

```bash
# istioctl analyze is your best friend here
istioctl analyze -n simple-buy --context=kind-cluster1

# Check what VirtualServices are configured
kubectl get virtualservices -n simple-buy --context=kind-cluster1 -o yaml

# Check what gateways exist
kubectl get gateways -n simple-buy --context=kind-cluster1

# Look at proxy routes for the ingress gateway
INGRESS_POD=$(kubectl get pods -n istio-system -l app=istio-ingressgateway --context=kind-cluster1 -o jsonpath='{.items[0].metadata.name}')
istioctl proxy-config routes $INGRESS_POD -n istio-system --context=kind-cluster1
```

**What `istioctl analyze` tells you:**
- `IST0101`: Referenced gateway `non-existent-gateway` not found
- `IST0134`: The host `authentication.simple-buy.svc.cluster.local` was not found

### Step 4 — Fix

```bash
# Apply the fixed VirtualService
kubectl apply -f exercises/02-virtualservice-misconfig/fixed-virtualservice.yaml --context=kind-cluster1
```

### Step 5 — Verify

```bash
# Run analyze again — should be clean
istioctl analyze -n simple-buy --context=kind-cluster1

# Test the route
curl -s http://localhost/api/auth/health 2>/dev/null || echo "Check if pods are ready"

# Verify routes in the proxy
istioctl proxy-config routes $INGRESS_POD -n istio-system --context=kind-cluster1
```

### Key Takeaways

- **Always use `istioctl analyze`** — it catches gateway references, host resolution, and port mismatches
- **VirtualService gateway references** must exactly match a Gateway resource name in the same namespace (or use `namespace/name` format)
- **Host names** must match actual Kubernetes service names
- Use `istioctl proxy-config routes` to see what the Envoy proxy actually has configured

### Cleanup

```bash
# Delete the broken/fixed VirtualService and restore original
kubectl delete virtualservice broken-routes -n simple-buy --context=kind-cluster1 2>/dev/null || true
kubectl apply -f sample-app/istio-virtualservice.yaml --context=kind-cluster1
```

---

## Exercise 3: mTLS & PeerAuthentication Issues

**Scenario**: After enabling strict mTLS across the namespace, a monitoring tool deployed outside the mesh can no longer reach the application services.

### What's Broken

1. **STRICT** PeerAuthentication is enforced namespace-wide
2. A client pod is deployed **without a sidecar** (simulating an external monitoring tool)
3. The non-mesh client cannot perform the mTLS handshake, so all its requests are rejected

### Step 1 — Apply the Broken Configuration

```bash
# Deploy strict mTLS
kubectl apply -f exercises/03-mtls-issues/broken-strict-mtls.yaml --context=kind-cluster1

# Deploy a non-mesh client (sidecar injection disabled)
kubectl apply -f exercises/03-mtls-issues/non-mesh-client.yaml --context=kind-cluster1

# Wait for the pod to be ready
kubectl wait --for=condition=ready pod -l app=non-mesh-client -n simple-buy --timeout=60s --context=kind-cluster1
```

### Step 2 — Observe the Problem

```bash
# Try to access a service from the non-mesh client
NON_MESH_POD=$(kubectl get pods -n simple-buy -l app=non-mesh-client --context=kind-cluster1 -o jsonpath='{.items[0].metadata.name}')

# This will fail with a connection reset — the sidecar on the target
# rejects plaintext traffic due to STRICT mTLS
kubectl exec -n simple-buy $NON_MESH_POD --context=kind-cluster1 -- \
  curl -s -o /dev/null -w "%{http_code}" http://auth.simple-buy:8081/health 2>/dev/null || echo "Connection failed (expected)"
```

### Step 3 — Diagnose

```bash
# Check PeerAuthentication policies
kubectl get peerauthentication -n simple-buy --context=kind-cluster1
kubectl get peerauthentication -n simple-buy --context=kind-cluster1 -o yaml

# Check if the client pod has a sidecar
kubectl get pod $NON_MESH_POD -n simple-buy --context=kind-cluster1 -o jsonpath='{.spec.containers[*].name}'
# Should show only "curl" — no "istio-proxy"

# Check mTLS status for the namespace
istioctl analyze -n simple-buy --context=kind-cluster1

# Check the TLS configuration on a mesh pod
AUTH_POD=$(kubectl get pods -n simple-buy -l app=auth --context=kind-cluster1 -o jsonpath='{.items[0].metadata.name}')
istioctl proxy-config clusters $AUTH_POD -n simple-buy --context=kind-cluster1 | head -20
```

### Step 4 — Fix

```bash
# Option 1: Switch to PERMISSIVE mode (allows both mTLS and plaintext)
kubectl apply -f exercises/03-mtls-issues/fixed-permissive-mtls.yaml --context=kind-cluster1
```

### Step 5 — Verify

```bash
# The non-mesh client should now be able to reach services
kubectl exec -n simple-buy $NON_MESH_POD --context=kind-cluster1 -- \
  curl -s -o /dev/null -w "%{http_code}" http://auth.simple-buy:8081/health

# Should return 200 (or whatever the health endpoint returns)
```

### Key Takeaways

| mTLS Mode | Behavior |
|---|---|
| `DISABLE` | No mTLS — all traffic is plaintext |
| `PERMISSIVE` | Accept both mTLS and plaintext (recommended for migration) |
| `STRICT` | Only mTLS — rejects all plaintext traffic |

- **STRICT mode is safest** but requires ALL clients to have sidecars
- Use **PERMISSIVE during migration** until all services are in the mesh
- Use `portLevelMtls` for fine-grained control on specific ports

### Cleanup

```bash
kubectl delete peerauthentication strict-mtls -n simple-buy --context=kind-cluster1 2>/dev/null || true
kubectl delete deployment non-mesh-client -n simple-buy --context=kind-cluster1 2>/dev/null || true
```

---

## Exercise 4: DestinationRule Conflicts

**Scenario**: After applying DestinationRules for circuit breaking, the product service starts returning intermittent 503 errors even under normal load.

### What's Broken

1. **Two conflicting DestinationRules** for the same host — Istio doesn't merge them, behavior is unpredictable
2. **Overly aggressive outlier detection** — ejects hosts after just 1 error
3. **Connection pool limits too low** — `maxConnections: 1`, `http1MaxPendingRequests: 1`

### Step 1 — Apply the Broken Configuration

```bash
kubectl apply -f exercises/04-destinationrule-conflicts/broken-destinationrule.yaml --context=kind-cluster1
```

### Step 2 — Observe the Problem

```bash
# Check the DestinationRules — notice two for the same host
kubectl get destinationrules -n simple-buy --context=kind-cluster1

# Try hitting the product service rapidly — should see 503 errors
for i in $(seq 1 10); do
  curl -s -o /dev/null -w "Request $i: %{http_code}\n" http://localhost/api/products 2>/dev/null
done
```

### Step 3 — Diagnose

```bash
# istioctl analyze detects duplicate DestinationRules
istioctl analyze -n simple-buy --context=kind-cluster1

# Check what the proxy actually has configured
CART_POD=$(kubectl get pods -n simple-buy -l app=cart --context=kind-cluster1 -o jsonpath='{.items[0].metadata.name}')

# View cluster configuration — look for outlier detection and connection pool
istioctl proxy-config clusters $CART_POD -n simple-buy --context=kind-cluster1 | grep product

# Check endpoint health — look for UNHEALTHY status
istioctl proxy-config endpoints $CART_POD -n simple-buy --context=kind-cluster1 | grep product

# Detailed cluster config (JSON output for connection pool settings)
istioctl proxy-config clusters $CART_POD -n simple-buy --context=kind-cluster1 \
  -o json | jq '.[] | select(.name | contains("product"))'
```

**What `istioctl analyze` tells you:**
- `IST0145`: Conflicting DestinationRules for host `product.simple-buy.svc.cluster.local`

### Step 4 — Fix

```bash
# Delete both broken DestinationRules
kubectl delete destinationrule product-mtls-conflict -n simple-buy --context=kind-cluster1
kubectl delete destinationrule product-loadbalancer -n simple-buy --context=kind-cluster1

# Apply the single, consolidated DestinationRule
kubectl apply -f exercises/04-destinationrule-conflicts/fixed-destinationrule.yaml --context=kind-cluster1
```

### Step 5 — Verify

```bash
# Only one DestinationRule should exist
kubectl get destinationrules -n simple-buy --context=kind-cluster1

# Run analyze — should be clean
istioctl analyze -n simple-buy --context=kind-cluster1

# Test again — should get consistent 200s
for i in $(seq 1 10); do
  curl -s -o /dev/null -w "Request $i: %{http_code}\n" http://localhost/api/products 2>/dev/null
done
```

### Key Takeaways

- **Never create multiple DestinationRules** for the same host in the same namespace — Istio uses non-deterministic selection
- **Set reasonable outlier detection thresholds** — `consecutive5xxErrors: 5` with `interval: 30s` is a good starting point
- **Connection pool limits affect traffic under load** — `maxConnections: 1` will throttle almost everything
- Use `istioctl proxy-config clusters -o json` to see the actual circuit breaker settings applied

### Cleanup

```bash
kubectl delete destinationrule product-destinationrule -n simple-buy --context=kind-cluster1 2>/dev/null || true
```

---

## Exercise 5: Cross-Cluster Connectivity

**Scenario**: The Product service on Cluster 2 is suddenly unreachable from Cluster 1. Cart and Frontend services are returning errors when trying to fetch product data.

### What's Broken

Two things happen in this exercise:
1. The **local product deployment on Cluster 1 is removed** — so the only product service lives on Cluster 2
2. The **remote secret for Cluster 2 is deleted** from Cluster 1 — so Istio can no longer discover Cluster 2's services

> **💡 Why remove the local product first?** The sample app deploys product on *both* clusters. If we only delete the remote secret, Istio silently falls back to the local product pod on Cluster 1 and you won't see any failure. Removing it first forces all product traffic to go cross-cluster.

### Step 1 — Break the Connectivity

```bash
# Run the script that removes local product and then deletes the remote secret
./exercises/05-cross-cluster-connectivity/break-connectivity.sh
```

### Step 2 — Observe the Problem

```bash
# Try to access products through the gateway — should fail or timeout
curl -s --max-time 5 http://localhost/api/products 2>/dev/null || echo "Request failed"

# Check if cluster1 can see any product endpoints
CART_POD=$(kubectl get pods -n simple-buy -l app=cart --context=kind-cluster1 -o jsonpath='{.items[0].metadata.name}')
istioctl proxy-config endpoints $CART_POD -n simple-buy --context=kind-cluster1 | grep product

# Product endpoints should be completely missing — no local, no remote
```

### Step 3 — Diagnose

```bash
# Check remote cluster status
istioctl remote-clusters --context=kind-cluster1 2>/dev/null || echo "Check Istio version for this command"

# Check if the remote secret exists
kubectl get secrets -n istio-system --context=kind-cluster1 | grep remote

# Check istiod logs for remote cluster errors
kubectl logs -n istio-system -l app=istiod --context=kind-cluster1 --tail=30 | grep -i "remote\|cluster2\|error"

# Confirm no product deployment on cluster1
kubectl get deployments -n simple-buy --context=kind-cluster1 | grep product

# Check endpoints — product service should have no endpoints at all
istioctl proxy-config endpoints $CART_POD -n simple-buy --context=kind-cluster1 | grep product
```

**Diagnosis:** Remote secret `istio-remote-secret-cluster2` is missing from `istio-system` namespace on cluster1. Istiod cannot authenticate with cluster2's API server to discover services. The local product deployment was also removed, leaving zero product endpoints.

### Step 4 — Fix

```bash
# Run the fix script that re-creates the remote secret and restores local product
./exercises/05-cross-cluster-connectivity/fix-connectivity.sh
```

### Step 5 — Verify

```bash
# Product endpoints should now appear from cluster2
CART_POD=$(kubectl get pods -n simple-buy -l app=cart --context=kind-cluster1 -o jsonpath='{.items[0].metadata.name}')
istioctl proxy-config endpoints $CART_POD -n simple-buy --context=kind-cluster1 | grep product

# Access products through the gateway
curl -s http://localhost/api/products 2>/dev/null | head -c 200

# Check remote secret is back
kubectl get secrets -n istio-system --context=kind-cluster1 | grep remote
```

### Key Takeaways

- **Remote secrets** are the foundation of multi-cluster — without them, Istiod can't discover cross-cluster services
- If a service is deployed on **both clusters**, Istio silently load-balances across all endpoints — removing the remote secret won't cause a visible failure
- Check `istioctl remote-clusters` to see the status of all connected clusters
- **Istiod logs** are critical — look for authentication failures and remote cluster errors
- Use `istioctl proxy-config endpoints` to verify that cross-cluster endpoints are being populated

---

## Exercise 6: Deep Envoy Proxy Debugging

**Scenario**: You've exhausted the high-level troubleshooting tools and need to dive into the Envoy proxy internals to understand what's happening at the data plane level.

### Using the Debug Script

A comprehensive debugging script is provided that runs all major proxy-config commands:

```bash
# Get a target pod name
CART_POD=$(kubectl get pods -n simple-buy -l app=cart --context=kind-cluster1 -o jsonpath='{.items[0].metadata.name}')

# Run the debug script
./exercises/06-envoy-debugging/debug-envoy.sh $CART_POD
```

### Manual Deep-Dive Commands

#### 1. Proxy Sync Status

Check if the proxy is synced with the control plane:

```bash
istioctl proxy-status --context=kind-cluster1
```

| Status | Meaning |
|---|---|
| `SYNCED` | Envoy config matches what Istiod pushed |
| `NOT SENT` | Istiod hasn't sent anything (new pod or no relevant config) |
| `STALE` | Envoy has config that Istiod hasn't confirmed yet |

#### 2. Listeners (What Ports is Envoy Listening On?)

```bash
istioctl proxy-config listeners $CART_POD -n simple-buy --context=kind-cluster1
```

#### 3. Routes (How is Traffic Being Routed?)

```bash
# All routes
istioctl proxy-config routes $CART_POD -n simple-buy --context=kind-cluster1

# Routes for a specific port
istioctl proxy-config routes $CART_POD -n simple-buy --context=kind-cluster1 --port 8082
```

#### 4. Clusters (What Upstream Services Does Envoy Know About?)

```bash
istioctl proxy-config clusters $CART_POD -n simple-buy --context=kind-cluster1

# Detailed JSON output for a specific cluster
istioctl proxy-config clusters $CART_POD -n simple-buy --context=kind-cluster1 \
  -o json | jq '.[] | select(.name | contains("product"))'
```

#### 5. Endpoints (What Are the Actual Backend IPs?)

```bash
# All endpoints
istioctl proxy-config endpoints $CART_POD -n simple-buy --context=kind-cluster1

# Filter for a specific service
istioctl proxy-config endpoints $CART_POD -n simple-buy --context=kind-cluster1 | grep product

# Show only healthy endpoints
istioctl proxy-config endpoints $CART_POD -n simple-buy --context=kind-cluster1 --status healthy
```

#### 6. Envoy Log Levels

```bash
# Enable debug logging (very verbose)
istioctl proxy-config log $CART_POD -n simple-buy --context=kind-cluster1 --level debug

# Enable debug for specific components only
istioctl proxy-config log $CART_POD -n simple-buy --context=kind-cluster1 --level connection:debug,router:debug,http:debug

# Reset to default
istioctl proxy-config log $CART_POD -n simple-buy --context=kind-cluster1 --level warning
```

#### 7. Full Config Dump

```bash
# Dump full Envoy config to a file for inspection
kubectl exec $CART_POD -n simple-buy -c istio-proxy --context=kind-cluster1 \
  -- pilot-agent request GET config_dump > envoy-config-dump.json

# Specific sections
kubectl exec $CART_POD -n simple-buy -c istio-proxy --context=kind-cluster1 \
  -- pilot-agent request GET config_dump?resource=dynamic_listeners

kubectl exec $CART_POD -n simple-buy -c istio-proxy --context=kind-cluster1 \
  -- pilot-agent request GET config_dump?resource=dynamic_route_configs
```

#### 8. Envoy Stats

```bash
# All stats
kubectl exec $CART_POD -n simple-buy -c istio-proxy --context=kind-cluster1 \
  -- pilot-agent request GET stats

# Upstream connection metrics
kubectl exec $CART_POD -n simple-buy -c istio-proxy --context=kind-cluster1 \
  -- pilot-agent request GET stats | grep upstream_cx

# HTTP metrics
kubectl exec $CART_POD -n simple-buy -c istio-proxy --context=kind-cluster1 \
  -- pilot-agent request GET stats | grep http.inbound

# Cluster-level stats
kubectl exec $CART_POD -n simple-buy -c istio-proxy --context=kind-cluster1 \
  -- pilot-agent request GET stats | grep cluster.outbound
```

### Key Takeaways

- **Start with `istioctl analyze`** for high-level issues, then drill down with `proxy-config`
- **Proxy sync status** tells you if the data plane matches the control plane
- **Listeners → Routes → Clusters → Endpoints** is the logical flow for debugging traffic paths
- Use **debug log levels sparingly** — they generate massive amounts of output
- **Config dumps** are the ultimate source of truth for what Envoy is actually doing

---

## istioctl Troubleshooting Cheat Sheet

### Configuration Analysis

```bash
# Analyze all namespaces
istioctl analyze --all-namespaces --context=kind-cluster1

# Analyze a specific namespace
istioctl analyze -n simple-buy --context=kind-cluster1

# Analyze a specific file before applying
istioctl analyze -n simple-buy my-config.yaml
```

### Proxy Inspection

```bash
# Sync status of all proxies
istioctl proxy-status --context=kind-cluster1

# Listeners, routes, clusters, endpoints
istioctl proxy-config listeners <pod> -n <ns>
istioctl proxy-config routes <pod> -n <ns>
istioctl proxy-config clusters <pod> -n <ns>
istioctl proxy-config endpoints <pod> -n <ns>

# Bootstrap config
istioctl proxy-config bootstrap <pod> -n <ns>
```

### Multi-Cluster

```bash
# Check remote cluster connectivity
istioctl remote-clusters --context=kind-cluster1

# Check remote secrets
kubectl get secrets -n istio-system | grep remote

# Istiod logs for multi-cluster
kubectl logs -n istio-system -l app=istiod --tail=50 | grep -i "remote\|cluster"
```

### Installation Verification

```bash
# Verify Istio installation
istioctl verify-install --context=kind-cluster1

# Check mesh configuration
kubectl get configmap istio -n istio-system --context=kind-cluster1 -o yaml
```

### Common Diagnostic Patterns

```bash
# "Why can't service A reach service B?"
# 1. Check endpoints
istioctl proxy-config endpoints <pod-A> -n <ns> | grep <service-B>

# 2. Check clusters
istioctl proxy-config clusters <pod-A> -n <ns> | grep <service-B>

# 3. Check routes
istioctl proxy-config routes <pod-A> -n <ns> | grep <service-B>

# 4. Check for DestinationRule/VirtualService issues
istioctl analyze -n <ns>

# 5. Check proxy logs
kubectl logs <pod-A> -n <ns> -c istio-proxy --tail=50
```

---

## Project Structure

```
06-troubleshooting/
├── 0-setup-clusters.sh              # All-in-one environment setup
├── cleanup.sh                        # Tear down everything
├── README.md                         # This file
├── configs/                          # Infrastructure configs (from 05-multi-cluster)
│   ├── istio/
│   ├── kind/
│   └── metallb/
├── sample-app/                       # App manifests (from 05-multi-cluster)
│   ├── kustomization.yaml
│   ├── *-deployment.yaml
│   └── cluster2-manifests/
└── exercises/
    ├── 01-sidecar-injection/         # Missing sidecar proxy
    │   ├── broken-namespace.yaml
    │   ├── broken-deployment.yaml
    │   ├── fixed-namespace.yaml
    │   └── fixed-deployment.yaml
    ├── 02-virtualservice-misconfig/  # Wrong routes, hosts, ports
    │   ├── broken-virtualservice.yaml
    │   └── fixed-virtualservice.yaml
    ├── 03-mtls-issues/               # STRICT mTLS vs non-mesh clients
    │   ├── broken-strict-mtls.yaml
    │   ├── non-mesh-client.yaml
    │   └── fixed-permissive-mtls.yaml
    ├── 04-destinationrule-conflicts/ # Duplicate rules, circuit breaking
    │   ├── broken-destinationrule.yaml
    │   └── fixed-destinationrule.yaml
    ├── 05-cross-cluster-connectivity/ # Remote secret issues
    │   ├── break-connectivity.sh
    │   └── fix-connectivity.sh
    └── 06-envoy-debugging/           # Deep proxy inspection
        └── debug-envoy.sh
```

## Cleanup

Remove all resources and clusters:

```bash
./cleanup.sh
```

## Additional Resources

- [Istio Troubleshooting Guide](https://istio.io/latest/docs/ops/diagnostic-tools/)
- [istioctl Reference](https://istio.io/latest/docs/reference/commands/istioctl/)
- [Envoy Proxy Admin Interface](https://www.envoyproxy.io/docs/envoy/latest/operations/admin)
- [Istio FAQ — Security](https://istio.io/latest/docs/ops/common-problems/security-issues/)
- [Istio FAQ — Traffic Management](https://istio.io/latest/docs/ops/common-problems/network-issues/)
