#!/bin/bash
# Builds the two guest images in /var/lib/sandbox/images, once (skipped when both exist):
#   summary-base.ext4  Ubuntu 24.04 minimal, Python, git, curl, the platform's CA, the summary script. No Docker.
#   review-base.ext4   the same base, plus Docker, the review helper, the Compose file, OpenCode's fixed config,
#                      the Semgrep rules, and the five tools' images and the Trivy database, loaded inside a build
#                      microVM. That's the only step where a guest has the internet: slot 0 gets a NAT rule for the
#                      build, and it's removed at the end (the health gate fails if any guest NAT rule is left).
# Both images: no network config for eth0 (the address comes from the kernel's ip= argument), no DNS,
# platform.internal -> 172.16.255.1, the supervisor's SSH key for root, cloud-init and snapd gone.
set -euo pipefail
S=/opt/sandbox
I=/var/lib/sandbox/images
B=/var/lib/sandbox/build
# shellcheck source=/dev/null
. $S/versions.lock
log() { printf '{"time":"%s","step":"images","msg":"%s"}\n' "$(date -u +%FT%TZ)" "$*"; }

[ -s $I/review-base.ext4 ] && [ -s $I/summary-base.ext4 ] && { log "both images exist"; exit 0; }
mkdir -p $I $B
cd $B

log "Ubuntu root archive, checked against Canonical's SHA256SUMS"
tarball=$(basename "$UBUNTU_ROOT_URL")
[ -s "$tarball" ] || curl -fsSLO "$UBUNTU_ROOT_URL"
curl -fsSL -o SHA256SUMS "$(dirname "$UBUNTU_ROOT_URL")/SHA256SUMS"
grep " \*\?$tarball\$" SHA256SUMS | sed 's/ \*/  /' | sha256sum -c - > /dev/null

chroot_run() { # chroot_run <root> <script>: with /proc, /dev, /sys and the host's resolver, for apt only
  local r=$1
  mount --bind /proc "$r/proc"; mount --bind /dev "$r/dev"; mount --bind /dev/pts "$r/dev/pts"; mount --bind /sys "$r/sys"
  rm -f "$r/etc/resolv.conf"; cp /run/systemd/resolve/resolv.conf "$r/etc/resolv.conf"
  local rc=0
  chroot "$r" /bin/bash -euc "$2" || rc=$?
  umount "$r/dev/pts" "$r/dev" "$r/proc" "$r/sys"
  rm -f "$r/etc/resolv.conf"; : > "$r/etc/resolv.conf"   # no DNS in a guest
  return $rc
}

log "The base root: packages, then the configuration every guest shares"
R=$B/base
rm -rf $R && mkdir -p $R
tar --numeric-owner -xJpf "$tarball" -C $R
chroot_run $R 'export DEBIAN_FRONTEND=noninteractive; apt-get update -qq > /dev/null
  apt-get install -y -qq --no-install-recommends git curl ca-certificates openssh-server python3 > /dev/null
  apt-get purge -y -qq snapd cloud-init > /dev/null 2>&1 || true; apt-get autoremove -y -qq > /dev/null; apt-get clean'
echo '/dev/vda / ext4 defaults 0 1' > $R/etc/fstab
echo sbx-guest > $R/etc/hostname
rm -f $R/etc/systemd/network/*.network $R/etc/netplan/*.yaml
printf '127.0.0.1 localhost sbx-guest\n172.16.255.1 platform.internal\n' > $R/etc/hosts
install -m 0644 /etc/sandbox/platform-ca.crt $R/usr/local/share/ca-certificates/platform-ca.crt
chroot $R update-ca-certificates > /dev/null
install -d -m 0700 $R/root/.ssh
install -m 0600 /var/lib/sandbox/ssh/id_ed25519.pub $R/root/.ssh/authorized_keys
printf 'PasswordAuthentication no\nPermitRootLogin prohibit-password\nUseDNS no\n' > $R/etc/ssh/sshd_config.d/sandbox.conf
chroot $R /bin/bash -c 'rm -f /etc/ssh/ssh_host_*; ssh-keygen -q -t ed25519 -N "" -f /etc/ssh/ssh_host_ed25519_key
  systemctl enable ssh serial-getty@ttyS0 > /dev/null 2>&1
  systemctl disable systemd-networkd systemd-resolved > /dev/null 2>&1 || true
  systemctl mask systemd-networkd-wait-online > /dev/null 2>&1 || true'
# One host key for every guest: the supervisor checks it (known_hosts), so it knows it reached a guest it built.
echo "172.16.0.* $(cut -d' ' -f1,2 $R/etc/ssh/ssh_host_ed25519_key.pub)" > /var/lib/sandbox/ssh/known_hosts
chmod 0644 /var/lib/sandbox/ssh/known_hosts

log "summary-base.ext4"
SR=$B/summary
rm -rf $SR && cp -a $R $SR
install -d $SR/opt/summary
install -m 0755 $S/guest/summary/summarize.py $SR/opt/summary/summarize.py
mkfs.ext4 -q -F -d $SR $B/summary.ext4 2G
mv $B/summary.ext4 $I/summary-base.ext4

log "review root: Docker from Ubuntu's archive, the helper, Compose, OpenCode's config, the rules"
RR=$B/review
rm -rf $RR && cp -a $R $RR
chroot_run $RR 'export DEBIAN_FRONTEND=noninteractive; apt-get update -qq > /dev/null
  apt-get install -y -qq --no-install-recommends docker.io docker-compose-v2 > /dev/null; apt-get clean'
install -d $RR/opt/review $RR/opt/review/rules $RR/opt/review/opencode $RR/opt/review/trivy-cache
install -m 0755 $S/guest/review/review $RR/opt/review/review
install -m 0644 $S/guest/review/compose.yaml $RR/opt/review/compose.yaml
install -m 0644 $S/guest/review/opencode/* $RR/opt/review/opencode/
install -m 0644 $S/guest/review/rules/*.yaml $RR/opt/review/rules/
for p in supply-chain security-audit; do curl -fsSL "https://semgrep.dev/c/p/$p" -o "$RR/opt/review/rules/p-$p.yaml"; done
grep -E '^(TRIVY|SEMGREP|GITLEAKS|PR_AGENT|OPENCODE)_IMAGE=' $S/versions.lock | sed 's/ *#.*//' > $RR/opt/review/images.env
mkfs.ext4 -q -F -d $RR $I/review-build.ext4 16G

log "Build microVM on slot 0, with a temporary NAT rule: pull the five images and the Trivy database"
OUT=$(ip route show default | awk '{print $5; exit}')
DNS=$(awk '/^nameserver/ {print $2; exit}' /run/systemd/resolve/resolv.conf)
nat_on() {
  sysctl -qw net.ipv4.ip_forward=1
  iptables -t nat -A POSTROUTING -s 172.16.0.2/32 -o "$OUT" -j MASQUERADE
  iptables -I SBX-FWD 1 -i tap0 -s 172.16.0.2 -o "$OUT" ! -d 169.254.169.254 -j ACCEPT
  iptables -I SBX-FWD 1 -o tap0 -d 172.16.0.2 -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
}
nat_off() {
  iptables -t nat -D POSTROUTING -s 172.16.0.2/32 -o "$OUT" -j MASQUERADE 2> /dev/null || true
  iptables -D SBX-FWD -i tap0 -s 172.16.0.2 -o "$OUT" ! -d 169.254.169.254 -j ACCEPT 2> /dev/null || true
  iptables -D SBX-FWD -o tap0 -d 172.16.0.2 -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT 2> /dev/null || true
  sysctl -qw net.ipv4.ip_forward=0
}
trap 'nat_off; /opt/sandbox/bin/sandbox-launch stop image-build > /dev/null 2>&1 || true' EXIT
nat_on
/opt/sandbox/bin/sandbox-launch boot 0 image-build build
G="ssh -i /var/lib/sandbox/ssh/id_ed25519 -o UserKnownHostsFile=/var/lib/sandbox/ssh/known_hosts -o StrictHostKeyChecking=yes -o ConnectTimeout=3 -o BatchMode=yes root@172.16.0.2"
for _ in $(seq 1 90); do $G true 2> /dev/null && break; sleep 2; done
# Docker starts at boot, before the build writes a resolver; it would keep "no DNS server", so restart it.
$G "echo nameserver $DNS > /etc/resolv.conf && systemctl restart docker"
$G 'set -e; . /opt/review/images.env
  for i in $SEMGREP_IMAGE $TRIVY_IMAGE $GITLEAKS_IMAGE $PR_AGENT_IMAGE $OPENCODE_IMAGE; do docker pull -q "$i"; done
  docker run --rm -v /opt/review/trivy-cache:/root/.cache/trivy "$TRIVY_IMAGE" image --download-db-only --cache-dir /root/.cache/trivy --quiet
  docker images --digests --format "{{.Repository}}:{{.Tag}} {{.Digest}} {{.Size}}"; du -sh /opt/review/trivy-cache; df -h / | tail -1
  : > /etc/resolv.conf; sync'
$G 'systemctl poweroff' 2> /dev/null || true
for _ in $(seq 1 60); do pgrep -f -- '--id image-build( |$)' > /dev/null || break; sleep 1; done
mv /srv/jailer/firecracker/image-build/root/rootfs.ext4 $I/review-base.ext4
chown root:root $I/review-base.ext4
chmod 0444 $I/*.ext4
nat_off
trap - EXIT
/opt/sandbox/bin/sandbox-launch stop image-build > /dev/null
rm -rf $B/base $B/summary $B/review
log "done: $(ls -s --block-size=M $I | tr '\n' ' ')"
