/// A label that stands in the scene and turns to face the camera.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';

void main() => runApp(const MaterialApp(home: TextInTheScene()));

/// A box with its name floating above it, drawn in the scene itself rather
/// than over the view: a `TextNode`, set by the platform's text engine with
/// the app's fonts into an atlas, a quarter of a metre tall and turned to the
/// eye. Being in the scene, it is hidden by what stands in front of it and
/// fogged with the rest; `Anchored3D` is the one to use for a Flutter widget.
class TextInTheScene extends StatelessWidget {
  /// Takes nothing: the box and its label are added once the device is open.
  const TextInTheScene({super.key});

  /// Adds the box, then the label once its text is set; the frames before
  /// it draw the box alone.
  Future<void> furnish(Flutter3dEngine engine) async {
    final box = DeviceMesh.upload(engine.device, CuboidShape().build());
    engine.scene.add(MeshNode(box, RenderMaterial()));
    final atlas = TextAtlas(
      device: engine.device,
      rasterizer: const FlutterTextRasterizer(),
    );
    final label = await TextNode.load(
      atlas: atlas,
      text: 'Gearbox',
      size: 0.25,
    );
    engine.scene.add(label..setPosition(0.0, 0.9, 0.0));
  }

  @override
  Widget build(BuildContext context) =>
      Flutter3dView(onCreated: (engine) => furnish(engine).ignore());
}
