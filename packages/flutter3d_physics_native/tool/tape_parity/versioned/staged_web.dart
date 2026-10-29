// What a versioned tape's harness reads in a browser: a file the script
// staged beside it. `flutter test --platform chrome` serves the
// application's `test/` at the root, so the staged files are under
// `/tape_parity/`.
// ignore_for_file: depend_on_referenced_packages
library;

import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

@JS('fetch')
external JSPromise<_Response> _fetch(JSString url);

extension type _Response(JSObject _) implements JSObject {
  external bool get ok;
  external int get status;
  external JSPromise<JSString> text();
  external JSPromise<JSArrayBuffer> arrayBuffer();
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

/// Answers `rootBundle` from the asset bundle the script staged under
/// `/tape_parity/assets/`, until the test ends.
///
/// A browser widget test drops every platform message unanswered (the web
/// engine's test environment ignores them), so `rootBundle.load`, which
/// asks on `flutter/assets`, would wait for ever, raising nothing; on the
/// VM the test binding answers that channel from the built bundle itself.
/// A key the bundle lacks is answered with nothing, as the engine answers
/// it, and `rootBundle` throws for it.
void serveStagedAssets() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMessageHandler('flutter/assets', (ByteData? message) async {
    // The key as the bundle sent it: already a URL's path.
    final key = utf8.decode(Uint8List.sublistView(message!));
    final response = await _fetch('/tape_parity/assets/$key'.toJS).toDart;
    if (!response.ok) return null;
    final bytes = (await response.arrayBuffer().toDart).toDart;
    return ByteData.sublistView(Uint8List.view(bytes));
  });
  addTearDown(() => messenger.setMockMessageHandler('flutter/assets', null));
}

/// Runs the test's clock on until the application's speakers have given
/// up, once its run is over.
///
/// The test page carries no `init_soloud.js`, so opening the speakers
/// waits out flutter_soloud's poll for its module (a hundred times 50 ms)
/// on each of the backend's twenty tries (250 ms apart), some 105 s of the
/// test's clock, before the application plays on silent; a test that ends
/// sooner leaves those timers pending and fails for them. None of it is
/// stepped: the speakers open after the run is handed over.
Future<void> letSpeakersSettle(WidgetTester tester) =>
    tester.pump(const Duration(minutes: 2));
