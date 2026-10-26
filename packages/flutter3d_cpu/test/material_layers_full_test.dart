/// The full layered model — `PbrLayeredFull`: the clear coat's own normal
/// map, the anisotropy texture and the specular map, which `PbrLayered`
/// keeps and does not draw.
///
///     dart test test/material_layers_full_test.dart
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:test/test.dart';

const int _size = 48;

/// The HDR frame of a sphere drawn with the material [paint] makes on the
/// device, lit by one directional light from the camera's side.
Float32List _render(RenderMaterial Function(CpuDevice device) paint) {
  final device = CpuDevice(
    width: _size,
    height: _size,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final camera = CameraNode()..setPosition(0.0, 0.0, 2.0);
  final light = LightNode(intensity: 3.0 * LightNode.legacyUnit)
    ..setRotationYawPitchRoll(0.3, -0.4, 0.0);
  final scene = Scene()
    ..add(
      MeshNode(
        DeviceMesh.upload(device, const SphereShape().build()),
        paint(device),
      ),
    )
    ..add(light)
    ..add(camera);
  final result = Renderer.create(device: device).render(
    width: _size,
    height: _size,
    scene: scene,
    views: <CameraView>[CameraView(camera: camera)],
    settings: const RenderSettings(
      tonemap: false,
      bloom: BloomSettings(enabled: false),
    ),
  );
  return device.readHdrPixels(result.frame);
}

/// A one-texel texture of [r], [g], [b] and [a], each nought to 255.
TextureHandle _texel(CpuDevice device, int r, int g, int b, [int a = 255]) =>
    device.createTextureFromPixels(
      width: 1,
      height: 1,
      format: TextureFormat.r8g8b8a8UNormInt,
      pixels: ByteData.sublistView(Uint8List.fromList(<int>[r, g, b, a])),
    );

/// A red dielectric with [layers], drawn by [lighting]; black with [black],
/// so all that is left of it is what it reflects.
RenderMaterial _paint(
  LightingModel lighting,
  MaterialExtensions layers, {
  TextureHandle? coatNormalMap,
  TextureHandle? anisotropyMap,
  TextureHandle? specularMap,
  bool black = false,
}) => RenderMaterial(
  lighting: lighting,
  baseColor: black
      ? LinearColor.fromSrgb(0, 0, 0, 1.0)
      : LinearColor.fromSrgb(0.8, 0.05, 0.05, 1.0),
  roughness: 0.4,
  extensions: layers,
  coatNormalMap: coatNormalMap,
  anisotropyMap: anisotropyMap,
  specularMap: specularMap,
);

/// The mean of the green channel, which a red base barely has: what is left
/// is almost all reflection.
double _meanGreen(Float32List hdr) {
  var sum = 0.0;
  for (var i = 1; i < hdr.length; i += 4) {
    sum += hdr[i];
  }
  return sum / (hdr.length / 4);
}

/// The largest difference of any channel of any pixel between [a] and [b].
double _largestChange(Float32List a, Float32List b) {
  var largest = 0.0;
  for (var i = 0; i < a.length; i++) {
    largest = math.max(largest, (a[i] - b[i]).abs());
  }
  return largest;
}

void main() {
  final coated = MaterialExtensions(clearcoat: 1.0, clearcoatRoughness: 0.1);

  test('without its textures it draws what the layered model draws', () {
    // Mutation: read the specular map's colour linear, or leave the coat on
    // a normal the empty map tilts, and the two part.
    final layered = _render((_) => _paint(LightingModel.pbrLayered, coated));
    final full = _render((_) => _paint(LightingModel.pbrLayeredFull, coated));
    expect(_largestChange(layered, full), lessThan(1e-6));
  });

  test('the specular map scales the dielectric reflection', () {
    final plain = MaterialExtensions(specular: 1.0);
    final white = _render(
      (device) => _paint(
        LightingModel.pbrLayeredFull,
        plain,
        specularMap: _texel(device, 255, 255, 255),
        black: true,
      ),
    );
    final none = _render(
      (device) => _paint(
        LightingModel.pbrLayeredFull,
        plain,
        specularMap: _texel(device, 255, 255, 255, 0),
        black: true,
      ),
    );
    final ignored = _render(
      (device) => _paint(
        LightingModel.pbrLayered,
        plain,
        specularMap: _texel(device, 255, 255, 255, 0),
        black: true,
      ),
    );
    final factorNone = _render(
      (_) => _paint(
        LightingModel.pbrLayeredFull,
        MaterialExtensions(specular: 0.0),
        black: true,
      ),
    );
    // Mutation: leave the map's alpha out of the strength, and a black
    // surface whose map says no reflection reflects as a white map's does.
    // A map of nought is a strength of nought.
    expect(_meanGreen(white), greaterThan(_meanGreen(none) + 0.01));
    expect(_largestChange(none, factorNone), lessThan(1e-6));
    // The layered model keeps it undrawn.
    expect(_largestChange(ignored, white), lessThan(1e-6));
  });

  test('the coat normal map tilts the coat, by its scale', () {
    final flat = _render((_) => _paint(LightingModel.pbrLayeredFull, coated));
    // A normal leaning well over towards the tangent.
    final tilted = _render(
      (device) => _paint(
        LightingModel.pbrLayeredFull,
        coated,
        coatNormalMap: _texel(device, 230, 128, 160),
      ),
    );
    final unscaled = _render(
      (device) => _paint(
        LightingModel.pbrLayeredFull,
        MaterialExtensions(
          clearcoat: 1.0,
          clearcoatRoughness: 0.1,
          clearcoatNormalScale: 0.0,
        ),
        coatNormalMap: _texel(device, 230, 128, 160),
      ),
    );
    // Mutation: light the coat on the geometric normal whatever the map, and
    // the tilted coat draws as the flat one.
    expect(_largestChange(flat, tilted), greaterThan(0.05));
    // A scale of nought flattens the map across, leaving a coat whose
    // normal leans only towards the geometric one, which is that normal.
    expect(_largestChange(flat, unscaled), lessThan(1e-3));
  });

  test("the anisotropy texture's blue scales the strength", () {
    final brushed = MaterialExtensions(anisotropyStrength: 1.0);
    final isotropic = _render(
      (_) => _paint(LightingModel.pbrLayeredFull, MaterialExtensions()),
    );
    final stretched = _render(
      (device) => _paint(
        LightingModel.pbrLayeredFull,
        brushed,
        anisotropyMap: _texel(device, 255, 128, 255),
      ),
    );
    final cancelled = _render(
      (device) => _paint(
        LightingModel.pbrLayeredFull,
        brushed,
        anisotropyMap: _texel(device, 255, 128, 0),
      ),
    );
    // Mutation: ignore the texture, and a blue of nought stretches the
    // highlight as far as a full one.
    expect(_largestChange(isotropic, stretched), greaterThan(0.05));
    expect(_largestChange(isotropic, cancelled), lessThan(1e-3));
  });

  test('withLayers hands it out only when asked, for its textures', () {
    final withNormal = MaterialExtensions(
      clearcoat: 1.0,
      clearcoatNormalTexture: const TextureBinding(imageIndex: 0),
    );
    expect(
      LightingModel.pbr.withLayers(withNormal),
      same(LightingModel.pbrLayered),
    );
    expect(
      LightingModel.pbr.withLayers(withNormal, layerTextures: true),
      same(LightingModel.pbrLayeredFull),
    );
    // Nothing for the full stage to draw: the layered model.
    expect(
      LightingModel.pbr.withLayers(
        MaterialExtensions(clearcoat: 1.0),
        layerTextures: true,
      ),
      same(LightingModel.pbrLayered),
    );
    expect(LightingModel.pbrLayeredFull.isLayered, isTrue);
  });
}
