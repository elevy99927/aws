"""platform-reconcile: makes the host match the platform's `clients` parameter. Runs as root, once at bootstrap and
then every minute (platform-reconcile.timer). Safe to run again; it only creates what's missing.

Per client in /<deployment>/clients:
  - a LiteLLM team "client-<name>-<random>" with the client's models and daily budget (max_budget, budget_duration 1d);
    every key the issuer makes for the client is in that team, so LiteLLM stops the client at the daily budget;
  - an issuer token: a random value in Parameter Store (SecureString, clients/<name>/issuer-token) and only its
    SHA-256 in the issuer's clients.json.
For a client that was removed: its parameters, its keys and its team are deleted.
Plus one internal client, "platform-health", for the health gate: all models, its token in a root-only file.

After the health gate has passed once on this boot, reconcile also rewrites `ready` with the clients now set up.
The chat bots (Synapse) are not built yet.
"""
import hashlib
import json
import os
import secrets
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "lib"))
sys.path.insert(0, os.path.join(HERE, "..", "issuer"))
import ssm  # noqa: E402
from issuer import LiteLLM  # noqa: E402
from keys import LIFETIME, NAME  # noqa: E402

DEPLOYMENT = os.environ.get("DEPLOYMENT", "llm-platform")
STATE = os.environ.get("ISSUER_STATE_DIR", "/srv/platform/issuer")
SECRETS = os.environ.get("PLATFORM_SECRETS_DIR", "/srv/platform/secrets")
RUN = os.environ.get("PLATFORM_RUN_DIR", "/run/platform")
try:
    ISSUER_GID = __import__("grp").getgrnam("platform-issuer").gr_gid  # clients.json: root, readable by the issuer
except KeyError:
    ISSUER_GID = -1
HEALTH = "platform-health"
FIELDS = ("models", "key_budget_usd", "keys_alive", "keys_per_hour", "key_lifetime")


def log(step, msg, **kw):
    print(json.dumps({"time": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "step": step, "msg": msg, **kw}),
          flush=True)


def param(name):
    return f"/{DEPLOYMENT}/{name}"


def write_private(path, text, mode=0o600, gid=-1):
    tmp = path + ".tmp"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, mode)
    with os.fdopen(fd, "w") as f:
        f.write(text)
    if gid >= 0:
        os.chown(tmp, 0, gid)
    os.chmod(tmp, mode)
    os.replace(tmp, path)


def wanted_clients(models):
    clients = json.loads(ssm.get(param("clients")))
    for name, c in clients.items():
        if not NAME.match(name) or name == HEALTH:
            raise ValueError(f"bad client name {name!r}")
        if not set(c["models"]) <= set(models):
            raise ValueError(f"client {name}: unknown model in {c['models']}")
        if "key_lifetime" in c and not LIFETIME.match(c["key_lifetime"]):
            raise ValueError(f"client {name}: bad key_lifetime")
    clients[HEALTH] = {"models": sorted(models), "key_budget_usd": 0.01, "daily_budget_usd": 0.5,
                       "keys_alive": 4, "keys_per_hour": 60, "key_lifetime": "2m", "chat": False}
    return clients


def ensure_team(api, name, c, team_id=None):
    """The client's team. A new team gets a new id (client-<name>-<random>): LiteLLM keeps a deleted team's spend
    in memory, so a client removed and added back under the same id would start the day over budget."""
    want = {"team_alias": name, "models": c["models"], "max_budget": float(c["daily_budget_usd"]),
            "budget_duration": "1d"}
    code, info = api.call("GET", f"/team/info?team_id={team_id}") if team_id else (404, None)
    if code != 200:
        team_id = f"client-{name}-{secrets.token_hex(3)}"
        code, out = api.call("POST", "/team/new", dict(want, team_id=team_id))
        if code != 200:
            raise RuntimeError(f"team/new {name}: {code} {str(out)[:200]}")
        log("team", "created", client=name, team=team_id)
        return team_id
    have = (info or {}).get("team_info") or {}
    if (sorted(have.get("models") or []) != sorted(want["models"]) or have.get("max_budget") != want["max_budget"]
            or have.get("budget_duration") != "1d"):
        code, out = api.call("POST", "/team/update", dict(want, team_id=team_id))
        if code != 200:
            raise RuntimeError(f"team/update {name}: {code} {str(out)[:200]}")
        log("team", "updated", client=name, team=team_id)
    return team_id


def ensure_token(name, current):
    """Returns the token's SHA-256. A new token only if the client has none, or its parameter is gone."""
    if name == HEALTH:
        path = os.path.join(SECRETS, "health-token")
        if not os.path.exists(path):
            write_private(path, secrets.token_urlsafe(32))
            log("token", "created", client=name)
        with open(path) as f:
            return hashlib.sha256(f.read().strip().encode()).hexdigest()
    pname = param(f"clients/{name}/issuer-token")
    if current.get("token_sha256") and ssm.exists(pname):
        return current["token_sha256"]
    token = "pit-" + secrets.token_urlsafe(32)
    ssm.put(pname, token, secure=True)
    log("token", "created", client=name, parameter=pname)
    return hashlib.sha256(token.encode()).hexdigest()


def remove_client(api, name, team_id):
    code, out = api.call("GET", f"/key/list?team_id={team_id}&return_full_object=true&size=100")
    tokens = [k.get("token") for k in (out or {}).get("keys", []) if isinstance(k, dict) and k.get("token")]
    if tokens:
        api.call("POST", "/key/delete", {"keys": tokens})
    if team_id:
        api.call("POST", "/team/delete", {"team_ids": [team_id]})
    for p in ("issuer-token", "matrix-bot-token"):
        ssm.delete(param(f"clients/{name}/{p}"))
    log("client", "removed", client=name, keys_deleted=len(tokens))


def write_ready(clients):
    with open(os.path.join(RUN, "health-ok")) as f:
        facts = json.load(f)
    facts["clients"] = sorted(n for n in clients if n != HEALTH)
    facts["written"] = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
    ssm.put(param("ready"), json.dumps(facts, sort_keys=True))
    log("ready", "written", clients=facts["clients"])


def main():
    with open(os.path.join(SECRETS, "litellm-master-key")) as f:
        api = LiteLLM(os.environ.get("ISSUER_LITELLM_URL", "http://127.0.0.1:4000"), f.read().strip())
    models = json.loads(ssm.get(param("models")))
    wanted = wanted_clients(models)
    path = os.path.join(STATE, "clients.json")
    try:
        with open(path) as f:
            current = json.load(f)
    except FileNotFoundError:
        current = {}
    out = {}
    for name, c in sorted(wanted.items()):
        entry = {k: c[k] for k in FIELDS if k in c}
        entry["team_id"] = ensure_team(api, name, c, current.get(name, {}).get("team_id"))
        entry["token_sha256"] = ensure_token(name, current.get(name, {}))
        out[name] = entry
    for name in sorted(set(current) - set(wanted)):
        remove_client(api, name, current[name].get("team_id"))
    if out != current:
        write_private(path, json.dumps(out, indent=2, sort_keys=True), 0o640, ISSUER_GID)
        log("clients", "written", clients=sorted(out))
    if os.path.exists(os.path.join(RUN, "health-ok")) and (out != current or "--ready" in sys.argv):
        write_ready(wanted)


if __name__ == "__main__":
    main()
