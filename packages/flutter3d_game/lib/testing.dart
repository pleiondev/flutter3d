/// What a test of a game reaches for and a game does not: hearing what the
/// game told the tools watching it.
library;

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show Registration;

import 'src/run/game_events.dart';

export 'src/cloud/cloud_save_store.dart' show MemoryCloudSaves;
export 'src/input/mouse_capture.dart' show ScriptedMouseCapture;
export 'src/run/game_events.dart' show ToolEventPoster;

/// Sends everything [postToolEvent] posts to [heard] instead of the VM
/// service, until the returned [Registration] is cancelled, which puts the
/// VM service back.
///
/// ```dart
/// final posted = <String>[];
/// addTearDown(captureToolEvents((kind, data) => posted.add(kind)).cancel);
/// ```
Registration captureToolEvents(ToolEventPoster heard) {
  final before = toolEventCapture;
  toolEventCapture = heard;
  return Registration(() => toolEventCapture = before);
}
