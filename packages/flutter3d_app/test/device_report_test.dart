/// A view or an `openDevice` that opens nothing says, for every backend it
/// tried, why it was rejected: on the failure an `errorBuilder` shows, in
/// the view's log, and in the line a tester pastes into a support report.
///
///     flutter test test/device_report_test.dart
@TestOn('vm')
library;

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_hardware/testing.dart' show FakeBackend;
import 'package:flutter_test/flutter_test.dart';

/// A registry where nothing opens: webgl's opener holds its device to a
/// feature it lacks, Impeller will not start, and neither will the
/// fallback.
DeviceRegistry _nothingOpens() => DeviceRegistry()
  ..addBackend(
    BackendId.cpu,
    (DeviceRequest _) async =>
        throw const DeviceUnavailableException('no software rasteriser'),
    asFallback: true,
  )
  ..addBackend(
    BackendId.impeller,
    (DeviceRequest _) async =>
        throw const DeviceUnavailableException('Impeller is not enabled'),
  )
  ..addBackend(BackendId.webgl, (DeviceRequest request) async {
    final device = FakeBackend();
    const DeviceRequest(
      width: 1,
      height: 1,
      requiredFeatures: <DeviceFeature>{DeviceFeature.renderBundles},
    ).checkSatisfiedBy(device);
    return device;
  });

void main() {
  testWidgets('the failure a view shows lists every candidate', (tester) async {
    // Mutation: drop `deviceReport` from `Flutter3dViewFailure`, or the
    // report from the registry's throw, and an error screen has the
    // refusals as text alone.
    Flutter3dViewFailure? failed;
    final log = EngineLog();
    final records = <LogRecord>[];
    log.listen(records.add);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 32,
          height: 24,
          child: Flutter3dView(
            log: log,
            device: DeviceSettings(devices: _nothingOpens()),
            view: ViewSettings(
              warmUp: false,
              errorBuilder: (BuildContext context, Flutter3dViewFailure f) {
                failed = f;
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    final report = failed!.deviceReport!;
    expect(report.candidates.map((DeviceCandidate c) => c.id), <BackendId>[
      BackendId.webgl,
      BackendId.impeller,
      BackendId.cpu,
    ]);
    final [webgl, impeller, cpu] = report.candidates;
    expect(webgl.rejected.single.kind, RejectionKind.missingFeature);
    expect(webgl.rejected.single.feature, DeviceFeature.renderBundles);
    expect(impeller.rejected.single.kind, RejectionKind.refused);
    expect(impeller.rejected.single.reason, 'Impeller is not enabled');
    expect(cpu.isFallback, isTrue);
    expect(cpu.rejected.single.kind, RejectionKind.refused);

    // Mutation: log the failure without the report, and a support report
    // built from the view's log says the view did not start but not why
    // each backend was passed over.
    final error = records.singleWhere(
      (LogRecord r) => r.level == LogLevel.error,
    );
    expect(error.message, contains(report.describe()));
  });

  test('a failure that is not a refusal to open has no report', () {
    expect(const Flutter3dViewFailure(error: 'lost').deviceReport, isNull);
    expect(
      const Flutter3dViewFailure(
        error: DeviceUnavailableException('a single backend'),
      ).deviceReport,
      isNull,
    );
  });

  test('openDevice prints every candidate before it rethrows', () async {
    // Mutation: drop `reportDeviceUnavailable` from `openDevice`, and a
    // tester's log says only which backends refused as they were tried.
    final printed = <String>[];
    final saved = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) => printed.add('$message');
    Object? thrown;
    try {
      await openDevice(width: 4, height: 4, registry: _nothingOpens());
    } on DeviceUnavailableException catch (error) {
      thrown = error;
    } finally {
      debugPrint = saved;
    }
    final report = (thrown! as DeviceUnavailableException).report!;
    expect(
      printed.where((String line) => line.contains('no backend opened')),
      <String>['flutter3d_app: no backend opened; ${report.describe()}'],
    );
    expect(
      report.describe(),
      contains('webgl rejected: it has no render-bundles'),
    );
  });
}
