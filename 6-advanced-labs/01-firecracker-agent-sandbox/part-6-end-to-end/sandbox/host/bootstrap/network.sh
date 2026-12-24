#!/bin/bash
# sandbox-network: the guests' side of the host, at every boot, before nginx and tinyproxy start.
#   - tap0 ... tapN-1, persistent, each owned by its slot's user (sbx-slotN), slot N on 172.16.0.(4N+1)/30
#   - one gateway address, 172.16.255.1, on a dummy interface: :443 the local gateway, :3128 the fetch proxy
#   - the firewall: guests forward nothing (no NAT, no internet, no metadata, no other guest); they reach only the
#     gateway address, through their slot's chain, which the launcher switches between fetch, review, summary
#     and closed. A closed port answers with a TCP reset, so a client fails at once instead of hanging.
#   - on the host itself: only root and the supervisor reach the instance metadata; the local gateway's user
#     reaches the platform's port 443 and nothing else.
# Safe to run again: it rebuilds its own chains from scratch.
set -euo pipefail
CONFIG=/etc/sandbox/config.json
cfg() { python3 -c 'import functools,json,sys; print(functools.reduce(lambda d, k: d[k], sys.argv[2:], json.load(open(sys.argv[1]))))' "$CONFIG" "$@"; }
SLOTS=$(cfg tap_slots)
PLATFORM_IP=$(cfg platform private_ip)
GW=172.16.255.1

sysctl -qw net.ipv4.ip_forward=0
for n in $(seq 0 $((SLOTS - 1))); do
  uid=$((10000 + n))
  ip link show "tap$n" > /dev/null 2>&1 || ip tuntap add "tap$n" mode tap user $uid group $uid
  ip addr replace "172.16.0.$((4 * n + 1))/30" dev "tap$n"
  sysctl -qw "net.ipv6.conf.tap$n.disable_ipv6=1"
  ip link set "tap$n" up
done
ip link show gw0 > /dev/null 2>&1 || ip link add gw0 type dummy
ip addr replace $GW/32 dev gw0
sysctl -qw net.ipv6.conf.gw0.disable_ipv6=1
ip link set gw0 up

# Our own chains, hooked once into the built-in ones. Nothing else on this host writes iptables (no Docker).
hook() { iptables -C "$1" "${@:2}" 2> /dev/null || iptables -I "$1" 1 "${@:2}"; }
fresh() { iptables -N "$1" 2> /dev/null || iptables -F "$1"; }

fresh SBX-FWD
iptables -A SBX-FWD -i tap+ -j DROP
iptables -A SBX-FWD -o tap+ -j DROP
hook FORWARD -j SBX-FWD

fresh SBX-IN
iptables -A SBX-IN -i tap+ -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
for n in $(seq 0 $((SLOTS - 1))); do
  chain="SBX-SLOT$n"
  iptables -N "$chain" 2> /dev/null || true   # its rules belong to the launcher; a new chain starts closed
  if [ "$(iptables -S "$chain" | wc -l)" -le 1 ]; then
    iptables -A "$chain" -p tcp -j REJECT --reject-with tcp-reset
    iptables -A "$chain" -j DROP
  fi
  iptables -A SBX-IN -i "tap$n" -s "172.16.0.$((4 * n + 2))" -d $GW -j "$chain"
done
iptables -A SBX-IN -i tap+ -p tcp -j REJECT --reject-with tcp-reset
iptables -A SBX-IN -i tap+ -j DROP
hook INPUT -j SBX-IN

fresh SBX-OUT
iptables -A SBX-OUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
iptables -A SBX-OUT -d 169.254.169.254 -m owner --uid-owner root -j ACCEPT
iptables -A SBX-OUT -d 169.254.169.254 -m owner --uid-owner sandbox -j ACCEPT
iptables -A SBX-OUT -d 169.254.169.254 -j REJECT
iptables -A SBX-OUT -m owner --uid-owner sandbox-gw -d "$PLATFORM_IP" -p tcp --dport 443 -j ACCEPT
iptables -A SBX-OUT -m owner --uid-owner sandbox-gw -j REJECT
hook OUTPUT -j SBX-OUT

# No guest NAT outside the image build (build-images.sh adds one for its build slot and removes it).
iptables -t nat -S POSTROUTING | grep -q -- '-s 172.16.0.' && echo "network: a NAT rule for a guest exists" >&2
echo "network: tap0-tap$((SLOTS - 1)), $GW, firewall chains ready"
