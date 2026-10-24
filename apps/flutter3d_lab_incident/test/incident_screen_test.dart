/// The incident's screen on a device that draws nothing: the view opens on
/// the device it is handed, the panel goes into the scene, and the buttons
/// step through the named moments from the one a link opened at.
///
///     flutter test test/incident_screen_test.dart
@TestOn('vm')
library;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_hardware/testing.dart' show FakeBackend;
import 'package:flutter3d_lab_incident/main.dart';
import 'package:flutter3d_lab_incident/src/incident_scenario.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shows nothing: there is no backend to present a fake's frame.
Widget _noPresenter(
  GraphicsDevice device,
  TextureHandle frame, {
  BoxFit fit = BoxFit.fill,
  FilterQuality quality = FilterQuality.none,
}) => const SizedBox.expand();

void main() {
  testWidgets('the view opens on the device it is handed, builds its '
      'scene, and the buttons walk the moments', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: IncidentScreen(
          device: DeviceSettings(
            device: FakeBackend(),
            presenter: _noPresenter,
          ),
          moment: spindleOverheatMoments.length - 1,
        ),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    // The device opened and the scene was built: the placeholder is gone,
    // and nothing said the view did not start.
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(DidNotStart), findsNothing);
    expect(tester.takeException(), isNull);

    // Opened at the last moment, as a link asks.
    expect(tester.widget<IconButton>(_button('Next moment')).onPressed, isNull);
    await tester.tap(_button('Previous moment'));
    await tester.pump();
    expect(
      tester.widget<IconButton>(_button('Next moment')).onPressed,
      isNotNull,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

Finder _button(String tooltip) => find.ancestor(
  of: find.byTooltip(tooltip),
  matching: find.byType(IconButton),
);
