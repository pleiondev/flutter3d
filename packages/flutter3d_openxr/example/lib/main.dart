/// A lesson in a headset, through OpenXR.
///
///     flutter run -d <a Quest, an Android XR or a Pico headset>
///
/// The planets of the inner solar system stand in front of the learner, a
/// curved panel of text beside them says what each one is, and the right
/// trigger goes on to the next, with a pulse in the hand. The frame-time
/// report under `doc/pacing/` is measured on this app.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_openxr/flutter3d_openxr.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';

import 'lesson.dart';

void main() => runApp(const LessonApp());

/// The app: one view, driven by the headset.
class LessonApp extends StatefulWidget {
  /// The lesson over the platform's OpenXR runtime, or [session] when given
  /// (a test's).
  const LessonApp({super.key, this.session, this.device});

  /// The session to drive, or null for `OpenXrSession()`.
  final XrSession? session;

  /// The device to draw on, or null for the platform's own.
  final DeviceSettings? device;

  @override
  State<LessonApp> createState() => _LessonAppState();
}

class _LessonAppState extends State<LessonApp> {
  final HeadsetLesson _lesson = HeadsetLesson();
  late final XrSession _session =
      widget.session ??
      OpenXrSession(
        settings: const OpenXrSettings(applicationName: 'flutter3d lesson'),
      );

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Flutter3dView(
      device: widget.device ?? const DeviceSettings(),
      xr: XrSettings(
        session: _session,
        request: const XrSessionRequest(
          optional: <XrCapability>{XrCapability.hands},
        ),
        panels: <XrPanel>[_lesson.panel],
        actions: <String, InputAction<Object>>{
          XrActionSource.sourceId(XrHand.right, XrControl.trigger):
              HeadsetLesson.next,
          XrActionSource.sourceId(XrHand.right, XrControl.pinch):
              HeadsetLesson.next,
        },
      ),
      onCreated: (Flutter3dEngine engine) => _lesson.build(
        engine,
        onStep: (int _) {
          if (_session.capabilities.contains(XrCapability.haptics)) {
            _session.vibrate(
              const XrHaptic(hand: XrHand.right, amplitude: 0.6),
            );
          }
        },
      ),
      view: ViewSettings(
        errorBuilder: (BuildContext context, Flutter3dViewFailure failure) =>
            Center(child: Text('No headset: ${failure.error}')),
      ),
    ),
  );
}
