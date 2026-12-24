#!/bin/bash
# sandbox-bootstrap: runs as root at every boot, started by sandbox-bootstrap.service. Every step is safe to run
# again. The supervisor claims no run until the health gate at the end writes /run/sandbox/healthy.
#   preflight -> packages -> Firecracker and the jailer -> the guest kernel -> users -> secrets and the platform's CA
#   -> network and firewall -> the local gateway and the fetch proxy -> the guest images -> the supervisor -> health
set -euo pipefail
S=/opt/sandbox
CONFIG=/etc/sandbox/config.json
# shellcheck source=/dev/null
. $S/versions.lock

log() { printf '{"time":"%s","step":"%s","msg":"%s"}\n' "$(date -u +%FT%TZ)" "$1" "$2"; }
cfg() { python3 -c 'import functools,json,sys; print(functools.reduce(lambda d, k: d[k], sys.argv[2:], json.load(open(sys.argv[1]))))' "$CONFIG" "$@"; }
REGION=$(cfg region)
PLATFORM_IP=$(cfg platform private_ip)
PREFIX=$(cfg platform parameter_prefix)    # /llm-platform/
CLIENT=$(cfg client_name)
SLOTS=$(cfg tap_slots)
param() { aws ssm get-parameter --region "$REGION" --name "$1" ${2:+--with-decryption} --query Parameter.Value --output json |
  python3 -c 'import json,sys; sys.stdout.write(json.load(sys.stdin))'; }

# The SSM Agent must honour interpolationType ENV_VAR (3.3.2746.0 or newer); an older one substitutes text.
agent_version_ok() {
  local v
  v=$(snap list amazon-ssm-agent 2> /dev/null | awk 'NR==2 {print $2}')
  [ -n "$v" ] && [ "$(printf '%s\n3.3.2746.0\n' "$v" | sort -V | head -1)" = "3.3.2746.0" ]
}

preflight() {
  rm -f /run/sandbox/healthy
  [ -e /dev/kvm ] || { log preflight "/dev/kvm missing: nested virtualization is off"; return 1; }
  snap refresh amazon-ssm-agent > /dev/null 2>&1 || true
  agent_version_ok || { log preflight "SSM Agent older than 3.3.2746.0"; return 1; }
  local free_gb
  free_gb=$(df --output=avail -BG / | tail -1 | tr -dc 0-9)
  [ "$free_gb" -ge 30 ] || { log preflight "only ${free_gb} GB free on /"; return 1; }
  # The platform must say it's ready (its own health gate passed) before this host uses it.
  for _ in $(seq 1 60); do param "${PREFIX}ready" > /dev/null 2>&1 && break; log preflight "the platform isn't ready yet"; sleep 20; done
  param "${PREFIX}ready" > /dev/null || { log preflight "the platform never reported ready"; return 1; }
  log preflight "kvm, SSM Agent $(snap list amazon-ssm-agent | awk 'NR==2 {print $2}'), ${free_gb} GB free, platform ready at $PLATFORM_IP"
}

packages() {
  local want=(nginx libnginx-mod-stream tinyproxy python3-boto3 e2fsprogs iptables)
  if [ "$(dpkg-query -W -f '${Status}\n' "${want[@]}" 2> /dev/null | grep -c 'install ok installed')" -eq ${#want[@]} ]; then
    log packages "present"; return 0
  fi
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq
  apt-get install -y -qq --no-install-recommends "${want[@]}" > /dev/null
  systemctl disable --now nginx tinyproxy > /dev/null 2>&1 || true   # started later, with our own units and configs
  log packages "installed ${want[*]}"
}

firecracker() {
  if [ "$(/usr/local/bin/firecracker --version 2> /dev/null | head -1)" != "Firecracker $FIRECRACKER_VERSION" ]; then
    local d u a=x86_64
    d=$(mktemp -d); u=https://github.com/firecracker-microvm/firecracker/releases/download/$FIRECRACKER_VERSION
    (cd "$d" && curl -fsSLO "$u/firecracker-$FIRECRACKER_VERSION-$a.tgz" && curl -fsSLO "$u/firecracker-$FIRECRACKER_VERSION-$a.tgz.sha256.txt" &&
      sha256sum -c "firecracker-$FIRECRACKER_VERSION-$a.tgz.sha256.txt" > /dev/null && tar -xzf "firecracker-$FIRECRACKER_VERSION-$a.tgz")
    install -m 0755 "$d/release-$FIRECRACKER_VERSION-$a/firecracker-$FIRECRACKER_VERSION-$a" /usr/local/bin/firecracker
    install -m 0755 "$d/release-$FIRECRACKER_VERSION-$a/jailer-$FIRECRACKER_VERSION-$a" /usr/local/bin/jailer
    rm -rf "$d"
  fi
  mkdir -p /var/lib/sandbox
  if [ ! -s /var/lib/sandbox/vmlinux ]; then
    curl -fsSL -o /var/lib/sandbox/vmlinux.tmp "$KERNEL_URL"
    chmod 0444 /var/lib/sandbox/vmlinux.tmp && mv /var/lib/sandbox/vmlinux.tmp /var/lib/sandbox/vmlinux
  fi
  log firecracker "$(/usr/local/bin/firecracker --version | head -1), jailer, kernel $(basename "$KERNEL_URL")"
}

users() {
  id sandbox > /dev/null 2>&1 || useradd --system --home-dir /var/lib/sandbox --shell /usr/sbin/nologin sandbox
  id sandbox-gw > /dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin sandbox-gw
  for n in $(seq 0 $((SLOTS - 1))); do
    id "sbx-slot$n" > /dev/null 2>&1 || useradd --system --uid $((10000 + n)) --user-group --no-create-home --shell /usr/sbin/nologin "sbx-slot$n"
  done
  install -d -m 0755 -o root -g root /var/lib/sandbox /var/lib/sandbox/images /var/log/sandbox
  install -d -m 0700 -o sandbox -g sandbox /var/lib/sandbox/ssh /var/lib/sandbox/runs /var/lib/sandbox/slots
  [ -s /var/lib/sandbox/ssh/id_ed25519 ] || runuser -u sandbox -- ssh-keygen -q -t ed25519 -N '' -C sandbox-supervisor -f /var/lib/sandbox/ssh/id_ed25519
  chmod 0755 /var/lib/sandbox/ssh   # known_hosts is read by root's health gate too; the private key stays 0600
  # The supervisor may run the launcher as root, and nothing else.
  echo 'sandbox ALL=(root) NOPASSWD: /opt/sandbox/bin/sandbox-launch' > /etc/sudoers.d/sandbox
  chmod 0440 /etc/sudoers.d/sandbox && visudo -cq -f /etc/sudoers.d/sandbox
  log users "sandbox, sandbox-gw, sbx-slot0..$((SLOTS - 1)); sudo for the launcher only"
}

secrets() {
  install -d -m 0750 -o root -g sandbox /etc/sandbox/secrets
  param "${PREFIX}clients/$CLIENT/issuer-token" decrypt > /etc/sandbox/secrets/issuer-token.tmp
  chown root:sandbox /etc/sandbox/secrets/issuer-token.tmp && chmod 0440 /etc/sandbox/secrets/issuer-token.tmp
  mv /etc/sandbox/secrets/issuer-token.tmp /etc/sandbox/secrets/issuer-token
  param "${PREFIX}ca-cert" > /etc/sandbox/platform-ca.crt
  chmod 0644 /etc/sandbox/platform-ca.crt
  openssl x509 -in /etc/sandbox/platform-ca.crt -noout > /dev/null
  grep -q " platform.internal$" /etc/hosts || echo "$PLATFORM_IP platform.internal" >> /etc/hosts
  log secrets "the issuer token (root:sandbox 0440) and the platform's CA; platform.internal -> $PLATFORM_IP"
}

network() {
  install -m 0644 $S/systemd/sandbox-network.service /etc/systemd/system/
  systemctl daemon-reload
  systemctl enable sandbox-network.service > /dev/null 2>&1
  systemctl restart sandbox-network.service
  log network "$(journalctl -u sandbox-network -n 1 -o cat)"
}

gateways() {
  # The local gateway: nginx's stream module passes 172.16.255.1:443 to the platform's port 443, as TCP. It has no
  # certificate and reads no request. Its workers run as sandbox-gw, which the firewall lets reach that one port.
  cat > /etc/nginx/nginx.conf << NGINX
load_module /usr/lib/nginx/modules/ngx_stream_module.so;
user sandbox-gw;
worker_processes 1;
pid /run/nginx.pid;
error_log /var/log/nginx/error.log;
events { worker_connections 256; }
stream {
  log_format basic '\$remote_addr [\$time_local] \$status \$bytes_sent \$bytes_received \$session_time';
  access_log /var/log/nginx/gateway.log basic;
  limit_conn_zone \$binary_remote_addr zone=perguest:1m;
  server {
    listen 172.16.255.1:443;
    proxy_pass $PLATFORM_IP:443;
    proxy_connect_timeout 5s;
    proxy_timeout 300s;
    limit_conn perguest 20;
  }
}
NGINX
  nginx -t -q
  # The fetch proxy: CONNECT to github.com:443 only.
  printf '^github\\.com$\n' > /etc/tinyproxy/filter
  cat > /etc/tinyproxy/tinyproxy.conf << 'TINY'
User tinyproxy
Group tinyproxy
Port 3128
Listen 172.16.255.1
Timeout 120
MaxClients 20
Allow 172.16.0.0/24
ConnectPort 443
Filter "/etc/tinyproxy/filter"
FilterDefaultDeny Yes
FilterExtended Yes
FilterURLs No
DisableViaHeader Yes
LogLevel Connect
LogFile "/var/log/tinyproxy/tinyproxy.log"
PidFile "/run/tinyproxy/tinyproxy.pid"
TINY
  systemctl enable nginx tinyproxy > /dev/null 2>&1
  systemctl restart nginx tinyproxy
  log gateways "local gateway 172.16.255.1:443 -> $PLATFORM_IP:443; fetch proxy 172.16.255.1:3128 -> github.com only"
}

images() {
  $S/bootstrap/build-images.sh
}

services() {
  install -m 0644 $S/systemd/sandbox-supervisor.service /etc/systemd/system/
  install -d -m 0755 -o sandbox -g sandbox /run/sandbox /run/sandbox/wake
  systemctl daemon-reload
  systemctl enable sandbox-supervisor.service > /dev/null 2>&1
  log services "sandbox-supervisor enabled"
}

health() {
  if $S/bootstrap/health.sh; then
    systemctl restart sandbox-supervisor.service
    log health "healthy: the supervisor may claim runs"
  else
    log health "the health gate failed: the host is not healthy"
    return 1
  fi
}

main() {
  log bootstrap "start, bundle $(cut -d= -f2 /etc/sandbox/bundle.env | cut -c1-12)"
  preflight
  packages
  firecracker
  users
  secrets
  network
  gateways
  images
  services
  health
  log bootstrap "done"
}

main "$@"
