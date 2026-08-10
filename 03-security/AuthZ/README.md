# Istio External Authorization (AuthZ) with FastAPI (Python) Service

This workshop module demonstrates **Istio External Authorization** using a custom **FastAPI (Python)** server and Istio's `CUSTOM` action in `AuthorizationPolicy`.

---

## 💡 Overview

While standard Istio `AuthorizationPolicy` (`ALLOW` / `DENY` actions) supports basic rules using paths, methods, namespaces, and JWT claims, complex real-world use cases require custom business logic, database attribute checks, or external identity providers.

Istio's **`CUSTOM` action** decouples authorization decision-making from the application core. Envoy proxies intercept incoming HTTP/gRPC calls, pause execution, and delegate authorization to an external service (`ext-auth-server`).

- **HTTP 200 OK**: Request is permitted and forwarded upstream to `movie-backend`.
- **HTTP 401 / 403**: Request is immediately rejected by Envoy proxy before reaching the application pod.

---

## 🏗️ Architecture

```
                               ┌──────────────────────────┐
                               │     Istio MeshConfig     │
                               │   extensionProviders:    │
                               │    - name: ext-authz     │
                               └────────────┬─────────────┘
                                            │
                                            ▼
┌──────────────┐     HTTP      ┌──────────────────────────┐
│              │ ─────────────►│   Istio IngressGateway   │
│ Client / Curl│               └────────────┬─────────────┘
│              │ ◄─────────────             │
└──────────────┘   401/200                  │
                                            ▼
                               ┌──────────────────────────┐
                               │     movie-backend        │
                               │      (Envoy Sidecar)     │
                               └──────┬───────────────────┘
                                      │
                   1. Auth Check      │     2. Return 200 OK / 401
                (forward headers)     ▼         (Headers added)
                               ┌──────────────────────────┐
                               │     ext-auth-server      │
                               │     (FastAPI Service)    │
                               └──────────────────────────┘
```

---

## 🔑 Key Configurations

### 1. Extension Provider Configuration (`infrastructure/istio/istio.yaml`)

Defines the HTTP authorizer service in `meshConfig`:

```yaml
meshConfig:
  extensionProviders:
    - name: "ext-authz"
      envoyExtAuthzHttp:
        service: "ext-auth-server.authz-demo.svc.cluster.local"
        port: "8000"
        path: "/auth"
        includeRequestHeadersInCheck: ["role", "x-user", "authorization"]
        headersToUpstreamOnAllow: ["role"]
```

### 2. AuthorizationPolicy with `CUSTOM` Action (`manifests/istio/authz-policy.yaml`)

Triggers the external authorizer provider for `/api/*` endpoints:

```yaml
apiVersion: security.istio.io/v1
kind: AuthorizationPolicy
metadata:
  name: ext-authz-policy
  namespace: authz-demo
spec:
  selector:
    matchLabels:
      app: movie-backend
  action: CUSTOM
  provider:
    name: ext-authz
  rules:
    - to:
        - operation:
            paths: ["/api/*", "/api"]
```

### 3. FastAPI Authorizer (`ext-auth-server/main.py`)

Python FastAPI decision point evaluating headers:

```python
from fastapi import FastAPI, Header, Response, status

app = FastAPI(title="Istio External Authorization Server")

@app.get("/auth")
def auth(response: Response, role: str = Header(None)):
    if role == "admin":
        response.status_code = status.HTTP_200_OK
        response.headers["role"] = role
        return {"message": "Access Granted", "user_role": role}

    response.status_code = status.HTTP_401_UNAUTHORIZED
    return {"message": "Access Denied: Requires admin role"}
```

---

## 📁 Directory Structure

```
AuthZ/
├── ext-auth-server/                  # FastAPI External Authorization Service
│   ├── main.py                       # Python FastAPI source code
│   ├── requirements.txt              # FastAPI & Uvicorn dependencies
│   ├── Dockerfile                    # Container image file
│   └── deploy.yaml                   # Kubernetes Deployment & Service
├── manifests/                        # Kubernetes & Istio YAML resources
│   ├── base/
│   │   ├── namespace.yaml            # Target namespace (authz-demo)
│   │   ├── configmap.yaml            # Observability config
│   │   ├── frontend.yaml             # Frontend deployment & service
│   │   ├── deployment-v1.yaml        # Movie backend workload
│   │   └── service.yaml              # Movie backend service
│   └── istio/
│       ├── gateway.yaml              # Istio Gateway definition
│       ├── destination-rule.yaml     # DestinationRule for movie-backend
│       ├── virtual-service.yaml      # VirtualService routing
│       └── authz-policy.yaml         # AuthorizationPolicy with CUSTOM action
├── infrastructure/                   # Cluster & Mesh setup
│   ├── kind/
│   │   └── kind-config.yaml          # Kind cluster configuration
│   └── istio/
│       └── istio.yaml                # Istio profile with ext-authz provider
├── scripts/                          # Operational & testing scripts
│   ├── deploy.sh                     # Automated deployment script
│   ├── cleanup.sh                    # Resource cleanup script
│   └── test-traffic.sh               # Authorization verification test script
└── README.md                         # Module documentation
```

---

## 🚀 Quick Start

### 1. Deploy the Complete Demo
Run the deployment script:
```bash
./scripts/deploy.sh deploy
```
*(Or launch the interactive menu with `./scripts/deploy.sh`)*

### 2. Verify External Authorization

#### Unauthenticated Request (Missing `role: admin` header):
```bash
curl -i http://localhost/api/
```
**Output:**
```http
HTTP/1.1 401 Unauthorized
content-type: application/json
date: ...
server: istio-envoy
content-length: 53

{"message":"Access Denied: Requires admin role"}
```

#### Authenticated Request (With `role: admin` header):
```bash
curl -i -H "role: admin" http://localhost/api/
```
**Output:**
```http
HTTP/1.1 200 OK
content-type: application/json
date: ...
server: istio-envoy

[{"title":"Movie List", ...}]
```

### 3. Cleanup
To clean up all deployed resources:
```bash
./scripts/cleanup.sh
```
