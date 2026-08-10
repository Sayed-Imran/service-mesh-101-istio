# Istio Mutual TLS (mTLS) Troubleshooting Guide

This guide helps diagnose and resolve common mTLS connection issues, handshake failures, and certificate misconfigurations in Istio.

---

## 🔍 Common Symptoms & Diagnostic Matrix

| Error Symptom | Cause | Resolution |
|---|---|---|
| `curl: (56) Recv failure: Connection reset by peer` | Legacy client attempting plaintext HTTP call to pod in `STRICT` mTLS mode. | Upgrade client to Istio mesh or switch `PeerAuthentication` to `PERMISSIVE`. |
| `HTTP 503 Service Unavailable` with `UC` / `UF` flags | Client Envoy proxy configured with `DISABLE` while server sidecar is in `STRICT` mode. | Ensure client `DestinationRule` matches server `PeerAuthentication` (`ISTIO_MUTUAL`). |
| `SSL: CERTIFICATE_VERIFY_FAILED` | Trust domain mismatch or invalid CA root cert in multi-cluster/custom CA setups. | Verify trust domain (`cluster.local`) and CA root certs mounted via SDS. |

---

## 🛠️ Useful Diagnostic Commands

### 1. Check TLS Configuration Status
Check if client and server TLS settings match:
```bash
istioctl authn tls-check <pod-name>.mtls-demo
```

### 2. Inspect SPIFFE Certificates
Inspect active X.509 certificates and validity dates for a pod sidecar:
```bash
istioctl proxy-config secret <pod-name>.mtls-demo
```

To view details of the default SPIFFE identity certificate:
```bash
istioctl proxy-config secret <pod-name>.mtls-demo -o json | jq '.dynamicActiveSecrets[0].secret.tlsCertificate.certificateChain.inlineBytes' -r | base64 -d | openssl x509 -noout -text
```

### 3. Check Envoy Listeners & Transport Sockets
Inspect whether the inbound listener uses TLS or plaintext:
```bash
istioctl proxy-config listener <pod-name>.mtls-demo --port 8000 -o json
```

### 4. Inspect Envoy Access Logs
Check sidecar logs for connection termination reasons:
```bash
kubectl logs <pod-name> -n mtls-demo -c istio-proxy --tail=50
```

Look for flags:
- `UC`: Upstream connection termination.
- `UF`: Upstream connection failure.
- `URX`: Upstream request rejected due to failed mTLS handshake.

---

## 💡 Resolving Connection Reset by Peer

When running in `STRICT` mTLS mode, external or legacy pods without an Envoy sidecar cannot complete a TLS handshake:

```bash
$ kubectl exec legacy-client-no-sidecar -n mtls-demo -- curl -i http://movie-backend:8000/api
curl: (56) Recv failure: Connection reset by peer
```

**Fix:**
If legacy non-mesh clients must access the service during migration, apply `PERMISSIVE` mode:

```bash
kubectl apply -f manifests/istio/peer-auth-permissive.yaml
```
