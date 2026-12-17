#!/usr/bin/env bash
# Shared helpers for moodle-sandbox scripts. Source it, don't run it.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1

info()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok()    { printf '\033[1;32m OK\033[0m %s\n' "$*"; }
warn()  { printf '\033[1;33mWARN\033[0m %s\n' "$*" >&2; }
fail()  { printf '\033[1;31mFAIL\033[0m %s\n' "$*" >&2; }
die()   { fail "$*"; exit 1; }

[[ -f .env ]] || die "No .env file. Run: cp .env.example .env  (then edit it)"

# Export every variable from .env
set -a
# shellcheck disable=SC1091
. ./.env
set +a

: "${STACKMAXIMA_VERSION:?STACKMAXIMA_VERSION missing in .env}"
SANDBOX_NETWORK="${SANDBOX_NETWORK:-moodle-sandbox}"
SANDBOX_SUBNET="${SANDBOX_SUBNET:-172.31.250.0/24}"
TZ="${TZ:-UTC}"
COMPOSE_FILE="${COMPOSE_FILE:-compose.yaml}"
GOEMAXIMA_GIT="${GOEMAXIMA_GIT:-https://github.com/mathinstitut/goemaxima.git}"
GOEMAXIMA_REF="${GOEMAXIMA_REF:-}"
JOBE_GIT="${JOBE_GIT:-https://github.com/trampgeek/jobeinabox.git}"
JOBE_REF="${JOBE_REF:-}"

is_local_mode() { [[ "$COMPOSE_FILE" == *compose.local.yaml* ]]; }

command -v docker >/dev/null || die "docker is not installed"
docker compose version >/dev/null 2>&1 || die "docker compose plugin is not installed"
