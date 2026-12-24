#!/bin/bash
# platform-bootstrap: runs as root at every boot, started by platform-bootstrap.service. Every step is safe to
# run again. `ready` is cleared first and written only by the health gate, so no client uses a half-built host.
set -euo pipefail
P=${PLATFORM_HOME:-/opt/platform}
D=/srv/platform
# shellcheck source=/dev/null
. /etc/platform.env
# shellcheck source=/dev/null
. "$P/versions.lock"
# Fixed uids, outside the system range: the postgres image's default (999) is the first uid useradd --system
# hands out, which made the issuer's user the owner of LiteLLM's database on the milestone 2 bench.
export DEPLOYMENT AWS_REGION LITELLM_UID=10100 ISSUER_UID=10101 POSTGRES_UID=10102

log() { printf '{"time":"%s","step":"%s","msg":"%s"}\n' "$(date -u +%FT%TZ)" "$1" "$2"; }
ssmc() { python3 -I "$P/lib/ssm.py" "$@"; }
unit() { systemctl "$@"; }   # the local test bench has no systemd and replaces this

clear_ready() {
  ssmc delete "/$DEPLOYMENT/ready"
  rm -f /run/platform/health-ok
  log ready "cleared"
}

# The data volume: wait for it by its id (it can attach after boot starts), format it only when it's blank,
# mount it. On Nitro instances an EBS volume is an NVMe device whose serial is the volume id without the dash.
data_volume() {
  local dev="/dev/disk/by-id/nvme-Amazon_Elastic_Block_Store_${DATA_VOLUME_ID//-/}" rc=0
  for _ in $(seq 1 60); do [ -e "$dev" ] && break; sleep 5; done
  [ -e "$dev" ] || { log data-volume "volume $DATA_VOLUME_ID never appeared"; return 1; }
  blkid -p "$dev" > /dev/null 2>&1 || rc=$?
  case $rc in
    0) ;;                                                    # already has a filesystem: keep it
    2) log data-volume "blank, formatting"; mkfs.ext4 -q -L platform-data "$dev" ;;
    *) log data-volume "blkid failed ($rc), not touching the volume"; return 1 ;;
  esac
  mkdir -p $D
  mountpoint -q $D || mount -o nodev,nosuid "$dev" $D
  log data-volume "mounted on $D"
}

# Docker, Compose and nginx from Ubuntu's archive, signed by Ubuntu, at the versions in versions.lock. The archive
# keeps only the newest version of a package, so apt reads it as it was on APT_SNAPSHOT (snapshot.ubuntu.com):
# the pinned versions stay installable. Two users: LiteLLM's (the only non-root user the metadata firewall allows) and the issuer's.
packages() {
  local want=(docker.io="$DOCKER_IO_VERSION" docker-compose-v2="$COMPOSE_V2_VERSION" nginx="$NGINX_VERSION")
  if ! dpkg-query -W -f '${Package}=${Version}\n' docker.io docker-compose-v2 nginx 2> /dev/null | sort |
      cmp -s - <(printf '%s\n' "${want[@]}" | sort); then
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq --snapshot "$APT_SNAPSHOT"
    apt-get install -y -qq --no-install-recommends --snapshot "$APT_SNAPSHOT" "${want[@]}" > /dev/null
    log packages "installed ${want[*]}"
  fi
  if ! command -v cosign > /dev/null; then   # not in Ubuntu's archive: the release binary, checked by its hash
    [ -n "$COSIGN_URL" ] || { log packages "cosign isn't pinned in versions.lock"; return 1; }
    curl -fsSL -o /usr/local/bin/cosign.tmp "$COSIGN_URL"
    echo "$COSIGN_SHA256  /usr/local/bin/cosign.tmp" | sha256sum -c - > /dev/null
    chmod 0755 /usr/local/bin/cosign.tmp && mv /usr/local/bin/cosign.tmp /usr/local/bin/cosign
  fi
  local u
  for u in litellm:$LITELLM_UID platform-issuer:$ISSUER_UID platform-pg:$POSTGRES_UID; do
    id "${u%%:*}" > /dev/null 2>&1 ||
      useradd --uid "${u#*:}" --user-group --no-create-home --shell /usr/sbin/nologin "${u%%:*}"
  done
}

# First boot only: the secrets, on the data volume. They never leave the host.
secrets() {
  install -d -m 0710 -o root -g platform-issuer $D/secrets
  local f
  for f in litellm-master-key:sk- litellm-salt-key:sk- pg-password:; do
    [ -s "$D/secrets/${f%%:*}" ] ||
      (umask 077; python3 -c 'import secrets,sys; print(sys.argv[1] + secrets.token_hex(24))' "${f#*:}" \
        > "$D/secrets/${f%%:*}")
  done
  chown root:platform-issuer $D/secrets/litellm-master-key; chmod 0440 $D/secrets/litellm-master-key
  chmod 0400 $D/secrets/litellm-salt-key $D/secrets/pg-password
  chown platform-pg:platform-pg $D/secrets/pg-password   # PostgreSQL runs as platform-pg and reads it
  (umask 077; {
    echo "POSTGRES_IMAGE=$POSTGRES_IMAGE"
    echo "LITELLM_IMAGE=$LITELLM_IMAGE"
    echo "LITELLM_UID=$LITELLM_UID"
    echo "POSTGRES_UID=$POSTGRES_UID"
    echo "BEDROCK_REGION=$BEDROCK_REGION"
    echo "LITELLM_MASTER_KEY=$(cat $D/secrets/litellm-master-key)"
    echo "LITELLM_SALT_KEY=$(cat $D/secrets/litellm-salt-key)"
    echo "PG_PASSWORD=$(cat $D/secrets/pg-password)"
  } > $D/secrets/stack.env)
  install -d -m 0700 -o platform-pg -g platform-pg $D/postgres
  [ "$(stat -c %u $D/postgres)" = "$POSTGRES_UID" ] || chown -R platform-pg:platform-pg $D/postgres
  install -d -m 0750 -o platform-issuer -g platform-issuer $D/issuer
  log secrets "in place"
}

ca() {
  "$P/bootstrap/ca.sh" $D/ca "$PRIVATE_IP"
  ssmc put "/$DEPLOYMENT/ca-cert" < $D/ca/ca.crt
  grep -q ' platform.internal$' /etc/hosts || echo "$PRIVATE_IP platform.internal" >> /etc/hosts
  log ca "$(openssl x509 -in $D/ca/ca.crt -noout -fingerprint -sha256 | cut -d= -f2)"
}

litellm_config() {
  install -d -m 0755 $D/litellm
  python3 -I "$P/stack/render_config.py" --models "$(cat /etc/platform-models.json)" --region "$BEDROCK_REGION" \
    > $D/litellm/config.yaml.tmp
  chmod 0644 $D/litellm/config.yaml.tmp && mv $D/litellm/config.yaml.tmp $D/litellm/config.yaml
}

gateway() {
  sed "s/@PRIVATE_IP@/$PRIVATE_IP/g" "$P/gateway/platform.conf.in" > /etc/nginx/conf.d/platform.conf
  install -m 0644 "$P/gateway/platform-litellm.inc" /etc/nginx/platform-litellm.inc
  rm -f /etc/nginx/sites-enabled/default
  nginx -t -q
  unit enable nginx
  unit reload-or-restart nginx
  log gateway "listening on $PRIVATE_IP: 443, 8443, 8448"
}

# By digest, and LiteLLM's signature checked: a digest alone doesn't prove who built the image.
images() {
  docker image inspect "$POSTGRES_IMAGE" > /dev/null 2>&1 || docker pull -q "$POSTGRES_IMAGE"
  docker image inspect "$LITELLM_IMAGE" > /dev/null 2>&1 || docker pull -q "$LITELLM_IMAGE"
  cosign verify --certificate-identity "$LITELLM_COSIGN_IDENTITY" \
    --certificate-oidc-issuer "$LITELLM_COSIGN_ISSUER" "$LITELLM_IMAGE" > /dev/null
  log images "pulled; LiteLLM's signature verified"
}

firewall() {
  install -m 0644 "$P"/systemd/platform-*.service "$P"/systemd/platform-*.timer /etc/systemd/system/
  unit daemon-reload
  unit enable platform-firewall.service
  LITELLM_UID=$LITELLM_UID "$P/bootstrap/firewall.sh"
  log firewall "metadata for root and uid $LITELLM_UID only"
}

stack() {
  docker compose -f "$P/stack/compose.yaml" --env-file $D/secrets/stack.env up -d --quiet-pull
  local c s
  for c in platform-postgres platform-litellm; do
    for _ in $(seq 1 60); do
      s=$(docker inspect --format '{{.State.Health.Status}}' $c 2> /dev/null || true)
      [ "$s" = healthy ] && break
      sleep 5
    done
    [ "$s" = healthy ] || { log stack "$c is $s"; return 1; }
  done
  log stack "postgres and litellm healthy"
}

issuer() {
  unit enable platform-issuer.service
  unit restart platform-issuer.service
  for _ in $(seq 1 30); do
    python3 -c 'import socket; socket.create_connection(("127.0.0.1", 8081), 1)' 2> /dev/null && break
    sleep 1
  done
  log issuer "listening on 127.0.0.1:8081"
}

reconcile() {
  python3 -I "$P/reconcile/reconcile.py"
  unit enable --now platform-reconcile.timer
}

health_gate() {
  python3 -I "$P/health/health_gate.py"
}

main() {
  log start "bundle ${BUNDLE_SHA256:0:12}, deployment $DEPLOYMENT"
  clear_ready
  data_volume
  packages
  firewall
  secrets
  ca
  litellm_config
  gateway
  images
  stack
  issuer
  reconcile
  health_gate
  log finish "ready"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
