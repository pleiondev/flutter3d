#!/usr/bin/env bash
# Everything a machine can check, in the order that fails fastest.
#
# One script rather than a list of steps in a workflow file, so that what CI
# runs and what you can run are the same thing. A workflow that drifts from
# what a developer can reproduce is a workflow whose failures nobody can fix.
#
#   tool/ci.sh
#
# What it does NOT do, stated so the gap is not mistaken for coverage:
#
#   * The Impeller half of the golden set. Those 130 scenes render through
#     flutter_gpu and need a real device, so they run from
#     packages/flutter3d/tool/golden.sh on a machine with a GPU: every night
#     in .github/workflows/nightly.yml, on the self-hosted `impeller` runner,
#     with the conformance harness, the plugin's GPU checks and pacing on the
#     Galaxy A55 beside them. The software
#     half runs here, and cross_backend_test.dart compares the two committed
#     reference sets with no device at all — which is the question that
#     actually matters.
#   * The performance budgets in ARCHITECTURE.md §14. There is no profiler for
#     a native frame yet and no stored baseline to compare against. The web has
#     one — packages/flutter3d_webgl/tool/profile_web.py, with its numbers in
#     its own header — and it is not run here: it builds a demo and drives a
#     browser, which is minutes, and nothing it measures fails a build yet.
#   * Frame pacing. tool/pacing.sh plays a recorded run through Impeller and
#     fails on any frame over 50 ms, which needs a GPU; .github/workflows/ci.yml
#     runs it in a macOS job of its own, and its report lives in doc/pacing/.
#     The nightly holds the A55 to p99 ≤ 33.3 ms on three demos.
#   * The wgpu sidecar on Direct3D 12. Its compute checks need Windows, so
#     .github/workflows/ci.yml's `wgpu-warp` job runs them on `windows-latest`
#     through WARP, the software Direct3D 12 adapter, with no GPU.
#   * The wgpu drawing device on Vulkan. Its contract suite and golden set
#     want Mesa 26's lavapipe, which a developer's machine rarely has, so
#     .github/workflows/ci.yml's `lavapipe` job runs tool/refchain_ci.sh's
#     `wgpu-lavapipe` and `goldens-wgpu` in a Debian container that has it.
#   * Builds of every application. .github/workflows/ci.yml's `build` job
#     builds what tool/build_apps.sh --matrix prints, one runner a cell.
#   * The Android and iOS builds. They are compiled, but not by this script:
#     .github/workflows/ci.yml has a job apiece, because one wants an Android
#     toolchain and the other only builds on macOS, and a script that asked a
#     Linux developer for both would be a script that fails for everybody. The
#     web build below is here rather than there for the opposite reason —
#     anything that runs `flutter` can do it.
#
# Five ways to run part of it:
#
#   tool/ci.sh --dry-run             every step's name, part and command,
#                                    run none
#   tool/ci.sh --only 'tool|root'    the steps whose name matches, the rest
#                                    named as skipped
#   tool/ci.sh --fast                analysis and the plain-Dart suites, with
#                                    the shader bundles analysis reads
#   tool/ci.sh --no-benchmarks       everything but the `benchmark` tag, for
#                                    a CI that runs it as a job of its own
#   tool/ci.sh --part packages       the steps of one part, or of several
#                                    (`--part browsers,apps`), with the
#                                    `setup` steps every part builds on
#
# **The parts are for a CI whose jobs have a ceiling.** Every step belongs to
# exactly one, set by `PART=` before it below, so a new package, application
# or service lands in its loop's part the day it is committed and the parts
# together are the whole script; `setup` is what the others read (the
# workspace resolved, the shader bundles and the effects' materials built)
# and runs with any of them. They are: `checks` (structure, generators,
# analysis, publishing, the services, the tools, the templates), `packages`
# (every package's suite), `browsers` (the suites in Chrome, the examples),
# `apps` (the applications and the web build), `corpus-apps` and
# `corpus-site` (the 0.8.5 corpus in two halves) and `benchmarks`.
# `.refchain/ci.yml` runs them as jobs of their own; test/ci_parts_test.dart
# holds that it runs each once.
#
# `--dry-run` is how a change to this file, or to the workflow that calls it,
# is proved to resolve without forty minutes of suites; `--only` is the step
# that went red, run again by its own name. `--fast` is what
# .github/workflows/fast_suites.yml runs on the Flutter SUPPORT names as the
# floor and, every week, on Flutter beta: the question there is whether the
# packages still compile and their simulation still steps on another SDK, and
# the applications, browsers and goldens would answer it slower and no better.
set -uo pipefail
cd "$(dirname "$0")/.."

DRY_RUN=false
ONLY=""
FAST=false
BENCHMARKS=true
PARTS=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=true; shift ;;
    --only) ONLY="$2"; shift 2 ;;
    --fast) FAST=true; shift ;;
    --no-benchmarks) BENCHMARKS=false; shift ;;
    --part) PARTS="$2"; shift 2 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

# The parts a step can be in; `setup` runs with every one of them.
KNOWN_PARTS="checks packages browsers apps corpus-apps corpus-site benchmarks"
for part in ${PARTS//,/ }; do
  [[ " $KNOWN_PARTS " == *" $part "* ]] ||
    { echo "unknown part: $part (the parts are: $KNOWN_PARTS)" >&2; exit 2; }
done
PART=checks

# What `--fast` runs: these steps by name, and every suite the package loop
# runs under `dart test`, which it marks through `fast_step`.
FAST_STEPS='^(pub get|shaders|example shaders|plugin example shaders|effects materials|analyze)$'
FAST_SUITE=false

FAILED=()
step() {
  local name="$1"; shift
  if [[ "$FAST" == true && "$FAST_SUITE" != true ]] && ! [[ "$name" =~ $FAST_STEPS ]]; then
    [[ "$DRY_RUN" == true ]] || echo "── $name (skipped: not --fast)"
    return
  fi
  if [[ -n "$ONLY" ]] && ! [[ "$name" =~ $ONLY ]]; then
    [[ "$DRY_RUN" == true ]] || echo "── $name (skipped: not --only)"
    return
  fi
  if [[ -n "$PARTS" && "$PART" != setup && ",$PARTS," != *",$PART,"* ]]; then
    [[ "$DRY_RUN" == true ]] || echo "── $name (skipped: in $PART, not --part $PARTS)"
    return
  fi
  echo ""
  echo "── $name"
  if [[ "$DRY_RUN" == true ]]; then
    echo "   [$PART] $*"
    return
  fi
  if ! "$@"; then
    FAILED+=("$name")
  fi
}

fast_step() {
  FAST_SUITE=true
  step "$@"
  FAST_SUITE=false
}

# A step in a workspace member that `tool/floor_workspace.sh` took out of
# the workspace, which the floor job does for the packages whose own
# Flutter floor is above the one it runs (as `flutter3d_impeller` and what
# depended on it were on 3.44, before rc.3), is skipped and says so: nothing in it resolves.
# The script moves such a member's pubspec aside, which is what this reads;
# everywhere else there is none and this skips nothing.
in_dir() {
  local dir="${1%/}"; shift
  if [[ -f "$dir/pubspec.yaml.floor" ]]; then
    echo "   (skipped: $dir is out of the workspace on this Flutter, see tool/floor_workspace.sh)"
    return 0
  fi
  ( cd "$dir" && "$@" )
}

# **First, because it is the only step that needs nothing.** Every rule in it
# reads source text: no `pub get`, no shader bundle, no device, under a second.
# Finding out that a package imports a genre after four minutes of building is
# finding out late what could have been known before anything started.
#
# It replaced twenty-three test files and two `grep` steps that used to be
# here. See tool/structure.dart for why they moved.
step "structure" dart run tool/structure.dart

# The list of what flutter3d does, `doc/capabilities.json`, holds each row to
# its file, its symbol and its test; a row whose evidence has gone fails.
step "capabilities" dart run tool/capabilities_check.dart

# **`ARCHITECTURE.md` §13 has claimed `dart format` as this repository's style
# since before there was a check for it, and 637 of 874 files did not match.**
# Not through neglect: Dart 3.7 changed the formatter, and a repository nobody
# reformats simply stays in the old shape while every document says otherwise.
#
# --output=none, so this reports and changes nothing; the fix is `dart format .`
# and it is one commit. Second in the order for the same reason the structure
# scan is first: it needs no packages resolved and finishes in under two
# seconds.
# Tracked files only: a test run leaves copies of sources under an ignored
# `build/`, and those are nobody's style.
step "format" bash -c 'git ls-files -z -- "packages/*.dart" "apps/*.dart" "tool/*.dart" | xargs -0 dart format --output=none --set-exit-if-changed'

PART=setup
step "pub get" flutter pub get
PART=checks

# **The one structure rule that needs the workspace resolved.** The API
# snapshots are parsed by the analyzer, which `tool/api` depends on, so on a
# fresh runner the scan above had nothing to run it with and said nothing.
# Asked again here by name, the shader-freshness way, where it cannot skip.
# The words match two rules: the API's, and the MCP tools' and VM
# extensions' — `api/<package>.mcp` and `.vm`, written by the same tool.
step "api snapshots" dart run tool/structure.dart --only 'snapshot its package commits'

# **Every Dart block of the docs, analyzed against today's API.** `migrate`
# and `dart fix` reach a user's code and never the pages that taught it, so
# a rename left its old spelling on the site with nothing to say so. Here
# rather than in the structure scan because it needs the workspace resolved
# and takes about a minute and a half; a block that is not meant to compile
# says so with ` ```dart fragment `.
step "doc blocks" in_dir tool/api dart run api_snapshot:doc_blocks

# The shader bundle is gitignored and its format is tied to the SDK version, so
# a fresh checkout has none. A test asserts it was built — deliberately a
# failure rather than a skip, because "CI built only one bundle" is one of the
# traps that test exists to catch.
#
# `ap-06`: `hook/build.dart` now builds this same bundle automatically for a
# real `flutter build`/`flutter run` — but `flutter analyze`, two lines
# below, does not run build hooks at all, and reports the declared asset as
# missing before any real build ever gets the chance to trigger one. This
# calls the same real logic the hook does (`lib/src/shader_bundle_build.dart`),
# directly, fast, with no full build — the manual `tool/build_shaders.sh`
# this replaced stays for the wider engine-development surface it alone
# offers (cross-package includes, a discoverable manifest, the binding
# table); this package's own single, fixed bundle needs none of that.
PART=setup
step "shaders" in_dir packages/flutter3d_impeller dart run bin/build_shader_bundle.dart

# The example's own loadable bundle — the engine's build script pointed at the
# example's manifest, then the WebGL package's packer. Gitignored like the
# engine's bundle and declared as an asset, so the example does not build
# without it; the `loaded-shader` golden is what loads it.
step "example shaders" in_dir packages/flutter3d/example ./tool/build_shaders.sh

# The sample plugin's bundle for its GPU harness, gitignored and declared as
# an asset the same way: without it `analyze` warns that the asset is missing.
step "plugin example shaders" in_dir packages/flutter3d_plugin_runtime/example/gpu dart run tool/build_bundle.dart

# The water's material, which `flutter3d_effects`' own hook compiles on every
# application build — and which `dart test` there, which runs no hook, reads.
step "effects materials" in_dir packages/flutter3d_effects dart run tool/build_materials.dart
PART=checks

# **And the one structure rule that could not fire where the scan runs.** The
# bundle is gitignored, so a fresh checkout has none and the freshness rule
# returned "nothing to compare" on the only machine that runs every rule — for
# as long as it has existed. Asked again here, where the bundle exists. Twelve
# milliseconds, and the alternative is a rule counted among the twenty that is
# structurally incapable of failing.
step "shader freshness" dart run tool/structure.dart --only 'shader bundle'

# The generators reproduce what is committed, or the committed thing is not
# the thing the generator makes any more. Same rule as the levels and the
# tracks — this one covers the four applications' icons.
#
# A script rather than `make_icons.py && git diff`, because that shape was wrong
# twice: its pathspecs named directories with a `*` in them, which in git
# matches the directory and nothing inside it, so it compared three files out of
# forty-three; and it compared bytes, which Pillow's per-platform LANCZOS does
# not reproduce across operating systems. See tool/check_icons.py.
step "icons" python3 tool/check_icons.py

# The models a template gives a new game. Regenerated and compared for the
# same reason the icons are — and for one more: `math.sin` is libm, so a
# generator that did not quantise its coordinates produces different bytes on a
# different machine, and this is the step that would say so.
#
# The templates' own documents — the vocabulary, the first level, the manifest
# listing these models — are written by the level step below, after this one,
# because the manifest reads which models are here.
step "models" bash -c 'python3 tool/make_models.py >/dev/null && git diff --exit-code -- "apps/flutter3d_editor/assets/templates" "apps/flutter3d_demo_dungeon/assets_src/models"'

# **The levels and the tracks, which `ARCHITECTURE.md` claimed were covered and
# were not.** §13 says anything a tool produces is regenerated here and diffed;
# the icons, the models and the WebGL table were, and the Python generators that
# write every level document in the repository were not — with their outputs
# tracked. `apps/flutter3d_demo_racing/test/frame_test.dart` even carries a
# hand-written note telling a reader to run `make_track.py` after changing a sky
# preset, which is a manual stand-in for exactly this step.
#
# **And then the list this step kept by hand went stale, which is why it does
# not keep one any more.** It named its generators one by one and said "all six
# are byte-reproducible"; by then there were twelve, and two of them —
# `make_cistern.py` and `make_sanctum.py` — had never been run here at all,
# though both write a tracked, shipped document. They were reproducible. Nothing
# had ever asked. `tool/regenerate_levels.dart` reads `generatedBy` out of the
# documents themselves, so a new level is covered the day it is committed and
# there is no list left to forget. The generators are Dart, in
# `flutter3d_editor_core/tool/levels/`, and write the templates too.
# `apps` and not `apps/*/assets`: a wildcard pathspec in the middle of a path
# matches nothing here, so the diff passed whatever the generators wrote — a
# check that cannot fail, which is worse than the stale list it replaced. Caught
# by breaking a generator and watching the step stay green. The whole tree is
# clean by the time this step runs, so the wider pathspec costs nothing.
step "levels" bash -c '
  set -e
  (cd packages/flutter3d_editor_core && dart run tool/regenerate_levels.dart)
  git diff --exit-code -- apps
'

# **The WebGL table is generated and nothing checked that it was current.** Its
# own header says so — "there is no check that this file is current" — and when
# somebody finally regenerated it, it turned out to be holding a sky shader from
# before the sky was rewritten: the browser was drawing a different sky from
# Impeller and no test could see it. Same shape as the icons and the models.
step "webgl shaders" bash -c 'cd packages/flutter3d_webgl && dart run tool/generate_shaders.dart >/dev/null && git diff --exit-code -- lib/engine_shaders.dart'

# **The same step for the WebGPU table, written the day the table was.** It is
# the one the trap above was set for: WGSL comes out of two external programs —
# `glslangValidator` and `naga`, neither of them a pub dependency — so this
# table can go stale not only because a shader changed but because a machine has
# a different compiler on it. A regeneration that is byte-identical is what says
# both are still true.
#
# It needs those two on `PATH` and fails rather than skips without them, for the
# reason the shader bundle step does: a check that quietly does nothing is worse
# than no check, because it reports green.
step "webgpu shaders" bash -c 'cd packages/flutter3d_webgpu && dart run tool/generate_shaders.dart >/dev/null && git diff --exit-code -- ../flutter3d_shaders/lib/engine_wgsl.dart'
# `H6`: the compute stages, from their own manifest, through the same glslang
# and naga. The same shape of check: regenerate, and fail on any difference.
step "webgpu compute shaders" bash -c 'cd packages/flutter3d_webgpu && dart run tool/generate_compute_shaders.dart >/dev/null && git diff --exit-code -- lib/src/engine_compute_shaders.dart'

# **The HLSL lint: every engine stage through the road a Direct3D 12 backend
# would take.** The same glslang and naga as the two steps above, naga writing
# HLSL this time, then DXC compiling it at shader model 6.0. Nothing reads HLSL
# yet; this holds that the stages are already text the strictest HLSL compiler
# accepts. Without DXC the naga half still runs and says DXC was skipped; under
# CI (`CI` is set) a missing DXC is a failure, because ci.yml installs it.
step "hlsl lint" in_dir packages/flutter3d_shaders dart run tool/hlsl_lint.dart ${CI:+--require-dxc}

# **Impeller on Linux, through OpenGL ES (D56).** Linux drew nothing through
# Impeller for as long as the engine's stages read `gl_VertexID`, which GLSL
# ES 1.00 does not have; they read the index from an attribute on that target
# now, and this is the run that says the driver agrees. The conformance harness
# under Xvfb, which is Mesa's llvmpipe: no GPU, and the strictest GLES the
# repository meets. Linux only, and on Linux it fails rather than skips
# without `xvfb-run` and the GTK headers, for the reason the shader steps
# above give.
if [[ "$(uname -s)" == Linux ]]; then
  step "impeller on linux" bash -c '
    command -v xvfb-run >/dev/null || { echo "needs xvfb-run (apt install xvfb)"; exit 1; }
    pkg-config --exists gtk+-3.0 || { echo "needs the GTK 3 headers (apt install libgtk-3-dev)"; exit 1; }
    (cd packages/flutter3d_impeller && dart run bin/build_shader_bundle.dart >/dev/null) &&
    (cd packages/flutter3d/example && ./tool/build_shaders.sh >/dev/null) &&
    xvfb-run -a packages/flutter3d_impeller/tool/conformance.sh --linux
  '
fi

# `G1`: the engine's data tables are generated and seeded, so running the
# generator again must write the same bytes the test pins by hash.
step "engine tables" bash -c 'cd packages/flutter3d_core && dart run tool/make_tables.dart >/dev/null && git diff --exit-code -- lib/src/engine/render/tables'

# **`qa-09`: the real Khronos validator, against a fresh `GltfWriter` export.**
# `fmt-11`'s own checker
# (`packages/flutter3d_core/lib/src/formats/gltf/gltf_validate.dart`) only ever
# checks that a declared `min`/`max` is the data's own, by design — see its
# doc comment for why the package that writes glTF has no business reaching
# for Node. This step is the other half: the actual validator, which knows
# the rest of the 2.0 spec, run from `tool/` the way `glslangValidator` and
# `naga` already are above — see tool/validate_gltf.dart's own doc comment for
# what it exports and validates, and what it deliberately does not. Needs
# `gltf_validator` on `PATH` and fails rather than skips without it, for the
# same reason those two do.
step "gltf validate" dart run tool/validate_gltf.dart

step "analyze" flutter analyze

# What `pub publish` would say about each package, without publishing anything.
# Twenty-six seconds, and it is the only thing that notices a package losing its
# licence, its changelog, or its version constraint on a sibling — none of which
# an analyser or a test can see, and all of which are found at the worst
# possible moment otherwise.
step "publish check" bash tool/publish_check.sh

# The modeller's pictures, as the tutorial and the documentation site show them,
# against the ones its own golden tests hold. `--check` was written for this
# line and nothing ever called it: the first time it was run by hand it found
# `animation-weights.png` published in two places and drawn differently by the
# editor, with every test green. A picture of a panel that has since moved is
# a tutorial step a reader cannot follow.
step "modeller screenshots" dart run tool/publish_modeler_screenshots.dart --check

# **WCAG 2.2 at level AA, wherever it is promised.** The widgets around a
# game, the lesson viewer and the pendulum lab each carry
# `test/accessibility_test.dart`, which mounts their screens at a large text
# size and asks Flutter's guidelines for labelled targets, target size and
# text contrast. Found by that path, one name everywhere. Each suite runs
# again in the loops below; this step is here so a broken promise is named
# as one, "accessibility flutter3d_game_ui", rather than as one red line
# among a package's two hundred tests. The structure rule `a package that
# promises WCAG AA keeps it` holds the list and checks this step is here.
for dir in packages/*/ apps/*/; do
  [ -f "$dir/test/accessibility_test.dart" ] || continue
  step "accessibility $(basename "$dir")" in_dir "$dir" flutter test test/accessibility_test.dart
done

# **Which packages are plain Dart is not this script's knowledge.** It named
# four of them here and `tool/structure/repository.dart` named the same four,
# and the two lists were free to disagree: a fifth plain package added there
# would have been run under `flutter test` by this loop — passing whether or not
# it was plain, which is the one thing those packages exist to make impossible.
# `--flat-dart` prints the list the rules are held to, so there is one list.
FLAT_DART="$(dart run tool/structure.dart --flat-dart)"
# Empty would send every plain package to `flutter test` below, and leave
# `--fast` with almost nothing to run while saying nothing about it.
[[ -n "$FLAT_DART" ]] || FAILED+=("the plain-Dart list")

# It walks `packages/`; the programs under `tool/` have a loop of their own
# below, after the services.
# The addons were packages one directory down, in `packages/addons/`, until
# 1.0.0-rc.1 merged them into `flutter3d_game_kit`, `flutter3d_game_ui`,
# `flutter3d_camera` and `flutter3d_post`, which this loop walks like the
# rest; a suite in `test/<library>/` is found by the `find` below.
PART=packages
for package in packages/*/; do
  name="$(basename "$package")"
  # Matched on the files rather than on the directory, for the reason the
  # example loop below already gives: an empty `test/` makes `flutter test`
  # exit non-zero rather than skip. Two packages lost their only test when the
  # structure rules moved out of them and turned this loop red for having
  # nothing to run.
  # `find` rather than `compgen -G`, which only ever looked at the top level:
  # a package whose suite lives in `test/render/` and has nothing beside it
  # would have been reported green having run nothing at all. No package
  # nests today, which is exactly why it was worth fixing before one does.
  [ -n "$(find "$package/test" -name '*_test.dart' -print -quit 2>/dev/null)" ] || continue
  # Plain Dart, and it is the point of those packages that they need no Flutter.
  # Running them under `flutter test` would pass either way and would therefore
  # prove nothing: `the simulation names no Flutter` reads their source, and
  # this line is the other half — the suite executed the way their callers will
  # execute them.
  # `flutter3d_physics` is here as well as in the list: it compiles without
  # Flutter and nothing has yet needed it to, so it is not in `flatDartPackages`
  # — see that table for why a rule kept for nobody is a rule that gets deleted
  # — but its suite runs the way its callers do all the same.
  # `flutter3d_audio_core` likewise: it names no Flutter since 1.0.0-rc.1
  # and has no caller without the SDK, but `flutter test` would not run a
  # package that does not depend on it.
  if [ "$name" = "flutter3d_physics" ] ||
     [ "$name" = "flutter3d_audio_core" ] ||
     printf '%s\n' "$FLAT_DART" | grep -qx "$name"; then
    fast_step "test $name" in_dir "$package" dart test
  else
    step "test $name" in_dir "$package" flutter test
  fi
done

# The chemistry bench, which `packages/education/` held until 1.0.0-rc.1, is
# `flutter3d_education`'s example now, and its suite runs in the loop over
# `packages/*/example/` further down.

# **The models service, which the loop above cannot see.** `cloud/server` is a
# service rather than a package, so it sits outside `packages/` and outside the
# pub workspace, resolves on its own, and would otherwise have no step at all.
# The migrations check fails when a `.sql` was edited and the Dart file the
# binary carries was not regenerated. The journey test against Postgres is
# `-t db` and is not run here: this script starts no database, and a step that
# skips when one is missing would be green whether or not the journey works.
PART=checks
step "pub get cloud/server" in_dir cloud/server dart pub get
step "analyze cloud/server" in_dir cloud/server dart analyze --fatal-infos
step "migrations cloud/server" in_dir cloud/server dart run tool/embed_migrations.dart --check
step "test cloud/server" in_dir cloud/server dart test -x db

# **The share server, built here rather than inside the test that starts it.**
# The platformer's `share_ghost_test.dart` races a ghost through it, and its
# packages' native build hooks take minutes on a runner that has never run
# them — minutes that used to sit inside one test's setUpAll. Built before the
# applications' loop below, so that test only starts it.
# In the applications' part, which is where the test that starts it runs.
PART=apps
step "build share server" bash tool/build_share_server.sh
PART=checks

# **The lessons service, same reason as the models one above.** `edu-02`'s own
# public page and iframe embed for a lesson document — `flutter3d_lessons`,
# serving `lessons.pleion.dev` — sat here with nobody running its `pub get`,
# `analyze` or `test` at all: not a package under `packages/`, not part of the
# pub workspace, and until this line, not part of this script either.
step "pub get cloud/lessons/server" in_dir cloud/lessons/server dart pub get
step "analyze cloud/lessons/server" in_dir cloud/lessons/server dart analyze --fatal-infos
step "test cloud/lessons/server" in_dir cloud/lessons/server dart test

# **The LTI service, the third of the same kind.** `lti-03`'s own launch
# endpoint over `flutter3d_education_lti`, outside the workspace like the two above,
# and named here for the same reason: a service nothing runs is a service
# nobody finds out about until it is deployed.
step "pub get cloud/lti/server" in_dir cloud/lti/server dart pub get
step "analyze cloud/lti/server" in_dir cloud/lti/server dart analyze --fatal-infos
step "test cloud/lti/server" in_dir cloud/lti/server dart test

# **The release dashboard judges the same scripts this one runs**, so a change
# to how it reads a result is a change to what "green" means on its page.
step "analyze tool/release_dashboard" in_dir tool/release_dashboard dart analyze --fatal-infos

# **Every program under `tool/` with a suite, found the way the packages
# are.** Until 1.0.0-rc.1 this script named two of them and a comment named
# the five it did not run — `convert_asset`, `skills`, `init`, `tutorial`,
# `godot_check` — as a hole. The first run of the loop found two of the five
# red: a skill that taught a class renamed at 1.0, and `init`'s pubspec
# still expecting 0.7.1. A loop rather than a list, so the next program is
# run the day it is committed. `dart test` unless the pubspec names the
# Flutter SDK (`webgpu_spike`, whose fixtures reach for `flutter_test`).
for suite in tool/*/; do
  [ -f "$suite/pubspec.yaml" ] || continue
  [ -n "$(find "$suite/test" -name '*_test.dart' -print -quit 2>/dev/null)" ] || continue
  if grep -q 'sdk: flutter' "$suite/pubspec.yaml"; then
    step "test tool/$(basename "$suite")" in_dir "$suite" flutter test
  else
    step "test tool/$(basename "$suite")" in_dir "$suite" dart test
  fi
done

# **The root's own suite**: the structure rules under `dart test`, which a
# check that only knows to call `dart test` at the root asks the same
# questions the first step of this script does, and the tests of the release
# scripts beside this one (`pacing.sh --fail-on`, the build matrix, the
# nightly badge, the release checklist). The rules run twice in one job for
# that, a few minutes, and the alternative is a root suite nothing runs.
step "test root" dart test

# **Five test files that nothing had ever run.** `flutter3d_webgl` marks them
# `@TestOn('browser')` — the conformance suite, the parity comparison against
# Impeller, a whole engine frame — so the loop above skips every one of them and
# reports the package green off its one platform-agnostic file. The first run of
# this step failed: the conformance table still paired the sky's cube fragment
# with a vertex stage it stopped sharing, which a browser refuses to link and
# which nothing else in the repository can see.
#
# Chrome, because that is what `flutter test --platform chrome` drives. A
# machine without it fails this step rather than skipping it, for the reason the
# shader bundle does.
PART=browsers
step "test flutter3d_webgl (browser)" in_dir packages/flutter3d_webgl flutter test --platform chrome

# **The same step, written before there is anything for it to catch.**
# `flutter3d_webgpu` today holds one platform-agnostic file, which the loop
# above already runs; the device and the encoder that follow it cannot be
# anything but `@TestOn('browser')`, because `dart:js_interop` is not a library
# the VM has. Five files in the package above went unrun for as long as they
# existed because this line was written after them, and the branch that adds
# the first browser file here would have to notice on its own that a green loop
# had stopped meaning anything. So the line is here first. Until then it costs
# a compile of the translation table for the web target, which is not nothing:
# that table is the one file in the package both platforms have to agree about.
step "test flutter3d_webgpu (browser)" in_dir packages/flutter3d_webgpu flutter test --platform chrome

# **The same trap, one package over.** `flutter3d_pointer_lock` grew a web backend — the
# browser has had `requestPointerLock` all along and this package was answering
# "unsupported" for it — and its tests are `@TestOn('browser')` for the reason
# the WebGL ones are: `dart:js_interop` is not a library the VM has. The loop
# above skips them and reports the package green off its platform-agnostic
# files.
step "test flutter3d_pointer_lock (browser)" in_dir packages/flutter3d_pointer_lock flutter test --platform chrome

# **The package whose whole job is a choice, asked to make it on the platform
# where there is now more than one answer.** The backend choice, now part of
# `flutter3d_app`, had a VM test that says outright it can only reach the
# native half; the browser half was left to the games' web builds, which
# compile it and never call it. That was tolerable while a browser meant
# WebGL2 and nothing else. It stopped being tolerable when the file grew a
# WebGPU probe: which backend an ordinary web build opens is a decision now,
# and a decision nothing runs is a default that moves the first time somebody
# edits four lines.
#
# The files are named because the package holds storage and level loading as
# well now, and `storage_places_test.dart` reaches `dart:io`: `@TestOn('vm')`
# filters what runs, not what is compiled, so one such file fails the whole
# browser run before anything is filtered.
step "test flutter3d_app (browser)" in_dir packages/flutter3d_app flutter test --platform chrome test/backend_choice_test.dart test/backend_choice_web_test.dart

# The level editor's web build (P11): the page's disk — session storage, the
# download — and that a browser build picks it. Named, for the same reason as
# above: the editor's other tests reach `dart:io`.
step "test flutter3d_editor (browser)" in_dir apps/flutter3d_editor flutter test --platform chrome test/disk_web_test.dart

# **The WebGPU spike in the browser.** Its VM run is in the loop over `tool/`
# above, which holds the translation tables and the README's count; this
# compiles the `dart:js_interop` half and draws the triangle where the machine
# has a GPU. Under two seconds, and it reports rather than fails where there
# is no WebGPU.
step "test webgpu_spike (browser)" in_dir tool/webgpu_spike flutter test --platform chrome

# **The simulation is platform-agnostic Dart, and that is exactly why it needed
# a second platform.** Both packages ran only on the VM, where an `int` is 64
# bits — and the web, where it is a double with 32-bit bitwise operations, is a
# supported target. Three places packed two numbers into one integer with a
# shift past bit 31: the collision world's pair key, the broadphase's cell key
# and the entity handle. On the VM all three were right. In a browser the first
# dropped a collision pair whenever two colliders stood in one trigger, the
# second collapsed every cell of a Z row into one bucket, and the third aliased
# an entity handle after 256 recycles of its index. None of it was reachable
# from a test nobody ran on the platform it broke on.
#
# Chrome rather than the VM only — the VM run above stays, because these are the
# packages whose failures need thousands of steps in a loop and the browser is
# the slower place to do that.
#
# **Three minutes where the VM has one, because the browser has one thread.**
# Every suite of a run is an iframe of one page, and package:test gives a
# suite's loading the suite's timeout. A suite that starts loading while
# another is inside a long synchronous test waits for it: on the forge's
# Linux runner, which runs compiled JavaScript about four times slower than
# a Mac, the accurate cloth draped over a ball held the page for 63 s and
# `dynamics_test.dart` failed to load at 60 s with nothing wrong in it.
# `--timeout 3x` scales the minute of dart_test.yaml for these two runs only.
step "test flutter3d_physics (browser)" in_dir packages/flutter3d_physics dart test -p chrome --timeout 3x
step "test flutter3d_sim (browser)" in_dir packages/flutter3d_sim dart test -p chrome --timeout 3x
# **And once at -O4, which is what `flutter build web` compiles with.** The
# runner's default is -O1, and dart2js at -O3 and above folded away the null
# check on a genre's run: every genre installed before its level — every
# game — was switched off in the shipped build while the line above passed.
# The file holds the shape that was miscompiled; see its header.
step "test flutter3d_sim (browser, -O4)" in_dir packages/flutter3d_sim \
  dart test -p chrome --dart2js-args=-O4 test/genre_before_run_test.dart
# The browser's model decoder in a Web Worker: compiled the way an
# application compiles it and held to the in-place decode of the same bytes.
# Its files are `@TestOn('browser')` under `test/web/`, so the core's VM run
# above skips them; the directory is named because the rest of the suite
# reaches `dart:io`.
step "test flutter3d_core (browser)" in_dir packages/flutter3d_core dart test -p chrome test/web/
# The browser's own WebAssembly under a plugin's Wasm module, step and render
# alike, held to what the interpreter answers. `@TestOn('browser')`, so the
# VM run above skips it, and named because the rest of the suite reaches
# `dart:io`.
step "test flutter3d_plugin_runtime (browser)" in_dir packages/flutter3d_plugin_runtime \
  dart test -p chrome test/wasm_browser_test.dart
# The native physics core as WebAssembly, under both web compilers: the
# shared scene to the native library's hash, on one thread and on four Web
# Workers, and flutter3d_physics' bodies on it through NativeDynamics. The second needs SharedArrayBuffer, which tool/chrome_sab.sh asks
# Chrome for; the test runner's pages are not cross-origin isolated. And two
# loads of the core that overlap, which must end in one module.
for compiler in dart2js dart2wasm; do
  step "test flutter3d_physics_native (browser, $compiler)" in_dir packages/flutter3d_physics_native \
    dart test -p chrome -c "$compiler" test/web_core_test.dart test/web_dynamics_test.dart \
      test/web_core_load_once_test.dart
  step "test flutter3d_physics_native (browser threads, $compiler)" in_dir packages/flutter3d_physics_native \
    env CHROME_EXECUTABLE="$PWD/packages/flutter3d_physics_native/tool/chrome_sab.sh" \
    dart test -p chrome -c "$compiler" test/web_threads_test.dart
  # Rapier as WebAssembly: loaded once, the shared scene to the native
  # library's digest, a rewind to the bits and every backend check.
  step "test flutter3d_physics_rapier (browser, $compiler)" in_dir packages/flutter3d_physics_rapier \
    dart test -p chrome -c "$compiler" test/web_test.dart
done
# The game layer's input files, named for the reason the application layer's
# are above: the saves, the settings document and the timeline's service
# extensions beside them reach `dart:io`.
step "test flutter3d_game (browser)" in_dir packages/flutter3d_game flutter test --platform chrome test/accommodations_test.dart test/bindings_test.dart test/desktop_input_test.dart test/game_config_test.dart test/pad_actions_test.dart test/playing_test.dart
# The touch controls moved to the game's widgets with their tests.
step "test flutter3d_game_ui (browser)" in_dir packages/flutter3d_game_ui flutter test --platform chrome test/touch/touch_controls_test.dart test/touch/touch_verbs_test.dart
# The strategy map's ground is painted off the main isolate where there is
# one; it went to `Isolate.run`, which a browser has not, and the site's map
# never loaded.
step "test flutter3d_demo_strategy (browser)" in_dir apps/flutter3d_demo_strategy flutter test --platform chrome test/ground_paint_test.dart
# The valley's and the reef's ground come from a lattice hash whose multiply
# a browser rounded, so their heightfields stood elsewhere there than in the
# runs the VM recorded; the same hash places the strategy map's trees.
step "test flutter3d_demo_hollow (browser)" in_dir apps/flutter3d_demo_hollow flutter test --platform chrome test/terrain_lattice_test.dart
step "test flutter3d_demo_reef (browser)" in_dir apps/flutter3d_demo_reef flutter test --platform chrome test/terrain_lattice_test.dart

# An example with tests, which until `packages/pad_input/example` there was none of.
# Its tests are the only ones that mount the tool the gamepad's manual acceptance
# is walked with, and a test CI never runs is a test that rots.
for example in packages/*/example/; do
  # Matched on the files rather than on the directory: an empty `test/` makes
  # `flutter test` exit non-zero rather than skip, and there is one of those in
  # the tree already.
  [ -n "$(find "$example/test" -name '*_test.dart' -print -quit 2>/dev/null)" ] || continue
  step "test $(basename "$(dirname "$example")") example" in_dir "$example" flutter test
done

# The examples written as from outside the repository: the outside sample
# plugin, which holds the default simulation to a racing tape recorded
# before fields and subsystems, and earns the plugin suite's badge; the
# reference backend, `flutter3d_backend_null`, which passes the conformance
# suite on published libraries alone and is what `flutter3d create plugin
# --kind backend` copies; and the cookbook, whose test builds each of its
# thirty recipes and draws a frame of it on the software rasteriser. The
# structure rule "the repository lists agree with the workspace" holds every
# one of them to the workspace and to this loop, and the `analyze` step
# above reads them as it reads every member.
for example in examples/*/; do
  [ -n "$(find "$example/test" -name '*_test.dart' -print -quit 2>/dev/null)" ] || continue
  step "test $(basename "$example")" in_dir "$example" flutter test
done

# Every kind `flutter3d create plugin` writes, generated against this tree,
# analysed, and its own unit and conformance tests run: a template is a
# string nobody compiles until somebody creates a plugin from it.
PART=checks
step "plugin templates compile" bash -c \
  'packages/flutter3d_build/tool/compile_plugin_kinds.sh "$(mktemp -d)"'

# **The `golden` tag runs in its own CI job, not here.**
#
# What the tag covers is in apps/flutter3d_modeler/dart_test.yaml: not only a
# picture held against a committed PNG but every test that draws a scene at
# all, because under `flutter test` there is no Impeller and each pixel is
# paid for in Dart. Two applications carry it, the modeller and the showcase.
#
# It was off everywhere from 2026-09-22: 43 of the modeller's tutorial
# screenshots failed on a Linux runner and passed on a developer's machine,
# because `cpu_shaders_color.dart` ran every pixel's sRGB conversion through
# `math.pow` and libm does not agree between platforms. That conversion now
# uses `portable_root.dart` (`gfx-90n`), and the comparison is still exact.
#
# What keeps it out of this script is time, not correctness: the suite is 51
# minutes of what was an 89-minute run, and the `check` job kept overrunning
# its hour. `render-apps` in .github/workflows/ci.yml runs it beside `check`.
# Locally, `flutter test --tags golden` in either application.
GOLDEN_EXCLUDE=(--exclude-tags golden)

PART=apps
for app in apps/*/; do
  [ -n "$(find "$app/test" -name '*_test.dart' -print -quit 2>/dev/null)" ] || continue
  step "test $(basename "$app")" in_dir "$app" flutter test "${GOLDEN_EXCLUDE[@]}"
done

# **A build nobody runs is a platform nobody supports.** Everything above tests
# the web backend and nothing above compiles a game for the web, so the one
# thing that breaks a browser build outright — a dependency that reaches for
# `dart:io`, an asset path that only exists on a developer's machine — was
# invisible here until somebody deployed.
#
# --wasm, because that is the compiler with something to say: it rejects
# `dart:html` and the legacy interop libraries outright, so this step is also
# what keeps the whole dependency tree on `package:web`. It builds the
# JavaScript output alongside, and `flutter_bootstrap.js` picks between them, so
# nothing is lost by asking for it.
#
# One of the three games and not all three: they differ in their level and their
# genre package, not in how they reach the browser, and three builds is three
# times the minutes for the same answer.
step "build web (wasm)" in_dir apps/flutter3d_demo_dungeon \
  flutter build web --wasm --release

# **And opened in a browser, held to what it throws.** The dart2wasm build
# of the WebGL backend once threw on its first frame while every test, run
# under dart2js, passed. The check drives headless Chrome over its DevTools
# pipe and fails on an uncaught exception or a console error; its selftest
# holds it to catching the original throw.
step "web check (selftest)" python3 tool/web_demo_check.py --selftest
step "web first frame (dungeon, wasm, WebGL2)" python3 tool/web_demo_check.py --build apps/flutter3d_demo_dungeon/build/web --seconds 40

# **And what that page weighs, held to P5's 5 MB.** `flutter3d_app`'s example
# built twice, as it ships and WebGL2-only, and each page — `main.dart.js`,
# the shader bundle its device reads and the physics core's wasm, gzipped —
# fails the step over 5,000,000 bytes. The WebGPU page was 5.23 MB before
# the view stopped naming the compiled WGSL table and the hook stopped
# handing a browser every backend's shaders in one file; both were one line
# away from coming back, and nothing else here weighs a page. Two release
# builds, five to ten minutes; the table it prints is the quickstart's
# figure.
step "web size" bash tool/web_size.sh

# **The 0.8.5 corpus, migrated and analysed.** Every app, every package's
# example and the Dart of the site's guide pages at the tag `v0.8.5`, each
# moved by `flutter3d migrate` onto this tree and analysed: an error the
# migration neither fixed nor marked with its TODO is a break the migration
# table does not carry, and fails the step. Tens of minutes, most of them
# `dart fix` resolving each project; it needs the tag in the checkout (a
# fetch with tags), and reports land in the scratch directory it names.
#
# **In two halves, by name, which together are the whole.** On the forge's
# Linux runner the eight projects it finished took 43 minutes and the step
# was still going when the job reached its six hours, so each half is a part
# of its own: the applications and the packages' examples, whose names start
# with anything but `s`, and the guide pages, `site_*`. The corpus is the
# tag's, so its names do not move.
PART=corpus-apps
step "migrate the 0.8.5 corpus (applications)" env 'CORPUS_ONLY=[!s]*' bash -c \
  'packages/flutter3d_build/tool/migrate_corpus.sh "$(mktemp -d)"'
PART=corpus-site
step "migrate the 0.8.5 corpus (site)" env 'CORPUS_ONLY=site_*' bash -c \
  'packages/flutter3d_build/tool/migrate_corpus.sh "$(mktemp -d)"'

# **The benchmarks, compiled rather than run.**
#
# `qa-13` of `doc/model-editor-plan.md` asks for the modeller's numbers to be an
# artefact of a build rather than something somebody remembers to take. Running
# them here would be the wrong half of that: a shared runner's timings are
# noise, and a threshold over noise is a step that goes red for reasons nobody
# can act on. What *is* worth checking on every commit is that they still
# compile ahead of time — which is the property the whole plain-Dart split
# exists for, and the one that breaks silently the day somebody adds an import.
#
# The figures themselves are taken on a named machine and written into
# `doc/model-editor.md` §6 with the date, the way `ARCHITECTURE.md` §14 asks.
PART=checks
step "benchmarks compile" bash -c '
  set -e
  out="$(mktemp -d)"
  trap "rm -rf \"$out\"" EXIT
  (cd packages/flutter3d_mesh && dart compile exe tool/bench.dart -o "$out/mesh" >/dev/null)
  (cd packages/flutter3d_mesh && dart compile exe tool/bench_persistence.dart -o "$out/persistence" >/dev/null)
  (cd packages/flutter3d_mesh && dart compile exe tool/bench_isolate.dart -o "$out/isolate" >/dev/null)
  (cd packages/flutter3d_core && dart compile exe tool/bench_bvh.dart -o "$out/bvh" >/dev/null)
  (cd packages/flutter3d && dart compile exe tool/bench/bench.dart -o "$out/engine" >/dev/null)
'

# **The benchmarks that are tests, run where they are asked for by name.**
# Every suite above holds a test to a minute, and a benchmark is minutes by
# nature, so each package's dart_test.yaml skips the `benchmark` tag and the
# loops above report those tests as skipped. A test that holds a wall-clock
# threshold carries the tag too: run in a loop beside other suites, on a
# loaded or an emulated runner, it reports the machine rather than the code. This runs them, so what they
# assert — a redraw costs more than a skip, a repeated stroke costs what the
# first did — is still checked on every commit. The 4K frame's own threshold
# is for one named machine and skips itself where CI is set.
#
# The frame's allocations on the software backend are their own step, because
# they are the one benchmark held to a baseline: 31 draw calls exactly, and
# the objects the engine and the rasteriser allocate for a warm frame within
# a tenth of the numbers `frame_allocation_benchmark_test.dart` writes down.
# Counts, not timings, so a shared runner measures them as well as a desk
# does. It runs `flutter test --enable-vmservice --tags benchmark
# --run-skipped test/frame_allocation_benchmark_test.dart` in
# `packages/flutter3d`, and fails a run that counted nothing.
#
# Some of them hold a wall-clock threshold, which means anything on the
# machine: the refchain host runs them as a job of their own, on a runner that
# takes one job at a time (`.refchain/ci.yml`, `benchmarks`), and asks this
# script for the rest with `--no-benchmarks`.
PART=benchmarks
if [[ "$BENCHMARKS" == true ]]; then
  step "benchmark frame allocations (cpu)" bash tool/benchmarks.sh allocations
  step "benchmarks" bash tool/benchmarks.sh tagged
fi

echo ""
if [[ "$DRY_RUN" == true ]]; then
  echo "dry run: nothing was run"
  exit 0
fi
if [ ${#FAILED[@]} -eq 0 ]; then
  echo "all green"
  exit 0
fi
echo "failed: ${FAILED[*]}"
exit 1
