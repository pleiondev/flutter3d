/// The picture split into panes draws each pane in its own rectangle of one
/// frame, and a flat pane's click selects by its ray what it selects by its
/// pixel.
///
///     flutter test test/split_viewports_test.dart
///
/// The editor answers a click twice: by the pixel the pick pass reads back,
/// and by the ray `ViewportPane.flatRay` traces, which is what places a
/// thing, drags a bar and names a brush inside a batch. A plan whose camera
/// stood or turned one way and whose ray went another would select one
/// crate and place beside the other.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_editor/src/pane_views.dart';
import 'package:flutter3d_editor_core/flutter3d_editor_core.dart';
import 'package:flutter_test/flutter_test.dart';

const int _width = 160;
const int _height = 80;

/// Two crates of two materials: `west` at x −3, `north` at z −3, so a plan
/// turned a quarter or mirrored puts the wrong one under each pixel.
String _document() => jsonEncode(<String, Object?>{
  'version': 1,
  'materials': <String, Object?>{
    'west': <String, Object?>{
      'baseColor': <double>[0.8, 0.2, 0.2, 1.0],
    },
    'north': <String, Object?>{
      'baseColor': <double>[0.2, 0.2, 0.8, 1.0],
    },
  },
  'brushes': <Object?>[
    <String, Object?>{
      'at': <double>[-3.0, 0.5, 0.0],
      'size': <double>[1.5, 1.0, 1.5],
      'material': 'west',
    },
    <String, Object?>{
      'at': <double>[0.0, 0.5, -3.0],
      'size': <double>[1.5, 1.0, 1.5],
      'material': 'north',
    },
  ],
  'lights': <Object?>[
    <String, Object?>{
      'type': 'point',
      'at': <double>[0.0, 6.0, 0.0],
      'color': <double>[1.0, 1.0, 1.0],
      'intensity': 6.0,
      'range': 30.0,
    },
  ],
});

void main() {
  test(
    'a plan beside the picture picks by the pixel what its ray hits',
    () async {
      final device = CpuDevice(
        width: _width,
        height: _height,
        shaders: CpuShaderLibrary(builtinCpuShaders()),
      );
      final renderer = Renderer.create(device: device);
      final editing = Editing.parse(_document(), path: 'level.json');
      final loaded = await LevelLoader().build(
        editing.level,
        device: device,
        registry: vocabularyOf(editing.level),
      );
      final scene = loaded.scene;

      final fly = CameraNode(
        projection: const PerspectiveProjection(fieldOfView: 1.0),
      )..setPosition(0.0, 3.0, 8.0);
      fly.lookAt(Vector3.zero());
      scene.add(fly);

      // The picture on the left, the plan on the right, centred on the origin
      // and ten metres tall.
      final viewports = EditorViewports(layout: ViewportLayout.sideBySide);
      viewports.panes[1].frame(Vector3.zero(), span: 10.0);
      final panes = PaneViews(clearColor: LinearColor(0.0, 0.0, 0.0, 1.0));
      for (final camera in panes.cameras) {
        scene.add(camera);
      }
      expect(PaneViews.isSplit(viewports), isTrue);
      panes.place(viewports, fly);
      final views = panes.shown(viewports);
      expect(views, hasLength(2));
      expect(views.first.camera, same(fly));
      expect(views.last.viewportFraction.x, 0.5);

      // Where each crate is on the plan, in the plan's own pixels, by the
      // pane's own arithmetic: 10 m over 80 px, the middle at (40, 40).
      final plan = viewports.panes[1];
      final paneSize = Vector2(_width / 2, _height.toDouble());
      final onWest = Vector2(40.0 - 3.0 * 8.0, 40.0);
      final onNorth = Vector2(40.0, 40.0 - 3.0 * 8.0);
      final westRay = plan.flatRay(onWest, paneSize);
      final northRay = plan.flatRay(onNorth, paneSize);
      expect(
        Picking.brushAt(editing.level.brushes, westRay.from, westRay.along),
        0,
      );
      expect(
        Picking.brushAt(editing.level.brushes, northRay.from, northRay.along),
        1,
      );

      // The same two pixels, as fractions of the whole frame.
      double u(Vector2 at) => (_width / 2 + at.x) / _width;
      double v(Vector2 at) => at.y / _height;
      final westPick = renderer.pickPixel(u(onWest), v(onWest));
      final northPick = renderer.pickPixel(u(onNorth), v(onNorth));
      final emptyPick = renderer.pickPixel(u(Vector2(70.0, 70.0)), 70.0 / 80.0);
      renderer.render(
        width: _width,
        height: _height,
        scene: scene,
        views: views,
      );

      // Mutation: a plan camera looking down with +Z up the pane — the north
      // crate is drawn at the bottom and the top pixel finds nothing.
      // Mutation: an orthographic height other than the pane's span — both
      // crates drawn nearer the middle than their rays say.
      expect((await westPick)?.name, 'west');
      expect((await northPick)?.name, 'north');
      expect(await emptyPick, isNull);
    },
  );

  test('a plan cut under the roof shows and picks the room', () async {
    // The two crates under a roof three metres up, as an indoor level is.
    final document = jsonDecode(_document()) as Map<String, Object?>;
    (document['materials']!
        as Map<String, Object?>)['roof'] = <String, Object?>{
      'baseColor': <double>[0.2, 0.8, 0.2, 1.0],
    };
    (document['brushes']! as List<Object?>).add(<String, Object?>{
      'at': <double>[0.0, 3.25, 0.0],
      'size': <double>[12.0, 0.5, 12.0],
      'material': 'roof',
    });
    final device = CpuDevice(
      width: _width,
      height: _height,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    final renderer = Renderer.create(device: device);
    final editing = Editing.parse(jsonEncode(document), path: 'level.json');
    final loaded = await LevelLoader().build(
      editing.level,
      device: device,
      registry: vocabularyOf(editing.level),
    );
    final scene = loaded.scene;
    final viewports = EditorViewports(layout: ViewportLayout.sideBySide);
    final plan = viewports.panes[1]..frame(Vector3.zero(), span: 10.0);
    final panes = PaneViews(clearColor: LinearColor(0.0, 0.0, 0.0, 1.0));
    for (final camera in panes.cameras) {
      scene.add(camera);
    }
    final fly = CameraNode()..setPosition(0.0, 1.7, 8.0);
    scene.add(fly);

    final paneSize = Vector2(_width / 2, _height.toDouble());
    final onWest = Vector2(40.0 - 3.0 * 8.0, 40.0);
    Future<String?> pickWest() async {
      panes.place(viewports, fly);
      final pick = renderer.pickPixel(
        (_width / 2 + onWest.x) / _width,
        onWest.y / _height,
      );
      renderer.render(
        width: _width,
        height: _height,
        scene: scene,
        views: panes.shown(viewports),
      );
      return (await pick)?.name;
    }

    expect(await pickWest(), 'roof', reason: 'a whole plan sees the roof');
    final ray = plan.flatRay(onWest, paneSize);
    expect(Picking.brushAt(editing.level.brushes, ray.from, ray.along), 2);

    // Mutation: place the plan's camera ignoring the cut (its near plane
    // and eye a kilometre up) — the roof is still what the pixel shows.
    plan.cut = 2.0;
    expect(PaneViews.labelOf(plan), 'top · cut 2.00 m');
    expect(await pickWest(), 'west', reason: 'cut under the roof');
    final cutRay = plan.flatRay(onWest, paneSize);
    expect(
      Picking.brushAt(editing.level.brushes, cutRay.from, cutRay.along),
      0,
      reason: 'the ray picks what the pixel shows',
    );
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, contains('key == LogicalKeyboardKey.keyX'));
    expect(main, contains('PaneViews.labelOf(pane)'));
  });

  test(
    'one pane through the fly camera draws through the editor\'s own view',
    () {
      final viewports = EditorViewports();
      expect(PaneViews.isSplit(viewports), isFalse);
      viewports.panes.first.angle = ViewAngle.top;
      expect(PaneViews.isSplit(viewports), isTrue);

      // The screen hands the split views to the engine's view and places
      // them every frame; read off its source, which no test mounts without
      // a window. Mutation: draw through the low layer's surface again.
      final main = File('lib/main.dart').readAsStringSync();
      expect(
        main,
        contains(
          'views: _split ? _panes.shown(_viewports) : <CameraView>[_view]',
        ),
      );
      expect(main, contains('child: Flutter3dView('));
      expect(
        main,
        isNot(
          contains(
            'Scene'
            'Surface(',
          ),
        ),
      );
      expect(main, contains('_panes.place(_viewports, _camera)'));
      expect(main, contains('key == LogicalKeyboardKey.backslash'));
    },
  );
}
