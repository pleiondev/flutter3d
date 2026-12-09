/// A registry that opens nothing says, for every backend it tried, why it
/// was rejected — no feature, a limit short, would not start — as values;
/// one that opens something keeps the same report on the device.
///
///     dart test test/device_report_test.dart
library;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:test/test.dart';

const DeviceRequest _bundlesAndFour = DeviceRequest(
  width: 4,
  height: 4,
  requiredFeatures: <DeviceFeature>{DeviceFeature.renderBundles},
  requiredLimits: <String, int>{'maxColorAttachments': 4},
);

/// Three backends that each fall short of [_bundlesAndFour] another way:
/// webgl lacks the feature, impeller will not start, and the cpu fallback
/// has the feature and two colour attachments, not four.
DeviceRegistry<Object> _everyOneShort() => DeviceRegistry<Object>()
  ..addBackend(
    BackendId.cpu,
    (_) async => FakeBackend(
      extraFeatures: <DeviceFeature>[DeviceFeature.renderBundles],
    ),
    asFallback: true,
  )
  ..addBackend(
    BackendId.impeller,
    (_) async => throw const DeviceUnavailableException('no Metal device'),
  )
  ..addBackend(
    BackendId.webgl,
    (_) async => FakeBackend(maxColorAttachments: 8),
  );

Future<DeviceUnavailableException> _refusal(
  Future<GraphicsDevice> Function() open,
) async {
  try {
    await open();
  } on DeviceUnavailableException catch (error) {
    return error;
  }
  fail('the registry opened a device');
}

void main() {
  test('a refusal to open lists every candidate with its reasons', () async {
    // Mutation: drop `report:` from the throw in `_openFirst`, and a
    // support screen has one sentence to parse instead of three candidates.
    // Mutation: add each candidate without `_rejectionsOf(error)`, and every
    // one reads as chosen.
    final error = await _refusal(
      () => _everyOneShort().openFor(_bundlesAndFour),
    );
    final report = error.report!;
    expect(report.candidates.map((DeviceCandidate c) => c.id), <BackendId>[
      BackendId.webgl,
      BackendId.impeller,
      BackendId.cpu,
    ]);
    expect(report.chosen, isNull);
    expect(report.rejected, hasLength(3));

    final [webgl, impeller, cpu] = report.candidates;
    expect(webgl.isFallback, isFalse);
    expect(webgl.rejected.single.kind, RejectionKind.missingFeature);
    expect(webgl.rejected.single.feature, DeviceFeature.renderBundles);
    expect(webgl.rejected.single.reason, 'it has no render-bundles');

    expect(impeller.rejected.single.kind, RejectionKind.refused);
    expect(impeller.rejected.single.reason, 'no Metal device');

    // Mutation: mark no candidate as the fallback, and a report cannot say
    // the software rasteriser was the last resort that also fell short.
    expect(cpu.isFallback, isTrue);
    expect(cpu.rejected.single.kind, RejectionKind.limitShortfall);
    expect(cpu.rejected.single.limit, 'maxColorAttachments');
    expect(cpu.rejected.single.reason, contains('below the 4'));

    expect(error.refusals, hasLength(3));
    expect(report.describe(), contains('webgl rejected: it has no'));
    expect(report.describe(), contains('impeller rejected: no Metal device'));
    expect(report.describe(), contains('cpu (fallback) rejected:'));
  });

  test('every shortfall of one device is its own reason', () async {
    // Mutation: keep only the first shortfall in `rejectionsOf`, and a
    // device short of a feature and a limit is reported short of one.
    final registry = DeviceRegistry<Object>()
      ..addBackend(BackendId.webgl, (_) async => FakeBackend());
    final error = await _refusal(() => registry.openFor(_bundlesAndFour));
    final rejected = error.report!.candidates.single.rejected;
    expect(rejected.map((Rejected r) => r.kind), <RejectionKind>[
      RejectionKind.missingFeature,
      RejectionKind.limitShortfall,
    ]);
  });

  test('a limit no device knows is its own kind', () async {
    // Mutation: report an unknown limit as `limitShortfall`, and a typo in
    // the request reads as a weak GPU.
    final registry = DeviceRegistry<Object>()
      ..addBackend(BackendId.cpu, (_) async => FakeBackend());
    final error = await _refusal(
      () => registry.openFor(
        const DeviceRequest(
          width: 1,
          height: 1,
          requiredLimits: <String, int>{'maxColourAttachments': 1},
        ),
      ),
    );
    final rejected = error.report!.candidates.single.rejected.single;
    expect(rejected.kind, RejectionKind.unknownLimit);
    expect(rejected.limit, 'maxColourAttachments');
  });

  test('a backend that answers another id is rejected for it', () async {
    // Mutation: drop the report from `_openHeld`'s id check, and the
    // candidate reads as a backend that would not start.
    final registry = DeviceRegistry<Object>()
      ..addBackend(BackendId.webgl, (_) async => FakeBackend());
    final error = await _refusal(
      () => registry.openById(
        BackendId.webgl,
        const DeviceRequest(width: 1, height: 1),
      ),
    );
    final candidate = error.report!.candidates.single;
    expect(candidate.id, BackendId.webgl);
    expect(candidate.rejected.single.kind, RejectionKind.wrongBackend);
    expect(candidate.rejected.single.reason, contains('fakebackend'));
  });

  test('a registry with nothing added reports no candidate', () async {
    final error = await _refusal(
      () => DeviceRegistry<Object>().open(width: 1, height: 1),
    );
    expect(error.report!.candidates, isEmpty);
    expect(error.report!.describe(), 'no backend was tried');
  });

  test('a device opened keeps the report, the chosen one last', () async {
    // Mutation: hand `recordBackendChoice` no report, and a diagnostics
    // panel on a fallback device sees no candidate at all.
    final registry = _everyOneShort();
    final device = await registry.openFor(
      const DeviceRequest(
        width: 4,
        height: 4,
        requiredFeatures: <DeviceFeature>{DeviceFeature.renderBundles},
      ),
    );
    final report = BackendChoice.of(device)!.report;
    expect(report.candidates.map((DeviceCandidate c) => c.isChosen), <bool>[
      false,
      false,
      true,
    ]);
    expect(report.chosen!.id, BackendId.cpu);
    expect(report.chosen!.isFallback, isTrue);
    expect(report.rejected.map((DeviceCandidate c) => c.id), <BackendId>[
      BackendId.webgl,
      BackendId.impeller,
    ]);
    expect(report.describe(), endsWith('cpu (fallback) chosen'));
  });

  test('a first backend that starts is the only candidate', () async {
    // Mutation: record the report before the chosen candidate is added, and
    // it says nothing was chosen.
    final registry = DeviceRegistry<Object>()
      ..addBackend(BackendId.cpu, (_) async => FakeBackend());
    final device = await registry.open(width: 1, height: 1);
    final report = BackendChoice.of(device)!.report;
    expect(report.candidates.single.id, BackendId.cpu);
    expect(report.chosen, same(report.candidates.single));
    expect(report.rejected, isEmpty);
  });

  test('checkSatisfiedBy names the one device it held', () {
    // Mutation: throw from `checkSatisfiedBy` without a report, and an
    // opener that checks its own device loses the kinds to `refused`.
    final device = FakeBackend();
    try {
      _bundlesAndFour.checkSatisfiedBy(device);
      fail('the request was satisfied');
    } on DeviceUnavailableException catch (error) {
      final candidate = error.report!.candidates.single;
      expect(candidate.id, device.backendId);
      expect(candidate.rejected, hasLength(2));
      expect(error.refusals, candidate.rejected.map((Rejected r) => r.reason));
    }
  });

  test('an opener that checks its own device keeps the kinds', () async {
    // Mutation: read only `message` in `_rejectionsOf`, and a backend that
    // calls `checkSatisfiedBy` itself is reported as one that would not
    // start.
    final registry = DeviceRegistry<Object>()
      ..addBackend(BackendId.webgpu, (DeviceRequest request) async {
        final device = FakeBackend(maxColorAttachments: 8);
        request.checkSatisfiedBy(device);
        return device;
      });
    final error = await _refusal(() => registry.openFor(_bundlesAndFour));
    final candidate = error.report!.candidates.single;
    expect(candidate.id, BackendId.webgpu);
    expect(candidate.rejected.single.kind, RejectionKind.missingFeature);
  });

  test('the report is what a support report attaches, as JSON', () async {
    // Mutation: leave the feature or the limit out of `Rejected.toJson`,
    // and the attachment says a candidate fell short without saying on
    // what.
    final error = await _refusal(
      () => _everyOneShort().openFor(_bundlesAndFour),
    );
    expect(error.report!.toJson(), <String, Object?>{
      'candidates': <Object?>[
        <String, Object?>{
          'id': 'webgl',
          'fallback': false,
          'chosen': false,
          'rejected': <Object?>[
            <String, Object?>{
              'kind': 'missingFeature',
              'reason': 'it has no render-bundles',
              'feature': 'render-bundles',
            },
          ],
        },
        <String, Object?>{
          'id': 'impeller',
          'fallback': false,
          'chosen': false,
          'rejected': <Object?>[
            <String, Object?>{'kind': 'refused', 'reason': 'no Metal device'},
          ],
        },
        <String, Object?>{
          'id': 'cpu',
          'fallback': true,
          'chosen': false,
          'rejected': <Object?>[
            <String, Object?>{
              'kind': 'limitShortfall',
              'reason': 'maxColorAttachments is 2, below the 4 asked for',
              'limit': 'maxColorAttachments',
            },
          ],
        },
      ],
    });
  });

  test('every kind reads back by its name', () {
    for (final kind in RejectionKind.values) {
      expect(RejectionKind.byName(kind.name), same(kind));
    }
    expect(RejectionKind.byName('nope'), isNull);
  });
}
