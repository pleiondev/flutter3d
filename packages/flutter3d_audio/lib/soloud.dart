/// The SoLoud adapter's one door that names `flutter_soloud`'s own types:
/// [adoptSoLoud], for a game that already holds a SoLoud engine.
///
/// **Outside the engine's semver promise, and inside `flutter_soloud`'s.**
/// A signature here names `SoLoud`, so a major of `flutter_soloud` is a
/// change here; this library follows that package's major, as SUPPORT.md
/// says, and `package:flutter3d_audio/flutter3d_audio.dart` names no
/// `flutter_soloud` type at all.
library;

export 'src/soloud_backend.dart' show adoptSoLoud;
