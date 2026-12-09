#!/usr/bin/env bash
# The wgpu drawing device on Vulkan, Mesa's lavapipe, in a Linux container on
# this machine: the contract suite and the golden set, the frames compared with
# the set a Mac recorded on Metal and with Impeller's.
#
#   tool/wgpu_vulkan_docker.sh                 everything
#   tool/wgpu_vulkan_docker.sh cube-shadow sky those scenes only
#   tool/wgpu_vulkan_docker.sh --mesa=sid      Mesa from Debian sid, not trixie
#   tool/wgpu_vulkan_docker.sh --clean         drop the cached SDK volume after
#
# What tool/refchain_ci.sh runs as `wgpu-lavapipe` and `goldens-wgpu` on an
# x86-64 runner, here in a container of the host's own architecture (arm64 on
# an Apple Mac, whose Linux VM runs it natively; wgpu-native has a release for
# linux-aarch64 and the hook takes it). The forge's jobs need Mesa 26 or
# later, which trixie's 25.0.7 is not: `--mesa=sid` is the run that matches
# them, the default the one that shows the anisotropy check failing. The
# checkout is mounted read only and
# copied into a volume, so nothing here writes into it: the frames, the logs
# and the table land in OUT (by default $TMPDIR/wgpu-vulkan).
#
# **The shader bundles come from the checkout, built.** They are impellerc
# output tied to the SDK, and the example's WGSL section needs glslang and
# naga; built on the host, the container draws from the same bytes the Mac
# set was recorded from. Run packages/flutter3d_impeller/tool/build_shaders.sh
# and packages/flutter3d/example/tool/build_shaders.sh first.
#
# **What it reports**: the two test logs (conformance.log), the golden run
# (goldens.log), and parity.log, a line a scene from
# packages/flutter3d_app/test/wgpu_parity_test.dart: the share of pixels past
# eight per channel against Metal and against Impeller. The exit code is the
# first of the three that failed. SUPPORT.md keeps the last measurement and
# says which scenes are past the line on lavapipe and why.
#
# Docker with a memory ceiling (DOCKER_MEMORY, 6g by default); the SDK and the
# pub cache stay in the volume f3d-wgpu-vulkan between runs. The container is
# removed on exit, whichever way it ends.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"

MESA=trixie
CLEAN=false
SCENES=()
for arg in "$@"; do
  case "$arg" in
    --mesa=trixie | --mesa=sid) MESA="${arg#--mesa=}" ;;
    --clean) CLEAN=true ;;
    -*) echo "unknown option: $arg" >&2; exit 2 ;;
    *) SCENES+=("$arg") ;;
  esac
done

command -v docker >/dev/null || { echo "no docker on the PATH" >&2; exit 2; }
for bundle in packages/flutter3d_impeller/assets/shaders/flutter3d.shaderbundle \
  packages/flutter3d/example/assets/shaders/example.f3dshaders; do
  [[ -f "$bundle" ]] || { echo "$bundle is missing; build the shader bundles first (see the header)" >&2; exit 2; }
done
FLUTTER="$(sed -n 's/^flutter = "\(.*\)"$/\1/p' .mise.toml)"
[[ -n "$FLUTTER" ]] || { echo ".mise.toml pins no flutter" >&2; exit 2; }

OUT="${OUT:-${TMPDIR:-/tmp}/wgpu-vulkan}"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
rm -rf "$OUT/frames"
VOLUME=f3d-wgpu-vulkan
NAME="f3d-wgpu-vulkan-$$"

# The script the container runs, beside the output so a failed run can be
# read and run again by hand.
cat >"$OUT/inner.sh" <<'INNER'
#!/usr/bin/env bash
set -uo pipefail
export DEBIAN_FRONTEND=noninteractive
if [[ "$MESA" == sid ]]; then
  echo "deb http://deb.debian.org/debian sid main" >/etc/apt/sources.list.d/sid.list
fi
apt-get update -qq
apt-get install -y -qq --no-install-recommends git curl ca-certificates unzip xz-utils zip \
  clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev libstdc++-14-dev lld \
  xvfb xauth libvulkan1 mesa-vulkan-drivers rsync procps >/dev/null
if [[ "$MESA" == sid ]]; then
  apt-get install -y -qq -t sid mesa-vulkan-drivers >/dev/null
fi
dpkg-query -W mesa-vulkan-drivers

SDK=/vol/flutter-$FLUTTER
if [[ ! -x "$SDK/bin/flutter" ]]; then
  rm -rf "$SDK"
  git -c advice.detachedHead=false clone -q --depth 1 -b "$FLUTTER" https://github.com/flutter/flutter.git "$SDK"
fi
git config --global --add safe.directory "*"
export PATH="$SDK/bin:$PATH" PUB_CACHE=/vol/pub-cache
flutter config --no-analytics --no-cli-animations --enable-linux-desktop >/dev/null
flutter precache --linux >/dev/null
flutter --version | head -1

rsync -a --delete --exclude=build/ --exclude=.dart_tool/ --exclude=.ci/ \
  --exclude=target/ --exclude=node_modules/ --exclude=ephemeral/ --exclude=.git \
  --exclude="*.actual.png" \
  /src/ /vol/work/
cd /vol/work
flutter pub get >/dev/null

# Asked for by name, so that no Vulkan adapter is a failure rather than
# another adapter's picture or a run of declined checks.
export F3D_WGPU_BACKEND=vulkan F3D_WGPU_FALLBACK=1
STATUS=0
{
  (cd packages/flutter3d_wgpu && flutter test test/sidecar_test.dart test/drawing_device_test.dart)
  wgpu=$?
  (cd packages/flutter3d_app && flutter test test/wgpu_drawing_conformance_test.dart test/wgpu_drawing_test.dart)
  app=$?
  [[ $wgpu -eq 0 && $app -eq 0 ]]
} >/out/conformance.log 2>&1 || STATUS=1
tail -n 3 /out/conformance.log

xvfb-run -a -s "-screen 0 1280x1024x24" \
  packages/flutter3d/tool/golden.sh --wgpu --out=/out/frames "$@" >/out/goldens.log 2>&1 ||
  { [[ $STATUS -eq 0 ]] && STATUS=2; }
tail -n 2 /out/goldens.log

(cd packages/flutter3d_app && F3D_WGPU_FRAMES=/out/frames F3D_WGPU_ADAPTER=lavapipe \
  flutter test test/wgpu_parity_test.dart) >/out/parity-test.log 2>&1 ||
  { [[ $STATUS -eq 0 ]] && STATUS=3; }
grep -o "PARITY .*" /out/parity-test.log | sort -u >/out/parity.log
tail -n 1 /out/parity-test.log
exit $STATUS
INNER

trap 'docker rm -f "$NAME" >/dev/null 2>&1 || true' EXIT
STATUS=0
docker run --rm --name "$NAME" --memory="${DOCKER_MEMORY:-6g}" \
  -e MESA="$MESA" -e FLUTTER="$FLUTTER" \
  -v "$VOLUME:/vol" -v "$ROOT:/src:ro" -v "$OUT:/out" \
  debian:trixie bash /out/inner.sh ${SCENES[@]+"${SCENES[@]}"} || STATUS=$?
if [[ "$CLEAN" == true ]]; then
  docker volume rm "$VOLUME" >/dev/null
fi

echo
echo "conformance: $OUT/conformance.log"
echo "goldens:     $OUT/goldens.log, frames in $OUT/frames"
echo "parity:      $OUT/parity.log"
# The scenes past their line, read in the C locale: one whose decimal
# separator is a comma reads 0.497 as nought.
LC_ALL=C awk '{ v = $8; l = $NF; sub("%", "", v); sub("%", "", l); if (v + 0 > l + 0) print "  past the line: " $0 }' \
  "$OUT/parity.log" 2>/dev/null || true
exit $STATUS
