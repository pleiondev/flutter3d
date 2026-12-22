#!/usr/bin/env bash
# The conformance checks on an Android emulator, through each of Impeller's
# two Android backends on a software GPU — what CI can run without a phone.
#
#   tool/android_emulator_conformance.sh               both backends
#   tool/android_emulator_conformance.sh gles          OpenGL ES only
#   tool/android_emulator_conformance.sh vulkan        Vulkan only
#   ... --report FILE                                  append each verdict
#
#   gles    the emulator's `swangle_indirect`: the guest's OpenGL ES is ANGLE
#           over SwiftShader, and Impeller is told `opengles`
#   vulkan  the emulator's `swiftshader_indirect`: the guest's Vulkan is
#           SwiftShader, and Impeller is told `vulkan`
#
# **Each backend gets an emulator of its own**, started for it and killed
# after: the GPU mode is fixed when the emulator boots, and an emulator left
# over from one run would hand the next the other mode's driver. Headless
# (`-no-window`), with no snapshot loaded or saved, so nothing on the desk
# changes and every run boots the same way.
#
# The AVD is `$FLUTTER3D_AVD`, or the first `emulator -list-avds` names. With
# none, one is made from `$FLUTTER3D_AVD_IMAGE` (a system image package, such
# as `system-images;android-35;google_apis;x86_64`) if that is set, which is
# how a runner with a fresh SDK gets one. The SDK is `$ANDROID_HOME`, else
# `$ANDROID_SDK_ROOT`, else `~/Library/Android/sdk` or `~/Android/Sdk`.
#
# **Why the two software paths are the CI's and not only a phone's.** A
# shader one GLES driver links and another refuses is the class of failure a
# Mac's Metal never shows; ANGLE over SwiftShader is a strict, deterministic
# GLES, and SwiftShader's Vulkan validates what a phone's driver may let by.
# Neither stands for a phone's speed or its driver bugs; that is the phone
# rows' work.
set -uo pipefail

cd "$(dirname "$0")/.."
HERE="$(pwd)"

MODES=()
REPORT=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    gles|vulkan) MODES+=("$1"); shift ;;
    --report) REPORT="${2:?--report needs a file}"; shift 2 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done
[[ ${#MODES[@]} -gt 0 ]] || MODES=(gles vulkan)

SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
if [[ -z "$SDK" ]]; then
  for candidate in "$HOME/Library/Android/sdk" "$HOME/Android/Sdk"; do
    [[ -d "$candidate" ]] && SDK="$candidate" && break
  done
fi
[[ -n "$SDK" && -x "$SDK/emulator/emulator" ]] || {
  echo "no Android SDK with an emulator; set ANDROID_HOME" >&2
  exit 2
}
export ANDROID_HOME="$SDK"
export PATH="$SDK/platform-tools:$SDK/emulator:$PATH"

AVD="${FLUTTER3D_AVD:-$(emulator -list-avds 2>/dev/null | head -1)}"
if [[ -z "$AVD" ]]; then
  IMAGE="${FLUTTER3D_AVD_IMAGE:-}"
  [[ -n "$IMAGE" ]] || {
    echo "no AVD; set FLUTTER3D_AVD, or FLUTTER3D_AVD_IMAGE to make one" >&2
    exit 2
  }
  AVDMANAGER="$(ls "$SDK"/cmdline-tools/*/bin/avdmanager 2>/dev/null | head -1)"
  [[ -x "$AVDMANAGER" ]] || { echo "no avdmanager under $SDK/cmdline-tools" >&2; exit 2; }
  AVD=flutter3d-conformance
  echo no | "$AVDMANAGER" create avd -n "$AVD" -k "$IMAGE" --force >/dev/null || exit 2
fi

# A port of its own, so an emulator somebody has open keeps its serial.
PORT="${FLUTTER3D_EMULATOR_PORT:-5582}"
SERIAL="emulator-$PORT"
BOOT_TIMEOUT="${FLUTTER3D_BOOT_TIMEOUT:-600}"

EMULATOR_PID=""
stop_emulator() {
  if [[ -n "$EMULATOR_PID" ]]; then
    adb -s "$SERIAL" emu kill >/dev/null 2>&1 || true
    for _ in $(seq 1 30); do
      kill -0 "$EMULATOR_PID" 2>/dev/null || break
      sleep 1
    done
    kill -9 "$EMULATOR_PID" 2>/dev/null || true
    wait "$EMULATOR_PID" 2>/dev/null || true
    EMULATOR_PID=""
  fi
}
trap stop_emulator EXIT

boot() { # GPU mode
  local log
  log="$(mktemp "${TMPDIR:-/tmp}/flutter3d_emulator.XXXXXX")"
  emulator -avd "$AVD" -port "$PORT" -no-window -no-audio -no-boot-anim \
    -no-snapshot -gpu "$1" >"$log" 2>&1 &
  EMULATOR_PID=$!
  local waited=0
  until [[ "$(adb -s "$SERIAL" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" == 1 ]]; do
    if ! kill -0 "$EMULATOR_PID" 2>/dev/null || [[ $waited -ge $BOOT_TIMEOUT ]]; then
      echo "the emulator did not boot with -gpu $1; its log:" >&2
      tail -20 "$log" >&2
      return 1
    fi
    sleep 2
    waited=$((waited + 2))
  done
  # What the guest says it draws with, for the record.
  local renderer
  renderer="$(adb -s "$SERIAL" shell dumpsys SurfaceFlinger 2>/dev/null \
    | sed -n 's/^GLES: //p' | head -1 | tr -d '\r')"
  echo "booted $AVD with -gpu $1${renderer:+ (GLES: $renderer)}"
}

STATUS=0
for mode in "${MODES[@]}"; do
  case "$mode" in
    gles) gpu=swangle_indirect; backend=opengles ;;
    vulkan) gpu=swiftshader_indirect; backend=vulkan ;;
  esac
  echo "=== $mode: -gpu $gpu, impeller $backend"
  if ! boot "$gpu"; then
    STATUS=1
    verdict="did not boot"
  else
    out="$(mktemp "${TMPDIR:-/tmp}/flutter3d_android_conformance.XXXXXX")"
    "$HERE/tool/conformance.sh" --android="$SERIAL" \
      --impeller-backend="$backend" 2>&1 | tee "$out"
    if [[ ${PIPESTATUS[0]} -eq 0 ]]; then
      verdict="$(grep -E '^=== [0-9]+ passed' "$out" | tail -1)"
    else
      STATUS=1
      verdict="$(grep -E '^=== [0-9]+ passed' "$out" | tail -1)"
      # A run that never reported went down inside a check, which
      # conformance.sh names.
      [[ -n "$verdict" ]] ||
        verdict="no report; $(grep -E '^last check started: ' "$out" | tail -1)"
      verdict="FAILED $verdict"
    fi
    rm -f "$out"
  fi
  stop_emulator
  if [[ -n "$REPORT" ]]; then
    printf '%s\t%s\t%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%MZ)" "$mode" "$gpu" \
      "$verdict" >>"$REPORT"
  fi
done
exit $STATUS
