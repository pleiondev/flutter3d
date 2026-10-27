/// What the fallback banner says: the backend by the name it states, and
/// advice that fits where the app runs.
///
///     flutter test test/fallback_notice_test.dart
///
/// **A release web build minifies type names**, so a banner built from
/// `runtimeType` read "Drawing with minified:mz" over a WebGL2 page, and
/// told the browser's user to edit Info.plist. `CpuDevice` stands in here
/// because its `runtimeType` and its `backendName` differ, as a minified
/// type and `'WebGL2'` do.
library;

import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_app/src/view/fallback_notice.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final device = CpuDevice(
    width: 16,
    height: 16,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  tearDownAll(device.dispose);

  test('names the backend by its backendName, not its type', () {
    for (final inBrowser in const [false, true]) {
      final text = fallbackNotice(
        Flutter3dAppLocalizations.english,
        device,
        inBrowser: inBrowser,
      );
      expect(text, startsWith('Drawing with ${device.backendName}:'));
      expect(text, isNot(contains('${device.runtimeType}')));
    }
  });

  test('in a browser, gives a browser advice, not Impeller switches', () {
    final text = fallbackNotice(
      Flutter3dAppLocalizations.english,
      device,
      inBrowser: true,
    );
    expect(text, contains('WebGPU'));
    expect(text, contains('HTTPS'));
    for (final native in const [
      'Impeller',
      'Info.plist',
      'manifest',
      '--enable-impeller',
    ]) {
      expect(text, isNot(contains(native)));
    }
  });

  test('natively, keeps the Impeller advice', () {
    final text = fallbackNotice(
      Flutter3dAppLocalizations.english,
      device,
      inBrowser: false,
    );
    expect(text, contains('Info.plist'));
    expect(text, isNot(contains('HTTPS')));
  });

  test('Russian says the browser advice too', () {
    final text = fallbackNotice(
      Flutter3dAppLocalizations.forLocale(const Locale('ru')),
      device,
      inBrowser: true,
    );
    expect(text, startsWith('Рисует ${device.backendName}:'));
    expect(text, contains('WebGPU'));
    expect(text, isNot(contains('Info.plist')));
  });
}
