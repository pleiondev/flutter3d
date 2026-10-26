/// The level's ground drawn in the editor: what the splat map paints is the
/// colour the picture shows where the brush went, and a sculpted height is
/// the height drawn, seen through a plan pane.
///
///     flutter test test/terrain_view_test.dart
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_editor/src/pane_views.dart';
import 'package:flutter3d_editor/src/terrain_view.dart';
import 'package:flutter3d_editor_core/flutter3d_editor_core.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';

const int _size = 48;

/// A flat field 17 samples a side, a metre apart, with its corner off the
/// origin so the mesh's placement is under test too.
Heightfield _field() => Heightfield(
  columns: 17,
  rows: 17,
  cellSize: 1.0,
  heights: Float32List(17 * 17),
  origin: const WorldPosition(10.0, 0.0, -4.0),
);

/// The frame of [scene] through a plan pane centred on the field, the whole
/// picture one flat pane: what `PaneViews` hands the surface.
Float32List _plan(CpuDevice device, Scene scene) {
  final viewports = EditorViewports()..panes.first.angle = ViewAngle.top;
  viewports.panes.first.frame(Vector3(18.0, 0.0, 4.0), span: 16.0);
  final panes = PaneViews(clearColor: LinearColor(0.0, 0.0, 0.0, 1.0));
  scene.add(panes.cameras.first);
  panes.place(viewports, CameraNode());
  final result = Renderer.create(device: device).render(
    width: _size,
    height: _size,
    scene: scene,
    views: panes.shown(viewports),
    settings: RenderSettings(
      tonemap: false,
      bloom: const BloomSettings(enabled: false),
      specular: 0.0,
    ),
  );
  return device.readHdrPixels(result.frame);
}

Scene _lit() => Scene()
  ..add(
    LightNode(intensity: 3.0 * LightNode.legacyUnit, castsShadow: false)
      ..lookAt(Vector3(0.0, -1.0, 0.0)),
  )
  ..ambientIntensity = 0.0;

Vector3 _at(Float32List hdr, int x, int y) {
  final i = (y * _size + x) * 4;
  return Vector3(hdr[i], hdr[i + 1], hdr[i + 2]);
}

void main() {
  test('paint shows where the brush went, in the layer it laid', () {
    final device = CpuDevice(
      width: _size,
      height: _size,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    final field = _field();
    // Snow, layer two, over the western half of the field.
    final mask = TerrainLayerMask(17, 17);
    for (var z = -4.0; z <= 12.0; z += 1.0) {
      mask.paint(
        field,
        13.0,
        z,
        2,
        const TerrainBrush(radius: 3.2, strength: 1.0, falloff: 0.0),
      );
    }
    final scene = _lit();
    final view = TerrainView(device)..place(scene, field, mask);
    expect(view.node, isNotNull);
    final hdr = _plan(device, scene);

    // The plan is 16 m across 48 px, centred on the field's middle: the
    // western quarter at x ≈ 12, the eastern at x ≈ 36.
    final west = _at(hdr, 12, 24);
    final east = _at(hdr, 36, 24);
    expect(west.length, greaterThan(0.0), reason: 'the ground is drawn');
    expect(east.length, greaterThan(0.0), reason: 'the ground is drawn');
    // Mutation: the mask not bound — every texel reads as painted and the
    // two halves are drawn alike. Mutation: texture coordinates in metres
    // rather than over the field — the mask repeats and both halves read
    // one texel.
    // Snow is near white: as much blue as green. Grass is greener than it
    // is blue, under the sky's light as well as the sun's.
    expect(west.z, greaterThan(west.y * 0.95), reason: 'snow in the west');
    expect(east.y, greaterThan(east.z * 1.3), reason: 'grass in the east');
    expect(west.z, greaterThan(east.z * 1.5));
  });

  test('a sculpted height is the height drawn', () {
    final device = CpuDevice(
      width: _size,
      height: _size,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    final field = _field();
    final scene = _lit();
    final view = TerrainView(device)..place(scene, field, null);
    final mesh = view.node!.mesh;
    final before = mesh.bounds.max.y;

    final editing = Editing(
      level: withHeightfield(Level(), field),
      path: 'hills.json',
    );
    final stroke = TerrainStroke.begin(
      editing,
      TerrainTool.raise,
      const TerrainBrush(radius: 3.0, strength: 2.0),
    )!..dab(18.0, 4.0);
    view.heightsChanged(stroke.field);

    // Mutation: heightsChanged a no-op — the picture keeps the flat field
    // while the stroke raises a hill under it.
    expect(identical(view.node!.mesh, mesh), isTrue, reason: 'in place');
    expect(mesh.bounds.max.y, greaterThan(before + 1.5));
  });

  test(
    'the editor draws its ground and keeps its splat map with the level',
    () {
      // Read off the screen's source, which no test mounts without a window.
      final main = File('lib/main.dart').readAsStringSync();
      expect(
        main,
        contains(
          '_terrain?.place(loaded.scene, ground, editing.terrainLayers)',
        ),
      );
      expect(main, contains('editing.terrainLayers = _maskWritten'));
      expect(
        main,
        contains('TerrainLayerMask.pathFor(found, editing.level.heightfield)'),
      );
      expect(main, contains('await _saveMask(path, force: copy)'));
      expect(main, contains('stroke.finish()'));
      // Paint goes through the document's undo, as a sculpt does.
      expect(main, contains('TerrainPaintStroke.begin('));
      expect(main, contains('paint.finish()'));
    },
  );
}
