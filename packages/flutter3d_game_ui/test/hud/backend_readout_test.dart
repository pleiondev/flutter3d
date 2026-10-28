/// Which backend draws the frames and at what quality, for a debug overlay.
///
///     flutter test test/hud/backend_readout_test.dart
library;

import 'package:flutter/material.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_game/flutter3d_game.dart';
import 'package:flutter3d_game_ui/flutter3d_game_ui.dart';
import 'package:flutter_test/flutter_test.dart';

CpuDevice _device() => CpuDevice(
  width: 8,
  height: 8,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

void main() {
  testWidgets('the readout names the backend, the level and the preset', (
    WidgetTester tester,
  ) async {
    // Mutation: print the backend alone and a report from a phone on auto
    // cannot say whether the picture was drawn at low.
    final device = _device();
    final quality = GameQuality(preset: QualityPreset.low);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BackendReadout(device: device, quality: quality),
        ),
      ),
    );
    expect(find.text('GPU'), findsOneWidget);
    expect(
      find.text('${device.backendName} · Low (Low)'),
      findsOneWidget,
    );
  });

  test('without a quality it is the backend, and a dash before a device', () {
    const words = Flutter3dGameLocalizations.english;
    final device = _device();
    expect(
      BackendReadout.wordsFor(words, device, null),
      device.backendName,
    );
    expect(BackendReadout.wordsFor(words, null, null), '—');
    expect(
      BackendReadout.wordsFor(words, device, GameQuality()),
      '${device.backendName} · High (Auto)',
      reason: 'auto starts at the top of a desktop\'s table',
    );
  });
}
