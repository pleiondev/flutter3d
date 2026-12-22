#!/usr/bin/env bash
# Runs flutter3d_conformance against this backend, and says so with a code.
#
#   tool/conformance.sh          run the checks and exit non-zero on a failure
#   tool/conformance.sh --stay   leave the application up with the list on screen
#   tool/conformance.sh --linux  the same on Linux, through OpenGL ES (under
#                                xvfb-run on a machine with no display)
#   tool/conformance.sh --windows  the same on Windows, through OpenGL ES on
#                                ANGLE (Direct3D 11; WARP without a GPU)
#   tool/conformance.sh --android[=SERIAL] [--impeller-backend=vulkan|opengles]
#                                the same on an Android device or emulator,
#                                through the backend named (Vulkan if none),
#                                failing if the engine drew with the other
#
# **Why this is a script and not a test.** Flutter GPU needs Impeller, and a
# headless `flutter test` does not enable it — the same platform fact that makes
# `packages/flutter3d/tool/golden.sh` drive an application. The checks are the
# same list either way; only the harness differs.
#
# **Why it exists at all.** Before it, the only way this backend's conformance
# was ever checked was somebody remembering to open the app and read a list. It
# went unrun long enough that a check added *together with* a fix had never once
# been executed on the backend the fix was for — which was found by running it
# by hand and is exactly the sort of thing nobody finds twice.
set -uo pipefail

cd "$(dirname "$0")/.."
EXAMPLE_DIR="$(pwd)/../flutter3d/example"

STAY=false
DEVICE=macos
ANDROID=false
BACKEND=""
for arg in "$@"; do
  case "$arg" in
    --stay) STAY=true ;;
    --linux) DEVICE=linux ;;
    --windows) DEVICE=windows ;;
    --android) ANDROID=true; DEVICE="" ;;
    --android=*) ANDROID=true; DEVICE="${arg#--android=}" ;;
    --impeller-backend=vulkan|--impeller-backend=opengles)
      BACKEND="${arg#--impeller-backend=}" ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

# **Android, through the backend asked for and no other.** The example's
# Gradle build writes `--impeller-backend` into the manifest key the engine
# reads (`android/app/build.gradle.kts`), and the run is held to the line the
# engine logs when it picks one: Impeller falls back from Vulkan to OpenGL ES
# on a device whose Vulkan it does not trust, and a green list drawn through
# the other backend says nothing about the one this run was for. On an
# emulator, `tool/android_emulator_conformance.sh` starts the emulator in the
# GPU mode that gives each backend (`swangle_indirect` for OpenGL ES through
# ANGLE, `swiftshader_indirect` for Vulkan through SwiftShader) and calls this.
EXTRA=()
if [[ "$ANDROID" == true ]]; then
  [[ -n "$BACKEND" ]] || BACKEND=vulkan
  if [[ -z "$DEVICE" ]]; then
    DEVICE=$(adb devices | awk 'NR > 1 && $2 == "device" { print $1; exit }')
    [[ -n "$DEVICE" ]] || { echo "no Android device or emulator attached" >&2; exit 2; }
  fi
  EXTRA=(--android-project-arg="impellerBackend=$BACKEND")
elif [[ -n "$BACKEND" ]]; then
  echo "--impeller-backend is for --android" >&2
  exit 2
fi
# `FLUTTER3D_CONFORMANCE_SKIP='<check>|<check>'` leaves those checks out of
# the run, each reported as a SKIP: for a device where one of them takes the
# process down, so the rest of the list is still read.
if [[ -n "${FLUTTER3D_CONFORMANCE_SKIP:-}" ]]; then
  EXTRA+=(--dart-define="skip=$FLUTTER3D_CONFORMANCE_SKIP")
fi

# **Linux draws through Impeller's OpenGL ES backend, and only when asked.**
# The embedder keeps Flutter GPU off unless the engine is given
# `--enable-flutter-gpu`; a debug build reads engine switches from the
# environment, so the run carries them there. Under Xvfb the driver is Mesa's
# llvmpipe, which is the strictest GLES this repository meets: it is where a
# stage reading `gl_VertexID` was refused, before the index became an
# attribute on that target (`flutter3d_shaders/shaders/lib/vertex_index.glsl`).
#
# **Windows the same way, through ANGLE.** The Windows embedder's GL is ANGLE
# over Direct3D 11, so Impeller's OpenGL ES backend draws there on whatever
# adapter Direct3D picks: a GPU, or WARP on a CI machine with none, which is
# the strict software rasteriser this run is for.
if [[ "$DEVICE" == linux || "$DEVICE" == windows ]]; then
  export FLUTTER_ENGINE_SWITCHES=2
  export FLUTTER_ENGINE_SWITCH_1=enable-impeller
  export FLUTTER_ENGINE_SWITCH_2=enable-flutter-gpu
fi

# The bundle is impellerc output and only this backend can read it. Without it
# the application starts and every check fails on a shader it cannot find, which
# reads as a broken backend and is a missing build step.
BUNDLE="$(pwd)/assets/shaders/flutter3d.shaderbundle"
if [[ ! -f "$BUNDLE" ]]; then
  echo "shader bundle missing; run tool/build_shaders.sh" >&2
  exit 2
fi

# And the example's own loadable bundle, which its pubspec declares: Flutter
# will not build the harness without it, and the message it gives names an
# asset rather than the script that writes one.
LOADABLE="$EXAMPLE_DIR/assets/shaders/example.f3dshaders"
if [[ ! -f "$LOADABLE" ]]; then
  echo "the example's shader bundle is missing; run $EXAMPLE_DIR/tool/build_shaders.sh" >&2
  exit 2
fi

if [[ "$STAY" == true ]]; then
  ( cd "$EXAMPLE_DIR" && exec flutter run -d "$DEVICE" -t lib/conformance_main.dart \
      "${EXTRA[@]+"${EXTRA[@]}"}" --dart-define=stay=true )
  exit $?
fi

# Long enough for a cold build, which is minutes rather than seconds. The checks
# themselves take under a second: they are clears, uploads and a handful of
# draws into sixteen-pixel targets.
TIMEOUT=${FLUTTER3D_CONFORMANCE_TIMEOUT:-600}

# A file rather than command substitution, for the reason golden.sh writes down:
# the application inherits the write end of a pipe, so a surviving app holds the
# substitution open long after `flutter run` has exited — which looks like a
# hang and is not.
# A template with its X's: BSD `mktemp -t` takes a prefix, GNU refuses one.
LOG="$(mktemp "${TMPDIR:-/tmp}/flutter3d_conformance.XXXXXX")"
# `FLUTTER3D_CONFORMANCE_LOG=FILE` keeps the whole run, the device's own log
# lines among it, for a CI job to keep as an artifact.
trap 'if [[ -n "${FLUTTER3D_CONFORMANCE_LOG:-}" ]]; then cp "$LOG" "$FLUTTER3D_CONFORMANCE_LOG"; fi; rm -f "$LOG"' EXIT

( cd "$EXAMPLE_DIR" && exec flutter run -d "$DEVICE" --debug \
    -t lib/conformance_main.dart "${EXTRA[@]+"${EXTRA[@]}"}" ) >"$LOG" 2>&1 &
PID=$!

WAITED=0
while kill -0 "$PID" 2>/dev/null; do
  if [[ $WAITED -ge $TIMEOUT ]]; then
    kill -TERM "$PID" 2>/dev/null || true
    sleep 2
    kill -9 "$PID" 2>/dev/null || true
    wait "$PID" 2>/dev/null || true
    echo "timed out after ${TIMEOUT}s"
    sed -n '1,40p' "$LOG"
    exit 124
  fi
  sleep 1
  WAITED=$((WAITED + 1))
done
wait "$PID" 2>/dev/null

# The verdict comes from the printed report rather than from `flutter run`'s own
# status, which reports on the tool and not on the application. The application
# exits with a code of its own; this is the second half of the same statement,
# and it also catches a run that never reached the report at all.
# **Matched loosely on purpose, and it was not loose enough once.** The report
# grew a third number when a check the backend cannot be asked stopped counting
# as a pass, and both patterns here were anchored on `failed ===` — so the first
# run after that change reported "the application never reported" on a run where
# all thirty-one checks passed. A verdict read out of a printed line has to be
# written to survive the line gaining a field, because the line will.
if ! grep -qE '=== [0-9]+ passed, [0-9]+ failed' "$LOG"; then
  echo "the application never reported."
  # Which check it was in, and what the engine said as it went down: the
  # harness names each check before running it for this case.
  LAST=$(grep -E 'RUN   ' "$LOG" | tail -1 | sed -E 's/.*RUN   //')
  [[ -n "$LAST" ]] && echo "last check started: $LAST"
  grep -E '\[FATAL:|Abort message|Failed to compile|ERROR: [0-9]+:[0-9]+:' "$LOG" \
    | sed -E 's/^.*(\[FATAL:|Abort message|Failed to compile|ERROR: )/\1/' | sort -u | head -20
  echo "Last of its output:"
  grep -vE '^(Launching|Syncing|Building|Flutter run|[a-z] [A-Z])' "$LOG" | tail -20
  exit 1
fi

grep -E '^(I/)?(flutter[^:]*: )?(PASS|FAIL|SKIP|        |=== )' "$LOG" \
  | sed -E 's/^(I\/)?flutter[^:]*: //'

# The backend the engine says it drew with, on Android, against the one asked
# for: `Using the Impeller rendering backend (Vulkan).` or `(OpenGLES).`.
if [[ "$ANDROID" == true ]]; then
  USED=$(sed -n 's/.*Using the Impeller rendering backend (\([A-Za-z]*\)).*/\1/p' "$LOG" | tail -1)
  case "$BACKEND:$USED" in
    vulkan:Vulkan|opengles:OpenGLES) echo "impeller backend: $USED" ;;
    *)
      echo "asked for impeller backend $BACKEND, the engine drew with '${USED:-nothing it named}'"
      exit 1 ;;
  esac
fi

# A decline is not a failure — the backend was asked something it is not in a
# position to answer, and said so. It is also not nothing, so it is named rather
# than left to be counted off the report line by whoever reads it.
DECLINED=$(sed -n 's/.*failed, \([0-9]\+\) declined ===.*/\1/p' "$LOG" | tail -1)
if [[ -n "${DECLINED:-}" && "$DECLINED" != 0 ]]; then
  echo "($DECLINED check(s) declined — this backend was not asked them)"
fi

if grep -qE '=== [0-9]+ passed, 0 failed' "$LOG"; then
  exit 0
fi
exit 1
