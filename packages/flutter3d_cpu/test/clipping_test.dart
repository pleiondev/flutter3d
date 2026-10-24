/// Section cuts: `RenderSettings.clipping` takes away what is in front of a
/// plane's back or on the wrong side of a box, in the picture, the pick and
/// the host's ray alike.
///
///     dart test test/clipping_test.dart
///
/// One red box in front of a green wall, the camera looking at both through
/// the box. Whatever the cut, the middle pixel says which of the two the eye
/// sees there, and the pick and the ray must say the same.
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

  /// Which box the middle pixel shows: 'front', 'back' or null.
  String? middle(RenderSettings settings) {
    renderer.render(
      width: _size,
      height: _size,
      scene: scene,
      views: <CameraView>[CameraView(camera: camera)],
      settings: settings,
    );
    final frame = probe.last!;
    final i = ((_size ~/ 2) * _size + _size ~/ 2) * 4;
    final r = frame[i], g = frame[i + 1];
    if (r > 0.5 && g < 0.1) return 'front';
    if (g > 0.5 && r < 0.1) return 'back';
    return null;
  }

  Future<String?> picked(RenderSettings settings) async {
    final at = renderer.pickPixel(0.5, 0.5);
    middle(settings);
    return (await at)?.name;
  }

  String? cast(ClippingSettings? clipping) {
    final ray = Raycaster()
      ..clipping = clipping
      ..setFromNdc(camera, 0.0, 0.0, aspect: 1.0);
    return ray.intersectScene(scene)?.node?.name;
  }
}

RenderSettings _cut(ClippingSettings clipping) => RenderSettings(
  bloom: const BloomSettings(enabled: false),
  tonemap: false,
  clipping: clipping,
);

/// Keeps z below −6: the wall stays, the box goes.
final ClipPlane _behindTheBox = ClipPlane(
  normal: Vector3(0.0, 0.0, -1.0),
  point: const WorldPosition(0.0, 0.0, -6.0),
);

void main() {
  test('this backend draws the cut', () {
    expect(_Stage().renderer.drawsClipping, isTrue);
  });

  test('no cut: the box is in front of the wall', () async {
    final it = _Stage();
    expect(it.middle(_cut(const ClippingSettings())), 'front');
    expect(await it.picked(_cut(const ClippingSettings())), 'front');
    expect(it.cast(null), 'front');
  });

  test('a plane takes the box away, and the tap goes through it', () async {
    // Mutation: drop the discard in `readSurface` — the box stays red; drop
    // the bind in the pick pass — the pick says 'front'; leave the plane test
    // out of the ray — the ray says 'front'.
    final it = _Stage();
    final clip = ClippingSettings(planes: <ClipPlane>[_behindTheBox]);
    expect(it.middle(_cut(clip)), 'back');
    expect(await it.picked(_cut(clip)), 'back');
    expect(it.cast(clip), 'back');
  });

  test('a plane facing the other way keeps the box', () {
    final it = _Stage();
    final clip = ClippingSettings(
      planes: <ClipPlane>[
        ClipPlane(
          normal: Vector3(0.0, 0.0, 1.0),
          point: const WorldPosition(0.0, 0.0, -6.0),
        ),
      ],
    );
    expect(it.middle(_cut(clip)), 'front');
    expect(it.cast(clip), 'front');
  });

  test('a box kept inside crops to the wall; cut away it notches the box', () {
    final it = _Stage();
    final crop = ClippingSettings(
      box: ClipBox(
        center: const WorldPosition(0.0, 0.0, -8.0),
        halfExtents: Vector3(5.0, 5.0, 1.0),
      ),
    );
    expect(it.middle(_cut(crop)), 'back');
    expect(it.cast(crop), 'back');

    final notch = ClippingSettings(
      box: ClipBox(
        center: const WorldPosition(0.0, 0.0, -4.0),
        halfExtents: Vector3.all(1.5),
        keep: ClipBoxKeep.outside,
      ),
    );
    expect(it.middle(_cut(notch)), 'back');
    expect(it.cast(notch), 'back');
  });

  test('a node that opts out stays whole, in the picture and to the ray', () {
    // Mutation: ignore `clippable` in `_bindClip` — the box goes.
    final it = _Stage();
    it.front.clippable = false;
    final clip = ClippingSettings(planes: <ClipPlane>[_behindTheBox]);
    expect(it.middle(_cut(clip)), 'front');
    expect(it.cast(clip), 'front');
  });

  test('a cut that stops applying leaves no plane bound behind it', () {
    // The block stays bound from one draw to the next; the node kept whole
    // must be handed the block that cuts nothing. Mutation: bind nothing for
    // an uncut node — the wall, drawn after the box, inherits its plane.
    final it = _Stage();
    it.back.clippable = false;
    final clip = ClippingSettings(
      planes: <ClipPlane>[
        ClipPlane(
          normal: Vector3(0.0, 0.0, 1.0),
          point: const WorldPosition(0.0, 0.0, -2.5),
        ),
      ],
    );
    // Keeps z above −2.5: the box goes, the wall is whole by its own say.
    expect(it.middle(_cut(clip)), 'back');
  });

  test('the cut follows the scene origin', () {
    // The cuts are world positions; the scene's space starts where its
    // origin is, and a shift moves every node so the world stays put.
    // Mutation: write the box without subtracting the origin — it lands a
    // kilometre from the models and crops everything away.
    final it = _Stage();
    it.scene.shiftOrigin(const WorldPosition(1000.0, 0.0, 0.0));
    final crop = ClippingSettings(
      box: ClipBox(
        center: const WorldPosition(0.0, 0.0, -8.0),
        halfExtents: Vector3(5.0, 5.0, 1.0),
      ),
    );
    expect(it.middle(_cut(crop)), 'back');
    expect(it.cast(crop), 'back');
  });

  test('the gizmo hook: a plane and a box read from a node', () {
    final handle = SceneNode()
      ..setPosition(0.0, 0.0, -6.0)
      ..setRotation(Quaternion.axisAngle(Vector3(1.0, 0.0, 0.0), -1.5707963));
    final plane = ClipPlane.ofNode(handle);
    expect(plane.normal.z, closeTo(-1.0, 1e-6));
    expect(plane.distanceTo(const WorldPosition(0, 0, -8)), closeTo(2.0, 1e-5));

    final marker = SceneNode()
      ..setPosition(1.0, 2.0, 3.0)
      ..setScale(2.0, 4.0, 6.0);
    final box = ClipBox.ofNode(marker);
    expect(box.halfExtents, Vector3(1.0, 2.0, 3.0));
    expect(box.contains(const WorldPosition(1.9, 3.9, 5.9)), isTrue);
    expect(box.contains(const WorldPosition(2.1, 2.0, 3.0)), isFalse);
  });

  test('the cuts draw as lines for a viewer to show while dragging', () {
    final lines = DebugDraw();
    lines.addClipping(
      ClippingSettings(
        planes: <ClipPlane>[_behindTheBox],
        box: ClipBox(
          center: WorldPosition.origin,
          halfExtents: Vector3.all(1.0),
        ),
      ),
    );
    // A plane is a square and its normal, five lines; a box twelve edges.
    expect(lines.lineCount, 17);
  });
}
