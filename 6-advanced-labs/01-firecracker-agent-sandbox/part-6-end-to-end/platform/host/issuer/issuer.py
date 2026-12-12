"""platform-issuer: the only holder of LiteLLM's master key. Clients get 15-minute virtual keys from it, behind the
gateway's port 8443. Standard library only; runs on the host's Python as its own user (systemd), on 127.0.0.1.

  POST   /v1/keys            {"alias": "<run>-review-1", "model": "review-model"}  -> 201 {"key", "alias", "model", "expires"}
  DELETE /v1/keys/<alias>                                                          -> 200 {"alias", "state"}
  GET    /v1/keys/<alias>                                                          -> 200 {"alias", "state", "spend", ...}

- The client is known from its bearer token (reconcile writes each client's token hash and policy to clients.json).
  A client only ever sees its own records.
- The lifetime, routes, limits and budget come from the client's policy. A request with any other field is refused.
- Caps per client: keys alive at once, keys created per hour. The daily budget is the client's LiteLLM team.
- One operation at a time per alias. A delete that arrives while the create is still running waits, then deletes.
  A delete of an alias the issuer hasn't seen leaves a tombstone, so a create that arrives late is refused.
  An alias is used once: a lost answer is recovered by delete, then a new alias (the next attempt number).
- Logs: one JSON line per event with the key's id and expiry. Never the key.
"""
import hashlib
import hmac
import http.server
import json
import os
import re
import secrets
import sqlite3
import sys
import threading
import time
import urllib.error
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from keys import ALIAS, key_request  # noqa: E402

LISTEN = os.environ.get("ISSUER_LISTEN", "127.0.0.1:8081")
LITELLM = os.environ.get("ISSUER_LITELLM_URL", "http://127.0.0.1:4000")
STATE = os.environ.get("ISSUER_STATE_DIR", "/srv/platform/issuer")
MASTER_FILE = os.environ.get("ISSUER_MASTER_KEY_FILE", "/srv/platform/secrets/litellm-master-key")
PATH = re.compile(r"^/v1/keys(?:/([A-Za-z0-9_-]{1,80}))?$")
LIVE = ("creating", "live")


def log(event, **kw):
    print(json.dumps({"time": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "event": event, **kw}), flush=True)


class LiteLLM:
    def __init__(self, url, master):
        self.url, self.master = url, master

    def call(self, method, path, body=None):
        req = urllib.request.Request(self.url + path, method=method,
                                     data=json.dumps(body).encode() if body is not None else None,
                                     headers={"Authorization": f"Bearer {self.master}",
                                              "Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                return r.status, json.loads(r.read() or b"null")
        except urllib.error.HTTPError as e:
            raw = e.read()
            try:
                return e.code, json.loads(raw)
            except ValueError:
                return e.code, raw.decode(errors="replace")[:300]


class Issuer:
    def __init__(self, state_dir, litellm, clock=time.time):
        self.dir, self.litellm, self.now = state_dir, litellm, clock
        self.db_lock = threading.Lock()
        self.alias_locks, self.alias_locks_guard = {}, threading.Lock()
        self.client_locks = {}
        self.db = sqlite3.connect(os.path.join(state_dir, "keys.db"), check_same_thread=False, isolation_level=None)
        self.db.execute("""CREATE TABLE IF NOT EXISTS keys (
            id TEXT PRIMARY KEY, client TEXT NOT NULL, alias TEXT NOT NULL, model TEXT, token_id TEXT,
            state TEXT NOT NULL, created REAL NOT NULL, expires REAL, deleted REAL, spend REAL,
            UNIQUE (client, alias))""")
        self._clients, self._clients_mtime = {}, None

    # -- clients.json, written by reconcile: {"<name>": {"token_sha256", "models", "key_budget_usd", ...}}
    def clients(self):
        path = os.path.join(self.dir, "clients.json")
        try:
            mtime = os.stat(path).st_mtime_ns
        except FileNotFoundError:
            return {}
        if mtime != self._clients_mtime:
            with open(path) as f:
                self._clients, self._clients_mtime = json.load(f), mtime
        return self._clients

    def client_for(self, auth):
        if not auth or not auth.startswith("Bearer "):
            return None, None
        digest = hashlib.sha256(auth[7:].strip().encode()).hexdigest()
        for name, policy in self.clients().items():
            if hmac.compare_digest(digest, policy.get("token_sha256", "")):
                return name, policy
        return None, None

    def lock_for(self, client, alias):
        with self.alias_locks_guard:
            return self.alias_locks.setdefault((client, alias), threading.Lock())

    def client_lock(self, client):
        with self.alias_locks_guard:
            return self.client_locks.setdefault(client, threading.Lock())

    def q(self, sql, *args):
        with self.db_lock:
            return self.db.execute(sql, args).fetchall()

    # -- the three calls; each returns (status, body)
    def create(self, client, policy, body):
        if not isinstance(body, dict) or set(body) != {"alias", "model"}:
            return 400, {"error": "the body is exactly {\"alias\", \"model\"}; lifetime and budget are the platform's"}
        alias, model = body["alias"], body["model"]
        if not isinstance(alias, str) or not ALIAS.match(alias):
            return 400, {"error": "bad alias"}
        if model not in policy.get("models", []):
            return 403, {"error": f"model {model!r} is not allowed for this client"}
        with self.lock_for(client, alias):
            if self.q("SELECT 1 FROM keys WHERE client=? AND alias=?", client, alias):
                return 409, {"error": "alias already used; delete it and use the next attempt number"}
            with self.client_lock(client):  # the caps are counted and the record reserved in one step
                now = self.now()
                alive = self.q("SELECT COUNT(*) FROM keys WHERE client=? AND state IN ('creating','live') "
                               "AND (expires IS NULL OR expires > ?)", client, now)[0][0]
                if alive >= int(policy.get("keys_alive", 4)):
                    return 429, {"error": "too many keys alive for this client"}
                hour = self.q("SELECT COUNT(*) FROM keys WHERE client=? AND state != 'deleted-unseen' "
                              "AND model IS NOT NULL AND created > ?", client, now - 3600)[0][0]
                if hour >= int(policy.get("keys_per_hour", 20)):
                    return 429, {"error": "too many keys this hour for this client"}
                rid = secrets.token_hex(6)
                self.q("INSERT INTO keys (id, client, alias, model, state, created) VALUES (?,?,?,?,?,?)",
                       rid, client, alias, model, "creating", now)
            code, made = self.litellm.call("POST", "/key/generate", key_request(client, alias, model, policy, rid))
            if code != 200 or not isinstance(made, dict) or not made.get("key"):
                self.q("UPDATE keys SET state='failed' WHERE id=?", rid)
                self.litellm.call("POST", "/key/delete", {"key_aliases": [f"{client}.{alias}.{rid}"]})
                log("create-failed", client=client, alias=alias, record=rid, status=code)
                return 502, {"error": "the model platform refused the key"}
            expires = made.get("expires")
            exp_ts = _ts(expires) if expires else None
            self.q("UPDATE keys SET state='live', token_id=?, expires=? WHERE id=?", made.get("token"), exp_ts, rid)
            log("created", client=client, alias=alias, record=rid, key_id=made.get("token"), model=model,
                expires=expires)
            return 201, {"key": made["key"], "alias": alias, "model": model, "expires": expires}

    def delete(self, client, alias):
        with self.lock_for(client, alias):
            rows = self.q("SELECT id, state, token_id FROM keys WHERE client=? AND alias=?", client, alias)
            if not rows:  # not seen yet: a tombstone, so a create that lands late is refused
                self.q("INSERT INTO keys (id, client, alias, state, created, deleted) VALUES (?,?,?,?,?,?)",
                       secrets.token_hex(6), client, alias, "deleted", self.now(), self.now())
                log("tombstone", client=client, alias=alias)
                return 200, {"alias": alias, "state": "deleted"}
            rid, state, token_id = rows[0]
            if state in LIVE and token_id:
                spend = self._spend(token_id)
                code, out = self.litellm.call("POST", "/key/delete", {"keys": [token_id]})
                if code != 200:
                    log("delete-failed", client=client, alias=alias, record=rid, status=code)
                    return 502, {"error": "the model platform did not delete the key; try again"}
                self.q("UPDATE keys SET state='deleted', deleted=?, spend=? WHERE id=?", self.now(), spend, rid)
                log("deleted", client=client, alias=alias, record=rid, key_id=token_id, spend=spend)
            elif state != "deleted":
                self.q("UPDATE keys SET state='deleted', deleted=? WHERE id=?", self.now(), rid)
            return 200, {"alias": alias, "state": "deleted"}

    def info(self, client, alias):
        rows = self.q("SELECT state, model, token_id, created, expires, deleted, spend FROM keys "
                      "WHERE client=? AND alias=?", client, alias)
        if not rows:
            return 404, {"error": "no such alias"}
        state, model, token_id, created, expires, deleted, spend = rows[0]
        if state == "live" and expires and expires <= self.now():
            state = "expired"
        if state in ("live", "expired") and token_id:
            spend = self._spend(token_id)
        elif state == "deleted" and token_id:
            spend = self._spend(token_id, after_delete=True) or spend
        return 200, {"alias": alias, "state": state, "model": model, "created": created, "expires": expires,
                     "deleted": deleted, "spend": spend, "spend_source": "reported by LiteLLM"}

    def _spend(self, token_id, after_delete=False):
        if not after_delete:
            code, out = self.litellm.call("GET", f"/key/info?key={token_id}")
            if code == 200 and isinstance(out, dict):
                return (out.get("info") or {}).get("spend")
            return None
        # A deleted key: LiteLLM's spend logs keep the key's id.
        code, out = self.litellm.call("GET", f"/spend/logs?api_key={token_id}")
        if code == 200 and isinstance(out, list):
            return round(sum(float(r.get("spend") or 0) for r in out), 10)
        return None


def _ts(iso):
    from datetime import datetime
    return datetime.fromisoformat(iso.replace("Z", "+00:00")).timestamp()


def handler(issuer):
    class H(http.server.BaseHTTPRequestHandler):
        server_version = "platform-issuer"
        sys_version = ""

        def log_message(self, *a):
            pass

        def reply(self, code, body):
            data = json.dumps(body).encode()
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(data)

        def route(self, method):
            m = PATH.match(self.path)
            if not m:
                return self.reply(404, {"error": "not found"})
            client, policy = issuer.client_for(self.headers.get("Authorization"))
            if not client:
                return self.reply(401, {"error": "unknown client"})
            alias = m.group(1)
            if method == "POST" and alias is None:
                n = int(self.headers.get("Content-Length") or 0)
                if n > 4096:
                    return self.reply(413, {"error": "body too large"})
                try:
                    body = json.loads(self.rfile.read(n) or b"null")
                except ValueError:
                    return self.reply(400, {"error": "not JSON"})
                return self.reply(*issuer.create(client, policy, body))
            if method == "DELETE" and alias:
                return self.reply(*issuer.delete(client, alias))
            if method == "GET" and alias:
                return self.reply(*issuer.info(client, alias))
            return self.reply(405, {"error": "method not allowed"})

        def do_POST(self):
            self.route("POST")

        def do_DELETE(self):
            self.route("DELETE")

        def do_GET(self):
            self.route("GET")

    return H


def main():
    with open(MASTER_FILE) as f:
        master = f.read().strip()
    issuer = Issuer(STATE, LiteLLM(LITELLM, master))
    host, port = LISTEN.rsplit(":", 1)
    srv = http.server.ThreadingHTTPServer((host, int(port)), handler(issuer))
    log("listening", address=LISTEN)
    srv.serve_forever()


if __name__ == "__main__":
    main()
