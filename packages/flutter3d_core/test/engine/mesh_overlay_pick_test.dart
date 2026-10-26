/// A modeller's overlay answers a pick: `MeshOverlay.hitTest` names the
/// handle, wash or line under the point, by its batch and its first vertex,
/// and says which of them a mesh in front may hide.
///
///     dart test test/engine/mesh_overlay_pick_test.dart
///
/// Each test was written by breaking what it covers; the mutation is named.
library;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/backend.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show LinearColor;
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const LinearColor _white = LinearColor(1, 1, 1);

/// An overlay seen from the origin down −Z, nudged nowhere.
MeshOverlay _overlay(CameraNode camera) =>
    MeshOverlay(
        vertexShader: wrapShader(backend: 0, name: 'DebugLineVertex'),
        fragmentShader: wrapShader(backend: 1, name: 'DebugLine'),
      )
      ..biasPixels = 0
      ..lookThrough(camera, 64, 64);

/// The question down −Z from the origin, through [camera].
ContributorHitContext _down(CameraNode camera) => ContributorHitContext(
  ray: LocalRay(Vector3.zero(), Vector3(0.0, 0.0, -1.0)),
  view: CameraView(camera: camera),
  request: const PickRequest(0.5, 0.5),
  viewportWidth: 64.0,
  viewportHeight: 64.0,
);

CameraNode _camera() => CameraNode(
  projection: const PerspectiveProjection(
    fieldOfView: 1.0,
    near: 0.1,
    far: 100.0,
  ),
);

void main() {
  test('the nearest handle under the point answers, by its batch', () {
    // A handle five metres out, a wash over the axis at eight, and a handle
    // beside the axis at two. Mutation: keep the farthest — the wash
    // answers; drop the triangle's edge test — the handle beside the axis
    // answers.
    final camera = _camera();
    final overlay = _overlay(camera)
      ..point(Vector3(0.0, 0.0, -5.0), _white, size: 10)
      ..point(Vector3(1.0, 0.0, -2.0), _white, size: 10)
      ..wash(
        Vector3(-1.0, -1.0, -8.0),
        Vector3(1.0, -1.0, -8.0),
        Vector3(0.0, 2.0, -8.0),
        _white,
      );
    final hit = overlay.hitTest(_down(camera))!;
    expect(identical(hit.part, overlay.handles), isTrue);
    expect(hit.element, anyOf(0, 3), reason: 'one of the first quad\'s two');
    expect(hit.distance, closeTo(5.0, 1e-6));
    expect(hit.position!.z, closeTo(-5.0, 1e-6));
    expect(hit.clippable, isFalse, reason: 'the overlay is drawn whole');
    expect(hit.occludable, isTrue, reason: 'and depth-tested');
  });

  test('a line is hit within its width in pixels, not one pixel', () {
    // A line across the axis four metres out, and one a metre beside it.
    // Mutation: hit only what the ray touches exactly — nothing answers;
    // forget the width's growth with depth — the near line, a metre off,
    // answers too.
    final camera = _camera();
    final overlay = _overlay(camera)
      ..edge(Vector3(-1.0, 0.004, -4.0), Vector3(1.0, 0.004, -4.0), _white)
      ..edge(Vector3(-1.0, 1.0, -1.0), Vector3(1.0, 1.0, -1.0), _white);
    final hit = overlay.hitTest(_down(camera))!;
    expect(identical(hit.part, overlay.lines), isTrue);
    expect(hit.element, 0);
    expect(hit.distance, closeTo(4.0, 1e-6));

    overlay.lineHitPixels = 0.1;
    expect(overlay.hitTest(_down(camera)), isNull, reason: 'too far across');
  });

  test('what is drawn through the model is not hidden by it', () {
    // Mutation: mark every hit occludable — a gizmo inside a cube cannot be
    // picked through it.
    final camera = _camera();
    final overlay = _overlay(camera);
    overlay.throughGeometry(() {
      overlay.point(Vector3(0.0, 0.0, -3.0), _white, size: 10);
    });
    final hit = overlay.hitTest(_down(camera))!;
    expect(identical(hit.part, overlay.handlesThrough), isTrue);
    expect(hit.occludable, isFalse);
  });

  test('an empty overlay answers nothing', () {
    final camera = _camera();
    expect(_overlay(camera).hitTest(_down(camera)), isNull);
  });
}
