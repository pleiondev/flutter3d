/// A `RenderMaterial.polyline` given a segment and a gap draws its segments
/// and gaps, measured in metres along the line, and runs them on at its flow speed by
/// the frame's `MaterialTime`.
///
///     dart test test/polyline_patterned_test.dart
///
/// Measured in rendered pixels on the software device, along the middle row
/// of a line across the frame: the renderer, the time it writes into the
/// pattern and the stage together.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _width = 240;
const int _height = 40;

/// The middle row of a line from x = -3.25 to 2.75 drawn with [material]
/// at [seconds] of the frame's time, one flag a column: drawn or not.
Future<List<bool>> _row(RenderMaterial material, {double seconds = 0}) async {
  final device = CpuDevice(
    width: _width,
    height: _height,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final renderer = Renderer.create(device: device);
  final camera = CameraNode()
    ..setPosition(0, 0, 4)
    ..lookAt(Vector3.zero());
  final scene = Scene()
    ..add(
      MeshNode(
        DeviceMesh.upload(
          device,
          buildPolyline(<Vector3>[
            Vector3(-3.25, 0, 0),
            Vector3(2.75, 0, 0),
          ], width: 6),
        ),
        material,
      ),
    )
    ..add(camera);
  final frame = renderer.render(
    width: _width,
    height: _height,
    scene: scene,
    views: <CameraView>[
      CameraView(camera: camera, clearColor: LinearColor.fromSrgb(0, 0, 0, 1)),
    ],
    settings: const RenderSettings().withExtension(
      MaterialTime.slot,
      MaterialTime(seconds: seconds),
    ),
  );
  final bytes = Uint8List.sublistView(await device.readback(frame.frame));
  final y = _height ~/ 2;
  return <bool>[
    for (var x = 0; x < _width; x++) bytes[(y * _width + x) * 4] > 64,
  ];
}

/// The share of the columns between the first drawn and the last that are
/// drawn.
double _share(List<bool> row) {
  final first = row.indexOf(true);
  final last = row.lastIndexOf(true);
  final span = row.sublist(first, last + 1);
  return span.where((drawn) => drawn).length / span.length;
}

void main() {
  test('a segment and a gap cut the line by its length in metres', () async {
    final solid = await _row(RenderMaterial.polyline());
    final patterned = await _row(
      RenderMaterial.polyline(segment: 0.5, gap: 1.0),
    );
    // Mutation: compare the remainder with the gap rather than the segment, or
    // leave the line on the plain stage, and the share is two thirds or one.
    expect(_share(solid), 1.0);
    // Four segments of half a metre from the first at nought to the last
    // ending at five metres: two metres drawn in five.
    expect(_share(patterned), closeTo(0.4, 0.03));
    // The centre of the frame is 3.25 m along: a quarter into a segment.
    expect(patterned[_width ~/ 2], isTrue);
  });

  test('the segments run on at the flow speed by the frame\'s time', () async {
    final material = RenderMaterial.polyline(
      segment: 0.5,
      gap: 1.0,
      flowSpeed: 0.5,
    );
    // Mutation: bind the pattern without the frame's time in its w, and the
    // pattern stands still.
    final still = await _row(material);
    final second = await _row(material, seconds: 1);
    final period = await _row(material, seconds: 3);
    // Half a metre on, the centre is a quarter into the gap after the segment
    // before it; a whole period on, it is where it started.
    expect(still[_width ~/ 2], isTrue);
    expect(second[_width ~/ 2], isFalse);
    expect(period, still);
    // The time is the renderer's to write: the material keeps its own.
    expect(material.polylinePattern, <double>[0.5, 1.0, 0.5, 0]);
  });

  test('a segment needs a gap, and a solid line keeps its stage', () {
    expect(RenderMaterial.polyline().lighting, same(LightingModel.polyline));
    expect(RenderMaterial.polyline().polylinePattern, isNull);
    expect(
      RenderMaterial.polyline(segment: 1, gap: 2).lighting,
      same(LightingModel.polylinePatterned),
    );
    // Named by its stage, so a saved patterned line reads back as this model.
    expect(
      LightingModels.shipped.named('PolylinePatterned'),
      same(LightingModel.polylinePatterned),
    );
    expect(
      LightingModel.byName('PolylinePatterned'),
      same(LightingModel.polylinePatterned),
    );
    expect(() => RenderMaterial.polyline(segment: 1), throwsArgumentError);
    expect(
      () => RenderMaterial.polyline(segment: -1, gap: 1),
      throwsArgumentError,
    );
  });
}
