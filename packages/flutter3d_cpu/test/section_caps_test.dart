/// Section caps: `ClippingSettings.caps` fills the face a cut opens in a
/// closed mesh, off by default.
///
///     dart test test/section_caps_test.dart
///
/// One red box in front of a green wall, the camera looking at both through
/// the box, and a plane through the box's middle that keeps its far half.
/// With no caps the eye looks into the box, past its culled back faces, at
/// the wall; with caps it sees the cap's flat colour there. A plane that cuts
/// only part of the face leaves the front face where it stands.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _size = 24;

/// Reads the scene target as the scene pass left it.
final class _SceneProbe extends RenderNode {
  _SceneProbe(this._device);

  final CpuDevice _device;
  Float32List? last;

  @override
  String get name => 'scene probe';

  @override
  List<ResourceId> get reads => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  List<ResourceId> get writes => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  void execute(RenderFrame frame) {
    final scene = frame.resources.texture(FrameResourceIds.hdrColor);
    last = _device.readHdrPixels(scene);
    frame.resources.provide(FrameResourceIds.hdrColor, scene);
  }
}

final class _Stage {
  _Stage() {
    device = CpuDevice(
      width: _size,
      height: _size,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    MeshNode box(String name, Vector3 size, LinearColor color, double z) =>
        MeshNode(
          DeviceMesh.upload(device, CuboidShape(size: size).build()),
          RenderMaterial(
            name: name,
            lighting: LightingModel.unlit,
            baseColor: color,
          ),
          name: name,
        )..setPosition(0.0, 0.0, z);
    front = box('front', Vector3.all(2.0), const LinearColor(1, 0, 0), -4.0);
    back = box(
      'back',
      Vector3(20.0, 20.0, 0.2),
      const LinearColor(0, 1, 0),
      -8.0,
    );
    camera = CameraNode()..lookAt(Vector3(0.0, 0.0, -1.0));
    scene = Scene()
      ..add(front)
      ..add(back)
      ..add(camera);
    probe = _SceneProbe(device);
    renderer = Renderer.create(device: device)..renderSteps.addNode(probe);
  }

  late final CpuDevice device;
  late final MeshNode front;
  late final MeshNode back;
  late final CameraNode camera;
  late final Scene scene;
  late final _SceneProbe probe;
  late final Renderer renderer;

  /// The last frame's report.
  FrameResult? last;

  /// What the pixel at column [x] of the middle row shows: 'box', 'wall',
  /// 'cap' or null.
  String? at(RenderSettings settings, {int x = _size ~/ 2}) {
    last = renderer.render(
      width: _size,
      height: _size,
      scene: scene,
      views: <CameraView>[CameraView(camera: camera)],
      settings: settings,
    );
    final frame = probe.last!;
    final i = ((_size ~/ 2) * _size + x) * 4;
    final r = frame[i], g = frame[i + 1], b = frame[i + 2];
    if (r > 0.5 && g < 0.1 && b < 0.1) return 'box';
    if (g > 0.5 && r < 0.1 && b < 0.1) return 'wall';
    if (b > 0.5 && r < 0.1 && g < 0.1) return 'cap';
    return null;
  }
}

/// Blue, so a cap is told from both boxes at a glance.
const SectionCaps _blue = SectionCaps(color: LinearColor(0.0, 0.0, 1.0));

RenderSettings _cut(ClippingSettings clipping) => RenderSettings(
  bloom: const BloomSettings(enabled: false),
  tonemap: false,
  clipping: clipping,
);

/// Keeps z below −4: the box's far half, its front face gone.
final ClipPlane _throughTheBox = ClipPlane(
  normal: Vector3(0.0, 0.0, -1.0),
  point: const WorldPosition(0.0, 0.0, -4.0),
);

void main() {
  test('off by default', () {
    expect(const ClippingSettings().caps, isNull);
    expect(ClippingSettings(planes: <ClipPlane>[_throughTheBox]).caps, isNull);
  });

  test('a cut box shows the wall through it without caps', () {
    final it = _Stage();
    final clip = ClippingSettings(planes: <ClipPlane>[_throughTheBox]);
    expect(it.at(_cut(clip)), 'wall');
  });

  test('with caps the cut face is filled in their colour', () {
    // Mutation: leave `_encodeSectionCaps` out of the scene pass — the wall
    // shows; draw the caps culling back faces — the box's own far face is
    // what the camera would see, and it is culled, so the wall shows.
    final it = _Stage();
    final clip = ClippingSettings(
      planes: <ClipPlane>[_throughTheBox],
      caps: _blue,
    );
    expect(it.at(_cut(clip)), 'cap');
  });

  test('the cap is the cut face only: front faces left whole still show', () {
    // Keeps x below zero: the left half of the box stands, its front face
    // there unbroken, and the right half is cut away down to the wall.
    // Mutation: draw the caps with no depth test — the left half turns blue.
    final it = _Stage();
    final clip = ClippingSettings(
      planes: <ClipPlane>[
        ClipPlane(
          normal: Vector3(-1.0, 0.0, 0.0),
          point: const WorldPosition(0.3, 0.0, 0.0),
        ),
        _throughTheBox,
      ],
      caps: _blue,
    );
    expect(it.at(_cut(clip), x: 4), 'wall');
    expect(it.at(_cut(clip), x: _size ~/ 2 - 2), 'cap');
  });

  test('a section box cuts and caps as the planes do', () {
    final it = _Stage();
    final notch = ClippingSettings(
      box: ClipBox(
        center: const WorldPosition(0.0, 0.0, -3.0),
        halfExtents: Vector3.all(0.6),
        keep: ClipBoxKeep.outside,
      ),
      caps: _blue,
    );
    expect(it.at(_cut(notch)), 'cap');
    expect(it.at(_cut(notch), x: 1), 'wall');
  });

  test('caps alone cut nothing and draw nothing', () {
    // Mutation: draw the caps whenever they are set — the box's culled far
    // face stays behind its front face, so the picture holds, but the draw
    // count gives it away.
    final it = _Stage();
    // The first frame does work of its own; the second is the steady one.
    it.at(_cut(const ClippingSettings()));
    expect(it.at(_cut(const ClippingSettings())), 'box');
    final plain = it.last!.drawCalls;
    expect(it.at(_cut(const ClippingSettings(caps: _blue))), 'box');
    expect(it.last!.drawCalls, plain);
    // And the same frame with a cut does draw them: one more draw, the box.
    final cut = ClippingSettings(planes: <ClipPlane>[_throughTheBox]);
    it.at(_cut(cut));
    final uncapped = it.last!.drawCalls;
    it.at(_cut(cut.copyWith(caps: _blue)));
    expect(it.last!.drawCalls, uncapped + 1);
  });

  test('an open surface, a node the cut does not reach and another layer '
      'get no cap', () {
    final clip = ClippingSettings(
      planes: <ClipPlane>[_throughTheBox],
      caps: _blue,
    );

    // A double-sided material is an open surface: its back is lit red.
    // Mutation: cap double-sided nodes — the back turns blue.
    final sheet = _Stage();
    sheet.front.material.doubleSided = true;
    expect(sheet.at(_cut(clip)), 'box');

    // Mutation: ignore `clippable` in `_capsNode` — the whole front face is
    // drawn over by the cap colour of its back.
    final whole = _Stage();
    whole.front.clippable = false;
    expect(whole.at(_cut(clip)), 'box');

    // Mutation: ignore the layer mask — the cap shows.
    final elsewhere = _Stage();
    elsewhere.front.layerMask = 2;
    expect(elsewhere.at(_cut(clip)), 'wall');
    expect(
      elsewhere.at(_cut(clip.copyWith(caps: _blue.copyWith(layerMask: 3)))),
      'cap',
    );
  });

  test('settings compare by value and copy every field', () {
    final clip = ClippingSettings(
      planes: <ClipPlane>[_throughTheBox],
      caps: _blue,
    );
    expect(clip.copyWith(), clip);
    expect(clip.copyWith(clearCaps: true).caps, isNull);
    expect(clip.copyWith(clearCaps: true), isNot(clip));
    expect(
      const SectionCaps(),
      const SectionCaps(color: LinearColor(0.75, 0.2, 0.15)),
    );
    expect(_blue.copyWith(layerMask: 4).layerMask, 4);
    expect(_blue.copyWith(layerMask: 4).color, _blue.color);
    expect(_blue.hashCode, const SectionCaps(color: _blueColor).hashCode);
  });
}

const LinearColor _blueColor = LinearColor(0.0, 0.0, 1.0);
