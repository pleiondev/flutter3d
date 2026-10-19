/// What a test of a game built on this package reaches that the game does
/// not: the opener of the device a game's `Model3dComponent`s share.
///
/// **Not for a game.** The main library has no global to change; a test that
/// needs a software device under its components says so here, and puts the
/// opener back when it is done.
library;

import 'package:flutter3d/flutter3d.dart' show BackendOpener, Registration;

import 'src/embed/shared_device.dart';

/// Opens the device each game's `Model3dComponent`s share with [open]
/// rather than `flutter3d_app`'s `openDevice`, until the returned
/// [Registration] is cancelled, which puts back the opener there was
/// before. [open] is a [BackendOpener], handed the `DeviceRequest` every
/// other opener is.
Registration overrideSharedDeviceOpener(BackendOpener open) {
  final before = sharedDeviceOpener;
  sharedDeviceOpener = open;
  return Registration(() => sharedDeviceOpener = before);
}
