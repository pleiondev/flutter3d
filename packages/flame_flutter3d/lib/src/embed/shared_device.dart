/// How a game's shared device is opened for its `Model3dComponent`s: not
/// exported by the package's main library, set only through `testing.dart`.
library;

import 'package:flutter3d/flutter3d.dart'
    show BackendOpener, DeviceRequest, GraphicsDevice;
import 'package:flutter3d_app/flutter3d_app.dart' show openDevice;

/// `flutter3d_app`'s `openDevice`, or what a test put in its place.
BackendOpener sharedDeviceOpener = _openDevice;

Future<GraphicsDevice> _openDevice(DeviceRequest request) =>
    openDevice(width: request.width, height: request.height);
