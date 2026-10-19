#!/usr/bin/env bash
# The CI of the refchain host, `.refchain/ci.yml`, around the scripts every
# other CI runs.
#
#   tool/refchain_ci.sh fast   tool/ci.sh --fast, on every push
#   tool/refchain_ci.sh full   tool/ci.sh, on the heads of main and 1.0.0
#   tool/refchain_ci.sh gpu    the Impeller goldens, the conformance harness
#                              and the sample plugin's checks on WebGL2,
#                              WebGPU and Impeller, on the same heads
#
# **The runner's sandbox writes only two places**: the checkout and
# CARGO_TARGET_DIR, a directory per repository that outlives the job. The
# home directory is read only, so the SDK under it, `~/.pub-cache` and
# Flutter's own settings files cannot be written, and the runner's PATH has
# no Flutter at all. So the SDK is cloned into CARGO_TARGET_DIR at the version
# `.mise.toml` pins, once per version, and HOME, PUB_CACHE and TMPDIR live
# beside it. Nothing here reads the machine's own Flutter: a runner that
# needed it would pass on one Mac and fail on the next.
#
# **The heavy jobs say when they did not run.** The spec has no branch
# filter, and the runner is one Mac, so `full` and `gpu` run only on a commit
# that is the head of main or 1.0.0 and print that they skipped otherwise:
# green on a branch means the fast job passed, never that the full one did.
set -euo pipefail
cd "$(dirname "$0")/.."

KIND="${1:?usage: tool/refchain_ci.sh fast|full|gpu}"
STATE="${CARGO_TARGET_DIR:?the refchain runner sets CARGO_TARGET_DIR}"

if [[ "$KIND" != fast ]]; then
  head="$(git rev-parse HEAD)"
  on_branch=false
  for branch in main 1.0.0; do
    if [[ "$(git rev-parse -q --verify "refs/remotes/origin/$branch" || true)" == "$head" ]]; then
      on_branch=true
    fi
  done
  if [[ "$on_branch" != true ]]; then
    echo "skipped: $KIND runs on the heads of main and 1.0.0, and $head is neither"
    exit 0
  fi
fi

VERSION="$(sed -n 's/^flutter = "\(.*\)"$/\1/p' .mise.toml)"
[[ -n "$VERSION" ]] || { echo ".mise.toml pins no flutter version" >&2; exit 2; }
SDK="$STATE/flutter-$VERSION"
if [[ ! -x "$SDK/bin/flutter" ]]; then
  rm -rf "$SDK.partial"
  git clone --quiet --depth 1 --branch "$VERSION" \
    https://github.com/flutter/flutter.git "$SDK.partial"
  mv "$SDK.partial" "$SDK"
fi

# Named as well as on PATH: a shallow clone has no tags, so `flutter
# --version --machine` reports no flutterRoot, and the scripts that find the
# SDK through it (the example's build_shaders.sh) fall back to this.
export FLUTTER_ROOT="$SDK"
export HOME="$STATE/home"
export PUB_CACHE="$STATE/pub-cache"
export TMPDIR="$STATE/tmp"
export PATH="$SDK/bin:$SDK/bin/cache/dart-sdk/bin:$PATH"
mkdir -p "$HOME" "$PUB_CACHE" "$TMPDIR"
flutter config --no-analytics >/dev/null
dart --disable-analytics >/dev/null
flutter --version

case "$KIND" in
  fast) exec tool/ci.sh --fast ;;
  full) exec tool/ci.sh ;;
  gpu)
    flutter pub get
    (cd packages/flutter3d_impeller && dart run bin/build_shader_bundle.dart)
    (cd packages/flutter3d/example && ./tool/build_shaders.sh)
    status=0
    packages/flutter3d/tool/golden.sh || status=1
    packages/flutter3d_impeller/tool/conformance.sh || status=1
    (cd packages/flutter3d_plugin_runtime/example/gpu && tool/render_conformance.sh) || status=1
    exit $status
    ;;
  *) echo "unknown kind: $KIND (fast, full or gpu)" >&2; exit 2 ;;
esac
