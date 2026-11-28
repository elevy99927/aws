#!/bin/bash
# platform-bootstrap: runs as root at every boot, started by platform-bootstrap.service. Every step is safe to
# run again. Status: the data volume step is written; the rest is milestone 2. Until then the host stops here
# and never writes the "ready" parameter, so no client uses it.
set -euo pipefail
# shellcheck source=/dev/null
. /etc/platform.env

log() { printf '{"time":"%s","step":"%s","msg":"%s"}\n' "$(date -u +%FT%TZ)" "$1" "$2"; }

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
  mkdir -p /srv/platform
  mountpoint -q /srv/platform || mount -o nodev,nosuid "$dev" /srv/platform
  log data-volume "mounted on /srv/platform"
}

main() {
  log start "bundle ${BUNDLE_SHA256:0:12}, deployment $DEPLOYMENT"
  data_volume
  # Milestone 2, in this order: packages (Docker from Docker's apt repository, pinned; cosign), first-boot
  # secrets on the data volume, the CA and the gateway certificate, the images by digest (LiteLLM's signature
  # checked), the stack, platform-reconcile, the metadata firewall, the health gate, then the "ready" parameter.
  log stack "not built yet (milestone 2): the host is not ready"
  exit 1
}

main "$@"
