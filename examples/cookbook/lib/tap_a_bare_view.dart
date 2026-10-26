/// A tap on a bare view, with no 3D widgets in it, answered with what it hit.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';

void main() => runApp(const MaterialApp(home: TapABareView()));

/// Three named boxes added to the engine's scene by hand, and a line under
/// them that names the one a tap landed on. `Flutter3dView.onTap` casts the
/// tap through the view's camera into the scene it draws, as
/// `Flutter3dEngine.hitTest` does on request; a tap on nothing calls nothing.
class TapABareView extends StatefulWidget {
  /// Takes nothing: the boxes are added once the view has opened its device.
  const TapABareView({super.key});

  @override
  State<TapABareView> createState() => _TapABareViewState();
}

class _TapABareViewState extends State<TapABareView> {
  final camera = CameraNode()
    ..setPosition(0.0, 2.0, 6.0)
    ..lookAt(Vector3.zero());
  String said = 'Tap a box';

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: <Widget>[
      Flutter3dView(
        camera: camera,
        onCreated: (engine) {
          final box = CuboidShape().build();
          final mesh = DeviceMesh.upload(engine.device, box);
          for (final (i, name) in ['left', 'middle', 'right'].indexed) {
            engine.scene.add(
              MeshNode(mesh, RenderMaterial(), name: name)
                ..setPosition((i - 1) * 1.6, 0.0, 0.0),
            );
          }
        },
        onTap: (tap) => setState(() => said = 'The ${tap.hit.node?.name} box'),
      ),
      Align(alignment: Alignment.bottomCenter, child: Text(said)),
    ],
  );
}
