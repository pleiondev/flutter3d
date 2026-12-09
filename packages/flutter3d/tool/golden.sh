#!/usr/bin/env bash
# Records or compares the golden render references.
#
# Golden rendering needs a real GPU, so it cannot run under `flutter test`,
# which is headless. Each scene runs as the example application instead, which
# renders one fully-specified frame and exits with a code this script reads.
#
#   tool/golden.sh              compare every scene against its reference
#   tool/golden.sh --update     record them instead
#   tool/golden.sh shadow-teapot        just that one
#   tool/golden.sh --cpu        draw them with the software backend instead
#   tool/golden.sh --wgpu       draw them with the wgpu drawing device instead
#   tool/golden.sh --no-build   reuse the application already built
#   tool/golden.sh --wgpu --out=DIR
#                               record this machine's frames into DIR, leaving
#                               the committed set alone (a parity run)
#
# **One build for the whole suite, and the reason is disk rather than time.**
# This script used to call `flutter run -d macos` once a scene with the scene
# name in a `--dart-define`. A define is a compile-time input, so every scene
# was a fresh kernel compile filed under a fresh fingerprint directory in
# `example/.dart_tool/flutter_build` — roughly forty-six megabytes of `app.dill`
# apiece, and nothing has ever deleted one. Seven hundred and twenty-three of
# them, sixteen gigabytes, had collected in the main checkout by the time anyone
# measured; a full pass of forty-three scenes could not finish on a machine with
# room for a couple of gigabytes, which meant the Impeller set had stopped being
# runnable at all. The scene, the direction and the reference directory arrive
# in the process environment now, so `flutter build macos` runs once and the
# built binary is launched once a scene. That is the shape the browser stand has
# had all along, for the same arithmetic.
#
# Launching the binary rather than `flutter run` is part of the same change and
# not incidental: `flutter run` rebuilds, re-checks the toolchain and attaches a
# VM service on every scene, and none of the three has anything to do with the
# picture. The application prints its verdict with `print` and exits with a code,
# which is all this script ever read.
#
# **Nothing here needs the screen, or the person in front of it.** On macOS the
# application sees the scene's name in its environment and keeps out of the
# way: it never activates, has no Dock icon and puts its window off every
# screen (MainFlutterWindow.swift), and it draws its frames on its own timer
# rather than the display's (GoldenRunner.drive). It used to open in front of
# whatever someone was doing, once a scene, and a window covered by the next
# thing they clicked stopped drawing until the scene's time ran out. Run it on
# a machine in use, or with the display asleep; the verdicts are the same.
#
# --cpu draws the same scenes through flutter3d_cpu and compares against that
# backend's own references, in packages/flutter3d_cpu/test/goldens. Its own,
# not Impeller's: the software rasteriser has no multisampling, so it cannot
# reproduce these pictures byte for byte and a shared reference set would need
# a tolerance, which is a threshold that stops watching. Held to zero against
# itself, it answers "did this backend change"; the cross-backend question —
# "do the two draw the same picture" — is a plain test over the two committed
# reference sets, in flutter3d_cpu/test/cross_backend_test.dart, and needs no
# device at all.
#
# --wgpu draws them through the wgpu drawing device, wgpu-native over Metal
# here and over Vulkan on a Linux runner (lavapipe, with
# F3D_WGPU_BACKEND=vulkan F3D_WGPU_FALLBACK=1), against its own references in
# packages/flutter3d_wgpu/test/goldens. Its own for the reason the software
# set has its own: held to zero against itself it answers "did wgpu change",
# and flutter3d_app/test/wgpu_cross_backend_test.dart answers "does it draw
# Impeller's picture" from the two committed sets. Recorded on a Mac's GPU;
# lavapipe is the same WGSL through another rasteriser, so a run there is
# compared at the channel tolerance and reports what it cannot match.
#
# IMPORTANT: the shader bundle format is tied to the Flutter version, so
# references recorded on one SDK will not match another. Re-record after an
# upgrade, and read the diff rather than accepting it blindly — that difference
# is the entire thing these tests exist to show.
set -uo pipefail

cd "$(dirname "$0")/.."
PACKAGE_DIR="$(pwd)"
GOLDEN_DIR="$PACKAGE_DIR/test/goldens"
EXAMPLE_DIR="$PACKAGE_DIR/example"

UPDATE=false
CPU=false
WGPU=false
BUILD=true
OUT_DIR=''
SCENES=()

for arg in "$@"; do
  case "$arg" in
    --update) UPDATE=true ;;
    --cpu) CPU=true ;;
    --wgpu) WGPU=true ;;
    --no-build) BUILD=false ;;
    --out=*) OUT_DIR="${arg#--out=}" ;;
    -*) echo "unknown option: $arg" >&2; exit 2 ;;
    *) SCENES+=("$arg") ;;
  esac
done

ASKED_BY_NAME=true
if [[ ${#SCENES[@]} -eq 0 ]]; then
  ASKED_BY_NAME=false
  # The list lives in golden_scenes.dart; this pulls the names out rather than
  # keeping a second copy that can fall out of step.
  # A while-read loop rather than `mapfile`, which macOS's system bash (3.2)
  # does not have.
  while IFS= read -r line; do
    SCENES+=("$line")
  done < <(
    grep -oE "name: '[a-z0-9-]+'" example/lib/src/spike/golden_scenes.dart |
      sed "s/name: '//; s/'//"
  )
  # The per-lighting-model scenes are generated in a loop, so their names are
  # not literals and the grep above cannot see them.
  for model in unlit lambert blinnphong pbr toon normals; do
    SCENES+=("lighting-$model")
  done
fi

if [[ "$CPU" == true && "$WGPU" == true ]]; then
  echo "--cpu and --wgpu are two golden sets; ask for one" >&2
  exit 2
fi

BACKEND_DEFINE=()
if [[ "$CPU" == true ]]; then
  GOLDEN_DIR="$PACKAGE_DIR/../flutter3d_cpu/test/goldens"
  BACKEND_DEFINE=(--dart-define=cpuBackend=true)
fi
if [[ "$WGPU" == true ]]; then
  GOLDEN_DIR="$PACKAGE_DIR/../flutter3d_wgpu/test/goldens"
  BACKEND_DEFINE=(--dart-define=wgpuBackend=true)
fi

mkdir -p "$GOLDEN_DIR"

# A scene a set refuses, by name with the reason after a tab, in
# `refused.txt` beside its references: the structure rule that holds each set
# to the scene list reads the same names from `_goldenSetGaps`. A whole pass
# leaves them out and says so, since a reference that cannot be drawn would
# fail every night; a scene asked for by name is drawn regardless, which is how
# whoever fixes the refusal sees it draw.
if [[ $ASKED_BY_NAME == false && -f "$GOLDEN_DIR/refused.txt" ]]; then
  KEPT=()
  for scene in "${SCENES[@]}"; do
    reason="$(awk -F'\t' -v s="$scene" '$1 == s { print $2 }' "$GOLDEN_DIR/refused.txt")"
    if [[ -n "$reason" ]]; then
      echo "refused: $scene ($reason)"
    else
      KEPT+=("$scene")
    fi
  done
  SCENES=(${KEPT[@]+"${KEPT[@]}"})
fi

# **--out records into a directory of its own**, for a machine whose frames
# are to be compared rather than held to zero: wgpu on lavapipe or on WARP,
# against the set a Mac recorded and against Impeller's, by
# flutter3d_app/test/wgpu_parity_test.dart. Recording into the set itself
# would overwrite the references that comparison reads. The refusals above
# are still the set's own.
if [[ -n "$OUT_DIR" ]]; then
  mkdir -p "$OUT_DIR"
  GOLDEN_DIR="$(cd "$OUT_DIR" && pwd)"
  UPDATE=true
fi

# The bundle belongs to the backend package now: it is impellerc output, and
# only flutter3d_impeller can read it. Still required under --cpu: the
# application links both backends, and Flutter fails a declared asset that is
# missing whichever one draws.
BUNDLE="$PACKAGE_DIR/../flutter3d_impeller/assets/shaders/flutter3d.shaderbundle"
if [[ ! -f "$BUNDLE" ]]; then
  echo "shader bundle missing; run ../flutter3d_impeller/tool/build_shaders.sh" >&2
  exit 2
fi

# The example's own loadable bundle, for `loaded-shader`. Declared in the
# example's pubspec, so every scene needs it to build, not only the one that
# loads it — and under --cpu as much as on Impeller, since the file carries a
# section for each and the software backend reads its stage list.
LOADABLE="$EXAMPLE_DIR/assets/shaders/example.f3dshaders"
if [[ ! -f "$LOADABLE" ]]; then
  echo "the example's shader bundle is missing; run example/tool/build_shaders.sh" >&2
  exit 2
fi

# **Two desktops, because one of them has no GPU and that is the point** —
# `gfx-72n`. The Impeller half of this set needs a real device and always will;
# the software half does not, and a Linux runner under Xvfb is how a pull
# request that moves a golden goes red in CI rather than on somebody's machine
# days later. The only things that differ are the build command and where the
# binary lands: the launch below is `exec "$APP_BIN"` either way, and every
# scene, every comparison and every exit code is shared.
#
# The build directory carries the architecture, which this reads rather than
# assumes — a runner may be x64 or arm64 and neither is this script's business.
#
# **Profile, not debug.** The scene, the direction and the directory arrive in
# the environment, which every build mode reads, and nothing the runner does
# leans on asserts. Debug was what `flutter run` defaulted to when this script
# drove it by hand, and it stayed: the software rasteriser under the JIT took
# two to seven minutes a scene on the Linux runner. `GOLDEN_MODE=debug` brings
# it back where an assert is the point.
MODE="${GOLDEN_MODE:-profile}"
case "$MODE" in
  debug) MODE_DIR='Debug' ;;
  profile) MODE_DIR='Profile' ;;
  release) MODE_DIR='Release' ;;
  *) echo "GOLDEN_MODE is debug, profile or release, not $MODE" >&2; exit 2 ;;
esac
case "$(uname -s)" in
  Linux)
    HOST='Linux'
    BUILD_ARGS=(linux "--$MODE")
    APP_BIN="$(echo "$EXAMPLE_DIR"/build/linux/*/"$MODE"/bundle/flutter3d)"
    ;;
  # Git bash on Windows, for the wgpu set on Direct3D 12 (WARP on a runner
  # without a GPU, with F3D_WGPU_BACKEND=dx12 F3D_WGPU_FALLBACK=1).
  MINGW* | MSYS* | CYGWIN*)
    HOST='Windows'
    BUILD_ARGS=(windows "--$MODE")
    APP_BIN="$(echo "$EXAMPLE_DIR"/build/windows/*/runner/"$MODE_DIR"/flutter3d.exe)"
    ;;
  *)
    HOST='macOS'
    BUILD_ARGS=(macos "--$MODE")
    APP_BIN="$EXAMPLE_DIR/build/macos/Build/Products/$MODE_DIR/flutter3d.app/Contents/MacOS/flutter3d"
    ;;
esac

if [[ "$BUILD" == true ]]; then
  # Braces, because the ellipsis is not ASCII and macOS ships bash 3.2, which
  # reads its bytes as more of the variable's name: `$HOST…` is the unset
  # `HOST…`, and under `set -u` that ends the run before it builds anything.
  echo "building the example for ${HOST}…"
  (cd "$EXAMPLE_DIR" && flutter build "${BUILD_ARGS[@]}" \
    ${BACKEND_DEFINE[@]+"${BACKEND_DEFINE[@]}"})
  # Re-read it: the glob above ran before the build existed, so on a first
  # Linux build it matched nothing and stayed as the pattern.
  if [[ "$HOST" == 'Linux' ]]; then
    APP_BIN="$(echo "$EXAMPLE_DIR"/build/linux/*/"$MODE"/bundle/flutter3d)"
  elif [[ "$HOST" == 'Windows' ]]; then
    APP_BIN="$(echo "$EXAMPLE_DIR"/build/windows/*/runner/"$MODE_DIR"/flutter3d.exe)"
  fi
fi

if [[ ! -x "$APP_BIN" ]]; then
  echo "no application at $APP_BIN; drop --no-build" >&2
  exit 2
fi

# How long one scene may take before it is treated as stalled rather than slow.
# A scene renders ninety frames and exits, which is about half a minute.
#
# Ninety seconds now, where it was five minutes: the five covered a cold build
# happening inside the first scene, and there is no build inside a scene any
# more. What is left is a launch and ninety frames, so a scene that has not
# spoken in a minute and a half is stuck rather than slow.
SCENE_TIMEOUT=${FLUTTER3D_SCENE_TIMEOUT:-90}

# The software backend needs longer, and the two heaviest scenes need much
# longer. cube-shadow-many and cube-shadow-crowded draw six faces per light
# into 1024-pixel tiles, and a rasteriser written in Dart takes seconds a frame
# at that size where Impeller takes milliseconds. Both were reported FAILED
# four runs in a row under the limit the hardware backend needs; run alone with
# more patience each renders and passes.
#
# Raising the limit rather than shrinking the atlas for this backend, which was
# the other candidate and is the wrong one: the tile size is a *scene* setting,
# so a smaller atlas here would draw a different picture and cross-backend
# comparison of every shadow scene would stop meaning anything. It would also
# not have helped much — clearing the whole 6144x4096 atlas measures 66ms; the
# cost is rasterising casters into the tiles, not the atlas itself.
#
# Half an hour since fog-torches: volumetric fog round a grid of clustered
# lights takes three to four minutes on an M3 Pro, and the forge's Linux runner, three to four times
# slower at this, ran out of fifteen twice where the scene passes untouched.
if [[ "$CPU" == true ]]; then
  SCENE_TIMEOUT=${FLUTTER3D_SCENE_TIMEOUT:-1800}
fi

# **How long a scene may go without drawing a frame, which is what a hang
# looks like and what the limit above was too blunt to see.** The application
# prints a line for every frame it counts (`golden frame N of 90`), so a log
# that has stopped growing is a scene that has stopped drawing. Half an hour
# was the price of a hang on the software backend while the only clock was the
# whole scene's, and the commonest hang was not the renderer at all: a window
# someone had covered stopped getting frames from the display. That one is gone
# — the runner draws on its own timer and the window is off screen — and what
# remains is reported as STALL after this long without a frame rather than
# after the whole scene's allowance.
#
# Thirty seconds on Impeller, where a frame is milliseconds and loading the
# model before the first one is a few seconds. Two minutes on the software
# backend, whose slowest frame — volumetric fog round the clustered lights, on
# the forge's Linux runner — is about ten seconds; the half hour above stays as
# the scene's whole allowance, because that scene's ninety frames still need
# fifteen minutes there.
STALL_TIMEOUT=${FLUTTER3D_STALL_TIMEOUT:-30}
if [[ "$CPU" == true ]]; then
  STALL_TIMEOUT=${FLUTTER3D_STALL_TIMEOUT:-120}
fi

# Kills the example app and *waits for it to be gone*.
#
# `pkill` only asks. The next launch used to start while the previous process
# was still exiting, macOS answered "Failed to foreground app; open returned 1",
# the new app came up without a window, its ninetieth frame never arrived and
# `flutter run` waited for an app that would never report. That is the stall
# this whole function exists to remove, and the waiting is the part that does
# it — the `pkill` was already here and was not enough.
reap_app() {
  # Git bash has no pkill or pgrep; the image name is the application's.
  if [[ "$HOST" == 'Windows' ]]; then
    taskkill //F //IM flutter3d.exe >/dev/null 2>&1 || true
    sleep 1
    return 0
  fi
  pkill -f "$APP_BIN" 2>/dev/null || true
  for _ in $(seq 1 60); do
    pgrep -f "$APP_BIN" >/dev/null 2>&1 || return 0
    sleep 0.25
  done
  # Still there after fifteen seconds: it is not exiting on its own.
  pkill -9 -f "$APP_BIN" 2>/dev/null || true
  sleep 1
}

# Runs one scene into a log file, giving up after SCENE_TIMEOUT.
#
# A file rather than `output=$(...)`: command substitution waits for end of file
# on a pipe, and the app inherits the write end of that pipe. A surviving app
# therefore held the substitution open long after the launch had returned, which
# looked like the launch hanging and was not. Redirecting to a file makes the
# script wait for the process it actually started.
#
# The scene, the direction and the directory are exported rather than compiled
# in, which is what lets every scene share one build; the application reads all
# three from its environment and falls back to the defines of the same name, so
# a `flutter run` driven by hand still works the way it always did.
run_scene() {
  local scene="$1" log="$2"

  (
    cd "$EXAMPLE_DIR" &&
      FLUTTER3D_GOLDEN="$scene" \
        FLUTTER3D_GOLDEN_DIR="$GOLDEN_DIR" \
        FLUTTER3D_GOLDEN_UPDATE="$UPDATE" \
        exec "$APP_BIN"
  ) >"$log" 2>&1 &
  local pid=$!

  local waited=0 quiet=0 size=0 grown
  while kill -0 "$pid" 2>/dev/null; do
    grown="$(wc -c <"$log" | tr -d ' ')"
    if [[ "$grown" -gt "$size" ]]; then
      size="$grown"
      quiet=0
    fi
    if [[ $waited -ge $SCENE_TIMEOUT || $quiet -ge $STALL_TIMEOUT ]]; then
      kill -TERM "$pid" 2>/dev/null || true
      sleep 2
      kill -9 "$pid" 2>/dev/null || true
      wait "$pid" 2>/dev/null || true
      if [[ $quiet -ge $STALL_TIMEOUT ]]; then
        stall="no frame in ${quiet}s"
      else
        stall="still drawing after ${waited}s"
      fi
      return 124
    fi
    sleep 1
    waited=$((waited + 1))
    quiet=$((quiet + 1))
  done
  wait "$pid" 2>/dev/null
}

# Free space on the volume the build and the references live on, in mebibytes.
FLOOR_MIB=${FLUTTER3D_DISK_FLOOR_MIB:-10240}

free_mib() {
  df -m "$PACKAGE_DIR" | awk 'NR == 2 { print $4 }'
}

pass=0
fail=0
stall=""
stopped=""
failed_scenes=()
# `mktemp -t prefix` means two different things. BSD takes the prefix and
# appends the random part itself; GNU reads the argument as a template and
# refuses one without at least three trailing X's — "too few X's in template".
# Spelling the template out is what both agree on.
log="$(mktemp "${TMPDIR:-/tmp}/flutter3d-golden.XXXXXX")"
trap 'rm -f "$log"' EXIT

for scene in "${SCENES[@]}"; do
  # **Checked before each scene, and the run stops rather than fills the
  # volume.** A golden run writes a picture per disagreement and the build it
  # launches is already on disk, so no single scene is expensive now; what makes
  # this worth a check anyway is that a machine out of space does not fail as a
  # golden mismatch, it fails as a truncated PNG or a launch that cannot write
  # its log, and that reads as a rendering problem to whoever comes next. Ten
  # gibibytes is a floor with room for a whole second run under it, so stopping
  # here never costs more than the run in progress.
  remaining="$(free_mib)"
  if [[ -n "$remaining" && "$remaining" -lt "$FLOOR_MIB" ]]; then
    stopped="$scene"
    echo "STOPPED before $scene: $((remaining / 1024)) GiB free, floor is" \
      "$((FLOOR_MIB / 1024)) GiB"
    break
  fi

  printf '%-28s' "$scene"

  # Reaped *before* each scene rather than after, because the straggler may
  # also predate this run entirely. The cost is real and worth stating: an
  # example app opened by hand for debugging is indistinguishable from a
  # leftover and gets killed too. The suite launches and drives that app
  # anyway, so it already needed it to itself.
  reap_app
  stall=""
  run_scene "$scene" "$log"

  # One retry, and only when the run produced no verdict at all — a launch
  # that died before drawing, or a stall. Neither says anything about the
  # picture. A scene that rendered and *disagreed* is never retried: that is a
  # finding, and retrying until a golden agrees is how a suite comes to pin
  # nothing.
  if ! grep -q "GOLDEN $scene:" "$log"; then
    reap_app
    stall=""
    run_scene "$scene" "$log"
  fi

  # Its own word, because it is its own finding: not a picture that disagreed
  # but a scene that stopped drawing, and the last frame it counted says where.
  if [[ -n "$stall" ]] && ! grep -q "GOLDEN $scene:" "$log"; then
    last="$(grep -o 'golden frame [0-9]* of [0-9]*' "$log" | tail -1)"
    echo "STALL ($stall; ${last:-no frame drawn})"
    grep -E "Error|Exception|error:" "$log" | sed 's/^/    /'
    fail=$((fail + 1))
    failed_scenes+=("$scene")
    continue
  fi

  # The application exits 0 on a match and non-zero otherwise, but it also
  # prints its own message, which is where the numbers are.
  if grep -q "GOLDEN $scene: \(PASS\|recorded\)" "$log"; then
    # The verdict is printed even when it passes, and that is not noise. It
    # used to be the only defence: the threshold allowed 0.2% of pixels to
    # differ, so "ok" covered everything from a byte-identical frame to one
    # that was 0.199% wrong and about to break — two scenes sat at 0.178% and
    # 0.100% for a whole session behind that word. The pixel threshold is zero
    # now, so "ok" means zero differing pixels; the count is printed anyway,
    # because the worst channel delta beside it is the one number that still
    # moves and the only warning that the hardware is drifting.
    # Not anchored to the start of the line. The application prints its verdict
    # with `print` — it has to, because dart:io does not exist in a browser and
    # the same runner serves both — and whatever launched it may prefix the
    # line: run under `flutter run` it arrives behind "flutter: ", run as the
    # binary it arrives bare. An anchored extraction found nothing under the
    # first of those, so every scene passed and printed a blank line: the count
    # survived and the numbers vanished, which is the exact state printing them
    # was meant to end.
    verdict="$(sed -n "s/^.*GOLDEN $scene: //p" "$log" | head -1)"
    if [[ -z "$verdict" ]]; then
      # A pass whose numbers cannot be read is not a pass worth reporting.
      echo "FAILED (verdict matched but could not be extracted — see $log)"
      fail=$((fail + 1))
      failed_scenes+=("$scene")
      continue
    fi
    echo "ok  $verdict"
    pass=$((pass + 1))
  else
    echo "FAILED"
    grep -E "GOLDEN|Error|Exception|error:" "$log" |
      sed 's/^/    /'
    fail=$((fail + 1))
    failed_scenes+=("$scene")
  fi
done

reap_app

echo
echo "$pass passed, $fail failed, $(($(free_mib) / 1024)) GiB free"
if [[ -n "$stopped" ]]; then
  echo "stopped at $stopped with ${#SCENES[@]} scenes asked for; the rest were" \
    "not compared"
fi
if [[ $fail -gt 0 ]]; then
  echo "failed: ${failed_scenes[*]}"
  echo "compare <name>.png against <name>.actual.png in $GOLDEN_DIR"
  exit 1
fi
# A run that stopped early answered nothing about the scenes it never reached,
# and a zero here would say it did.
if [[ -n "$stopped" ]]; then exit 1; fi
