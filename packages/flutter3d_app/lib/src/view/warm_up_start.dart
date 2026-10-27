/// When a view's warm-up starts: once the view is laid out, or, in a
/// browser, once the first frame of the scene is on the screen.
///
/// **In a browser a post-frame callback runs before the frame is seen.**
/// Flutter's frame there is one `requestAnimationFrame` callback, and the
/// browser composites what it drew only after that callback returns, post-
/// frame callbacks included. A warm-up started from the first laid-out
/// frame's post-frame callback, as it is natively, paid its first slice
/// before the first frame reached the screen, and so delayed it. There it
/// waits for the frame that drew the scene to finish and for the next one
/// to begin, the first moment after the browser has presented, and starts
/// outside that frame's work.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/scheduler.dart';

/// Replaces [warmUpWaitsForPresent]'s answer in a test; null outside one.
@visibleForTesting
bool? debugWarmUpWaitsForPresent;

/// Whether the warm-up waits for the first frame of the scene to be
/// presented ([afterPresented]) rather than starting after the first
/// laid-out frame: in a browser.
bool get warmUpWaitsForPresent => debugWarmUpWaitsForPresent ?? kIsWeb;

/// Runs [then] once the frame in flight, or the next one when none is, has
/// finished and the frame after it has begun: the first moment after the
/// browser put the earlier one on screen. [then] runs in a timer of its
/// own, so none of its work is that frame's.
void afterPresented(void Function() then) {
  final binding = SchedulerBinding.instance;
  binding
    ..addPostFrameCallback((_) {
      binding.scheduleFrameCallback((_) => Timer.run(then));
    })
    ..ensureVisualUpdate();
}
