#!/usr/bin/env bash
# Times a cold start in headless Chrome, from the navigation to the first
# frame of the scene the browser presents, for `flutter3d_app`'s example and
# for a `ModelViewer3D` showing a 5 MB GLB, on WebGL2 and on WebGPU, with the
# view's warm-up on and off — the Chrome part of the time-to-first-frame row,
# written to doc/pacing/first-frame-chrome.md.
#
#   tool/first_frame.sh                  five runs a case, the report written
#   tool/first_frame.sh --runs 9
#   tool/first_frame.sh --out <dir>      a rehearsal, outside the repository
#   tool/first_frame.sh --keep           leave the scratch copy and its builds
#
# **A scratch copy, never the checkout.** The example has no platform
# folders on purpose, so an APFS clone of the checkout under `$TMPDIR` (set
# it to a scratch volume first) gets `flutter create --platforms=web .` and
# two small entry points this script writes beside the example's own
# `main.dart`: one is the example's cube screen as `main.dart` builds it
# (its `buildScene`, the same camera and settings) with `warmUp` read from
# the page's query; the other is a `ModelViewer3D` of `model.glb` and
# nothing else. The copy takes the quickstart's `dart run
# flutter3d_build:init`, so the pages load the project's selected shader
# bundle as an application built from the quickstart does, and CanvasKit
# is served from the build (`--no-web-resources-cdn`). Each is built on its own (`flutter build web --release`),
# so neither page carries the other's code, and twice: as it ships, WebGPU
# tried first, and with `--dart-define=FLUTTER3D_WEBGPU=false`, the build a
# WebGL2-only site ships.
#
# **What a run is.** Chrome started headless with a fresh profile (no HTTP
# cache, no GPU shader cache, no compiled-script cache), the same flags
# `golden_web.py` gives it so the GPU is the machine's Metal one, pointed at
# the page served from localhost; the page closes when the numbers are in.
# Cases are interleaved run by run, so a machine that slows down slows all
# of them. The page and its marks are `tool/first_frame.py`'s; see its doc
# for what each column is.
#
# **The model** is written by `tool/first_frame.py` too: a deterministic GLB
# of about 5 MB, a 32,761-vertex mesh with normals and texture coordinates
# and a 1024 x 1024 base colour PNG that does not compress, which is the
# shape a product model on a web page has (most of its bytes a texture).
set -uo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"

RUNS=5
OUT="$ROOT/doc/pacing"
KEEP=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --runs)
      RUNS="$2"
      shift
      ;;
    --out)
      OUT="$2"
      shift
      ;;
    --keep) KEEP=true ;;
    -h | --help)
      sed -n '2,35p' "$0"
      exit 0
      ;;
    *)
      echo "tool/first_frame.sh: unknown argument $1" >&2
      exit 2
      ;;
  esac
  shift
done

if [[ -z "${TMPDIR:-}" || "$TMPDIR" == /tmp* || "$TMPDIR" == /private/* || "$TMPDIR" == /var/folders/* ]]; then
  echo "tool/first_frame.sh: set TMPDIR to a scratch volume first (the copy, the builds and Chrome's profiles go there)" >&2
  exit 2
fi

COMMIT="$(git -C "$ROOT" rev-parse --short=9 HEAD)"
if [[ -n "$(git -C "$ROOT" status --porcelain -- packages)" ]]; then
  echo "tool/first_frame.sh: packages/ has uncommitted changes; the numbers would not belong to $COMMIT" >&2
  exit 2
fi

SCRATCH="${TMPDIR%/}/first-frame-$COMMIT"
rm -rf "$SCRATCH"
echo "copying the checkout to $SCRATCH"
cp -c -R "$ROOT" "$SCRATCH" || exit 1
rm -rf "$SCRATCH/.git" "$SCRATCH/.dart_tool/hooks_runner"

EXAMPLE="$SCRATCH/packages/flutter3d_app/example"
cd "$EXAMPLE" || exit 1
flutter create --platforms=web . >/dev/null || exit 1
# The quickstart's step, as tool/ipa_size.sh takes it: the build hook writes
# the project's shader bundle, which the page then loads instead of asking
# for it, failing, and drawing from the compiled-in tables.
dart run flutter3d_build:init >/dev/null || exit 1

cat >lib/first_frame_marks.dart <<'DART'
// Written by tool/first_frame.sh into a scratch copy; never committed.
import 'dart:js_interop';

@JS('__firstFrame')
external void _mark(JSString name, JSString detail);

/// Tells the page's script [name] happened now.
void mark(String name, [String detail = '']) => _mark(name.toJS, detail.toJS);

/// Whether the page asked for the view's warm-up (`?warmup=0` turns it off).
bool get warmUpAsked => Uri.base.queryParameters['warmup'] != '0';
DART

cat >lib/first_frame_cube.dart <<'DART'
// Written by tool/first_frame.sh into a scratch copy; never committed.
// The example's cube screen as lib/main.dart builds it, with the warm-up
// read from the page and a mark on the first frame it draws.
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_app_example/main.dart' show buildScene;

import 'first_frame_marks.dart';

void main() {
  mark('main');
  runApp(
    const MaterialApp(
      title: 'A cube',
      debugShowCheckedModeBanner: false,
      home: _CubeScreen(),
    ),
  );
}

class _CubeScreen extends StatefulWidget {
  const _CubeScreen();

  @override
  State<_CubeScreen> createState() => _CubeScreenState();
}

class _CubeScreenState extends State<_CubeScreen> {
  final CameraNode _camera = CameraNode(name: 'eye');
  late final OrbitController _orbit = OrbitController(
    _camera,
    distance: 3.5,
    yaw: 0.6,
    pitch: 0.45,
  );
  bool _drawn = false;
  bool _warm = false;

  @override
  Widget build(BuildContext context) => Flutter3dView(
    camera: _camera,
    onCreated: (Flutter3dEngine engine) {
      engine.scene = buildScene(engine.device);
      engine.view.clearColor = LinearColor.fromSrgb(0.05, 0.05, 0.07, 1.0);
      mark('created', engine.device.backendId);
    },
    onBeforeFrame: (_) => _orbit.syncProjectionDepth(_camera),
    onFrame: (EngineFrame frame) {
      if (_drawn) return;
      _drawn = true;
      mark('drawing');
      SchedulerBinding.instance.addPostFrameCallback((_) => mark('presented'));
    },
    view: ViewSettings(
      warmUp: warmUpAsked,
      onWarmUpProgress: (double done) {
        if (_warm || done < 1.0) return;
        _warm = true;
        mark('warmed');
      },
      placeholder: const ColoredBox(
        color: Color(0xFF14161A),
        child: Center(child: CircularProgressIndicator()),
      ),
      errorBuilder: (_, Flutter3dViewFailure failure) {
        mark('failed', '${failure.error}');
        return DidNotStart(failure.error);
      },
    ),
  );
}
DART

cat >lib/first_frame_viewer.dart <<'DART'
// Written by tool/first_frame.sh into a scratch copy; never committed.
// A ModelViewer3D of the page's model.glb, and a mark on each stage of the
// load and on the first frame drawn after the model is in the scene.
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter3d_app/flutter3d_app.dart';

import 'first_frame_marks.dart';

void main() {
  mark('main');
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: ModelViewer3D(
          source: Uri.base.resolve('model.glb').toString(),
          semanticsLabel: 'A test model',
          view: ViewSettings(
            frames: FrameDemand.onRequest,
            warmUp: warmUpAsked,
          ),
          onProgress: (ModelViewerProgress progress) =>
              mark('stage', progress.state.name),
          onLoaded: (_) {
            mark('loaded');
            // The model went into the scene in this frame's build or the
            // next one's; the frame after that has drawn it.
            SchedulerBinding.instance.addPostFrameCallback((_) {
              SchedulerBinding.instance.scheduleFrame();
              SchedulerBinding.instance.addPostFrameCallback(
                (_) => mark('presented'),
              );
            });
          },
          onError: (Object failure) => mark('failed', '$failure'),
        ),
      ),
    ),
  );
}
DART

BUILDS="$EXAMPLE/build/first-frame"
mkdir -p "$BUILDS"
for entry in cube viewer; do
  for backend in webgpu webgl; do
    if [[ "$backend" == webgpu ]]; then try=true; else try=false; fi
    echo "building $entry for $backend"
    # CanvasKit from the build rather than from gstatic.com, so a cold
    # start times this machine and not the way to Google's CDN.
    flutter build web --release -t "lib/first_frame_$entry.dart" \
      --no-web-resources-cdn \
      --dart-define=FLUTTER3D_WEBGPU=$try \
      --output "$BUILDS/$entry-$backend" >"$BUILDS/$entry-$backend.log" 2>&1 || {
      tail -30 "$BUILDS/$entry-$backend.log" >&2
      exit 1
    }
  done
done

FLUTTER_VERSION="$(flutter --version --machine 2>/dev/null | sed -n 's/.*"frameworkVersion": *"\([^"]*\)".*/\1/p')"
python3 "$ROOT/tool/first_frame.py" \
  --builds "$BUILDS" --runs "$RUNS" --out "$OUT/first-frame-chrome.md" \
  --commit "$COMMIT" --flutter "$FLUTTER_VERSION"
STATUS=$?

if [[ "$KEEP" != true ]]; then
  rm -rf "$SCRATCH"
fi
exit $STATUS
