/// A view that hands its frames and the device's heat to the quality
/// controller it was given, and draws at the row that controller chose.
///
///     flutter test test/view_quality_test.dart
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

/// A policy that writes down what it was told and answers [pick].
final class _Spy extends QualityPolicy {
  _Spy({this.pick});

  final int? pick;
  final List<double?> pressures = <double?>[];
  final List<int> micros = <int>[];

  @override
  int? choose(QualityContext context) {
    pressures.add(context.thermalPressure);
    micros.add(context.micros);
    return pick;
  }
}

Future<void> _frames(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(microseconds: 16667));
  }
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

  testWidgets('every frame drawn reaches the controller with the device\'s '
      'heat', (tester) async {
    // Mutation: leave `_recordQuality` out of `onFrameDrawn`, and the
    // controller never hears a frame, so a phone that warms keeps drawing
    // the row it started at until the system throttles it.
    final spy = _Spy();
    final quality = AdaptiveQuality(
      QualityTable.of(DeviceClass.phone),
      settings: const AdaptiveQualitySettings(enabled: true),
      policy: spy,
    );
    final frames = <FrameInfo>[];
    await tester.pumpWidget(
      _view(
        FakeBackend(),
        ViewSettings(quality: quality, warmUp: false),
        frames,
      ),
    );
    await _frames(tester, 4);
    expect(spy.pressures, isNotEmpty);
    expect(spy.pressures, everyElement(isNull));

    readings.reading = const DeviceReading(thermal: ThermalState.serious);
    await _frames(tester, 3);
    expect(spy.pressures.last, ThermalState.serious.headroom);
    readings.reading = const DeviceReading(headroom: 0.8);
    await _frames(tester, 3);
    expect(spy.pressures.last, 0.8);
    expect(spy.micros, everyElement(greaterThanOrEqualTo(0)));
  });

  testWidgets('the frame is drawn at the row the controller chose', (
    tester,
  ) async {
    // Mutation: draw `widget.view.settings` without `AdaptiveQuality.apply`,
    // and the controller's choice changes nothing on the screen.
    final table = QualityTable.of(DeviceClass.phone);
    final small = table.rows.indexWhere(
      (QualityRow row) => row.setting.renderScale <= 0.75,
    );
    expect(small, greaterThan(0));
    final quality = AdaptiveQuality(
      table,
      settings: const AdaptiveQualitySettings(enabled: true),
      policy: _Spy(pick: small),
    );
    final frames = <FrameInfo>[];
    await tester.pumpWidget(
      _view(
        FakeBackend(),
        ViewSettings(quality: quality, warmUp: false),
        frames,
      ),
    );
    await _frames(tester, 4);
    final drawn = frames
        .map((FrameInfo f) => f.result?.frame.width)
        .whereType<int>()
        .toList();
    expect(drawn.first, greaterThan(drawn.last));
    expect(quality.index, small);
  });

  testWidgets('a view without a controller never reads the device for it', (
    tester,
  ) async {
    final frames = <FrameInfo>[];
    await tester.pumpWidget(
      _view(FakeBackend(), const ViewSettings(warmUp: false), frames),
    );
    await _frames(tester, 4);
    expect(frames, isNotEmpty);
    expect(readings.samples, 0);
  });

  test('the controller is part of the settings\' equality and copy', () {
    final quality = AdaptiveQuality(QualityTable.of(DeviceClass.phone));
    final settings = ViewSettings(quality: quality);
    expect(settings, isNot(const ViewSettings()));
    expect(settings, ViewSettings(quality: quality));
    expect(settings.copyWith().quality, same(quality));
    expect(settings.copyWith(clearQuality: true).quality, isNull);
  });
}
