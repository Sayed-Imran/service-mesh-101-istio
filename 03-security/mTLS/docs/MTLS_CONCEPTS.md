# Istio Mutual TLS (mTLS) Concepts & Architecture

Mutual TLS (mTLS) provides transparent service-to-service authentication and encryption in the service mesh without requiring application code changes.

---

## 🔒 What is Mutual TLS (mTLS)?

In traditional TLS (One-way TLS), the client verifies the identity of the server (e.g. web browser verifying an HTTPS site certificate).

In **Mutual TLS (mTLS)**:
1. **Server verifies Client Identity**: The server requests a certificate from the client and verifies it against trusted CAs.
2. **Client verifies Server Identity**: The client verifies the server certificate against trusted CAs.
3. **Encrypted Channel**: All payload data between the two sidecars is encrypted using TLS 1.3/1.2 symmetric keys.

```
┌────────────────────────────────────────────────────────────────────────┐
│                              POD A                                     │
│  ┌────────────────────┐     HTTP/Plaintext     ┌────────────────────┐  │
│  │ Application Container│─────────────────────►│ Istio Envoy Sidecar│  │
│  └────────────────────┘  (localhost loopback) └──────────┬─────────┘  │
└──────────────────────────────────────────────────────────│─────────────┘
                                                           │
                                        mTLS Tunnel        │
                                   (Encrypted + Authenticated)
                                                           │
┌──────────────────────────────────────────────────────────│─────────────┘
│  ┌────────────────────┐     HTTP/Plaintext     ┌─────────▼──────────┐  │
│  │ Application Container│◄─────────────────────│ Istio Envoy Sidecar│  │
│  └────────────────────┘  (localhost loopback) └────────────────────┘  │
│                              POD B                                     │
└────────────────────────────────────────────────────────────────────────┘
```

---

## 🆔 SPIFFE Identity in Istio

Istio uses the **SPIFFE (Secure Production Identity Framework for Everyone)** standard to issue identities to workloads in the mesh.

A SPIFFE ID follows this format:
```
spiffe://<trust-domain>/ns/<namespace>/sa/<service-account>
```

**Example:**
`spiffe://cluster.local/ns/mtls-demo/sa/default`

- **Trust Domain**: `cluster.local` (identifies the mesh cluster)
- **Namespace**: `mtls-demo`
- **Service Account**: `default`

### Certificate Issuance Workflow
1. When a pod starts, Istio's `pilot-agent` generates a public/private key pair and submits a Certificate Signing Request (CSR) to **Istiod** via gRPC.
2. Istiod acts as an in-cluster Certificate Authority (CA) or delegates to an external CA (HashiCorp Vault, cert-manager, ACME).
3. Istiod validates the pod's Kubernetes service account token and signs an X.509 certificate embedded with the SPIFFE ID.
4. Certificates are automatically mounted into Envoy via the Envoy **Secret Discovery Service (SDS)** and rotated periodically (default: 24 hours).

---

## ⚙️ PeerAuthentication Modes

`PeerAuthentication` defines how Envoy sidecars accept incoming traffic on the server side:

| Mode | Description | Use Case |
|---|---|---|
| `PERMISSIVE` | Accepts both mTLS and unencrypted plaintext traffic. | Ideal during mesh migration when legacy non-injected clients still exist. |
| `STRICT` | Enforces mTLS strictly. Rejects non-mTLS plaintext connections immediately. | Recommended production security posture (Zero-Trust). |
| `DISABLE` | Disables mTLS on sidecar inbound listener. Expects plaintext. | Integration with legacy non-TLS components. |
| `UNSET` | Inherits policy from parent scope (namespace or mesh root). | Default setting for child scopes. |

---

## 🎯 Scoping Hierarchy & Precedence Rules

Istio evaluates `PeerAuthentication` policies according to strict precedence rules (narrowest scope wins):

1. **Port-Level Policy**: Applies to a specific container port on a workload.
2. **Workload-Specific Policy**: Target pods selected by `spec.selector.matchLabels`.
3. **Namespace-Wide Policy**: Applied to a namespace (without `spec.selector`).
4. **Mesh-Wide Policy**: Applied to `istio-system` namespace.

```
               ┌─────────────────────────────────┐
               │    Mesh-Wide (istio-system)     │
               └────────────────┬────────────────┘
                                │ (overridden by)
                                ▼
               ┌─────────────────────────────────┐
               │  Namespace-Wide (e.g. mtls-demo) │
               └────────────────┬────────────────┘
                                │ (overridden by)
                                ▼
               ┌─────────────────────────────────┐
               │    Workload Selector (app: x)   │
               └────────────────┬────────────────┘
                                │ (overridden by)
                                ▼
               ┌─────────────────────────────────┐
               │      Port-Level (port: 8000)    │
               └─────────────────────────────────┘
```

---

## 🔄 Auto mTLS vs DestinationRule

- **Auto mTLS**: Istio automatically configures client sidecars to upgrade traffic to mTLS when communicating with servers that support mTLS.
- **DestinationRule TLS**: Explicitly specifies client-side TLS behavior (`ISTIO_MUTUAL`, `MUTUAL`, `SIMPLE`, `DISABLE`).
  - `ISTIO_MUTUAL`: Standard Istio mTLS using SPIFFE X.509 certificates managed automatically by Envoy SDS.
  - `MUTUAL`: Client-provided custom TLS certificates (e.g. for external egress services).
