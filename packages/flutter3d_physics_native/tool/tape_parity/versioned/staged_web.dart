// What a versioned tape's harness reads in a browser: a file the script
// staged beside it. `flutter test --platform chrome` serves the
// application's `test/` at the root, so the staged files are under
// `/tape_parity/`.
import 'dart:js_interop';

@JS('fetch')
external JSPromise<_Response> _fetch(JSString url);

extension type _Response(JSObject _) implements JSObject {
  external bool get ok;
  external int get status;
  external JSPromise<JSString> text();
}

/// Where the core's WebAssembly module is staged.
const String stagedCoreUrl = '/tape_parity/f3d_physics.wasm';

/// Where Rapier's WebAssembly module is staged.
const String stagedRapierUrl = '/tape_parity/f3d_rapier.wasm';

/// The text of the staged file [name].
Future<String> readStaged(String name) async {
  final url = '/tape_parity/$name';
  final response = await _fetch(url.toJS).toDart;
  if (!response.ok) {
    throw StateError(
      'fetching $url: HTTP ${response.status}; run '
      'tool/digest_platforms.sh versioned',
    );
  }
  return (await response.text().toDart).toDart;
}
