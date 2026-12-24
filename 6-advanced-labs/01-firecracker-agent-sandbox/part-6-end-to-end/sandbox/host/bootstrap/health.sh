#!/bin/bash
# The sandbox host's health gate, at the end of every bootstrap. It boots a probe microVM in slot 0 and checks, from
# inside the guest, what each firewall stage lets through and what it doesn't; then a test key at the platform.
# Only when every check passes it writes /run/sandbox/healthy. The supervisor claims no run before that.
set -uo pipefail
CONFIG=/etc/sandbox/config.json
cfg() { python3 -c 'import functools,json,sys; print(functools.reduce(lambda d, k: d[k], sys.argv[2:], json.load(open(sys.argv[1]))))' "$CONFIG" "$@"; }
REPO=$(python3 -c 'import json; print(json.load(open("/etc/sandbox/config.json"))["repos"][0])')
L=/opt/sandbox/bin/sandbox-launch
pass=0; fail=0
ok() { printf '  PASS  %s\n' "$1"; pass=$((pass + 1)); }
no() { printf '  FAIL  %s\n' "$1"; fail=$((fail + 1)); }
check() { local what=$1; shift; if "$@" > /dev/null 2>&1; then ok "$what"; else no "$what"; fi; }
refused() { local what="blocked: $1"; shift; if "$@" > /dev/null 2>&1; then no "$what"; else ok "$what"; fi; }
g() { ssh -i /var/lib/sandbox/ssh/id_ed25519 -o UserKnownHostsFile=/var/lib/sandbox/ssh/known_hosts -o StrictHostKeyChecking=yes \
  -o BatchMode=yes -o ConnectTimeout=3 -o LogLevel=ERROR root@172.16.0.2 "$@"; }
# A closed port must fail at once (a TCP reset), not hang: each probe gets 8 seconds.
fast_refusal() { local t0=$SECONDS; ! g "$1" > /dev/null 2>&1 && [ $((SECONDS - t0)) -lt 8 ]; }

rm -f /run/sandbox/healthy
echo "health gate: $(date -u +%FT%TZ)"
$L stop health-probe > /dev/null 2>&1 || true
$L stage 0 fetch > /dev/null
$L boot 0 health-probe probe > /dev/null
for _ in $(seq 1 60); do g true 2> /dev/null && break; sleep 1; done
check "the probe microVM booted (jailer, slot 0, ip= boot argument)" g true
check "the guest has its slot's address 172.16.0.2, from the kernel's ip= argument" g "grep -q ip=172.16.0.2:: /proc/cmdline && grep -q 172.16.0.2 /proc/net/fib_trie"

echo "stage fetch:"
check "github.com through the fetch proxy" g "https_proxy=http://172.16.255.1:3128 timeout 30 git ls-remote https://github.com/$REPO.git HEAD"
refused "example.com through the proxy" g "https_proxy=http://172.16.255.1:3128 curl -s -m 8 -o /dev/null https://example.com"
refused "api.github.com through the proxy" g "https_proxy=http://172.16.255.1:3128 curl -s -m 8 -o /dev/null https://api.github.com"
refused "the internet directly (1.1.1.1:443)" g "curl -s -m 5 -o /dev/null https://1.1.1.1"
refused "the instance metadata" g "curl -s -m 5 -o /dev/null http://169.254.169.254/latest/meta-data/"
refused "the platform's issuer port directly" g "curl -s -m 5 -o /dev/null https://$(cfg platform private_ip):$(cfg platform ports issuer)"
check "platform.internal:443 through the local gateway (TLS checked against the platform's CA)" \
  g "curl -s -m 10 -o /dev/null -w '%{http_code}' https://platform.internal/v1/models | grep -q 404"

echo "stage review:"
$L stage 0 review > /dev/null
check "the fetch proxy is refused at once" fast_refusal "curl -s -m 20 -o /dev/null http://172.16.255.1:3128"
check "platform.internal:443 still reachable" g "curl -s -m 10 -o /dev/null -w '%{http_code}' https://platform.internal/v1/models | grep -q 404"

echo "stage closed:"
$L stage 0 closed > /dev/null
check "platform.internal:443 is refused at once" fast_refusal "curl -s -m 20 -o /dev/null https://platform.internal/v1/models"
$L stop health-probe > /dev/null

echo "the host:"
refused "a NAT rule for a guest" sh -c "iptables -t nat -S POSTROUTING | grep -q -- '-s 172.16.0.'"
refused "the metadata, for the gateway's user" runuser -u sandbox-gw -- curl -s -m 3 -o /dev/null http://169.254.169.254/
refused "Docker on this host" command -v docker
check "a test key from the platform's issuer, then deleted" python3 - << 'PY'
import http.client, json, ssl, sys, time
c = json.load(open("/etc/sandbox/config.json"))["platform"]
tok = open("/etc/sandbox/secrets/issuer-token").read().strip()
def call(m, p, b=None):
    h = http.client.HTTPSConnection(c["hostname"], c["ports"]["issuer"], context=ssl.create_default_context(cafile="/etc/sandbox/platform-ca.crt"), timeout=20)
    h.request(m, p, json.dumps(b) if b else None, {"Authorization": "Bearer " + tok, "Content-Type": "application/json"})
    r = h.getresponse(); r.read(); return r.status
alias = f"health-{int(time.time())}"
sys.exit(0 if call("POST", "/v1/keys", {"alias": alias, "model": "review-model"}) == 201 and call("DELETE", f"/v1/keys/{alias}") == 200 else 1)
PY

echo "health gate: $pass passed, $fail failed"
if [ "$fail" -eq 0 ]; then
  printf '{"time": "%s", "passed": %d}\n' "$(date -u +%FT%TZ)" "$pass" > /run/sandbox/healthy
  exit 0
fi
exit 1
