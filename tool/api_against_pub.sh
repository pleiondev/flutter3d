#!/usr/bin/env bash
# Every published package's API against the version pub.dev has, before it
# goes out.
#
#   tool/api_against_pub.sh                 # every published package
#   tool/api_against_pub.sh flutter3d_core  # one
#
# **The second of the two checks `tasks/1.0-stability.md` decision 3 asks
# for.** The first is `api/<package>.api` and its structure rules, which
# compare the source with the snapshot this repository committed at its last
# release tag. This one compares with what was actually published, through
# a tool that resolves types rather than reading text: `dart_apitool` knows
# that a parameter typed `num` widening to `Object` broke nobody, and that a
# class changing its supertype did. Where they disagree, one of them is wrong,
# and a release is the wrong moment to find out which. So this runs as the
# last step of `tool/publish_check.sh`.
#
# **It fails, saying why, when it cannot ask.** A check that did not run
# is not a check that passed, and a release gate that prints "skipped" and
# exits 0 reads as green in a log nobody opens. So a missing `dart-apitool`
# and an unreachable pub.dev both exit 2, naming what is missing.
# `dart-apitool` is not a dependency of this repository; install it once:
#
#   dart pub global activate dart_apitool
#
# It is looked for on PATH, then in pub's global bin (`~/.pub-cache/bin`),
# where that command puts it and where PATH often does not reach.
#
# **What it hands the tool.** A copy of the package with `resolution:
# workspace` taken out and a `pubspec_overrides.yaml` pointing every sibling
# it names at this checkout, because the copy resolves outside the workspace
# and the siblings' new versions are not on pub.dev yet either. The original
# package is not touched.
set -uo pipefail
cd "$(dirname "$0")/.."

APITOOL="$(command -v dart-apitool || true)"
if [ -z "$APITOOL" ] && [ -x "${PUB_CACHE:-$HOME/.pub-cache}/bin/dart-apitool" ]; then
  APITOOL="${PUB_CACHE:-$HOME/.pub-cache}/bin/dart-apitool"
fi
if [ -z "$APITOOL" ]; then
  echo "api against pub.dev: FAILED, dart-apitool is not installed." >&2
  echo "  Install it with \`dart pub global activate dart_apitool\` and run" >&2
  echo "  this again. Nothing was compared." >&2
  exit 2
fi

if ! curl -sf --max-time 5 -o /dev/null https://pub.dev/api/packages/flutter3d; then
  echo "api against pub.dev: FAILED, pub.dev is not reachable. Nothing was compared." >&2
  exit 2
fi

# Under $TMPDIR when it is set: macOS's `mktemp -d` ignores it and writes to
# the system disk, which holds a copy of every package for the whole run.
WORK="$(mktemp -d "${TMPDIR:-/tmp}/api_against_pub.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT INT TERM

# dart_apitool's report of each package compared with a candidate. Kept in
# `$API_AGAINST_PUB_REPORTS` when that names a directory, to read them again
# with `dart run tool/api_against_pub.dart <dir>` without asking pub.dev.
REPORTS="${API_AGAINST_PUB_REPORTS:-$WORK/reports}"
mkdir -p "$REPORTS"

# Every package of this repository, "name directory" per line, so a copy can
# be pointed at its siblings. A file rather than an associative array: the
# bash macOS ships is 3.2, which has none.
LIST="$WORK/packages.txt"
for dir in packages/*/; do
  [ -f "$dir/pubspec.yaml" ] || continue
  name="$(awk '/^name:/ { print $2; exit }' "$dir/pubspec.yaml")"
  echo "$name $PWD/${dir%/}" >> "$LIST"
done

# The workspace's examples are never published and never compared, but a
# package may name one as a dev dependency (`flutter3d_build` names the
# outside backend its shader build is held to), and a copy resolving outside
# the workspace finds nothing on pub.dev under that name. So they are
# siblings to point at, in a list of their own that the loop below skips.
EXAMPLES="$WORK/examples.txt"
: > "$EXAMPLES"
for dir in examples/*/; do
  [ -f "$dir/pubspec.yaml" ] || continue
  name="$(awk '/^name:/ { print $2; exit }' "$dir/pubspec.yaml")"
  echo "$name $PWD/${dir%/}" >> "$EXAMPLES"
done

FAILED=0
while read -r name dir <&3; do
  if [ $# -gt 0 ] && ! printf '%s\n' "$@" | grep -qx "$name"; then
    continue
  fi
  if grep -Eq "^publish_to:[[:space:]]*['\"]?none" "$dir/pubspec.yaml"; then
    continue
  fi

  status="$(curl -s -o "$WORK/$name.json" -w '%{http_code}' --max-time 10 \
    "https://pub.dev/api/packages/$name")"
  if [ "$status" = 404 ]; then
    printf '%-28s not on pub.dev yet, nothing to compare\n' "$name"
    continue
  fi
  if [ "$status" != 200 ]; then
    printf '%-28s FAILED, pub.dev answered %s; nothing compared\n' "$name" "$status"
    FAILED=1
    continue
  fi
  # **The newest version pub.dev has, not its `latest`.** `latest` is the
  # newest stable one, so for a package whose candidate went up beside a
  # 0.8 it is the 0.8, and a candidate compared with that is a major past
  # it whatever it broke: every package "agreed" while the candidate it
  # replaces went unread. pub.dev lists `versions` in semver's order, a
  # build number (`1.0.0-rc.1+1`) after the version it builds on.
  old="$(python3 -I -c 'import json, sys
print(json.load(open(sys.argv[1]))["versions"][-1]["version"])' "$WORK/$name.json")"

  copy="$WORK/$name"
  mkdir -p "$copy"
  (cd "$dir" && tar --exclude=.dart_tool --exclude=build -cf - .) | (cd "$copy" && tar -xf -)
  grep -v '^resolution: workspace' "$dir/pubspec.yaml" > "$copy/pubspec.yaml"
  # A package inside the package (an `example/`) is a workspace member too and
  # would look for a workspace root the copy does not have. The API is lib/'s,
  # so those go.
  find "$copy" -mindepth 2 -name pubspec.yaml -exec dirname {} \; |
    while read -r nested; do rm -rf "$nested"; done
  {
    echo "dependency_overrides:"
    # Every sibling, not only the ones this package names: a sibling's own
    # siblings resolve here too, and their new versions are not on pub.dev
    # either. An override nothing depends on is ignored.
    while read -r sibling home; do
      [ "$sibling" = "$name" ] && continue
      echo "  $sibling:"
      echo "    path: $home"
    done < "$LIST"
    while read -r example home; do
      echo "  $example:"
      echo "    path: $home"
    done < "$EXAMPLES"
  } > "$copy/pubspec_overrides.yaml"

  # Against a release, `fully`: a break needs a major, an addition a minor,
  # as the two versions say. **Against a candidate, the label.** Semver lets
  # one candidate break the one before it, and the version a break goes out
  # under is held by the structure rule against `nextPublication`; what
  # this asks there is what the snapshots' rules ask, read from pub.dev's
  # copy rather than the tag's: every break is named in a `**Breaking:`
  # entry and has a migration (tool/api_against_pub.dart).
  case "$old" in
    *-*) mode=none ;;
    *) mode=fully ;;
  esac
  out="$("$APITOOL" diff --old "pub://$name/$old" --new "$copy" \
    --version-check-mode=$mode --report-format json \
    --report-file-path "$REPORTS/$name.json" 2>&1)"
  if [ $? -ne 0 ]; then
    printf '%-28s FAILED against %s\n' "$name" "$old"
    echo "$out" | sed 's/^/    /'
    FAILED=1
  elif [ "$mode" = none ]; then
    printf '%-28s compared with %s\n' "$name" "$old"
  else
    printf '%-28s agrees with its version against %s\n' "$name" "$old"
    rm -f "$REPORTS/$name.json"
  fi
  rm -rf "$copy"
done 3< "$LIST"

# The reports against a candidate, each break looked for in the CHANGELOG
# and the open migration table.
if ls "$REPORTS"/*.json > /dev/null 2>&1; then
  echo ""
  dart run tool/api_against_pub.dart "$REPORTS" || FAILED=1
fi

exit $FAILED
