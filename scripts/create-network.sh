#!/usr/bin/env bash
# Create the internal Docker network shared by the sandbox and Moodle.
# Safe to run repeatedly.
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/lib.sh"

if docker network inspect "$SANDBOX_NETWORK" >/dev/null 2>&1; then
  internal="$(docker network inspect -f '{{.Internal}}' "$SANDBOX_NETWORK")"
  subnet="$(docker network inspect -f '{{range .IPAM.Config}}{{.Subnet}} {{end}}' "$SANDBOX_NETWORK" | xargs)"
  ok "Network '$SANDBOX_NETWORK' exists (subnet: $subnet, internal: $internal)"
  [[ "$internal" == "true" ]] || warn "'$SANDBOX_NETWORK' is NOT internal: sandbox containers can reach the internet/host. Recreate it with this script after: docker network rm $SANDBOX_NETWORK"
  [[ "$subnet" == "$SANDBOX_SUBNET" ]] || warn "Subnet differs from SANDBOX_SUBNET=$SANDBOX_SUBNET. Moodle's cURL blocked hosts list must match the real subnet."
  exit 0
fi

# Refuse to create a subnet that is already used by another Docker network
for net in $(docker network ls -q); do
  for s in $(docker network inspect -f '{{range .IPAM.Config}}{{.Subnet}} {{end}}' "$net"); do
    [[ "$s" == "$SANDBOX_SUBNET" ]] && die "Subnet $SANDBOX_SUBNET is already used by Docker network $(docker network inspect -f '{{.Name}}' "$net"). Choose another SANDBOX_SUBNET."
  done
done

info "Creating internal network '$SANDBOX_NETWORK' ($SANDBOX_SUBNET)"
docker network create \
  --driver bridge \
  --internal \
  --subnet "$SANDBOX_SUBNET" \
  --label "org.moodle-sandbox=true" \
  "$SANDBOX_NETWORK" >/dev/null
ok "Network '$SANDBOX_NETWORK' created"
