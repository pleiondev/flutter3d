#!/usr/bin/env bash
# The proof that the 0.8 -> 1.0 migration works: the apps and examples of the
# last 0.8 release, migrated by `migrate` and analysed against this tree.
#
#   packages/flutter3d_build/tool/migrate_corpus.sh <empty scratch dir> [tag]
#
# 1. `git archive <tag>` (v0.8.5 by default) into the scratch dir: nothing in
#    the working tree changes.
# 2. Each app under apps/ and each package's example/ becomes a project of its
#    own: out of the workspace, with a `pubspec_overrides.yaml` pointing every
#    flutter3d package at this tree, and its path dependencies on flutter3d
#    packages turned into the minor each had at the tag (`^0.8.0`, and
#    `^0.5.0` for `pad_input`), the way a project on pub.dev declares them.
#    The Dart blocks of the site's guide pages at the tag (the quickstart,
#    the first-project page, each tutorial and any cookbook page) become a
#    project each too, `site_<page>`, built by `site_pages.py`: the code a
#    user copied from the site is migrated like the apps are.
#
#    A directory under a project with a pubspec of its own (the plugin
#    runtime example's `gpu/`) is a project of its own, `<project>_<dir>`,
#    prepared the same way and left where it is: a path dependency on its
#    parent, inside the corpus, stays a path. Its errors are counted on its
#    own line and not again in its parent's.
#
#    A relative import that leaves the project (a platformer test reaching
#    `../../../packages/flutter3d_effects/hook/` for the build hook's code)
#    named a file of the repo at the tag, beside the project. It is pointed
#    at that file in the archive, so the URI resolves where the project now
#    stands, and the file counts as a library outside the 1.0 promise.
# 3. `dart run flutter3d_build:migrate --lints-from <this repo>` on each.
# 4. `flutter analyze` on each. The line per project says how many errors are
#    left; the release needs zero. Warnings and infos (a TODO the migration
#    left, an unused import) are not counted, and neither is an error the
#    migration answered with a TODO: one under a `// TODO(flutter3d-1.0)`
#    it wrote, at most three lines above the use past a doc comment or an
#    annotation, or above the declaration of the local whose member the
#    use reads (`corpus_errors.dart`, the rule `migrate_fixture_test` holds
#    the fixture to). Such a use is the migration's report to its reader,
#    who has something to write there; the count beside it says how many.
#
#    Nor is an error outside the 1.0 promise, which the release keeps for
#    the published API (`outsidePromise` in `corpus_errors.dart`, held by
#    `corpus_errors_test`): one in a file that imports a library of a
#    package this repo never published (`publish_to: none`, like
#    `flutter3d_demo_content`), a `package:<repo package>/src/…` library no
#    public one exports, or a file a relative import reaches outside the
#    project, when the error names a type or function only such a library
#    declares, or follows from such an error (the body of the `for` loop
#    whose pattern it is, a use of the local whose declaration it is in or
#    that the declaration calls it for). They are listed on a line of their
#    own under the project and in `<name>.outside.txt`, and counted beside
#    the total, not in it: the migration owes nothing to code that reached
#    past the published API.
#
#    A page's blocks are fragments: they name a `world` or a `device` an
#    earlier block made, so they have errors before any migration. A page
#    project is analysed first against the tag's own packages, and only the
#    errors the migration adds count; the ones it already had are listed
#    beside them.
#
# Reports land in <scratch>/reports/. Re-running needs a fresh scratch dir.
set -euo pipefail

repo="$(cd "$(dirname "$0")/../../.." && pwd)"
scratch="${1:?usage: migrate_corpus.sh <empty scratch dir> [tag]}"
tag="${2:-v0.8.5}"
# The release the projects are on, for `migrate --from`: a project out of
# the workspace has no `pubspec.lock` to say it, and without one `migrate`
# starts at the oldest table, which would run the 0.8 renames over code
# written against a later release.
from="${tag#v}"
# Which projects to migrate, as a glob over their names: `site_*` for the
# pages alone. Everything by default.
only="${CORPUS_ONLY:-*}"
mkdir -p "$scratch"
if [ -n "$(ls -A "$scratch")" ]; then
  echo "$scratch is not empty" >&2
  exit 2
fi
archive="$scratch/archive"
corpus="$scratch/corpus"
reports="$scratch/reports"
mkdir -p "$archive" "$corpus" "$reports"

git -C "$repo" archive "$tag" apps packages site/content | tar -x -C "$archive"

# Each relative import of project $2 (copied from $1 in the archive) that
# leaves it, pointed at the file it named in the archive.
reroot() {
  python3 -I - "$1" "$2" "$archive" <<'PY'
import os, re, sys, pathlib
source, project, archive = (pathlib.Path(p).resolve() for p in sys.argv[1:])
directive = re.compile(r'''^(\s*(?:import|export|part)\s+)(['"])([^'"]+)\2''', re.M)
for path in sorted(project.rglob('*.dart')):
    origin = source / path.relative_to(project)
    text = path.read_text(encoding='utf-8', errors='surrogateescape')
    def point(m):
        uri = m.group(3)
        if ':' in uri or uri.startswith('/'):
            return m.group(0)
        target = pathlib.Path(os.path.normpath(origin.parent / uri))
        if target.is_relative_to(source) or not target.is_relative_to(archive):
            return m.group(0)
        q = m.group(2)
        return f"{m.group(1)}{q}{os.path.relpath(target, path.parent)}{q}"
    moved = directive.sub(point, text)
    if moved != text:
        path.write_text(moved, encoding='utf-8', errors='surrogateescape')
PY
}

# No trailing slash on a source: BSD cp would copy what is inside it.
for app in "$archive"/apps/*/; do
  cp -R "${app%/}" "$corpus/"
  reroot "${app%/}" "$corpus/$(basename "$app")"
done
for example in "$archive"/packages/*/example/; do
  name="$(basename "$(dirname "$example")")_example"
  cp -R "${example%/}" "$corpus/$name"
  reroot "${example%/}" "$corpus/$name"
done
python3 -I "$repo/packages/flutter3d_build/tool/site_pages.py" \
  "$archive/site/content" "$archive/packages" "$corpus"

# Each page project as the tag left it, resolved against the tag's own
# packages: the errors its fragments have before anything is migrated.
baseline="$scratch/baseline"
mkdir -p "$baseline"
{
  echo "dependency_overrides:"
  for dir in "$archive"/packages/*/; do
    [ -f "$dir/pubspec.yaml" ] || continue
    name="$(grep -m1 '^name:' "$dir/pubspec.yaml" | awk '{print $2}')"
    echo "  $name: {path: ${dir%/}}"
  done
} > "$scratch/pubspec_overrides.tag.yaml"
for page in "$corpus"/$only/; do
  name="$(basename "$page")"
  case "$name" in site_*) ;; *) continue ;; esac
  [ -d "$page" ] || continue
  cp -R "${page%/}" "$baseline/$name"
  cp "$scratch/pubspec_overrides.tag.yaml" "$baseline/$name/pubspec_overrides.yaml"
  (cd "$baseline/$name" && flutter pub get &&
    flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings) \
    > "$reports/$name.baseline.txt" 2>&1 || true
done

# An analyzer's errors without their line and column, which a migration
# moves: what stays the same error when the code around it is rewritten.
# Each once: without a place, two of one error in a file cannot be told
# apart, and a page whose fragment had it at the tag has it as its own. The
# shooter page's `ActorSystem` lacked its `random` at the tag, unseen while
# the page's imports left the class unresolved; once the migration's imports
# resolve it, the error the page always had is said a second time.
errors_of() {
  grep '^ *error ' "$1" | sed -E 's/:[0-9]+:[0-9]+ •/ •/' | sort -u || true
}

# The errors of project $2's report $1 the migration left no TODO at, less
# those outside the 1.0 promise, which go to the file $3.
unanswered_of() {
  dart "$repo/packages/flutter3d_build/tool/corpus_errors.dart" "$1" "$2" \
    "$repo" "$3"
}

# Each dependency on an engine package that the migration left on the
# constraint it had: the pubspec before ($1) against the one after ($2), one
# error line each. A project on `pad_input` 0.5 ends on the engine's pin.
unmoved_of() {
  python3 -I - "$1" "$2" <<'PY'
import re, sys, pathlib
owned = re.compile(r'^(flutter3d.*|flame_flutter3d.*|flame_multiplayer.*|pad_input|pointer_lock)$')
def constraints(path):
    return {
        m.group(1): m.group(2)
        for m in re.finditer(r'^\s+([a-z0-9_]+):[ \t]*(\S[^\n]*)$',
                             pathlib.Path(path).read_text(), flags=re.M)
        if owned.match(m.group(1))
    }
before, after = constraints(sys.argv[1]), constraints(sys.argv[2])
for name, constraint in sorted(before.items()):
    if after.get(name) == constraint:
        print(f"  error • `{name}: {constraint}` was not moved • pubspec.yaml:1:1 • unmoved_dependency")
PY
}

overrides="$scratch/pubspec_overrides.yaml"
{
  echo "dependency_overrides:"
  for dir in "$repo"/packages/*/; do
    [ -f "$dir/pubspec.yaml" ] || continue
    name="$(grep -m1 '^name:' "$dir/pubspec.yaml" | awk '{print $2}')"
    echo "  $name: {path: ${dir%/}}"
  done
} > "$overrides"

# Every project, each followed by the packages nested in it.
projects=()
for project in "$corpus"/$only/; do
  [ -d "$project" ] || continue
  projects+=("${project%/}")
  while IFS= read -r pubspec; do
    projects+=("$(dirname "$pubspec")")
  done < <(find "${project%/}" -mindepth 2 -name pubspec.yaml \
    -not -path '*/.dart_tool/*' -not -path '*/build/*' | sort)
done

# A project's name: its path in the corpus, `gpu/` under the plugin runtime
# example's being `flutter3d_plugin_runtime_example_gpu`.
name_of() {
  local path="${1#"$corpus"/}"
  echo "${path//\//_}"
}

for project in "${projects[@]}"; do
  cp "$overrides" "$project/pubspec_overrides.yaml"
  python3 -I - "$project/pubspec.yaml" "$archive/packages" "$corpus" <<'PY'
import re, sys, pathlib
path = pathlib.Path(sys.argv[1])
corpus = pathlib.Path(sys.argv[3]).resolve()
# Each package's version at the tag: a project on pub.dev asks for the
# minor it was built against, `^0.5.0` for `pad_input` beside the engine's
# `^0.8.0`.
versions = {}
for pubspec in pathlib.Path(sys.argv[2]).glob('*/pubspec.yaml'):
    spec = pubspec.read_text()
    name = re.search(r'^name:\s*(\S+)', spec, flags=re.M)
    version = re.search(r'^version:\s*((\d+)\.(\d+)\.\d+(-[0-9A-Za-z.]+)?)',
                        spec, flags=re.M)
    if name and version:
        # A prerelease is asked for by its own number: `^1.0.0` would not
        # admit `1.0.0-rc.1`.
        versions[name.group(1)] = (
            f"^{version.group(1)}" if version.group(4)
            else f"^{version.group(2)}.{version.group(3)}.0")
text = path.read_text()
text = re.sub(r'^resolution: workspace\n', '', text, flags=re.M)
owned = re.compile(r'^(flutter3d.*|flame_flutter3d.*|flame_multiplayer.*|pad_input|pointer_lock)$')
def plain(m):
    if not owned.match(m.group(2)):
        return m.group(0)
    # A path into the corpus is a nested package's on its parent, which
    # stays where it is.
    target = (path.parent / m.group(3).strip('\'"')).resolve()
    if target.is_relative_to(corpus):
        return m.group(0)
    return f"{m.group(1)}{m.group(2)}: {versions.get(m.group(2), '^0.8.0')}\n"
text = re.sub(r'^(\s+)([a-z0-9_]+):\s*\n\s+path:[ \t]*([^\n]*?)[ \t]*\n', plain,
              text, flags=re.M)
path.write_text(text)
PY
done

total=0
outside_total=0
for project in "${projects[@]}"; do
  name="$(name_of "$project")"
  cp "$project/pubspec.yaml" "$reports/$name.pubspec.before.yaml"
  (cd "$repo/packages/flutter3d_build" &&
    dart run flutter3d_build:migrate --from "$from" --lints-from "$repo" "$project") \
    > "$reports/$name.migrate.txt" 2>&1 || true
  (cd "$project" && flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings) \
    > "$reports/$name.analyze.txt" 2>&1 || true
  # A nested package's errors are its own project's, counted on its line.
  for inner in "${projects[@]}"; do
    case "$inner" in
      "$project"/*)
        grep -F -v " • ${inner#"$project"/}/" "$reports/$name.analyze.txt" \
          > "$reports/$name.analyze.own.txt" || true
        mv "$reports/$name.analyze.own.txt" "$reports/$name.analyze.txt"
        ;;
    esac
  done
  changed="$(grep -m1 'files changed\|files would change' "$reports/$name.migrate.txt" || echo 'migrate failed')"
  { unanswered_of "$reports/$name.analyze.txt" "$project" "$reports/$name.outside.txt"
    unmoved_of "$reports/$name.pubspec.before.yaml" "$project/pubspec.yaml"
  } > "$reports/$name.unanswered.txt"
  outside="$(wc -l < "$reports/$name.outside.txt" | tr -d ' ')"
  if [ -f "$reports/$name.baseline.txt" ]; then
    # Only what the migration added: an error the page had at the tag is
    # the page's own, and stays in <name>.baseline.txt.
    comm -13 <(errors_of "$reports/$name.baseline.txt") \
      <(errors_of "$reports/$name.unanswered.txt") > "$reports/$name.new-errors.txt"
    errors="$(wc -l < "$reports/$name.new-errors.txt" | tr -d ' ')"
    before="$(errors_of "$reports/$name.baseline.txt" | wc -l | tr -d ' ')"
    echo "$name: $errors errors the migration added ($before at $tag); $changed"
  else
    errors="$(wc -l < "$reports/$name.unanswered.txt" | tr -d ' ')"
    unmoved="$(grep -c 'unmoved_dependency$' "$reports/$name.unanswered.txt" || true)"
    todo="$(( $(grep -c '^ *error ' "$reports/$name.analyze.txt" || true) - errors - outside + unmoved ))"
    echo "$name: $errors errors ($todo more under a TODO the migration wrote); $changed"
  fi
  if [ "$outside" -gt 0 ]; then
    echo "  $outside more outside the 1.0 promise, in $name.outside.txt"
  fi
  total=$((total + errors))
  outside_total=$((outside_total + outside))
done
echo "corpus: $total errors after migration ($outside_total more outside the 1.0 promise)"
[ "$total" -eq 0 ]
