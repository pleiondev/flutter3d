/// What a test of a stereo view holds in place of a head tracker:
/// [ScriptedHeadTracker], which answers the head poses a test scripts.
///
/// Its own library, so the package's main library ships no stand-in: an
/// app imports `flutter3d_stereo.dart`, its tests this as well.
library;

export 'src/head_tracker.dart' show ScriptedHeadTracker;
