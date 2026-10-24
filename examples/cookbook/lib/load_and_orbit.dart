/// Load a glTF and orbit it: drag to turn, pinch or scroll to come closer.
///
///     flutter run -d macos -t lib/load_and_orbit.dart
library;

import 'package:flutter/material.dart';
import 'package:flutter3d_app/flutter3d_app.dart';

void main() => runApp(const MaterialApp(home: LoadAndOrbit()));

/// The robot from the model hub under the sun, on an orbit camera the person
/// turns with a drag and moves in and out with a pinch or the wheel.
class LoadAndOrbit extends StatelessWidget {
  /// Takes nothing: the model path and the camera are fixed in [build].
  const LoadAndOrbit({super.key});

  @override
  Widget build(BuildContext context) => Scene3D(
    children: <Widget>[
      // Turned by a drag, moved in and out by a pinch or the wheel.
      const OrbitCamera3D(distance: 6.0),
      const Light3D.sun(),
      // A model on the hub, by its reference: downloaded once, its hash
      // checked, then read from the device's cache, the network off or on.
      // `flutter3d doctor vendor` copies it into assets_src/ for release.
      Model3D(source: 'hub:78dc9583-8811-4f31-b9de-33c49f928f92@1'),
    ],
  );
}
