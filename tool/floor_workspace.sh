#!/usr/bin/env bash
# The workspace narrowed to the packages the running Flutter can resolve.
#
#   tool/floor_workspace.sh            narrow this checkout, and say what went
#   tool/floor_workspace.sh --dry-run  say what would go, change nothing
#   tool/floor_workspace.sh --flutter 3.50.0
#                                      as if that Flutter were running
#   tool/floor_workspace.sh --restore  put the checkout back as it was
#
# **Why the floor job needs it.** Every package names Flutter `>=3.50.0`
# since the release after 1.0.0-rc.3, so on the floor this drops nothing. It stays for the
# day SUPPORT.md's patch exception lets one floor move alone, as
# `flutter3d_impeller`'s did before rc.3. One `flutter pub get` resolves the
# whole workspace against one lock file, so on the floor a single member with a higher floor
# fails the resolve for all of them, and the floor job would say nothing
# about the sixty-odd packages that do resolve there.
#
# So this drops from the root `pubspec.yaml`'s `workspace:` list every
# member whose own Flutter floor is above the running one, and every member
# that depends on one of those, directly or not (dev dependencies too: the
# workspace resolves them). Each dropped directory is added to the root
# `analysis_options.yaml`'s excludes, as `cloud/**` is, and its own
# `pubspec.yaml` is moved aside to `pubspec.yaml.floor`: `flutter pub get`
# resolves a member's `example/` on its own when the example is not a
# member, and a dropped example would fail that resolve exactly as it would
# have failed the workspace's. `tool/ci.sh` skips a step in a directory
# whose pubspec is moved aside. What is left is what a user on that Flutter
# can depend on, and the job holds it to the floor.
#
# It edits committed files in place; `--restore` puts them back. With
# nothing above the running Flutter it changes nothing, so the weekly beta
# canary, which calls the same job, can run it too.
set -uo pipefail
cd "$(dirname "$0")/.."

DRY_RUN=false
FLUTTER=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=true; shift ;;
    --flutter) FLUTTER="$2"; shift 2 ;;
    --restore)
      git ls-files -z -- ':(glob)**/pubspec.yaml' | while IFS= read -r -d '' pubspec; do
        if [[ -f "$pubspec.floor" ]]; then mv "$pubspec.floor" "$pubspec"; fi
      done
      git checkout -- pubspec.yaml analysis_options.yaml
      exit $?
      ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

if [[ -z "$FLUTTER" ]]; then
  FLUTTER="$(flutter --version --machine 2>/dev/null |
    sed -n 's/.*"frameworkVersion": *"\([^"]*\)".*/\1/p')"
fi
[[ -n "$FLUTTER" ]] || { echo "floor_workspace: no Flutter version to compare against" >&2; exit 2; }

python3 - "$FLUTTER" "$DRY_RUN" <<'PY'
import pathlib
import re
import sys

running_text, dry_run = sys.argv[1], sys.argv[2] == 'true'


def version(text):
    """The leading x.y.z of a version as a tuple; a pre-release counts as
    its release, which is what a floor written as >=x.y.z admits."""
    m = re.match(r'(\d+)\.(\d+)\.(\d+)', text)
    if not m:
        sys.exit(f'floor_workspace: "{text}" is not a version')
    return tuple(int(p) for p in m.groups())


running = version(running_text)
root = pathlib.Path('pubspec.yaml')
root_text = root.read_text()
members = re.findall(r'^  - (\S+)\s*$', root_text.split('\nworkspace:\n', 1)[1], re.M)


def section_names(text, sections):
    """The names listed under the given top-level sections of a pubspec."""
    found, section = set(), None
    for line in text.split('\n'):
        top = re.match(r'^([a-z_]+):', line)
        if top:
            section = top.group(1)
            continue
        entry = re.match(r'^  ([a-z0-9_]+):', line)
        if entry and section in sections:
            found.add(entry.group(1))
    return found


name_of, floor_of, needs = {}, {}, {}
for member in members:
    text = (pathlib.Path(member) / 'pubspec.yaml').read_text()
    name = re.search(r'^name:\s*(\S+)', text, re.M).group(1)
    name_of[member] = name
    floor = re.search(r'^\s+flutter:\s*[\'"]>=\s*([0-9][^\'" ]*)', text, re.M)
    floor_of[member] = floor.group(1) if floor else None
    needs[member] = section_names(text, {'dependencies', 'dev_dependencies'})

above = {m for m, f in floor_of.items() if f and version(f) > running}
dropped = set(above)
dropped_names = {name_of[m] for m in dropped}
grew = True
while grew:
    grew = False
    for member in members:
        if member not in dropped and needs[member] & dropped_names:
            dropped.add(member)
            dropped_names.add(name_of[member])
            grew = True

if not dropped:
    print(f'floor_workspace: every member resolves on Flutter {running_text}')
    sys.exit(0)

print(f'floor_workspace: on Flutter {running_text}, {len(dropped)} of '
      f'{len(members)} members leave the workspace:')
for member in sorted(above):
    print(f'  {member} (needs Flutter >={floor_of[member]})')
for member in sorted(dropped - above):
    print(f'  {member} (depends on one of those)')
if dry_run:
    sys.exit(0)

root.write_text(''.join(
    line for line in root_text.splitlines(keepends=True)
    if not (line.startswith('  - ') and line[4:].strip() in dropped)
))

options = pathlib.Path('analysis_options.yaml')
text = options.read_text()
marker = 'analyzer:\n  exclude:\n'
if marker not in text:
    sys.exit('floor_workspace: analysis_options.yaml has no analyzer excludes')
added = ''.join(f'    - {member}/**\n' for member in sorted(dropped))
options.write_text(text.replace(
    marker,
    marker + '    # Out of the workspace on this Flutter (tool/floor_workspace.sh).\n' + added,
    1,
))

for member in dropped:
    pubspec = pathlib.Path(member) / 'pubspec.yaml'
    pubspec.rename(pubspec.with_name('pubspec.yaml.floor'))
PY
