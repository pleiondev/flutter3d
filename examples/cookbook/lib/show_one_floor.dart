/// Show one floor: a model's parts found by their names, and buttons that
/// show one storey of them alone or all of them again.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';

void main() => runApp(const MaterialApp(home: ShowOneFloor()));

/// The robot's storeys, bottom up, each by how its parts' names begin, as a
/// building's would be by the level its exporter wrote into each name.
const Map<String, List<String>> floors = <String, List<String>>{
  'Legs': <String>['Foot', 'Leg', 'LowerLeg'],
  'Body': <String>['Torso', 'Shoulder', 'Arm', 'Hand'],
  'Head': <String>['Head'],
};

/// The model, once it has loaded.
ModelInstance? robot;

/// Shows the parts of [floor] alone, or every part when it is `All`. A hidden
/// part is neither drawn nor hit by a tap. To hide a storey in one view and
/// keep it in another (a plan beside the 3D), give its parts a `layerMask`
/// bit and leave that bit out of the view's `CameraView.layerMask` instead.
void show(String floor) {
  for (final mesh in robot?.meshes ?? const <MeshNode>[]) {
    final name = mesh.name ?? '';
    mesh.isVisible = floor == 'All' || floors[floor]!.any(name.startsWith);
  }
}

/// The robot with a row of buttons under it, one a storey and one for all.
class ShowOneFloor extends StatelessWidget {
  /// Takes nothing: every part shows until a button is pressed.
  const ShowOneFloor({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Scene3D(
      children: <Widget>[
        const OrbitCamera3D(distance: 6.0),
        const Light3D.sun(),
        Model3D(
          source: 'hub:78dc9583-8811-4f31-b9de-33c49f928f92@1',
          onLoaded: (model) => robot = model,
        ),
      ],
    ),
    bottomNavigationBar: Wrap(
      children: <Widget>[
        for (final floor in <String>['All', ...floors.keys])
          TextButton(onPressed: () => show(floor), child: Text(floor)),
      ],
    ),
  );
}
