import 'package:flutter3d_core/flutter3d_core.dart';

import 'particle_contributor.dart' show ParticleContributor;
import 'particle_system.dart';

/// Reports what [pool] dropped since [reported] into [frame]'s
/// `FrameResult.overflows`, and answers the count to remember for the next
/// frame — since 1.0.0-rc.3.
///
/// The pool's [ParticleSystem.dropped] counts since it was made or last
/// reset; a frame lists only what is new since the frame before, so the
/// first frame after a burst says how many and the next says nothing. A
/// count below [reported] means somebody reset it between the two frames,
/// and all of it is new.
int reportPoolOverflow(
  ContributorFrame frame,
  ParticleSystem pool, {
  required int reported,
}) {
  final dropped = pool.dropped;
  final fresh = dropped >= reported ? dropped - reported : dropped;
  if (fresh > 0) {
    frame.services.reportOverflow(
      ResourceOverflow(
        resource: ParticleContributor.overflowResource,
        capacity: pool.capacity,
        dropped: fresh,
      ),
    );
  }
  return dropped;
}
