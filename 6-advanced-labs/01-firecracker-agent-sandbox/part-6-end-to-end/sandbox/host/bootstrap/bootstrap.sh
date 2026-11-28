#!/bin/bash
# sandbox-bootstrap: runs as root at every boot, started by sandbox-bootstrap.service. Every step is safe to run
# again. Status: the preflight checks are written; the rest is milestone 4. Until then the host stops here and
# never reports healthy, so the supervisor claims no run.
set -euo pipefail
CONFIG=/etc/sandbox/config.json

log() { printf '{"time":"%s","step":"%s","msg":"%s"}\n' "$(date -u +%FT%TZ)" "$1" "$2"; }
cfg() { python3 -c 'import functools,json,sys; print(functools.reduce(lambda d, k: d[k], sys.argv[2:], json.load(open(sys.argv[1]))))' "$CONFIG" "$@"; }

# The SSM Agent must honour interpolationType ENV_VAR (3.3.2746.0 or newer); an older one substitutes text.
agent_version_ok() {
  local v
  v=$(snap list amazon-ssm-agent 2>/dev/null | awk 'NR==2 {print $2}')
  [ -n "$v" ] && [ "$(printf '%s\n3.3.2746.0\n' "$v" | sort -V | head -1)" = "3.3.2746.0" ]
}

preflight() {
  [ -e /dev/kvm ] || { log preflight "/dev/kvm missing: nested virtualization is off"; return 1; }
  snap refresh amazon-ssm-agent > /dev/null 2>&1 || true
  agent_version_ok || { log preflight "SSM Agent older than 3.3.2746.0"; return 1; }
  local free_gb
  free_gb=$(df --output=avail -BG / | tail -1 | tr -dc 0-9)
  [ "$free_gb" -ge 30 ] || { log preflight "only ${free_gb} GB free on /"; return 1; }
  log preflight "kvm, SSM Agent and disk ok; platform $(cfg platform private_ip), client $(cfg client_name)"
}

main() {
  preflight
  # Milestone 4, in this order: the platform's ready record and a live call to it, packages (nginx with the
  # stream module, tinyproxy, the Python environment with hashes), Firecracker and the jailer v1.17.0 with the
  # release checksum, the kernel and the Ubuntu archive, secrets and the platform's CA, users and the sudoers
  # allowlist, network (TAPs, the gateway address, the firewall), the two guest images, the services, the
  # health gate, then "healthy".
  log stack "not built yet (milestone 4): the host is not healthy"
  exit 1
}

main "$@"
