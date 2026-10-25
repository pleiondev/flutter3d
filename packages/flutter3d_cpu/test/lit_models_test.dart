/// The subsurface, cloth and hair models — D49: each draws what only it
/// draws, through the renderer, its numbers coming in through its slot
/// table (D21).
///
///     dart test test/lit_models_test.dart
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart' show Vector3;

const int _size = 48;

/// The HDR frame of a sphere drawn by [lighting] with [parameters], lit by
/// one directional light travelling along [travel] — towards the camera
/// from behind the sphere is `(0, 0, 1)`, from behind the camera
/// `(0, 0, -1)` — with no ambient.
Float32List _render(
  LightingModel lighting, {
  required Vector3 travel,
  Map<String, List<double>> parameters = const <String, List<double>>{},
  double roughness = 0.5,
  double grey = 0.8,
  double specular = 1.0,
  bool shadows = false,
}) {
  final device = CpuDevice(
    width: _size,
    height: _size,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final camera = CameraNode()..setPosition(0.0, 0.0, 2.0);
  final sphere = MeshNode(
    DeviceMesh.upload(device, const SphereShape().build()),
    RenderMaterial(
      lighting: lighting,
      baseColor: LinearColor.fromSrgb(grey, grey, grey, 1.0),
      roughness: roughness,
      parameters: MaterialParameters.over(<String, Float32List>{
        for (final MapEntry(:key, :value) in parameters.entries)
          key: Float32List.fromList(value),
      }),
    ),
  );
  final light = LightNode(
    intensity: 3.0 * LightNode.legacyUnit,
    castsShadow: shadows,
  )..lookAt(travel);
  final scene = Scene()
    ..add(sphere)
    ..add(camera)
    ..add(light)
    ..ambientIntensity = 0.0;
  final result = Renderer.create(device: device).render(
    width: _size,
    height: _size,
    scene: scene,
    views: <CameraView>[CameraView(camera: camera)],
    settings: RenderSettings(
      tonemap: false,
      bloom: const BloomSettings(enabled: false),
      specular: specular,
    ),
  );
  return device.readHdrPixels(result.frame);
}

/// The mean of channel [channel] over the pixels of the sphere between
/// [from] and [to] of its radius on screen.
double _ring(Float32List hdr, double from, double to, {int channel = 0}) {
  var sum = 0.0;
  var count = 0;
  const center = _size / 2.0;
  const radius = _size * 0.28;
  for (var y = 0; y < _size; y++) {
    for (var x = 0; x < _size; x++) {
      final d = math.sqrt(
        (x + 0.5 - center) * (x + 0.5 - center) +
            (y + 0.5 - center) * (y + 0.5 - center),
      );
      if (d < radius * from || d > radius * to) continue;
      sum += hdr[(y * _size + x) * 4 + channel];
      count++;
    }
  }
  return sum / count;
}

/// The mean of channel [channel] over the whole sphere.
double _sphere(Float32List hdr, {int channel = 0}) =>
    _ring(hdr, 0.0, 1.0, channel: channel);

final Vector3 _fromBehind = Vector3(0.0, 0.0, 1.0);
final Vector3 _fromCamera = Vector3(0.0, 0.0, -1.0);
final Vector3 _fromRight = Vector3(-1.0, 0.0, 0.0);

void main() {
  group('names', () {
    test('a document names each model, in any case', () {
      for (final (word, model) in <(String, LightingModel)>[
        ('subsurface', LightingModel.subsurface),
        ('Cloth', LightingModel.cloth),
        ('HAIR', LightingModel.hair),
        ('terrainLayers', LightingModel.terrainLayers),
        ('grass', LightingModel.grass),
      ]) {
        expect(LightingModels.shipped.named(word), same(model));
        expect(LightingModel.byName(model.name), same(model));
      }
    });

    test('they stay out of the picker list the goldens walk', () {
      for (final model in <LightingModel>[
        LightingModel.subsurface,
        LightingModel.cloth,
        LightingModel.hair,
        LightingModel.terrainLayers,
        LightingModel.grass,
      ]) {
        expect(LightingModel.builtIn, isNot(contains(model)));
      }
    });

    test('an engine table refuses another model under their names', () {
      expect(
        () => LightingModels().add(const LightingModel('Fake', 'Cloth')),
        throwsA(predicate((Object? error) => '$error'.contains('Cloth'))),
      );
    });

    test('each declares its numbers in a block of its own', () {
      expect(
        LightingModel.subsurface.slots.blocks.single.name,
        'SubsurfaceInfo',
      );
      expect(
        LightingModel.subsurface.slots.textures.single.binding,
        'material_thickness',
      );
      expect(LightingModel.cloth.slots.blocks.single.name, 'ClothInfo');
      expect(LightingModel.hair.slots.blocks.single.name, 'HairInfo');
    });
  });

  group('subsurface', () {
    test('a light behind the sphere shines through it', () {
      final pbr = _sphere(_render(LightingModel.pbr, travel: _fromBehind));
      final glow = _sphere(
        _render(LightingModel.subsurface, travel: _fromBehind),
      );
      // Mutation: drop the scattered term and the sphere is as dark as the
      // metal-rough one, lit from behind with no ambient.
      expect(pbr, lessThan(1e-3));
      expect(glow, greaterThan(0.02));
    });

    test('the thickness comes in through the slot table', () {
      final thin = _sphere(
        _render(
          LightingModel.subsurface,
          travel: _fromBehind,
          parameters: <String, List<double>>{
            'thickness': <double>[0.1],
          },
        ),
      );
      final solid = _sphere(
        _render(
          LightingModel.subsurface,
          travel: _fromBehind,
          parameters: <String, List<double>>{
            'thickness': <double>[1.0],
          },
        ),
      );
      expect(solid, lessThan(1e-3));
      expect(thin, greaterThan(0.05));
    });

    // The frame comes back encoded for display, so a tenth of the light in
    // blue reads as about a third.
    test('it comes out in its own colour', () {
      final hdr = _render(
        LightingModel.subsurface,
        travel: _fromBehind,
        parameters: <String, List<double>>{
          'subsurfaceColor': <double>[1.0, 0.2, 0.1],
        },
      );
      expect(
        _sphere(hdr, channel: 0),
        greaterThan(_sphere(hdr, channel: 2) * 2.5),
      );
    });

    test('a thin body glows with the light behind it casting shadows', () {
      final shadowed = _sphere(
        _render(
          LightingModel.subsurface,
          travel: _fromBehind,
          shadows: true,
          parameters: <String, List<double>>{
            'thickness': <double>[0.2],
          },
        ),
      );
      // Mutation: shadow the scattered light in full, as the light in
      // front is, and the sphere's own body puts the glow out.
      expect(shadowed, greaterThan(0.02));
    });

    test('lit from the front it is the metal-rough model and more', () {
      final pbr = _sphere(_render(LightingModel.pbr, travel: _fromCamera));
      final lit = _sphere(
        _render(LightingModel.subsurface, travel: _fromCamera),
      );
      expect(lit, greaterThan(pbr));
      expect(lit, lessThan(pbr * 2.0));
    });
  });

  group('cloth', () {
    test('its sheen holds the rim up where Lambert falls away', () {
      double rim(LightingModel model) {
        final hdr = _render(model, travel: _fromCamera, roughness: 0.6);
        return _ring(hdr, 0.8, 1.0) / _ring(hdr, 0.0, 0.3);
      }

      // Mutation: drop the sheen lobe and the rim falls to Lambert's.
      expect(rim(LightingModel.cloth), greaterThan(rim(LightingModel.lambert)));
    });

    test('the sheen is specular, and the specular setting reaches it', () {
      final on = _ring(
        _render(LightingModel.cloth, travel: _fromCamera),
        0.8,
        1.0,
      );
      final off = _ring(
        _render(LightingModel.cloth, travel: _fromCamera, specular: 0.0),
        0.8,
        1.0,
      );
      expect(on, greaterThan(off * 1.1));
    });

    test('a subsurface colour wraps the light past the terminator', () {
      // Lit from the right: the left half of the sphere faces away.
      double darkSide(Map<String, List<double>> parameters) {
        final hdr = _render(
          LightingModel.cloth,
          travel: _fromRight,
          parameters: parameters,
          specular: 0.0,
        );
        var sum = 0.0;
        for (var y = 20; y < 28; y++) {
          for (var x = 13; x < 22; x++) {
            sum += hdr[(y * _size + x) * 4];
          }
        }
        return sum;
      }

      expect(darkSide(const <String, List<double>>{}), lessThan(1e-3));
      expect(
        darkSide(<String, List<double>>{
          'subsurfaceColor': <double>[0.5, 0.3, 0.3],
        }),
        greaterThan(0.05),
      );
    });
  });

  group('hair', () {
    test('a light behind the hair shines through its edges', () {
      final through = _sphere(_render(LightingModel.hair, travel: _fromBehind));
      final none = _sphere(
        _render(
          LightingModel.hair,
          travel: _fromBehind,
          parameters: <String, List<double>>{
            'transmission': <double>[0.0],
          },
        ),
      );
      expect(through, greaterThan(none + 0.01));
    });

    test('the highlight runs across the strands', () {
      // The sphere's tangents run round it: strands along them light a band
      // across them, strands along the bitangent a band the other way.
      final along = _render(
        LightingModel.hair,
        travel: _fromCamera,
        roughness: 0.4,
      );
      final across = _render(
        LightingModel.hair,
        travel: _fromCamera,
        roughness: 0.4,
        parameters: <String, List<double>>{
          'alongBitangent': <double>[1.0],
        },
      );
      var difference = 0.0;
      for (var i = 0; i < along.length; i += 4) {
        difference += (along[i] - across[i]).abs();
      }
      expect(difference, greaterThan(1.0));
    });

    test('its diffuse wraps a quarter of the way round', () {
      final hdr = _render(
        LightingModel.hair,
        travel: _fromRight,
        specular: 0.0,
        parameters: <String, List<double>>{
          'transmission': <double>[0.0],
        },
      );
      var dark = 0.0;
      for (var y = 20; y < 28; y++) {
        for (var x = 13; x < 22; x++) {
          dark += hdr[(y * _size + x) * 4];
        }
      }
      expect(dark, greaterThan(0.05));
    });
  });
}
