/// Colour by data: a value at every vertex looked up in a colour table, and
/// the frame showing the table's colours rather than a lit surface's.
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';

void main() => runApp(const MaterialApp(home: ColourByData()));

/// The ends of the table, in degrees Celsius.
const double lo = 20.0, hi = 80.0;

/// The colour of [lo], then of [hi], as sRGB bytes.
const List<int> blue = <int>[40, 70, 220, 255], red = <int>[230, 50, 30, 255];

/// A plate twenty degrees a metre warmer to the right, each vertex's
/// temperature written as its coordinate on a table of two texels, [blue] and
/// [red]. Their centres are at a quarter and three quarters, so a value at
/// [lo] or [hi] is that texel's colour and not a blend; beyond, it is clamped.
MeshData plate() {
  final mesh = const PlaneShape(width: 40, depth: 40, widthSegments: 80);
  final data = mesh.build(), u = data.layout.floatOffsetOf('texcoord');
  for (var v = 0; v < data.vertexCount; v++) {
    final at = v * data.layout.floatsPerVertex;
    final t = (50.0 + 20.0 * data.vertices[at] - lo) / (hi - lo);
    data.vertices[at + u] = 0.25 + 0.5 * t.clamp(0.0, 1.0);
  }
  return data;
}

/// The plate stood up before the view's camera, under an unlit material that
/// draws the table, with settings for measurement, so neither exposure nor
/// tone mapping moves a colour.
class ColourByData extends StatelessWidget {
  /// Takes nothing: the plate and the table are built once the device opens.
  const ColourByData({super.key});

  @override
  Widget build(BuildContext context) => Flutter3dView(
    view: ViewSettings(settings: const RenderSettings().forMeasurement()),
    onCreated: (engine) {
      final lut = engine.device.createTextureFromPixels(
        width: 2,
        height: 1,
        format: TextureFormat.r8g8b8a8UNormInt,
        pixels: Uint8List.fromList(blue + red).buffer.asByteData(),
      );
      engine.scene.add(
        MeshNode(
          DeviceMesh.upload(engine.device, plate()),
          RenderMaterial(lighting: LightingModel.unlit, albedo: lut),
        )..setRotationYawPitchRoll(0.0, 1.5708, 0.0),
      );
    },
  );
}
