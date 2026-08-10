from fastapi import FastAPI, Header, Response, status

app = FastAPI(title="Istio External Authorization Server")

@app.get("/health")
def health():
    return {"status": "healthy"}

@app.api_route("/{path:path}", methods=["GET", "POST", "PUT", "DELETE", "HEAD", "OPTIONS", "PATCH"])
def catch_all_auth(path: str, response: Response, role: str = Header(None)):
    """
    Catch-all External Authorization Endpoint for Istio Envoy Proxy.
    Envoy pauses the request and forwards metadata + path to this endpoint.
    - If header 'role: admin' is present -> Return 200 OK (Allow request).
    - Otherwise -> Return 401 Unauthorized (Deny request).
    """
    if role == "admin":
        response.status_code = status.HTTP_200_OK
        response.headers["role"] = role
        return {"message": "Access Granted", "user_role": role, "requested_path": path}

    response.status_code = status.HTTP_401_UNAUTHORIZED
    response.headers["role"] = role or "anonymous"
    return {"message": "Access Denied: Requires admin role", "provided_role": role, "requested_path": path}
