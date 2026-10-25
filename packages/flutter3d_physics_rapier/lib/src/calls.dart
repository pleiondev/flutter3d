/// The Rapier library's calls: natively through `dart:ffi`, in the browser
/// the WebAssembly module's, each an address an `int` on both.
library;

export 'calls_native.dart' if (dart.library.js_interop) 'calls_web.dart';
