#!/bin/bash
# The instance metadata (and so the host's role) for root and LiteLLM's user only. Host processes are matched by
# uid in OUTPUT; containers on a Docker bridge are forwarded, so DOCKER-USER refuses them all. Runs before Docker
# (platform-firewall.service) and again from bootstrap. Safe to run again.
set -euo pipefail
LITELLM_UID=${LITELLM_UID:-10100}
MD=169.254.169.254
iptables -N PLATFORM-METADATA 2> /dev/null || iptables -F PLATFORM-METADATA
iptables -A PLATFORM-METADATA -m owner --uid-owner 0 -j RETURN
iptables -A PLATFORM-METADATA -m owner --uid-owner "$LITELLM_UID" -j RETURN
iptables -A PLATFORM-METADATA -p tcp -j REJECT --reject-with tcp-reset
iptables -A PLATFORM-METADATA -j REJECT
iptables -C OUTPUT -d $MD -j PLATFORM-METADATA 2> /dev/null || iptables -I OUTPUT 1 -d $MD -j PLATFORM-METADATA
# Containers on a Docker bridge: forwarded traffic (DOCKER-USER), and INPUT too, for a metadata address that is
# local to the host (the milestone 2 bench; on EC2 it isn't, and hop limit 1 drops forwarded replies anyway).
iptables -C INPUT -d $MD ! -i lo -j REJECT 2> /dev/null || iptables -I INPUT 1 -d $MD ! -i lo -j REJECT
# Docker keeps an existing DOCKER-USER chain and its rules.
iptables -N DOCKER-USER 2> /dev/null || true
iptables -C DOCKER-USER -d $MD -j REJECT 2> /dev/null || iptables -I DOCKER-USER 1 -d $MD -j REJECT
