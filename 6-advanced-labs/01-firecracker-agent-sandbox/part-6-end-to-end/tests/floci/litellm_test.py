"""The platform's LiteLLM on Floci: 15-minute keys built by platform/host/issuer/keys.py, real answers from a small
Qwen model (LiteLLM -> Floci's Bedrock runtime -> Ollama), and the limits the plan promises. Standard library only.
run.sh calls it; the master key comes from the environment and is never printed.
  LITELLM_URL=http://127.0.0.1:14000 LITELLM_MASTER_KEY=... python3 -I litellm_test.py
"""
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request
import uuid

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "..", "platform", "host", "issuer"))
from keys import key_request  # noqa: E402

URL = os.environ.get("LITELLM_URL", "http://127.0.0.1:14000")
MASTER = os.environ["LITELLM_MASTER_KEY"]
POLICY = {"models": ["review-model", "summary-model"], "key_budget_usd": 0.5}
MARKER = f"MARKER-{uuid.uuid4().hex}"  # put in a prompt, then searched for in the database
results, notes, made = [], [], []


def call(method, path, key, body=None, timeout=180):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(URL + path, data=data, method=method,
                                 headers={"Authorization": f"Bearer {key}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            raw = r.read()
            try:
                return r.status, json.loads(raw or b"null")
            except ValueError:
                return r.status, raw.decode(errors="replace")
    except urllib.error.HTTPError as e:
        raw = e.read()
        try:
            return e.code, json.loads(raw or b"null")
        except ValueError:
            return e.code, raw.decode(errors="replace")[:300]


def chat(key, model="review-model", text="Answer in five words: what does a code reviewer do?", **extra):
    body = {"model": model, "messages": [{"role": "user", "content": text}], "max_tokens": 40, "temperature": 0.7}
    return call("POST", "/v1/chat/completions", key, {**body, **extra})


def new_key(alias, model="review-model", duration="15m", policy=POLICY):
    code, body = call("POST", "/key/generate", MASTER, key_request("agents-sandbox", alias, model, {**policy, "key_lifetime": duration}))
    if code != 200:
        raise SystemExit(f"/key/generate failed: {code} {str(body)[:300]}")
    made.append(body["key"])
    return body


def text_of(body):
    return json.dumps(body)[:200] if not isinstance(body, str) else body[:200]


def check(name, ok, detail=""):
    results.append(bool(ok))
    print(f"{'PASS' if ok else 'FAIL'}  {name}" + (f"   ({detail})" if detail else ""), flush=True)


def refused(code):
    return code in (400, 401, 403, 404, 405, 422, 429)


# 1. The proxy, as the admin
code, body = call("GET", "/health/readiness", MASTER)
check("LiteLLM is ready, with its database", code == 200 and str((body or {}).get("db", "")).startswith("connected"), text_of(body))
for path in ("/docs", "/openapi.json"):
    code, _ = call("GET", path, MASTER)
    check(f"{path} is off", code != 200, code)
# DISABLE_ADMIN_UI acts on the login, not on /ui: the dashboard's static files are still served, but no one can
# sign in to it. On the host, the gateway's path allowlist is what keeps /ui off the client ports.
code, body = call("GET", "/.well-known/litellm-ui-config", "none")
check("the admin UI reports itself disabled", code == 200 and isinstance(body, dict) and body.get("admin_ui_disabled") is True)
code, body = call("GET", "/sso/key/generate", "none")
check("the admin UI's sign-in shows the disabled page", "DISABLE_ADMIN_UI" in str(body), code)
code, _ = call("GET", "/ui", "none")
notes.append(f"/ui still answers {code} with the dashboard's static files (sign-in is off)")

# 2. A 15-minute review key, as the issuer will make it
run = "01TESTRUN00000000000000000"  # a run id, as the supervisor would pass it
k = new_key(f"{run}-review-1")
key = k["key"]
expires = k.get("expires") or ""
left = (time.mktime(time.strptime(expires[:19], "%Y-%m-%dT%H:%M:%S")) - time.mktime(time.gmtime())) if expires else -1
check("the key lives 15 minutes", 14 * 60 < left <= 15 * 60 + 5, f"{left:.0f} s left")
check("the key carries its alias and model", k.get("key_alias") == f"agents-sandbox.{run}-review-1" and k.get("models") == ["review-model"])

t0 = time.time()
code, body = chat(key, text=f"Reply with the word OK. {MARKER}")
answer = ((body or {}).get("choices") or [{}])[0].get("message", {}).get("content", "") if code == 200 else ""
check("the key gets a real answer from review-model", code == 200 and answer.strip() != "", f"{time.time() - t0:.1f} s: {answer.strip()[:60]!r}")
usage = (body or {}).get("usage", {}) if code == 200 else {}
check("the answer reports token use", usage.get("prompt_tokens", 0) > 0 and usage.get("completion_tokens", 0) > 0, usage)

# 3. What the key may not do
code, body = chat(key, model="summary-model")
check("another model is refused", refused(code) and ("summary-model" in text_of(body) or "key_model_access_denied" in text_of(body)), f"{code} {text_of(body)[:90]}")
for method, path, payload in (("POST", "/key/generate", {"duration": "1h"}), ("GET", "/key/info", None),
                              ("GET", "/v1/models", None), ("GET", "/spend/logs", None), ("POST", "/user/new", {}),
                              ("POST", "/bedrock/model/us.anthropic.claude-haiku-5-5/converse",
                               {"messages": [{"role": "user", "content": [{"text": "hi"}]}]})):
    code, body = call(method, path, key, payload)
    check(f"the key can't {method} {path}", refused(code), f"{code}")
code, body = chat(key, api_base="http://127.0.0.1:9", api_key="sk-other")
check("a caller's api_base and api_key are not used", code == 200 or refused(code), f"{code} {text_of(body)[:80]}")

# 4. Expiry, with a short key
short = new_key(f"{run}-short-1", duration="20s")
code, _ = chat(short["key"])
check("a 20-second key works at first", code == 200, code)
time.sleep(25)
code, body = chat(short["key"])
check("the 20-second key is refused once it has expired", refused(code) and "xpired" in text_of(body), f"{code} {text_of(body)[:80]}")

# 5. Delete: LiteLLM caches key checks, so a deleted key can work a little longer
victim = new_key(f"{run}-delete-1")
code, _ = chat(victim["key"])
check("a key works before it's deleted", code == 200, code)
code, body = call("POST", "/key/delete", MASTER, {"key_aliases": [victim["key_alias"]]})
check("delete by alias", code == 200, text_of(body)[:80])
t0, gone = time.time(), None
while time.time() - t0 < 90:
    code, _ = chat(victim["key"], text="hi")
    if refused(code):
        gone = time.time() - t0
        break
    time.sleep(5)
check("the deleted key stops working within 90 seconds", gone is not None, f"refused after {gone:.0f} s" if gone is not None else "still works")
notes.append(f"a deleted key was refused after {gone:.0f} s in this run" if gone is not None else "a deleted key still worked after 90 s")

# 6. Budget: a key with a tiny budget is refused once its spend passes it
tiny = new_key(f"{run}-budget-1", policy={**POLICY, "key_budget_usd": 1e-9})
code, _ = chat(tiny["key"])
check("a tiny-budget key gets its first answer", code == 200, code)
t0, stopped = time.time(), None
while time.time() - t0 < 90:
    code, body = chat(tiny["key"], text="hi")
    if refused(code) and "udget" in text_of(body):
        stopped = time.time() - t0
        break
    time.sleep(5)
check("over budget, the key is refused", stopped is not None, f"after {stopped:.0f} s more" if stopped is not None else f"{code}")
# LiteLLM checks budgets against the spend it holds in memory, and writes spend to the database in batches, so
# the admin's view catches up a little later.
t0, spend = time.time(), 0
while time.time() - t0 < 90 and not spend:
    code, body = call("GET", f"/key/info?key={tiny['key']}", MASTER)
    spend = ((body or {}).get("info") or {}).get("spend", 0) if code == 200 else 0
    if not spend:
        time.sleep(5)
check("the key's spend reaches the admin's view", spend > 0, f"spend {spend} after {time.time() - t0:.0f} s")
notes.append(f"a key's spend showed in /key/info after {time.time() - t0:.0f} s")


def sql(q):
    return subprocess.run(["docker", "exec", "p6-postgres", "psql", "-U", "litellm", "-d", "litellm", "-At", "-c", q],
                          capture_output=True, text=True, check=True).stdout.strip()


total, pt, ct = (float(x or 0) for x in sql('select sum(spend), sum(prompt_tokens), sum(completion_tokens) from "LiteLLM_SpendLogs"').split("|"))
expected = pt * 0.10e-6 + ct * 0.50e-6
check("spend uses Haiku 5.5's list price (USD 0.10 / 0.50 per million tokens)", total > 0 and abs(total - expected) < 1e-9,
      f"{pt:.0f} in, {ct:.0f} out: {total:.9f} vs {expected:.9f}")
kept = sql('select count(*) from "LiteLLM_SpendLogs" where messages::text not in (\'{}\', \'null\', \'[]\') or response::text not in (\'{}\', \'null\', \'[]\')')
check("the spend logs keep no prompt or response", kept == "0", f"{kept} rows with content")

# 7. What the database keeps
dump = subprocess.run(["docker", "exec", "p6-postgres", "pg_dump", "-U", "litellm", "litellm"],
                      capture_output=True, text=True, check=True).stdout
check("no prompt is stored (the marker isn't in the database)", MARKER not in dump, f"{len(dump)} bytes dumped")
check("no key is stored in plain text", not any(k in dump for k in made), f"{len(made)} keys checked")

# Clean up the keys this test made
call("POST", "/key/delete", MASTER, {"keys": made})
for n in notes:
    print(f"note: {n}")
print(f"litellm_test.py: {sum(results)} passed, {len(results) - sum(results)} failed")
sys.exit(0 if all(results) else 1)
