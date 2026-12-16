#!/bin/sh
# Builds famedly/zitadel-patched:<upstream tag>-<this repo's short sha>.
#
#   scripts/build.sh            fetch, patch, test, compile and build the image;
#                               prints the image tag (logs go to stderr)
#   scripts/build.sh prepare    only fetch upstream and apply the patches
#
# Environment:
#   UPSTREAM_REPO  git URL or path of zitadel (default: GitHub)
#   IMAGE          image name (default: famedly/zitadel-patched)
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
. "$ROOT/UPSTREAM"
UPSTREAM_REPO=${UPSTREAM_REPO:-https://github.com/zitadel/zitadel.git}
SRC="$ROOT/.work/zitadel"
IMAGE=${IMAGE:-famedly/zitadel-patched}

# Upstream at the pinned commit with our patches as commits on top, so
# `git format-patch` can regenerate them.
prepare() {
  [ -d "$SRC/.git" ] || git init -q "$SRC"
  git -C "$SRC" am --abort 2>/dev/null || true # left over from a patch that did not apply
  git -C "$SRC" fetch -q --depth 1 "$UPSTREAM_REPO" "$commit"
  git -C "$SRC" checkout -q --detach --force "$commit"
  git -C "$SRC" clean -qfdx
  git -C "$SRC" -c user.name=zitadel-patched -c user.email=build@localhost \
    am -q --3way "$ROOT"/patches/*.patch >&2 || {
      echo "resolve it in $SRC, then: git am --continue" >&2
      exit 1
    }
}

case "${1:-image}" in
  prepare)
    prepare
    ;;
  image)
    prepare
    sha=$(git -C "$ROOT" rev-parse --short HEAD)
    [ -z "$(git -C "$ROOT" status --porcelain)" ] || sha="$sha-dirty"
    docker build --build-arg "UPSTREAM_TAG=$tag" \
      --label "org.opencontainers.image.source=https://github.com/famedly/zitadel-patched" \
      --label "org.opencontainers.image.revision=$(git -C "$ROOT" rev-parse HEAD)" \
      -f "$ROOT/Dockerfile" -t "$IMAGE:$tag-$sha" "$SRC" >&2
    echo "$IMAGE:$tag-$sha"
    ;;
  *)
    echo "usage: $0 [image|prepare]" >&2
    exit 64
    ;;
esac
