/// What a test of code that locks the pointer holds in its place:
/// [ScriptedPointerLock], a platform that grants a capture unless told not
/// to and reports the motion a test moves the mouse by, installed as
/// `PointerLockPlatform.instance`.
///
/// Its own library, so the package's main library ships no stand-in: an
/// app imports `flutter3d_pointer_lock.dart`, its tests this as well.
library;

export 'src/scripted_pointer_lock.dart';
