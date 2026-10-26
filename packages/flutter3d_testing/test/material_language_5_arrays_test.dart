/// A material of the language's version 5 that reads a uniform array, drawn
/// on the software backend: the colour comes out of the element the index
/// picks, and a draw that writes the array recolours it with nothing
/// recompiled.
///
///     flutter test test/material_language_5_arrays_test.dart
///
/// **The renderer, the binding and the evaluator together.** The language's
/// own tests hold the layout and the element read; here the array goes in
/// through `MaterialParameters` as a level or a game sets it, and comes out
/// as pixels.
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/software.dart' show MaterialProgramStage;
import 'package:flutter3d_core/flutter3d_core.dart'
    show MaterialVariant, describeMaterial, parseMaterial, specializeMaterial;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_cpu/testing.dart';
import 'package:flutter_test/flutter_test.dart';

const int _width = 16;
const int _height = 16;

/// A wall coloured by the element `pick` names out of three.
const String _source = '''
f3dmat 5
material Swatch {
  uniform float pick = 1.0;
  uniform vec3 palette[3] = { vec3(1.0, 0.0, 0.0), vec3(0.0, 1.0, 0.0), vec3(0.0, 0.0, 1.0) };
  fragment { return vec4(palette[pick], 1.0); }
}
''';

/// The centre pixel of a wall drawn with [values] set by name.
Future<List<int>> _centre(Map<String, List<double>> values) async {
  final kit = cpuTestDevice(width: _width, height: _height);
  final device = kit.device;
  final program = specializeMaterial(
    parseMaterial(_source),
    const MaterialVariant('Swatch'),
  );
  final model = describeMaterial(
    program,
  ).lightingModel(label: 'Swatch', shaderName: 'Swatch');
  final scene = Scene()
    ..add(
      MeshNode(
        DeviceMesh.upload(
          device,
          CuboidShape(size: Vector3(20.0, 20.0, 0.1)).build(),
        ),
        RenderMaterial(
          lighting: model,
          parameters: MaterialParameters.of(values, schema: program.schema),
        ),
      ),
    );
  final renderer = Renderer.create(
    device: device,
    fallbackAlbedo: kit.albedo,
    fallbackNormal: kit.normal,
    materials: CpuShaderLibrary(<String, CpuStage>{
      model.shaderName: CpuStage.fragment(MaterialProgramStage(program)),
    }),
  );
  final result = renderer.render(
    width: _width,
    height: _height,
    scene: scene,
    views: <CameraView>[
      CameraView(
        camera: CameraNode(
          projection: const PerspectiveProjection(fieldOfView: 0.9),
        )..setPosition(0.0, 0.0, 3.0),
        clearColor: LinearColor.fromSrgb(0, 0, 0, 1),
      ),
    ],
  );
  final Uint8List pixels = (await device.readback(
    result.frame,
  )).buffer.asUint8List();
  final at = ((_height ~/ 2) * _width + _width ~/ 2) * 4;
  return pixels.sublist(at, at + 3);
}

void main() {
  test('the element the index picks is the colour drawn', () async {
    // Mutation: read the array at its element's width rather than a lane
    // of four an element, and the second element is drawn as a mix of the
    // first's and second's numbers.
    // The tone curve lifts the other channels of a saturated colour, so
    // the element is the channel that leads by far.
    final green = await _centre(const <String, List<double>>{});
    expect(green[1], greaterThan(green[0] + 100));
    expect(green[1], greaterThan(green[2] + 100));
    final blue = await _centre(const <String, List<double>>{
      'pick': <double>[2],
    });
    expect(blue[2], greaterThan(blue[0] + 100));
    expect(blue[2], greaterThan(blue[1] + 100));
  });

  test('a draw writes the array as std140 lays it, and is drawn so', () async {
    final white = await _centre(const <String, List<double>>{
      'palette': <double>[0, 0, 0, 0, 1, 1, 1, 0, 0, 0, 0, 0],
    });
    expect(white, everyElement(greaterThan(200)));
    // A value at the element's own width is refused by the schema, not
    // drawn as numbers out of place.
    expect(
      () => MaterialParameters.of(const <String, List<double>>{
        'palette': <double>[1, 1, 1, 1, 1, 1, 1, 1, 1],
      }, schema: parseMaterial(_source).schema),
      throwsA(isA<MaterialParameterException>()),
    );
  });
}
