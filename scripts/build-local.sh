#!/usr/bin/env bash
# Build the sandbox images locally from upstream sources, so they include
# the latest OS packages and security fixes.
#
#   scripts/build-local.sh            # build both images
#   scripts/build-local.sh jobe       # only Jobe
#   scripts/build-local.sh maxima     # only goemaxima
#
# Resulting images (used by compose.local.yaml):
#   local/jobeinabox:latest
#   local/goemaxima:${STACKMAXIMA_VERSION}
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "$0")/lib.sh"

command -v git >/dev/null || die "git is not installed (sudo apt install git)"
export DOCKER_BUILDKIT=1

targets=("$@")
[[ ${#targets[@]} -eq 0 ]] && targets=(jobe maxima)

build_jobe() {
  local ctx="$JOBE_GIT"
  [[ -n "$JOBE_REF" ]] && ctx+="#$JOBE_REF"

  local args=(--pull --no-cache -t local/jobeinabox:latest --build-arg "TZ=$TZ")
  if [[ -f secrets/api_keys ]]; then
    info "Jobe: using API keys from secrets/api_keys"
    args+=(--secret "id=api_keys,src=$ROOT/secrets/api_keys")
  else
    info "Jobe: no secrets/api_keys file, building without API keys"
  fi

  info "Jobe: building local/jobeinabox:latest from $ctx"
  docker build "${args[@]}" "$ctx"
  ok "Built local/jobeinabox:latest"
}

checkout_goemaxima() {
  local src="$1"
  if [[ -d "$src/.git" ]]; then
    git -C "$src" remote set-url origin "$GOEMAXIMA_GIT"
    git -C "$src" fetch --tags --prune --force origin
  else
    mkdir -p "$(dirname "$src")"
    git clone "$GOEMAXIMA_GIT" "$src"
  fi

  if [[ -n "$GOEMAXIMA_REF" ]]; then
    # Branch name first, then tag or commit
    git -C "$src" checkout --force --detach "origin/$GOEMAXIMA_REF" 2>/dev/null \
      || git -C "$src" checkout --force --detach "$GOEMAXIMA_REF"
  else
    git -C "$src" remote set-head origin --auto >/dev/null
    git -C "$src" checkout --force --detach origin/HEAD
  fi
  git -C "$src" clean -fdx >/dev/null
  info "goemaxima: source at $(git -C "$src" log -1 --format='%h %cd %s' --date=short)"
}

build_maxima() {
  local src="$ROOT/build/goemaxima"
  checkout_goemaxima "$src"

  [[ -x "$src/buildimage.sh" ]] || die "goemaxima: buildimage.sh not found in $src"
  if [[ -f "$src/versions" ]] && ! grep -q "$STACKMAXIMA_VERSION" "$src/versions"; then
    warn "goemaxima: $STACKMAXIMA_VERSION is not listed in $src/versions. The build will probably fail; check STACKMAXIMA_VERSION or GOEMAXIMA_REF."
  fi

  # buildimage.sh controls its own 'docker build' call, so refresh the
  # base images it uses ourselves (skips FROM lines that use variables).
  if [[ -f "$src/Dockerfile" ]]; then
    grep -iE '^[[:space:]]*FROM[[:space:]]' "$src/Dockerfile" \
      | awk '{print $2}' | grep -v '\$' | grep -viE '^scratch$' | sort -u \
      | while read -r base; do
          info "goemaxima: pulling base image $base"
          docker pull "$base" || warn "could not pull $base"
        done
  fi

  info "goemaxima: building stackmaxima $STACKMAXIMA_VERSION (this can take a while)"
  (cd "$src" && ./buildimage.sh "$STACKMAXIMA_VERSION")

  local built="goemaxima:${STACKMAXIMA_VERSION}-dev"
  docker image inspect "$built" >/dev/null 2>&1 \
    || die "goemaxima: expected image $built was not produced by buildimage.sh"
  docker tag "$built" "local/goemaxima:${STACKMAXIMA_VERSION}"
  ok "Built local/goemaxima:${STACKMAXIMA_VERSION}"
}

for t in "${targets[@]}"; do
  case "$t" in
    jobe)   build_jobe ;;
    maxima) build_maxima ;;
    *)      die "Unknown target '$t' (use: jobe, maxima)" ;;
  esac
done
