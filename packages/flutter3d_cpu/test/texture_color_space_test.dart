/// A texture says what its texels mean — `TextureColorSpace`, 41 N1 — and a
/// colour slot decodes it once: from sRGB when it is sRGB, not at all when
/// it is linear light.
///
///     dart test test/texture_color_space_test.dart
///
/// Drawn on the software rasteriser, through the unlit model, so what comes
/// out is the albedo the slot read. A grey of 128 is 0.216 of linear light
/// as sRGB and 0.502 as linear; a linear 55 is the same light as the sRGB
/// 128, which is the comparison that shows the decode happened once.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show LinearColor;
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _size = 16;

CpuDevice _device() => CpuDevice(
  width: _size,
  height: _size,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

Rgba8Image _grey(int level) => Rgba8Image(
  width: 2,
  height: 2,
  pixels: Uint8List.fromList(<int>[
    for (var i = 0; i < 4; i++) ...<int>[level, level, level, 255],
  ]),
);

/// The green of the middle pixel of a wall drawn with [texture] in [slot],
/// unlit, filling the view.
Future<int> _shown(
  CpuDevice device,
  TextureHandle texture, {
  bool emissive = false,
}) async {
  final renderer = Renderer.create(device: device);
  final material = emissive
      ? RenderMaterial(
          name: 'wall',
          baseColor: LinearColor.black,
          emissive: LinearColor.white,
          emissiveTexture: texture,
          lighting: LightingModel.pbr,
        )
      : RenderMaterial(
          name: 'wall',
          albedo: texture,
          lighting: LightingModel.unlit,
        );
  final scene = Scene()
    ..add(
      MeshNode(
        DeviceMesh.upload(
          device,
          CuboidShape(size: Vector3(40.0, 40.0, 0.1)).build(),
        ),
        material,
      ),
    );
  final camera = CameraNode()
    ..setPosition(0.0, 0.0, 3.0)
    ..lookAt(Vector3.zero());
  final frame = renderer.render(
    width: _size,
    height: _size,
    scene: scene,
    views: <CameraView>[CameraView(camera: camera)],
    settings: const RenderSettings(bloom: BloomSettings(enabled: false)),
  );
  final pixels = (await device.readback(frame.frame)).buffer.asUint8List();
  return pixels[((_size ~/ 2) * _size + _size ~/ 2) * 4 + 1];
}

void main() {
  test('a texture nothing assigned is sRGB, and its upload can say', () {
    final device = _device();
    final plain = uploadRgba8(device, _grey(128));
    final linear = uploadRgba8(
      device,
      _grey(128),
      colorSpace: TextureColorSpace.linear,
    );
    expect(TextureColorSpace.of(plain), TextureColorSpace.srgb);
    expect(TextureColorSpace.of(linear), TextureColorSpace.linear);
    // A format whose sampler decodes is linear light by the time it is read.
    final decoding = device.createTextureFromPixels(
      width: 1,
      height: 1,
      format: TextureFormat.r8g8b8a8UNormIntSRGB,
      pixels: ByteData.sublistView(
        Uint8List.fromList(<int>[128, 128, 128, 255]),
      ),
    );
    expect(TextureColorSpace.of(decoding), TextureColorSpace.linear);
    expect(TextureColorSpace.byName('linear'), TextureColorSpace.linear);
    expect(TextureColorSpace.byName('display-p3'), isNull);
  });

  test('a linear base colour is read as it stands, once', () async {
    final device = _device();
    final srgb128 = await _shown(device, uploadRgba8(device, _grey(128)));
    final linear55 = await _shown(
      device,
      uploadRgba8(device, _grey(55), colorSpace: TextureColorSpace.linear),
    );
    final linear128 = await _shown(
      device,
      uploadRgba8(device, _grey(128), colorSpace: TextureColorSpace.linear),
    );
    // Mutation: drop the flag from `emissive.w` (or the shader's test of
    // it), and the linear 128 is decoded as the sRGB one is: the same grey.
    expect(linear128, greaterThan(srgb128 + 40));
    // 55/255 is 0.2157 and sRGB 128 decodes to 0.2158: one light, decoded
    // once each.
    expect((linear55 - srgb128).abs(), lessThanOrEqualTo(2));
  });

  test('an sRGB-format texture is not decoded a second time', () async {
    final device = _device();
    final decoding = device.createTextureFromPixels(
      width: 1,
      height: 1,
      format: TextureFormat.r8g8b8a8UNormIntSRGB,
      pixels: ByteData.sublistView(
        Uint8List.fromList(<int>[128, 128, 128, 255]),
      ),
    );
    final srgb128 = await _shown(device, uploadRgba8(device, _grey(128)));
    expect(
      (await _shown(device, decoding) - srgb128).abs(),
      lessThanOrEqualTo(2),
    );
  });

  test('a linear emissive map is read as it stands, once', () async {
    final device = _device();
    final srgb128 = await _shown(
      device,
      uploadRgba8(device, _grey(128)),
      emissive: true,
    );
    final linear128 = await _shown(
      device,
      uploadRgba8(device, _grey(128), colorSpace: TextureColorSpace.linear),
      emissive: true,
    );
    expect(linear128, greaterThan(srgb128));
  });
}
