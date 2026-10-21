/// A mirror ball between two coloured walls shows each wall on its own side.
///
///     flutter test --platform chrome test/reflection_probe_test.dart
///
/// **The check `supportsRenderToMip` is answered by.** That capability is not a
/// question about attachments; it is a promise that a reflection probe works
/// here, because `ReflectionProbeNode.supportedOn` reads it and a device that
/// says yes is handed a probe to fill. The conformance suite asks the device
/// half — a pass aimed at one face of one level lands there, and its viewport
/// covers that level — and neither of those would notice a probe that captured
/// six views and then convolved them into a chain nobody sampled. So the
/// promise is checked where it is made: through the engine's own renderer,
/// against a room whose reflection has a side to it.
///
/// Direction is what a picture can prove and what nothing else here can. A red
/// wall at +X has to appear on the ball's right and a blue wall at −X on its
/// left; a probe with a face mirrored, a face upside down, two faces
/// transposed, or a chain filtered from the wrong level puts a colour on the
/// wrong side, and every one of those draws a plausible reflection. The
/// software backend asks the same three questions of the same room in
/// `flutter3d/test/cpu_reflection_probe_test.dart`, deliberately: two
/// rasterisers that agree about which side is which agree about the whole face
/// table.
///
/// **Chrome only.** There is no WebGPU on the Dart VM, and a browser without
/// one reports rather than fails — a red line about the machine is not a
/// finding about the code.
@TestOn('browser')
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_webgpu/engine_shaders.dart';
import 'package:flutter3d_webgpu/flutter3d_webgpu_web.dart';
import 'package:flutter_test/flutter_test.dart';

const int _width = 96;
const int _height = 96;

/// How far either side of the centre the ball is sampled.
///
/// The ball's projected radius is about a third of the frame; at seventy per
/// cent of it the surface normal is far enough round for the reflection to have
/// turned towards a wall, and still well inside the silhouette.
const int _offset = 22;

/// A wall at [at], its plane turned by [roll] about z so it faces the ball.
///
/// Unlit, so the colour on it is the colour in it whatever the light does, and
/// both sides drawn, so which way the plane's normal ends up cannot cull it out
/// of a probe face.
MeshNode _wall(
  WebGpuDevice device,
  Vector3 at,
  double roll,
  Vector4 color,
  String name,
) =>
    MeshNode(
        DeviceMesh.upload(device, const PlaneShape().build()),
        RenderMaterial(
          name: name,
          baseColor: _fromSrgb(color),
          lighting: LightingModel.unlit,
          doubleSided: true,
        ),
        name: name,
      )
      ..setPosition(at.x, at.y, at.z)
      ..setScale(6.0, 1.0, 6.0)
      ..setRotation(Quaternion.axisAngle(Vector3(0.0, 0.0, 1.0), roll));

/// The renderer, with the two fallback texels every material needs bound.
Renderer _renderer(WebGpuDevice device) {
  TextureHandle texel(List<int> rgba) {
    final made = device.createTextureFromPixels(
      width: 1,
      height: 1,
      format: TextureFormat.r8g8b8a8UNormInt,
      pixels: ByteData.sublistView(Uint8List.fromList(rgba)),
    );
    return made;
  }

  return Renderer.create(
    device: device,
    fallbackAlbedo: texel(<int>[255, 255, 255, 255]),
    fallbackNormal: texel(<int>[128, 128, 255, 255]),
  );
}

/// What [_room] builds: the device, a renderer over it, the scene, its
/// camera and the mirror ball.
final class _Room {
  const _Room({
    required this.device,
    required this.renderer,
    required this.scene,
    required this.camera,
    required this.ball,
  });

  final WebGpuDevice device;
  final Renderer renderer;
  final Scene scene;
  final CameraNode camera;
  final MeshNode ball;
}

_Room _room(WebGpuDevice device) {
  final scene = Scene()..ambientIntensity = 1.0 * LightNode.legacyUnit;

  final ball = MeshNode(
    DeviceMesh.upload(
      device,
      SphereShape(radius: 1.0, segments: 32, rings: 24).build(),
    ),
    RenderMaterial(
      name: 'mirror',
      baseColor: LinearColor.fromSrgb(1.0, 1.0, 1.0, 1.0),
      metallic: 1.0,
      roughness: 0.0,
      lighting: LightingModel.pbr,
    ),
    name: 'mirror',
  );

  scene
    ..add(ball)
    // A plane faces +Y; a quarter turn about z lays it flat against +X or −X.
    ..add(
      _wall(device, Vector3(4, 0, 0), math.pi / 2, Vector4(1, 0, 0, 1), 'red'),
    )
    ..add(
      _wall(
        device,
        Vector3(-4, 0, 0),
        -math.pi / 2,
        Vector4(0, 0, 1, 1),
        'blue',
      ),
    )
    ..add(
      LightNode(
        type: LightType.directional,
        intensity: 3.0 * LightNode.legacyUnit,
      )..setLocalForward(Vector3(0.0, -1.0, -0.3)),
    )
    ..add(ReflectionProbeNode(faceSize: 32, levels: 2)..excluded.add(ball));

  final camera = CameraNode(
    projection: const PerspectiveProjection(
      fieldOfView: 0.6,
      near: 0.1,
      far: 60.0,
    ),
  )..setPosition(0.0, 0.0, 6.0);
  camera.lookAt(Vector3.zero());
  scene.add(camera);

  return _Room(
    device: device,
    renderer: _renderer(device),
    scene: scene,
    camera: camera,
    ball: ball,
  );
}

Future<Uint8List> _draw(_Room it) async {
  final result = it.renderer.render(
    width: _width,
    height: _height,
    scene: it.scene,
    views: <CameraView>[
      CameraView(
        camera: it.camera,
        clearColor: LinearColor.fromSrgb(0.0, 0.0, 0.0, 1.0),
      ),
    ],
    settings: const RenderSettings(
      shadows: ShadowSettings(enabled: false),
      bloom: BloomSettings(enabled: false),
    ),
  );
  final pixels = await it.device.readback(result.frame);
  return pixels.buffer.asUint8List();
}

List<int> _at(Uint8List pixels, int x, int y) {
  final i = (y * _width + x) * 4;
  return <int>[pixels[i], pixels[i + 1], pixels[i + 2]];
}

/// The device, or null where this browser has no WebGPU.
///
/// **`markTestSkipped` marks a result; it does not stop a body.** This was a
/// `setUp` that called it and returned, leaving a `late` variable unassigned,
/// so on a runner whose headless Chrome offers no adapter every test here ran
/// anyway and died on `LateInitializationError` instead of skipping. Handing
/// back null and letting each test return is what the other suites in this
/// package do, and it is the shape that actually skips.
Future<WebGpuDevice?> _open() async {
  try {
    return await WebGpuDevice.open(
      width: _width,
      height: _height,
      stages: webGpuEngineShaders,
    );
  } on DeviceUnavailableException {
    markTestSkipped('no WebGPU in this browser');
    return null;
  }
}

void main() {
  test('this device offers a probe both halves of what one needs', () async {
    final device = await _open();
    if (device == null) return;
    // The capability under test, asked directly. It is one line and it is the
    // line the two tests below give meaning to: answering true here without
    // them is how a backend hands `ReflectionProbeNode.supportedOn` a yes and
    // gets a black ball instead of a skip.
    expect(device.features.has(DeviceFeature.cubeTextures), isTrue);
    expect(device.features.has(DeviceFeature.renderToMipLevel), isTrue);
    expect(ReflectionProbeNode.supportedOn(device), isTrue);
    device.dispose();
  });

  test(
    'the ball shows the red wall on its right and the blue on its left',
    () async {
      final device = await _open();
      if (device == null) return;
      final it = _room(device);
      final pixels = await _draw(it);

      final center = _at(pixels, _width ~/ 2, _height ~/ 2);
      final right = _at(pixels, _width ~/ 2 + _offset, _height ~/ 2);
      final left = _at(pixels, _width ~/ 2 - _offset, _height ~/ 2);

      expect(
        right[0],
        greaterThan(right[2] + 40),
        reason: 'right is red $right',
      );
      expect(left[2], greaterThan(left[0] + 40), reason: 'left is blue $left');
      // Straight ahead the ball reflects the empty space behind the camera,
      // which is the clear colour: neither wall.
      expect(
        center[0],
        lessThan(40),
        reason: 'centre reflects nothing: $center',
      );
      expect(center[2], lessThan(40));
      device.dispose();
    },
  );

  test('a ball with no probe reflects neither wall', () async {
    // The control, and what says the two colours above came out of the probe
    // rather than out of the room being red on one side. The same scene with
    // the probe taken out is a mirror metal in an empty environment, which is
    // nearly black everywhere.
    final device = await _open();
    if (device == null) return;
    final it = _room(device);
    it.scene.remove(it.scene.probes.single);
    final pixels = await _draw(it);
    final right = _at(pixels, _width ~/ 2 + _offset, _height ~/ 2);
    final left = _at(pixels, _width ~/ 2 - _offset, _height ~/ 2);
    expect(right[0], lessThan(40), reason: 'no red without a probe: $right');
    expect(left[2], lessThan(40), reason: 'no blue without a probe: $left');
    device.dispose();
  });
}

/// A `Vector4` holding a colour sRGB-encoded, as the linear colour it names.
LinearColor _fromSrgb(Vector4 c) => LinearColor.fromSrgb(c.x, c.y, c.z, c.w);
