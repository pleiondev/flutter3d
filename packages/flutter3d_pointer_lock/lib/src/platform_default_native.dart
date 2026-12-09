import 'pointer_lock_method_channel.dart';
import 'pointer_lock_platform_interface.dart';

/// The pointer capture a build outside the browser gets.
///
/// [MethodChannelPointerLock], whose `isSupported` is a whitelist: macOS,
/// Windows and Linux have a native side and answer true; Android and iOS have
/// one too and answer true only while a mouse is connected; anything else
/// answers false instead of raising `MissingPluginException` at the first
/// call. A game reads that answer and turns the camera with a drag instead.
PointerLockPlatform defaultPointerLockPlatform() => MethodChannelPointerLock();
