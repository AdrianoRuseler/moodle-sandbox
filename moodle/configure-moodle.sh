#!/usr/bin/env bash
# Apply the Moodle settings needed to use the sandbox, via Moodle's CLI.
# Run on the Docker host. Arguments:
#   $1  Moodle web container name   (default: moodle-app)
#   $2  Moodle code path in it      (default: /var/www/html)
#
# Sets:
#   - cURL blocked hosts list (all private ranges except the sandbox subnet)
#   - cURL allowed ports (adds 80 and 8080)
#   - STACK: server platform + goemaxima URL
#   - CodeRunner: Jobe server
# STACK's "Maxima version" must still be chosen in the admin page.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

CONTAINER="${1:-moodle-app}"
MDLHOME="${2:-/var/www/html}"

cfg() {  # cfg [--component=x] --name=y --set=z
  docker exec "$CONTAINER" php "$CLI" "$@"
}

CLI="$MDLHOME/admin/cli/cfg.php"
if ! docker exec "$CONTAINER" test -f "$CLI"; then
  CLI="$MDLHOME/public/admin/cli/cfg.php"
  docker exec "$CONTAINER" test -f "$CLI" || { echo "cfg.php not found in $CONTAINER"; exit 1; }
fi

echo "==> Current cURL blocked hosts:"
current="$(cfg --name=curlsecurityblockedhosts || true)"
printf '%s\n' "$current"

if [[ -z "$current" ]]; then
  new="$(python3 "$ROOT/scripts/moodle-curl-blocklist.py" </dev/null)"
else
  new="$(printf '%s\n' "$current" | python3 "$ROOT/scripts/moodle-curl-blocklist.py")"
fi
echo "==> New cURL blocked hosts:"
printf '%s\n' "$new"
cfg --name=curlsecurityblockedhosts --set="$new"

ports="$(cfg --name=curlsecurityallowedport || true)"
for p in 80 8080; do
  grep -qx "$p" <<<"$ports" || ports="$(printf '%s\n%s' "$ports" "$p" | sed '/^$/d')"
done
echo "==> cURL allowed ports: $(tr '\n' ' ' <<<"$ports")"
cfg --name=curlsecurityallowedport --set="$ports"

echo "==> STACK"
cfg --component=qtype_stack --name=platform --set=server || echo "   (qtype_stack not installed?)"
cfg --component=qtype_stack --name=maximacommandserver --set=http://maxima:8080/goemaxima || true

echo "==> CodeRunner"
cfg --component=qtype_coderunner --name=jobe_host --set=jobe || echo "   (qtype_coderunner not installed?)"

echo "==> Purging caches"
docker exec "$CONTAINER" php "${CLI%/cfg.php}/purge_caches.php" || true

echo "Done. Now open STACK settings, pick the Maxima version, and run the STACK healthcheck."
