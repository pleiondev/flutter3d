/// `EnvironmentMap.fromHdr`: a Radiance image kept in floats and convolved
/// on the device, so a sun far brighter than its sky stays a sun.
///
///     dart test test/environment_from_hdr_test.dart
///
/// **A mirror and a satin slab facing a sun.** The panorama is a dim sky of
/// a half with a disc two hundred times brighter at its centre, which is
/// −Z. A slab facing −Z, seen from −Z, reflects that direction at its centre
/// pixel: the mirror at the cube's base level, the satin one at a rough
/// level. The eight-bit environment clamps the sun to one; the float one
/// must keep it far past that at both.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show UnsupportedCapabilityException;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _width = 32;
const int _height = 32;

/// A 64 by 32 panorama: a sky of [sky] with a disc of [sun] about the
/// centre, the −Z direction, eleven degrees across.
HdrImage _studio({double sky = 0.5, double sun = 100.0}) {
  const w = 64;
  const h = 32;
  final rgb = Float32List(w * h * 3);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final dx = x + 0.5 - w / 2;
      final dy = y + 0.5 - h / 2;
      final value = dx * dx + dy * dy <= 4.0 ? sun : sky;
      rgb
        ..[(y * w + x) * 3] = value
        ..[(y * w + x) * 3 + 1] = value
        ..[(y * w + x) * 3 + 2] = value;
    }
  }
  return HdrImage(width: w, height: h, rgb: rgb);
}

/// Copies the lit scene out as floats before the composite.
final class _Probe extends RenderNode {
  _Probe(this._device);

  final CpuDevice _device;
  Float32List? last;

  @override
  String get name => 'probe hdr';

  @override
  RenderAnchor get defaultAnchor => RenderAnchor.beforePresent;

  @override
  List<ResourceId> get reads => const <ResourceId>[
    FrameResourceIds.frame,
    FrameResourceIds.hdrColor,
  ];

  @override
  List<ResourceId> get writes => const <ResourceId>[FrameResourceIds.frame];

  @override
  void execute(RenderFrame frame) {
    last = _device.readHdrPixels(
      frame.resources.texture(FrameResourceIds.hdrColor),
    );
    frame.resources.provide(
      FrameResourceIds.frame,
      frame.resources.texture(FrameResourceIds.frame),
    );
  }
}

CpuDevice _device() => CpuDevice(
  width: _width,
  height: _height,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

/// The red of the centre pixel of a white metal slab of [roughness] facing
/// −Z (+Z when [facing] is one), seen from that side, lit by the
/// environment [build] makes on [device] (a new one when null) and nothing
/// else.
double _centre(
  EnvironmentCube Function(CpuDevice device) build, {
  required double roughness,
  CpuDevice? device,
  double facing = -1.0,
}) {
  final on = device ?? _device();
  final slab = MeshNode(
    DeviceMesh.upload(on, CuboidShape(size: Vector3(4.0, 4.0, 0.1)).build()),
    RenderMaterial(
      baseColor: LinearColor.white,
      metallic: 1.0,
      roughness: roughness,
    ),
  );
  final camera = CameraNode()
    ..setPosition(0.0, 0.0, 3.0 * facing)
    ..lookAt(Vector3.zero());
  final cube = build(on);
  final scene = Scene()
    ..add(slab)
    ..add(camera)
    ..defaultLightWhenUnlit = false
    ..ambientIntensity = LightNode.legacyUnit
    ..environment = cube.texture
    ..environmentLevels = cube.levels;
  final probe = _Probe(on);
  Renderer.create(device: on)
    ..renderSteps.addNode(probe)
    ..render(
      width: _width,
      height: _height,
      scene: scene,
      views: <CameraView>[CameraView(camera: camera)],
      settings: RenderSettings(
        tonemap: false,
        bloom: const BloomSettings(enabled: false),
        shadows: const ShadowSettings(enabled: false),
      ),
    );
  final at = ((_height ~/ 2) * _width + _width ~/ 2) * 4;
  return probe.last![at];
}

EnvironmentCube _float(CpuDevice device) =>
    EnvironmentMap.fromHdr(device, _studio(), size: 32, levels: 4);

EnvironmentCube _eightBit(CpuDevice device) {
  final image = _studio();
  return EnvironmentMap.fromPanorama(
    device,
    EnvironmentMap.hdrToRgba8(image),
    width: image.width,
    height: image.height,
    size: 32,
    levels: 4,
  );
}

void main() {
  test('the mirror shows the sun, not white', () {
    // Mutation: upload the faces through `hdrToRgba8` instead. The mirror
    // then shows one, the eight-bit environment's clamp.
    expect(_centre(_eightBit, roughness: 0.0), lessThanOrEqualTo(1.01));
    expect(_centre(_float, roughness: 0.0), greaterThan(20.0));
  });

  test('a satin finish still carries the sun past white', () {
    // A rough level spreads the disc over the lobe, so less of it reaches
    // the centre, but it is light the eight-bit cube threw away.
    final float = _centre(_float, roughness: 0.5);
    final eight = _centre(_eightBit, roughness: 0.5);
    expect(eight, lessThanOrEqualTo(1.01));
    expect(float, greaterThan(eight * 2.0));
  });

  test('the cube is in the device HDR format and says its levels', () {
    final device = _device();
    final cube = EnvironmentMap.fromHdr(device, _studio(), size: 32, levels: 9);
    expect(cube.texture.format, device.hdrColorFormat);
    expect(cube.texture.type, TextureType.textureCube);
    // Trimmed as a probe's chain is: 32 allocates four levels below its base.
    expect(cube.levels, math.max(1, 32.bitLength - 2));
  });

  test('below white it is the eight-bit environment, level for level', () {
    // A panorama the eight bits can hold builds the same cube either way:
    // the same faces, the same lobe at each roughness, so the float cube
    // differs only by the eight-bit rounding. Each level reads a halved
    // copy here and the base there, which a picture with no small bright
    // thing in it cannot tell apart.
    HdrImage gradient() {
      const w = 64;
      const h = 32;
      final rgb = Float32List(w * h * 3);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final at = (y * w + x) * 3;
          rgb
            ..[at] = 0.2 + 0.6 * x / w
            ..[at + 1] = 0.5
            ..[at + 2] = 0.8 - 0.6 * y / h;
        }
      }
      return HdrImage(width: w, height: h, rgb: rgb);
    }

    for (final roughness in <double>[0.0, 0.5, 1.0]) {
      final float = _centre(
        (device) =>
            EnvironmentMap.fromHdr(device, gradient(), size: 16, levels: 3),
        roughness: roughness,
      );
      final eight = _centre((device) {
        final image = gradient();
        return EnvironmentMap.fromPanorama(
          device,
          EnvironmentMap.hdrToRgba8(image),
          width: image.width,
          height: image.height,
          size: 16,
          levels: 3,
        );
      }, roughness: roughness);
      expect(
        float,
        closeTo(eight, eight * 0.06),
        reason: 'roughness $roughness',
      );
    }
  });

  test('refuses what it cannot build, by name', () {
    final device = _device();
    expect(
      () => EnvironmentMap.fromHdr(
        MaskedDevice(
          device,
          disabledFeatures: const <DeviceFeature>[
            DeviceFeature.renderToMipLevel,
          ],
        ),
        _studio(),
      ),
      throwsA(isA<UnsupportedCapabilityException>()),
    );
    expect(
      () => EnvironmentMap.fromHdr(
        device,
        HdrImage(width: 4, height: 2, rgb: Float32List(5)),
      ),
      throwsArgumentError,
    );
    expect(
      () => EnvironmentMap.fromHdr(device, _studio(), levels: 0),
      throwsArgumentError,
    );
  });
  group('fromImageLight', () {
    // A file's own levels: six faces each, decoded by the caller's decoder.
    // Here a face's bytes are its face index and its side, and the decoder
    // paints +Z an sRGB red of 255 and the rest black.
    Future<Rgba8Image?> decode(Uint8List bytes) async {
      if (bytes.length != 2) return null;
      final side = bytes[1];
      final pixels = Uint8List(side * side * 4);
      for (var i = 0; i < side * side; i++) {
        pixels
          ..[i * 4] = bytes[0] == 4 ? 255 : 0
          ..[i * 4 + 3] = 255;
      }
      return Rgba8Image(width: side, height: side, pixels: pixels);
    }

    _Lit document({required int levels, int size = 8}) => _Lit(
      images: <EncodedImage>[
        for (var level = 0; level < levels; level++)
          for (var face = 0; face < 6; face++)
            EncodedImage(
              bytes: Uint8List.fromList(<int>[
                face,
                math.max(1, size >> level),
              ]),
            ),
      ],
      light: ModelImageLight(
        specularImageSize: size,
        specularImages: <List<int>>[
          for (var level = 0; level < levels; level++)
            <int>[for (var face = 0; face < 6; face++) level * 6 + face],
        ],
      ),
    );

    test('the file\'s levels are the chain, read as linear light', () async {
      final device = _device();
      final cube = await EnvironmentMap.fromImageLight(
        device,
        document(levels: 3),
        decodeImage: decode,
      );
      expect(cube.levels, 2);
      expect(cube.texture.format, TextureFormat.r16g16b16a16Float);
      // A mirror facing −Z, seen from −Z, reflects −Z: black. Turned half
      // way round it would see +Z's red; the cube itself is what the file
      // said, so reflect +Z by facing the other way.
      final red = _centre(
        (d) => cube,
        roughness: 0.0,
        device: device,
        facing: 1.0,
      );
      // sRGB 255 is linear one.
      expect(red, closeTo(1.0, 0.05));
    });

    test('a single level is convolved into a chain', () async {
      final cube = await EnvironmentMap.fromImageLight(
        _device(),
        document(levels: 1),
        decodeImage: decode,
      );
      expect(cube.levels, greaterThan(0));
    });

    test('a face of the wrong size is refused by name', () async {
      final lit = document(levels: 2);
      final wrong = _Lit(
        images: <EncodedImage>[
          ...lit.images.take(6),
          for (var face = 0; face < 6; face++)
            EncodedImage(bytes: Uint8List.fromList(<int>[face, 3])),
        ],
        light: lit.imageLights.single,
      );
      await expectLater(
        EnvironmentMap.fromImageLight(_device(), wrong, decodeImage: decode),
        throwsFormatException,
      );
    });
  });
}

/// A document holding [images] and one image-based light, the one its
/// scene names.
final class _Lit extends ModelDocument {
  _Lit({required this.images, required ModelImageLight light})
    : imageLights = <ModelImageLight>[light];

  @override
  final List<EncodedImage> images;

  @override
  final List<ModelImageLight> imageLights;

  @override
  int? get sceneImageLight => 0;

  @override
  List<ModelSurface> get surfaces => const <ModelSurface>[];

  @override
  List<SurfaceMaterial> get materials => const <SurfaceMaterial>[];

  @override
  List<String> get warnings => const <String>[];
}
