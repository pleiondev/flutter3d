#!/usr/bin/env bash
# The web half of P5: what a browser fetches to draw `flutter3d_app`'s
# example, gzipped, for the build as it ships (WebGPU tried first) and for
# the WebGL2-only build (`--dart-define=FLUTTER3D_WEBGPU=false`), held to
# the limit of 5 MB.
#
#   tool/web_size.sh                 build both, print the table, fail over
#                                    the limit
#   tool/web_size.sh --json          the same as JSON on stdout
#   tool/web_size.sh --keep          leave the scratch copy and its builds
#   tool/web_size.sh --builds <dir>  measure builds made before (one
#                                    directory per backend, `webgpu` and
#                                    `webgl`), build nothing
#
# **What counts** is what P5 names: `main.dart.js` with the parts dart2js
# split off it that the page loads before its first frame, the shader
# bundle the build hook wrote for the project, and the engine's wasm
# modules. CanvasKit, fonts and Flutter's own bootstrap are Flutter's and
# the same for every application, so they are not counted. A part loaded
# only when the code asks for it (a deferred library: a debug view, a
# rarely drawn stage) is listed apart and not counted, because a page that
# never asks never fetches it. `tool/web_size.py` says how a part is told
# from the other kind.
#
# **Gzip at level 9**, each file on its own, as a server compressing
# statically does; the bytes are reproducible because the gzip header
# carries no name and no time.
#
# **A scratch copy, never the checkout**, as tool/first_frame.sh builds:
# the example has no platform folders on purpose, so an APFS clone under
# `$TMPDIR` (set it to a scratch volume first) gets `flutter create
# --platforms=web .` and the quickstart's `dart run flutter3d_build:init`.
set -uo pipefail

cd "$(dirname "$0")/.." || exit 2
ROOT="$(pwd)"

KEEP=false
JSON=false
BUILDS=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --keep) KEEP=true ;;
    --json) JSON=true ;;
    --builds)
      BUILDS="$2"
      shift
      ;;
    -h | --help)
      sed -n '2,32p' "$0"
      exit 0
      ;;
    *)
      echo "tool/web_size.sh: unknown argument $1" >&2
      exit 2
      ;;
  esac
  shift
done

ARGS=()
if [[ "$JSON" == true ]]; then ARGS+=(--json); fi

if [[ -n "$BUILDS" ]]; then
  exec python3 "$ROOT/tool/web_size.py" --builds "$BUILDS" "${ARGS[@]}"
fi

# On a Mac the system volume's temporary directories are refused, as
# tool/first_frame.sh refuses them: two web builds and a copy of the
# checkout fill a system disk. A Linux runner's /tmp is its scratch.
if [[ "$(uname)" == Darwin ]]; then
  if [[ -z "${TMPDIR:-}" || "$TMPDIR" == /tmp* || "$TMPDIR" == /private/* || "$TMPDIR" == /var/folders/* ]]; then
    echo "tool/web_size.sh: set TMPDIR to a scratch volume first (the copy and the builds go there)" >&2
    exit 2
  fi
  COPY=(cp -c -R)
else
  COPY=(cp -R --reflink=auto)
fi

COMMIT="$(git -C "$ROOT" rev-parse --short=9 HEAD)"
SCRATCH="${TMPDIR:-/tmp}"
SCRATCH="${SCRATCH%/}/web-size-$COMMIT-$$"
rm -rf "$SCRATCH"
echo "copying the checkout to $SCRATCH" >&2
"${COPY[@]}" "$ROOT" "$SCRATCH" || exit 1
rm -rf "$SCRATCH/.git" "$SCRATCH/.dart_tool/hooks_runner"

EXAMPLE="$SCRATCH/packages/flutter3d_app/example"
cd "$EXAMPLE" || exit 1
flutter create --platforms=web . >/dev/null || exit 1
dart run flutter3d_build:init >/dev/null || exit 1

OUT="$EXAMPLE/build/web-size"
mkdir -p "$OUT"
for backend in webgpu webgl; do
  if [[ "$backend" == webgpu ]]; then try=true; else try=false; fi
  echo "building the example for $backend" >&2
  flutter build web --release --no-web-resources-cdn --source-maps \
    --dart-define=FLUTTER3D_WEBGPU=$try \
    --output "$OUT/$backend" >"$OUT/$backend.log" 2>&1 || {
    tail -30 "$OUT/$backend.log" >&2
    exit 1
  }
done

python3 "$ROOT/tool/web_size.py" --builds "$OUT" --commit "$COMMIT" \
  --sizes "$EXAMPLE/flutter3d_generated/.flutter3d_sizes.json" "${ARGS[@]}"
STATUS=$?

if [[ "$KEEP" != true ]]; then
  rm -rf "$SCRATCH"
else
  echo "builds kept in $OUT" >&2
fi
exit $STATUS
