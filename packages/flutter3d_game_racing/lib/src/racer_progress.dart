import 'package:flutter3d_sim/flutter3d_sim.dart';

/// How far round one car has got.
///
/// Everything here is derived from where the car is, once per step, and none of
/// it is stored on the car: a car does not know what a lap is, and the whole
/// point of [RaceMode.freeRoam] is that it still drives when nothing is
/// counting.
final class RacerProgress {
  /// The progress of car [index], at the start of the line with nothing
  /// counted.
  RacerProgress({required this.index});

  /// Which car this belongs to. Nought is the player.
  final int index;

  /// How far along the track, in metres. Wraps at the finish line.
  double s = 0.0;

  /// How many complete laps, counted only when every checkpoint was passed on
  /// the way round.
  int lap = 0;

  /// The checkpoint this car is driving towards.
  int nextCheckpoint = 0;

  /// True while the car has been going the wrong way long enough to mean it.
  bool wrongWay = false;

  /// True while the car is off the racing surface.
  bool offRoad = false;

  /// How far to the side of the centre line the car is, in metres.
  double lateral = 0.0;

  /// How long this lap has taken so far, in simulated seconds.
  double lapSeconds = 0.0;

  /// The quickest completed lap, or null before there is one.
  /// In simulated seconds.
  double? bestLap;

  /// How long the car has been racing.
  /// In simulated seconds.
  double totalSeconds = 0.0;

  /// How long each sector of the current lap took, for the sectors finished.
  ///
  /// **A sector is the stretch between two checkpoints**, which the track
  /// already carries — so this needs nothing authored that a circuit did not
  /// already have. The last entry of a completed lap is the run from the final
  /// checkpoint to the line.
  ///
  /// Cleared when a lap begins. What a driver compares against is
  /// [bestSectors], which is not.
  final List<double> sectorTimes = <double>[];

  /// How long the current slide has been held, in seconds. Zero when straight.
  ///
  /// **A slide is not a mode**, which is what [VehicleController.slipAngle]'s
  /// own doc is about: locking the wheels spends the tyres' grip on stopping
  /// them and the steering keeps turning the nose, so the slide falls out of
  /// the driving. Scoring it is only a matter of reading, which is what this
  /// is — and it is why a drift can be caught, held and driven out of rather
  /// than entered.
  double driftForSeconds = 0.0;

  /// What the current slide is worth so far.
  ///
  /// Grows faster the further sideways and the faster the car is going, which
  /// is the shape every game that scores this uses: a slow slide at a small
  /// angle should be worth almost nothing, or a driver scores by wobbling.
  /// In radian-metres: the slip angle in radians times the metres covered while
  /// sliding.
  double driftScore = 0.0;

  /// The best single slide, and everything scored this session.
  ///
  /// Two numbers because they answer different questions: the best is what a
  /// driver is chasing and the total is what a session was worth. A game that
  /// wants neither reads neither.
  /// Both in radian-metres, as [driftScore] is.
  double bestDrift = 0.0;

  /// Everything scored this session, in radian-metres.
  double totalDrift = 0.0;

  /// The quickest each sector has been driven in, or null before it has been.
  ///
  /// **Per sector rather than per lap, and that is the whole point of having
  /// them.** A lap time says a driver was two tenths off; a sector time says
  /// where. The ghost was unreadable without this: it showed a car ahead or
  /// behind and nothing about which corner lost it.
  ///
  /// Kept across laps and across a whole race, so the comparison is against
  /// the best this driver has managed here rather than against the lap they
  /// happen to be on.
  final List<double?> bestSectors = <double?>[];

  /// The time this car finished at, or null while it is still going.
  /// In simulated seconds since the start.
  double? finishedAt;

  /// Whether this car has crossed the line for the last time, so that
  /// [finishedAt] is set.
  bool get isFinished => finishedAt != null;

  /// Laps and metres together: the number cars are ranked by.
  double progressAlong(double lapLength) => lap * lapLength + s;

  // --- what happened on this step, for a sound or a caption ------------------

  /// How long the lap just completed took.
  /// In simulated seconds.
  double lastLap = 0.0;

  /// What this car has done so far.
  ///
  /// **The step flags are deliberately not here.** They say what happened on
  /// one step, and they are cleared at the top of the next one — a save that
  /// carried them would make a restored race announce a lap, a checkpoint and a
  /// respawn that happened before it was written down. What is saved is the
  /// state; the edges belong to the step that produced them.
  Map<String, Object?> save() => <String, Object?>{
    's': s,
    'lap': lap,
    'nextCheckpoint': nextCheckpoint,
    'wrongWay': wrongWay,
    'offRoad': offRoad,
    'lateral': lateral,
    'lapTime': lapSeconds,
    if (bestLap != null) 'bestLap': bestLap,
    'totalTime': totalSeconds,
    if (finishedAt != null) 'finishedAt': finishedAt,
    'lastLap': lastLap,
  };

  /// Puts back what [save] wrote.
  ///
  /// A missing number reads as nought and a missing flag as false; a missing
  /// [bestLap] or [finishedAt] reads as null, never set.
  void restore(Map<String, Object?> from) {
    s = from.number('s');
    lap = from.integer('lap');
    nextCheckpoint = from.integer('nextCheckpoint');
    wrongWay = from.flag('wrongWay');
    offRoad = from.flag('offRoad');
    lateral = from.number('lateral');
    lapSeconds = from.number('lapTime');
    // Absent means never set, which is not the same as nought: a car with a
    // best lap of zero has driven a perfect lap in no time at all, and every
    // ranking that reads it puts them first for ever.
    bestLap = from['bestLap'] is num ? from.number('bestLap') : null;
    totalSeconds = from.number('totalTime');
    finishedAt = from['finishedAt'] is num ? from.number('finishedAt') : null;
    lastLap = from.number('lastLap');
    clearStepFlags();
  }

  /// Does nothing: what a step did is published as events now, and this car
  /// keeps no flags for one step to clear. Kept so callers that clear each
  /// step still compile.
  void clearStepFlags() {}
}
