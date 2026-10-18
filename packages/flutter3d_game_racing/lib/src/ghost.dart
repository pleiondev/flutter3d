import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';

import 'vehicle/vehicle_controller.dart';

/// Writes down where a car was: the engine's [GhostRecorder], told what a
/// car is.
///
/// The one line that knows a vehicle: where it keeps its heading, its
/// position and its own idea of up. A lap is the engine's [GhostTape] and
/// is played back by its [GhostPlayback].
extension GhostOfACar on GhostRecorder {
  /// Records [vehicle]'s place at [time], if enough time has passed.
  void recordVehicle(double time, VehicleController vehicle) => record(
    time,
    position: vehicle.position,
    yaw: vehicle.headingYaw,
    // The middle column of the car's basis is its own up, which is what
    // makes a ghost on a banked corner lean with the road.
    up: vehicle.visualBasis.getColumn(1),
  );
}

/// The lap a tape is, and the document it is kept as.
///
/// **The document's shape lives here rather than in the engine**, and the
/// engine's own genre test is what put it here: `lapTime` and `frames` are the
/// keys already written on players' disks, and `lap` is a word a package with
/// no idea what a race is may not say. A format is a contract with a file, and
/// the file is this game's.
extension GhostDocument on GhostTape {
  /// What the lap took. The reason anybody keeps the tape.
  /// In seconds.
  double get lapSeconds => seconds;

  /// The lap in the shared envelope (`f3d.ghost`, [ghostFormatVersion]),
  /// then `lapTime` and `frames`.
  Map<String, Object?> toJson() => <String, Object?>{
    ...ghostFormat.envelope(),
    'lapTime': seconds,
    'frames': <Map<String, Object?>>[for (final frame in poses) frame.toJson()],
  };
}

/// The version of the lap document this build writes, and the newest it
/// reads.
///
/// Version 1 is the bare `{"version": 1, "lapTime": …, "frames": …}` every
/// lap before 1.0 was kept as; version 2 is the same body in the shared
/// envelope. The body did not change, so the step between them is the
/// identity.
const int ghostFormatVersion = 2;

/// The lap document in the registry: `f3d.ghost`.
const FormatSpec ghostFormat = FormatSpec(
  id: 'f3d.ghost',
  version: ghostFormatVersion,
  suffixes: <String>['.ghost.json'],
  fixture: 'test/fixtures/v<N>/lap.ghost.json',
);

/// Reads a lap back from what was written.
///
/// Forwards compatibility in the one direction that matters: a player's best
/// lap is the thing they would most mind losing to a format change. A lap
/// from before the envelope reads as version 1; one from a newer build, or
/// another format's document, throws a [DocumentFormatException] saying which.
GhostTape ghostTapeFromJson(Map<String, Object?> json) {
  final lap = ghostFormat.read(json, refuse: DocumentFormatException.new);
  return GhostTape(
    seconds: (lap['lapTime']! as num).toDouble(),
    poses: <GhostFrame>[
      for (final frame in lap['frames']! as List<Object?>)
        GhostFrame.fromJson(frame! as Map<String, Object?>),
    ],
  );
}
