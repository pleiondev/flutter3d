#!/usr/bin/env bash
# Compares or records an application's `golden` tag the way the CI runner
# draws it, from a Mac.
#
#   tool/goldens_linux.sh apps/flutter3d_modeler            compare
#   tool/goldens_linux.sh apps/flutter3d_modeler --update   record
#   tool/goldens_linux.sh apps/flutter3d_modeler --update test/frame_test.dart
#
# **The runner's pictures are the reference.** A screenshot with Roboto in it
# rasterises its glyphs differently on macOS and on Linux, one to three per
# cent of the frame, so a set recorded on a Mac never passes in `render-apps`.
# This runs that job itself, `tool/refchain_ci.sh goldens-app`, on the
# runner's Ubuntu and architecture, in a container: `linux/amd64`, which a
# Mac with Apple silicon runs through Rosetta. The SDK is the one the job
# clones at the `.mise.toml` version, not an image's: a Flutter image tagged
# with a version is somebody else's promise, and the one this script used to
# name stopped existing. Native arm64 would be faster and would probably
# agree, but Skia's vector paths differ between NEON and SSE, and "probably"
# is what a golden is there to replace.
#
# **A copy, not a mount.** The checkout goes in as a tar of what git tracks
# plus what it would track, and comes back as the application's goldens
# directory and nothing else. A mounted checkout would have `flutter pub get`
# rewrite `.dart_tool/package_config.json` with the container's paths, and
# the next run on the Mac would resolve packages into a directory that does
# not exist.
#
# The job's cache — the SDK, the pub cache — lives in a named volume, so only
# the first run downloads it.
set -euo pipefail

# Ubuntu 26.04, the Linux runner's, by digest.
IMAGE="ubuntu:26.04@sha256:c098726dd9b9733f3e885f8de0ef375206a311b0a317eadc40d347b1115fb944"

if [[ $# -lt 1 ]]; then
  sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'
  exit 64
fi
app=${1%/}
shift
update=""
if [[ ${1:-} == --update ]]; then
  update=--update-goldens
  shift
fi
tests=("$@")

root=$(git rev-parse --show-toplevel)
cd "$root"
[[ -d $app/test/goldens ]] || { echo "no $app/test/goldens" >&2; exit 66; }

out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

set +e
git ls-files -z --cached --others --exclude-standard |
  COPYFILE_DISABLE=1 tar --null -T - -cf - |
  docker run -i --rm --platform linux/amd64 \
    -v flutter3d-linux-ci:/state \
    -e CARGO_TARGET_DIR=/state -e LANG=C.UTF-8 \
    -v "$out":/out \
    "$IMAGE" bash -euo pipefail -c '
      export DEBIAN_FRONTEND=noninteractive
      apt-get update -qq >/dev/null
      apt-get install -y -qq --no-install-recommends \
        ca-certificates git curl unzip xz-utils python3 clang libarchive-tools >/dev/null
      # bsdtar in place of tar, for this script and for Flutter, which
      # unpacks its artifacts with `tar`: the GNU tar of 26.04 creates each
      # file with a system call Rosetta answers with ENOSYS, and extracts
      # nothing. The runner itself is x86-64 and has no such trouble.
      ln -s /usr/bin/bsdtar /usr/local/bin/tar
      mkdir /work && cd /work && tar -xf -
      app="$1"; shift
      status=0
      tool/refchain_ci.sh goldens-app "${app#apps/}" "$@" || status=$?
      cp -R "$app/test/goldens/." /out/
      exit $status
    ' _ "$app" $update ${tests[@]+"${tests[@]}"}
status=$?
set -e

if [[ -n $update ]]; then
  rsync -a --checksum "$out"/ "$app/test/goldens/"
  git status --short -- "$app/test/goldens"
fi
exit $status
