"""platform-health-gate: the last bootstrap step, run as root. `ready` is written only if every check passes.

Through the real gateway (https://platform.internal, the host's own /etc/hosts entry, the platform's CA):
  - the issuer refuses a call without a token;
  - per model alias: a test key from the issuer (client "platform-health") answers one request with one output
    token, is refused for another model, and is refused after the issuer deletes it;
  - LiteLLM's admin, UI, docs and pass-through paths answer 404 from the gateway on every client port;
  - the instance metadata: reachable for root and LiteLLM's user, refused for the gateway's and issuer's users and
    for a container on a Docker bridge.
"""
import hashlib
import http.client
import json
import os
import socket
import ssl
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "lib"))

HOST = "platform.internal"
CA = os.environ.get("PLATFORM_CA_CERT", "/srv/platform/ca/ca.crt")
SECRETS = os.environ.get("PLATFORM_SECRETS_DIR", "/srv/platform/secrets")
RUN = os.environ.get("PLATFORM_RUN_DIR", "/run/platform")
PORTS = {"inference": 443, "issuer": 8443, "chat": 8448}
ADMIN_PATHS = ["/", "/ui", "/ui/", "/docs", "/redoc", "/openapi.json", "/health", "/health/liveliness", "/metrics",
               "/key/generate", "/key/info", "/key/list", "/team/new", "/user/new", "/spend/logs", "/model/info",
               "/v1/models", "/models", "/bedrock/model/x/converse", "/anthropic/v1/messages", "/sso/key/generate",
               "/config/update", "/_synapse/admin/v1/users", "/v1/keys/../../key/generate"]
DENIED_USERS = ["www-data", "platform-issuer"]   # the gateway's and the issuer's users
ALLOWED_USERS = ["root", "litellm"]
METADATA = "169.254.169.254"
failures = []


def check(name, ok, **detail):
    print(json.dumps({"check": name, "ok": bool(ok), **detail}), flush=True)
    if not ok:
        failures.append(name)


def https(port, method, path, body=None, token=None):
    ctx = ssl.create_default_context(cafile=CA)
    c = http.client.HTTPSConnection(HOST, port, context=ctx, timeout=120)
    h = {"Content-Type": "application/json"}
    if token:
        h["Authorization"] = f"Bearer {token}"
    c.request(method, path, body=json.dumps(body) if body is not None else None, headers=h)
    r = c.getresponse()
    raw = r.read()
    try:
        return r.status, json.loads(raw or b"null")
    except ValueError:
        return r.status, raw[:200].decode(errors="replace")


def chat(key, model):
    return https(443, "POST", "/v1/chat/completions",
                 {"model": model, "max_tokens": 1, "messages": [{"role": "user", "content": "Say OK."}]}, key)


def keys_and_models(health_token, models):
    code, _ = https(8443, "POST", "/v1/keys", {"alias": "x", "model": models[0]})
    check("issuer refuses a call without a token", code == 401, status=code)
    run = time.strftime("%H%M%S")
    for i, model in enumerate(models):
        alias = f"health-{run}-{i}"
        code, out = https(8443, "POST", "/v1/keys", {"alias": alias, "model": model}, health_token)
        if code != 201:
            check(f"{model}: issuer makes a test key", False, status=code, error=str(out)[:200])
            continue
        key = out["key"]
        code, out = chat(key, model)
        check(f"{model}: one request, one output token", code == 200, status=code,
              usage=(out or {}).get("usage") if isinstance(out, dict) else None)
        other = next((m for m in models if m != model), "platform-health-no-such-model")
        code, _ = chat(key, other)
        check(f"{model}: key refused for {other}", code in (401, 403), status=code)
        code, _ = https(8443, "DELETE", f"/v1/keys/{alias}", token=health_token)
        check(f"{model}: issuer deletes the key", code == 200, status=code)
        code, _ = chat(key, model)
        check(f"{model}: deleted key refused", code == 401, status=code)


def admin_paths():
    for port_name, port in PORTS.items():
        if port_name == "chat" and os.environ.get("CHAT_ENABLED", "false") != "true":
            continue
        bad = []
        for path in ADMIN_PATHS:
            for method in ("GET", "POST"):
                try:
                    code, _ = https(port, method, path, {} if method == "POST" else None)
                except OSError as e:
                    code = str(e)
                if code != 404:
                    bad.append(f"{method} {path} -> {code}")
        check(f"port {port} ({port_name}): admin and pass-through paths answer 404", not bad, bad=bad[:8])


def probe_as(user):
    code = ("import socket,sys\ns=socket.socket();s.settimeout(3)\n"
            f"try:\n s.connect(('{METADATA}',80));print('open')\nexcept OSError as e:\n print('refused')")
    out = subprocess.run(["runuser", "-u", user, "--", "python3", "-c", code], capture_output=True, text=True)
    return out.stdout.strip()


def metadata():
    for u in ALLOWED_USERS:
        r = probe_as(u)
        check(f"metadata reachable for {u}", r == "open", result=r)
    for u in DENIED_USERS:
        r = probe_as(u)
        check(f"metadata refused for {u}", r == "refused", result=r)
    out = subprocess.run(["docker", "exec", "platform-postgres", "bash", "-c",
                          f"timeout 3 bash -c 'exec 3<>/dev/tcp/{METADATA}/80' && echo open || echo refused"],
                         capture_output=True, text=True)
    check("metadata refused for a bridge container", out.stdout.strip() == "refused", result=out.stdout.strip())


def containers():
    for name in ("platform-litellm", "platform-postgres"):
        out = subprocess.run(["docker", "inspect", "--format", "{{.State.Health.Status}}", name],
                             capture_output=True, text=True)
        check(f"{name} healthy", out.stdout.strip() == "healthy", status=out.stdout.strip() or out.stderr.strip())


def owners():
    import pwd
    st = os.stat("/srv/platform/postgres")
    check("PostgreSQL's data belongs to platform-pg alone", pwd.getpwuid(st.st_uid).pw_name == "platform-pg"
          and st.st_mode & 0o077 == 0, owner=pwd.getpwuid(st.st_uid).pw_name, mode=oct(st.st_mode & 0o777))
    out = subprocess.run(["docker", "top", "platform-postgres", "-o", "pid,user:32"], capture_output=True, text=True)
    users = sorted({line.split()[1] for line in out.stdout.splitlines()[1:] if len(line.split()) > 1})
    check("PostgreSQL runs as platform-pg", users == ["platform-pg"], users=users)


def facts():
    with open(CA, "rb") as f:
        pem = f.read().decode()
    der = ssl.PEM_cert_to_DER_cert(pem)
    return {"instance_id": os.environ.get("INSTANCE_ID", socket.gethostname()),
            "boot_time": open("/proc/stat").read().split("btime ")[1].split()[0],
            "bundle_sha256": os.environ.get("BUNDLE_SHA256", ""),
            "ca_sha256": hashlib.sha256(der).hexdigest()}


def main():
    import ssm
    deployment = os.environ.get("DEPLOYMENT", "llm-platform")
    models = sorted(json.loads(ssm.get(f"/{deployment}/models")))
    with open(os.path.join(SECRETS, "health-token")) as f:
        token = f.read().strip()
    containers()
    owners()
    keys_and_models(token, models)
    admin_paths()
    metadata()
    if failures:
        print(json.dumps({"result": "FAILED", "failed": failures}), flush=True)
        sys.exit(1)
    os.makedirs(RUN, exist_ok=True)
    with open(os.path.join(RUN, "health-ok"), "w") as f:
        json.dump(facts(), f)
    subprocess.run([sys.executable, os.path.join(HERE, "..", "reconcile", "reconcile.py"), "--ready"], check=True)
    print(json.dumps({"result": "PASSED"}), flush=True)


if __name__ == "__main__":
    main()
