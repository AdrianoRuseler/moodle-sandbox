#!/usr/bin/env bash
# Update and (re)start the sandbox.
#   official mode: pull the newest images from Docker Hub
#   local mode:    rebuild images from source (scripts/build-local.sh)
# Then recreate changed containers, remove old images and run the tests.
#
#   scripts/update.sh            # update everything
#   scripts/update.sh --no-test  # skip scripts/test.sh
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/lib.sh"

run_tests=1
[[ "${1:-}" == "--no-test" ]] && run_tests=0

"$ROOT/scripts/create-network.sh"

if is_local_mode; then
  info "Mode: local build"
  "$ROOT/scripts/build-local.sh"
else
  info "Mode: official images"
  docker compose pull
fi

info "Starting containers"
docker compose up -d --remove-orphans

info "Removing unused images"
docker image prune -f >/dev/null

if [[ $run_tests -eq 1 ]]; then
  info "Waiting for services to start"
  sleep 15
  "$ROOT/scripts/test.sh"
fi
