/// Clothing on a body: a garment rigged to its own copy of the body's
/// skeleton, moved onto the body's joints so it moves as the body does.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';

void main() => runApp(const MaterialApp(home: ClothingOnABody()));

/// Where both come from. The robot is the body, and a second copy of it
/// stands in for a garment's file: its skinned hands are a pair of gloves
/// exported with their own copy of the body's joints, as a garment is.
const String robot = 'hub:78dc9583-8811-4f31-b9de-33c49f928f92@1';

/// What the gloves are made of.
final RenderMaterial cloth = RenderMaterial(baseColor: LinearColor(0, 0.1, 1));

/// The body and the garment, each once it has loaded.
ModelInstance? body, garment;

/// Keeps the body that has loaded, and dresses it if the garment is in.
void bodyLoaded(ModelInstance model) => dress(body = model, garment);

/// Keeps the garment that has loaded, and dresses the body if it is in.
void garmentLoaded(ModelInstance model) => dress(body, garment = model);

/// Dresses [b] in [g] once both have loaded, whichever came first. Each of
/// the garment's skeletons keeps its inverse binds and takes the body's
/// joints of the same names, so the gloves bend with the body's walk and not
/// with their own copy of the joints, which no clip moves.
void dress(ModelInstance? b, ModelInstance? g) {
  if (b == null || g == null) return;
  final worn = {for (final skin in g.skeletons) skin: skin.rebound(b.root)};
  for (final mesh in g.meshes) {
    // The skinned parts are the clothes; the copy's rigid parts stay hidden.
    mesh
      ..isVisible = mesh.skeleton != null
      ..skeleton = worn[mesh.skeleton]
      ..material = cloth;
  }
  // The body's own hands would show through the gloves, so they go.
  for (final mesh in b.meshes) {
    mesh.isVisible = mesh.skeleton == null;
  }
}

/// The robot walking, in blue gloves that walk with it.
class ClothingOnABody extends StatelessWidget {
  /// Takes nothing: the body, the garment and the clip are fixed.
  const ClothingOnABody({super.key});

  @override
  Widget build(BuildContext context) => Scene3D(
    // A new scene loads both again, so neither is left from an old one.
    onCreated: (_) => body = garment = null,
    children: <Widget>[
      const OrbitCamera3D(distance: 6.0),
      const Light3D.sun(),
      Model3D(source: robot, animation: 'Walking', onLoaded: bodyLoaded),
      Model3D(source: robot, onLoaded: garmentLoaded),
    ],
  );
}
