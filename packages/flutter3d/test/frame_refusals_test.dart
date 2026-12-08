// A test, not a fixed step: it may time itself and check a result with
// the machine's own math.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// The two fields of `FrameResult` whose whole job is to explain a missing
/// picture.
///
///     flutter test test/frame_refusals_test.dart
///
/// `wireframeDeclined` and `shadowsDenied` are the engine's answer to "I asked
/// for this and did not get it", and both were written, documented and shipped
/// with nothing asserting either. A field like that is worse than absent: an
/// author reads the doc comment, believes the frame will say so, and takes
/// silence as "it worked".
///
/// Recorded through the fake device rather than drawn, because what is being
/// pinned is a refusal — there is by definition no picture of it. The device
/// that cannot draw lines is `FakeBackend(supportsWireframe: false)`, which is
/// what the WebGL and software backends both answer.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/geometry.dart';
import 'package:flutter3d_core/src/engine/geometry/device_mesh.dart';
import 'package:flutter3d_core/src/engine/render/material.dart';
import 'package:flutter3d_core/src/engine/render/pass_contributor.dart';
import 'package:flutter3d_core/src/engine/render/render_view.dart';
import 'package:flutter3d_core/src/engine/render/renderer.dart';
import 'package:flutter3d_core/src/engine/scene/camera_node.dart';
import 'package:flutter3d_core/src/engine/scene/light_node.dart';
import 'package:flutter3d_core/src/engine/scene/mesh_node.dart';
import 'package:flutter3d_core/src/engine/scene/scene.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart' show LightType;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart';

/// A renderer over a fake device, and a room with one cube in it.
///
/// [pointCasters] point lights are hung around the cube, each asking for a
/// cube shadow, so a count above `Renderer.shadowedLights` is a scene where
/// the allocator has to turn somebody away.
({FakeBackend device, Renderer renderer, Scene scene, CameraNode camera})
_build({bool supportsWireframe = true, int pointCasters = 0}) {
  final device = FakeBackend(supportsWireframe: supportsWireframe);
  final texel = device.createTextureFromPixels(
    width: 1,
    height: 1,
    format: TextureFormat.r8g8b8a8UNormInt,
    pixels: ByteData(4),
  );
  final renderer = Renderer.create(
    device: device,
    fallbackAlbedo: texel,
    fallbackNormal: texel,
  );
  final scene = Scene(name: 'refusals');
  final camera = CameraNode(name: 'eye')..setPosition(0.0, 0.0, 4.0);
  scene.root.add(camera);
  scene.root.add(
    MeshNode(
      DeviceMesh.upload(device, CuboidShape(size: Vector3.all(1.0)).build()),
      RenderMaterial(name: 'cube'),
      name: 'cube',
    ),
  );
  for (var i = 0; i < pointCasters; i++) {
    final angle = i * 2.0 * math.pi / pointCasters;
    scene.root.add(
      LightNode(name: 'torch $i', type: LightType.point)
        ..intensity = 5.0 * LightNode.legacyUnit
        ..range = 12.0
        ..castsShadow = true
        // Spread around the cube rather than stacked, so relevance has
        // something to rank and every one of them is in view.
        ..setPosition(2.0 * math.cos(angle), 0.5, 2.0 * math.sin(angle)),
    );
  }
  return (device: device, renderer: renderer, scene: scene, camera: camera);
}

FrameResult _render(
  ({FakeBackend device, Renderer renderer, Scene scene, CameraNode camera})
  frame, {
  required RenderSettings settings,
}) => frame.renderer.render(
  width: 64,
  height: 48,
  scene: frame.scene,
  views: <CameraView>[CameraView(camera: frame.camera)],
  settings: settings,
);

/// Wireframe with everything else that costs a pass switched off.
RenderSettings _plain({bool wireframe = false, bool shadows = false}) =>
    RenderSettings(
      wireframe: wireframe,
      bloom: const BloomSettings(enabled: false),
      shadows: ShadowSettings(enabled: shadows),
    );

void main() {
  group('wireframeDeclined', () {
    test('a device with no line primitives says so, and draws filled', () {
      // The whole failure this field exists for: the backends refuse a polygon
      // mode they have no line primitives for, and the engine was swallowing
      // the refusal — a solid model, no exception, and no word anywhere.
      //
      // Mutation: dropping `&& !device.supportsWireframe` from
      // `renderer.dart` leaves the flag false here and the test fails;
      // dropping `&& device.supportsWireframe` from `renderer_scene_pass.dart`
      // sends `PolygonMode.line` to a device that refuses it, and the second
      // expectation fails.
      final frame = _build(supportsWireframe: false);
      final result = _render(frame, settings: _plain(wireframe: true));

      expect(result.wireframeDeclined, isTrue);
      expect(
        frame.device.passes.first.recordedOf<RecordedPolygonMode>().map(
          (RecordedPolygonMode m) => m.mode,
        ),
        everyElement(PolygonMode.fill),
        reason: 'the request must not reach a backend that would refuse it',
      );
    });

    test('a device that can draw lines is not declined, and gets them', () {
      final frame = _build();
      final result = _render(frame, settings: _plain(wireframe: true));

      expect(result.wireframeDeclined, isFalse);
      expect(
        frame.device.passes.first.recordedOf<RecordedPolygonMode>().map(
          (RecordedPolygonMode m) => m.mode,
        ),
        contains(PolygonMode.line),
      );
    });

    test('a setting nobody asked for is not a refusal', () {
      // The field says "asked for and could not be given", not "cannot be
      // given" — a device with no wireframe drawing a scene that wanted none
      // has refused nothing.
      final result = _render(
        _build(supportsWireframe: false),
        settings: _plain(),
      );
      expect(result.wireframeDeclined, isFalse);
    });
  });

  group('shadowsDenied', () {
    test('more casters than the atlas has rows leaves a count behind', () {
      // Eight is `LightNode.maxLights`, so this is the most crowded room the
      // engine can be handed: every light is shaded and two of them cannot be
      // shadowed.
      //
      // Mutation: `_shadowsDenied = 0` in place of
      // `assignment.denied.length` — the field the renderer writes and nothing
      // read — fails both expectations below.
      const casters = 8;
      final result = _render(
        _build(pointCasters: casters),
        settings: _plain(shadows: true),
      );

      expect(
        result.shadowsDenied,
        greaterThan(0),
        reason: 'a `castsShadow` that did nothing has to say so',
      );
      expect(
        result.shadowsDenied,
        casters - Renderer.shadowedLights,
        reason: 'every light past the atlas rows shades unshadowed',
      );
    });

    test('a scene inside the atlas denies nobody', () {
      final result = _render(
        _build(pointCasters: Renderer.shadowedLights),
        settings: _plain(shadows: true),
      );
      expect(result.shadowsDenied, 0);
    });
  });

  group('overflows', () {
    test(
      'a frame where everything fits lists nothing, and allocates no list',
      () {
        final result = _render(_build(), settings: _plain(shadows: true));
        expect(result.overflows, isEmpty);
        expect(identical(result.overflows, const <ResourceOverflow>[]), isTrue);
      },
    );

    test('the shadow rows report what shadowsDenied counts', () {
      // Mutation: leave the engine's caps out of the list, and the entry is
      // missing while `shadowsDenied` still says two.
      const casters = 8;
      final result = _render(
        _build(pointCasters: casters),
        settings: _plain(shadows: true),
      );
      expect(
        result.overflowOf(ResourceOverflow.pointShadowRows),
        ResourceOverflow(
          resource: ResourceOverflow.pointShadowRows,
          capacity: Renderer.shadowedLights,
          dropped: casters - Renderer.shadowedLights,
        ),
      );
    });

    test('lights past the slots and the list are reported as lights', () {
      // Thirty-two light a draw: eight slots and the list's twenty-four.
      // Thirty-five lamps leave three unlit.
      final frame = _build();
      for (var i = 0; i < 35; i++) {
        frame.scene.root.add(
          LightNode(name: 'lamp $i', type: LightType.point)
            ..intensity = LightNode.legacyUnit
            ..range = 30.0
            ..setPosition(i * 0.1 - 1.75, 1.0, 0.0),
        );
      }
      final result = _render(frame, settings: _plain());
      expect(result.lightsDropped, 3);
      expect(
        result.overflowOf(ResourceOverflow.lights),
        const ResourceOverflow(
          resource: ResourceOverflow.lights,
          capacity: 32,
          dropped: 3,
        ),
      );
    });

    test('a contributor reports through the services, once per resource', () {
      final frame = _build();
      final pool = _Pool();
      frame.renderer.renderSteps.addContributor(pool);
      pool.reports = <int>[2, 5, 0];
      final result = _render(frame, settings: _plain());
      // The most any one report said, not the sum: two reports of one cap
      // from two views are the same overflow twice.
      expect(
        result.overflows.where((o) => o.resource == _Pool.name).toList(),
        <ResourceOverflow>[
          const ResourceOverflow(resource: _Pool.name, capacity: 4, dropped: 5),
        ],
      );
      // A report of nothing is no entry, and the next frame starts empty:
      // a list kept across frames would still hold the five.
      pool.reports = <int>[0];
      expect(_render(frame, settings: _plain()).overflows, isEmpty);
    });

    test('a held frame repeats the overflows of the frame it stands for', () {
      final frame = _build();
      final pool = _Pool()..reports = <int>[3];
      frame.renderer.renderSteps.addContributor(pool);
      frame.device.completesImmediately = false;
      FrameResult? held;
      for (var i = 0; i < 6 && held == null; i++) {
        final result = _render(frame, settings: _plain());
        if (result.held) held = result;
      }
      expect(held, isNotNull);
      expect(held!.overflowOf(_Pool.name)?.dropped, 3);
    });
  });
}

/// A contributor with a pool of four that reports [reports], one after the
/// other, each frame it is drawn.
final class _Pool extends PassContributor {
  static const String name = 'test.pool';

  List<int> reports = const <int>[];

  @override
  void encode(ContributorFrame frame) {
    for (final dropped in reports) {
      frame.services.reportOverflow(
        ResourceOverflow(resource: name, capacity: 4, dropped: dropped),
      );
    }
  }
}
