/// The contact shadow, carried into a history of its own — `R3`: a new offset
/// of the march every frame and a history make the same shadow as a march
/// that is dithered inside one frame.
///
///     dart test test/temporal_contact_shadow_test.dart
///
/// Read off the contact-shadow resource itself, after the history, by a node of
/// the test's own that runs after the composite.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart' show Vector3;

const int _width = 64;
const int _height = 48;

final class _ShadowProbe extends RenderNode {
  _ShadowProbe(this._device);

  final CpuDevice _device;
  Float32List? last;

  @override
  String get name => 'ao probe';

  @override
  RenderAnchor get defaultAnchor => RenderAnchor.beforePresent;

  @override
  List<ResourceId> get reads => const <ResourceId>[
    FrameResourceIds.frame,
    FrameResourceIds.contactShadow,
  ];

  @override
  List<ResourceId> get writes => const <ResourceId>[FrameResourceIds.frame];

  @override
  void execute(RenderFrame frame) {
    last = _device.readHdrPixels(
      frame.resources.texture(FrameResourceIds.contactShadow),
    );
    frame.resources.provide(
      FrameResourceIds.frame,
      frame.resources.texture(FrameResourceIds.frame),
    );
  }
}

RenderSettings _settings({required bool temporal}) => RenderSettings(
  bloom: const BloomSettings(enabled: false),
  contactShadows: const ContactShadowSettings(
    enabled: true,
    length: 2.0,
    steps: 16,
  ),
  antiAlias: AntiAliasSettings(temporal: TemporalSettings(enabled: temporal)),
);

/// A box standing in the corner of two walls and a floor: creases for the
/// occlusion to find.
_Stage _staged() {
  final device = CpuDevice(
    width: _width,
    height: _height,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final cube = DeviceMesh.upload(device, CuboidShape().build());
  MeshNode slab(
    double x,
    double y,
    double z,
    double sx,
    double sy,
    double sz,
  ) => MeshNode(cube, RenderMaterial())
    ..setPosition(x, y, z)
    ..setScale(sx, sy, sz);
  final camera = CameraNode()..setPosition(0.0, 1.0, 3.0);
  final scene = Scene()
    ..add(slab(0.0, -0.5, 0.0, 6.0, 0.1, 6.0))
    ..add(slab(0.0, 1.0, -2.0, 6.0, 3.0, 0.1))
    ..add(slab(0.0, 0.0, -1.2, 0.8, 0.8, 0.8))
    ..add(camera)
    ..add(
      LightNode(intensity: 3.0 * LightNode.legacyUnit)
        ..lookAt(Vector3(-1.0, -0.5, 0.2)),
    );
  final probe = _ShadowProbe(device);
  return _Stage(
    renderer: Renderer.create(device: device)..renderSteps.addNode(probe),
    scene: scene,
    view: CameraView(
      camera: camera,
      clearColor: LinearColor.fromSrgb(0.0, 0.0, 0.0, 1.0),
    ),
    probe: probe,
  );
}

Float32List _ao(_Stage it, RenderSettings settings) {
  it.renderer.render(
    width: _width,
    height: _height,
    scene: it.scene,
    views: <CameraView>[it.view],
    settings: settings,
  );
  return it.probe.last!;
}

double _mean(Float32List ao) {
  var sum = 0.0;
  for (var i = 0; i < ao.length; i += 4) {
    sum += ao[i];
  }
  return sum / (ao.length / 4);
}

void main() {
  test('the accumulated contact shadow is the full shadow', () {
    final full = _mean(_ao(_staged(), _settings(temporal: false)));

    final it = _staged();
    late Float32List last;
    for (var i = 0; i < 24; i++) {
      last = _ao(it, _settings(temporal: true));
    }
    // Mutation: return `now` from the accumulate shader's mirror. One offset
    // of the march per frame lights or shadows a contact by its own luck, and
    // the mean drifts.
    expect(_mean(last), closeTo(full, 0.03));
    expect(full, lessThan(0.99), reason: 'the scene has contacts to shadow');
  });

  test('and it holds still from frame to frame', () {
    final it = _staged();
    for (var i = 0; i < 24; i++) {
      _ao(it, _settings(temporal: true));
    }
    // Counted, not the one worst pixel, and over every pair of a whole period
    // of the march's offsets (they repeat after 32 frames), not one pair. The
    // accumulate clamps the history to this frame's 3 x 3 neighbourhood, as
    // every backend's does to keep a moving edge from ghosting, so on the rim
    // of a contact a pixel whose neighbours all missed this frame lets go of
    // its history at once: measured, 0 to 9 of the 3072 pixels move by 0.15 or
    // more between frames, and the worst of them by anything from 0.13 to
    // 0.67 depending on the frame. The old check took one pair and its worst
    // pixel, and read 0.21.
    // Mutation: return `now` from the accumulate shader's mirror. Every pair
    // then moves 166 to 230 pixels by 0.15 or more, most of them by a whole
    // shadow.
    var before = Float32List.fromList(_ao(it, _settings(temporal: true)));
    for (var frame = 0; frame < 32; frame++) {
      final now = Float32List.fromList(_ao(it, _settings(temporal: true)));
      var moved = 0;
      for (var i = 0; i < now.length; i += 4) {
        if ((now[i] - before[i]).abs() >= 0.15) moved++;
      }
      // One pixel in a hundred: three times what the clamp lets go, under a
      // fifth of what a frame with no history moves.
      expect(moved, lessThan(now.length ~/ 4 ~/ 100), reason: 'frame $frame');
      before = now;
    }
  });

  test('without temporal on, the shadow reads no noise and keeps no '
      'history', () {
    final it = _staged();
    final result = it.renderer.render(
      width: _width,
      height: _height,
      scene: it.scene,
      views: <CameraView>[it.view],
      settings: _settings(temporal: false),
    );
    expect(
      result.passes.map((p) => p.name),
      isNot(contains('contact shadow history')),
    );
  });
}

/// A renderer, the scene, its view and the shadow probe.
final class _Stage {
  const _Stage({
    required this.renderer,
    required this.scene,
    required this.view,
    required this.probe,
  });

  final Renderer renderer;
  final Scene scene;
  final CameraView view;
  final _ShadowProbe probe;
}
