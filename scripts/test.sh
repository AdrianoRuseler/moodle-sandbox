#!/usr/bin/env bash
# Smoke tests for the sandbox, run from a throw-away container on the
# sandbox network (the same view Moodle has).
#
#   scripts/test.sh          # quick checks
#   scripts/test.sh --full   # also run Jobe's own test suite
set -uo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/lib.sh"

CURL_IMAGE="curlimages/curl:latest"
failures=0

curl_net() {
  docker run --rm --network "$SANDBOX_NETWORK" "$CURL_IMAGE" -fsS --max-time 20 "$@"
}

check() {  # check "description" command...
  local desc="$1"; shift
  if "$@"; then ok "$desc"; else fail "$desc"; failures=$((failures + 1)); fi
}

info "Containers"
docker compose ps

info "Jobe (CodeRunner)"
check "Jobe lists languages" bash -c '
  out="$(docker run --rm --network "'"$SANDBOX_NETWORK"'" "'"$CURL_IMAGE"'" -fsS --max-time 20 \
        http://jobe/jobe/index.php/restapi/languages)" || exit 1
  echo "    $out" | cut -c1-200
  [[ "$out" == *python3* ]]'

check "Jobe runs a Python program" bash -c '
  payload="{\"run_spec\":{\"language_id\":\"python3\",\"sourcecode\":\"print(\\\"hello sandbox\\\")\"}}"
  out="$(docker run --rm --network "'"$SANDBOX_NETWORK"'" "'"$CURL_IMAGE"'" -fsS --max-time 30 \
        -H "Content-Type: application/json; charset=utf-8" -X POST --data "$payload" \
        http://jobe/jobe/index.php/restapi/runs)" || exit 1
  echo "    $out" | cut -c1-200
  [[ "$out" == *"hello sandbox"* ]]'

info "goemaxima (STACK)"
check "goemaxima answers on :8080 (/metrics)" bash -c '
  out="$(docker run --rm --network "'"$SANDBOX_NETWORK"'" "'"$CURL_IMAGE"'" -fsS --max-time 20 \
        http://maxima:8080/metrics)" || exit 1
  [[ -n "$out" ]]'

info "Isolation"
check "Jobe cannot reach the internet" bash -c '
  ! docker exec jobe python3 -c "import urllib.request; urllib.request.urlopen(\"https://example.com\", timeout=5)" >/dev/null 2>&1'

internal="$(docker network inspect -f '{{.Internal}}' "$SANDBOX_NETWORK" 2>/dev/null || echo missing)"
check "Network '$SANDBOX_NETWORK' is internal" test "$internal" = "true"

if [[ "${1:-}" == "--full" ]]; then
  info "Jobe test suite (takes a few minutes)"
  check "Jobe testsubmit.py" docker exec -t jobe /usr/bin/python3 /var/www/html/jobe/testsubmit.py
fi

echo
if [[ $failures -eq 0 ]]; then
  ok "All checks passed"
else
  fail "$failures check(s) failed"
  exit 1
fi
