/// A view that slows down while the device saves its battery, when asked.
///
///     flutter test test/low_power_cadence_test.dart
library;

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_app/testing.dart';
import 'package:flutter3d_hardware/testing.dart' show FakeBackend;
import 'package:flutter_test/flutter_test.dart';

Widget _noPresenter(
  GraphicsDevice device,
  TextureHandle frame, {
  BoxFit fit = BoxFit.fill,
  FilterQuality quality = FilterQuality.none,
}) => const SizedBox.expand();

Widget _view(FakeBackend device, ViewSettings view, List<FrameInfo> frames) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox(
        width: 32,
        height: 24,
        child: Flutter3dView(
          device: DeviceSettings(device: device, presenter: _noPresenter),
          view: view,
          onFrame: (EngineFrame f) => frames.add(f.frame),
        ),
      ),
    );

/// Frames drawn over [count] refreshes of a 60 Hz display.
Future<int> _drawnOver(
  WidgetTester tester,
  List<FrameInfo> frames,
  int count,
) async {
  final before = frames.length;
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(microseconds: 16667));
  }
  return frames.length - before;
}

void main() {
  late DeviceReadings platform;
  late ScriptedDeviceReadings readings;

  setUp(() {
    platform = DeviceReadings.instance;
    readings = ScriptedDeviceReadings();
    DeviceReadings.instance = readings;
  });

  tearDown(() => DeviceReadings.instance = platform);

  testWidgets('Low Power Mode holds the view to its low-power cap', (
    tester,
  ) async {
    // Mutation: leave the low-power cap out of the cadence in `_tick` — the
    // view goes on drawing sixty a second on a phone that asked to save its
    // battery.
    final device = FakeBackend();
    final frames = <FrameInfo>[];
    await tester.pumpWidget(
      _view(
        device,
        const ViewSettings(lowPowerFrameRateCap: 30.0, warmUp: false),
        frames,
      ),
    );
    await tester.pump();
    final full = await _drawnOver(tester, frames, 60);
    expect(full, greaterThanOrEqualTo(58));

    readings.reading = const DeviceReading(lowPower: true);
    final saving = await _drawnOver(tester, frames, 60);
    expect(saving, inInclusiveRange(29, 31));

    readings.reading = const DeviceReading(lowPower: false);
    expect(await _drawnOver(tester, frames, 60), greaterThanOrEqualTo(58));
  });

  testWidgets('the lower of the two caps wins', (tester) async {
    final device = FakeBackend();
    final frames = <FrameInfo>[];
    readings.reading = const DeviceReading(lowPower: true);
    await tester.pumpWidget(
      _view(
        device,
        const ViewSettings(
          frameRateCap: 20.0,
          lowPowerFrameRateCap: 30.0,
          warmUp: false,
        ),
        frames,
      ),
    );
    await tester.pump();
    expect(await _drawnOver(tester, frames, 60), inInclusiveRange(19, 21));
  });

  testWidgets('a view that names no low-power cap never asks the device', (
    tester,
  ) async {
    // Off by default: the platform is not read, and the frame rate does not
    // change under a view written against rc.2.
    final device = FakeBackend();
    final frames = <FrameInfo>[];
    readings.reading = const DeviceReading(lowPower: true);
    await tester.pumpWidget(
      _view(device, const ViewSettings(warmUp: false), frames),
    );
    await tester.pump();
    expect(await _drawnOver(tester, frames, 60), greaterThanOrEqualTo(58));
    expect(readings.samples, 0);
  });

  test('the setting is part of the settings\' equality and copy', () {
    const settings = ViewSettings(lowPowerFrameRateCap: 30.0);
    expect(settings, isNot(const ViewSettings()));
    expect(settings.copyWith().lowPowerFrameRateCap, 30.0);
    expect(
      settings.copyWith(clearLowPowerFrameRateCap: true).lowPowerFrameRateCap,
      isNull,
    );
    expect(
      const ViewSettings().copyWith(lowPowerFrameRateCap: 24.0),
      const ViewSettings(lowPowerFrameRateCap: 24.0),
    );
  });
}
