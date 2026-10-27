#!/usr/bin/env bash
# Measures the release IPA of `packages/flutter3d_app/example` — P5's iOS
# column — in a scratch copy, and prints the line the quickstart carries.
#
#   tool/ipa_size.sh                     build and measure at HEAD
#   tool/ipa_size.sh --keep              leave the scratch copy for a look
#   tool/ipa_size.sh --no-selection      the example as committed, no hook
#
# **With the shader selection on**, as P5 asks and as the APK was measured:
# the copy runs `dart run flutter3d_build:init`, the quickstart's step, so
# the build hook writes the project's own bundle of the stages it needs.
# `flutter3d_impeller`'s full bundle is then written empty by its asset
# transformer, so only the selected stages ship; with `--no-selection` the
# full bundle is the one that ships. The list of the largest files printed
# at the end shows which.
#
# **A scratch copy, never the checkout.** The example has no platform
# folders on purpose (its pubspec says why), so the copy is where
# `flutter create --platforms=ios .` runs. The copy is an APFS clone of the
# checkout (`cp -c`), made under `$TMPDIR` — set it to a scratch volume
# first — so it costs no space and keeps the build caches; the copy's `.git`
# is removed so nothing done there reaches the repository.
#
# **What is measured.** `flutter build ipa --release --no-codesign` stops at
# `Runner.xcarchive`, because an IPA is only exported signed. An IPA is a zip
# of `Payload/Runner.app`, so the script zips the archived app the way the
# export does (`ditto -c -k --keepParent`, deflate) and counts that file's
# bytes: the download a user's phone receives before App Store thinning. A
# release iOS build is arm64 alone, so thinning has no other slice to strip;
# the signature an export adds is a few kilobytes. The unpacked `.app` is
# printed beside it, the number App Store Connect calls the install size.
#
# Threshold (P5): 25 MB, read as MiB the way the APK's limit is. That one
# is 32 MiB since rc.3, raised from 20 because on mobile `flutter3d_app`
# links `flutter3d_wgpu`'s wgpu-native beside Impeller and the selected
# shader bundle grew to 7.3 MB; the IPA's 25 stands.
set -uo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"

KEEP=false
SELECTION=true
while [[ $# -gt 0 ]]; do
  case "$1" in
    --keep) KEEP=true ;;
    --no-selection) SELECTION=false ;;
    -h | --help)
      sed -n '2,33p' "$0"
      exit 0
      ;;
    *)
      echo "tool/ipa_size.sh: unknown argument $1" >&2
      exit 2
      ;;
  esac
  shift
done

if [[ -z "${TMPDIR:-}" || "$TMPDIR" == /tmp* || "$TMPDIR" == /private/* || "$TMPDIR" == /var/folders/* ]]; then
  echo "tool/ipa_size.sh: set TMPDIR to a scratch volume first (the copy and the build take gigabytes)" >&2
  exit 2
fi

COMMIT="$(git -C "$ROOT" rev-parse --short=9 HEAD)"
if [[ -n "$(git -C "$ROOT" status --porcelain -- packages)" ]]; then
  echo "tool/ipa_size.sh: packages/ has uncommitted changes; the number would not belong to $COMMIT" >&2
  exit 2
fi

SCRATCH="${TMPDIR%/}/ipa-size-$COMMIT"
rm -rf "$SCRATCH"
echo "copying the checkout to $SCRATCH"
cp -c -R "$ROOT" "$SCRATCH" || exit 1
rm -rf "$SCRATCH/.git"
# A clone of a checkout whose hooks ran under another SDK carries their
# stale hashes; the build would refuse them as "Invalid SDK hash".
rm -rf "$SCRATCH/.dart_tool/hooks_runner"

EXAMPLE="$SCRATCH/packages/flutter3d_app/example"
cd "$EXAMPLE" || exit 1
flutter create --platforms=ios --org dev.pleion.flutter3d . >/dev/null || exit 1
if [[ "$SELECTION" == true ]]; then
  dart run flutter3d_build:init >/dev/null || exit 1
fi
flutter build ipa --release --no-codesign || exit 1

APP="$EXAMPLE/build/ios/archive/Runner.xcarchive/Products/Applications/Runner.app"
if [[ ! -d "$APP" ]]; then
  echo "tool/ipa_size.sh: no Runner.app in the archive" >&2
  exit 1
fi

PAYLOAD="$EXAMPLE/build/ios/ipa-measure"
rm -rf "$PAYLOAD"
mkdir -p "$PAYLOAD/Payload"
ditto "$APP" "$PAYLOAD/Payload/Runner.app"
(cd "$PAYLOAD" && ditto -c -k --keepParent Payload Runner.ipa) || exit 1

IPA_BYTES="$(stat -f %z "$PAYLOAD/Runner.ipa")"
APP_BYTES="$(find "$APP" -type f -exec stat -f %z {} + | awk '{s += $1} END {print s}')"
FLUTTER_VERSION="$(flutter --version --machine 2>/dev/null | sed -n 's/.*"frameworkVersion": *"\([^"]*\)".*/\1/p')"
mib() { LC_ALL=C awk -v b="$1" 'BEGIN {printf "%.1f", b / 1048576}'; }
thousands() { LC_ALL=en_US.UTF-8 printf "%'d" "$1"; }

echo
echo "commit:        $COMMIT"
echo "flutter:       $FLUTTER_VERSION"
echo "date:          $(date +%Y-%m-%d)"
echo "selection:     $SELECTION"
echo "ipa (zipped):  $(thousands "$IPA_BYTES") bytes, $(mib "$IPA_BYTES") MiB"
echo "app (on disk): $(thousands "$APP_BYTES") bytes, $(mib "$APP_BYTES") MiB"
echo "largest files of the app:"
(cd "$APP" && find . -type f -size +500k -exec stat -f "%z %N" {} + | sort -rn | head -8 |
  LC_ALL=C awk '{printf "  %8.1f MiB  %s\n", $1 / 1048576, $2}')

STATUS=0
if (( IPA_BYTES > 25 * 1048576 )); then
  echo "OVER P5's 25 MiB"
  STATUS=1
else
  echo "within P5's 25 MiB"
fi

if [[ "$KEEP" != true ]]; then
  rm -rf "$SCRATCH"
fi
exit $STATUS
