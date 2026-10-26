#!/usr/bin/env bash
# Measures the release IPA of `packages/flutter3d_app/example` — P5's iOS
# column — in a scratch copy, and prints the line the quickstart carries.
#
#   tool/ipa_size.sh                     build and measure at HEAD
#   tool/ipa_size.sh --keep              leave the scratch copy for a look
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
# Threshold (P5): 25 MB, read as MiB the way the APK's 20 MB was.
set -uo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"

KEEP=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --keep) KEEP=true ;;
    -h | --help)
      sed -n '2,25p' "$0"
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
mib() { awk -v b="$1" 'BEGIN {printf "%.1f", b / 1048576}'; }
thousands() { printf "%'d" "$1" 2>/dev/null || echo "$1"; }

echo
echo "commit:        $COMMIT"
echo "flutter:       $FLUTTER_VERSION"
echo "date:          $(date +%Y-%m-%d)"
echo "ipa (zipped):  $(LC_NUMERIC=en_US.UTF-8 thousands "$IPA_BYTES") bytes, $(mib "$IPA_BYTES") MiB"
echo "app (on disk): $(LC_NUMERIC=en_US.UTF-8 thousands "$APP_BYTES") bytes, $(mib "$APP_BYTES") MiB"
echo "largest parts of the app:"
(cd "$APP" && du -sk Frameworks/* Frameworks/App.framework/flutter_assets Runner 2>/dev/null | sort -rn | head -8 |
  awk '{printf "  %8.1f MiB  %s\n", $1 / 1024, $2}')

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
