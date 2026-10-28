/// The shell's marks for the newest release, its backend switch and its
/// quality preset.
///
///     flutter test test/release_shell_test.dart
@Tags(['skip_very_good_optimization'])
library;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_showcase/src/catalog/catalog.dart';
import 'package:flutter3d_showcase/src/catalog/release.dart';
import 'package:flutter3d_showcase/src/demo/demo_run.dart';
import 'package:flutter3d_showcase/src/demo/device_holder.dart';
import 'package:flutter3d_showcase/src/demo/quality.dart';
import 'package:flutter3d_showcase/src/registry/registry.dart';
import 'package:flutter3d_showcase/src/shell/app.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/page_harness.dart';

void main() {
  test('the release is the newest version the catalog names', () {
    // Mutation: read only `since`. A release that changed pages and added
    // none would then not be the release the chip names.
    expect(currentRelease, '1.0.0-rc.3');
    expect(shortRelease(currentRelease), 'rc.3');
    expect(shortRelease('0.8.2'), '0.8.2');
    final Set<String> touched = <String>{
      for (final f in touchedIn(currentRelease, kCatalog)) f.id,
    };
    // A page this release changed counts, and one it did not touch does not.
    expect(touched, contains('area-lights'));
    expect(touched, isNot(contains('pbr-lighting')));
    expect(isUpdatedIn(featureNamed('area-lights')!, currentRelease), isTrue);
    expect(isNewIn(featureNamed('area-lights')!, currentRelease), isFalse);
  });

  test('Low lowers what a page asks for and High hands it back as it came', () {
    // Mutation: leave `render` passing the page's settings straight through.
    // The preset would change nothing on any page.
    const RenderSettings asked = RenderSettings(
      shadows: ShadowSettings(resolution: 2048),
    );
    expect(identical(QualityPreset.high.apply(asked), asked), isTrue);
    final RenderSettings low = QualityPreset.low.apply(asked);
    expect(low.renderScale, closeTo(0.6, 1e-9));
    expect(low.shadows.resolution, 512);
    final RenderSettings medium = QualityPreset.medium.apply(asked);
    expect(medium.renderScale, closeTo(0.85, 1e-9));
    expect(medium.shadows.resolution, 2048);
  });

  test('every page is drawn through the preset', () async {
    // Mutation: build `settingsAt` from the page alone. The render scale at
    // Low would stay at the page's one, and the frame drawn at Low would be
    // the frame drawn at High.
    final DemoRun run = await DemoRun.start(
      cpuDevice(),
      kDemos['shadow-settings']!(),
    );
    try {
      run.update(1 / 60);
      expect(run.settingsAt(QualityPreset.high).renderScale, 1.0);
      expect(run.settingsAt(QualityPreset.low).renderScale, closeTo(0.6, 1e-9));
      final FrameResult frame = run.render(
        320,
        180,
        quality: QualityPreset.low,
      );
      run.demo.verify(run.scene, frame);
    } finally {
      run.dispose();
    }
  });

  group('the shell', () {
    Future<DeviceHolder> open(
      WidgetTester tester, {
      List<BackendId> offered = const <BackendId>[BackendId.cpu],
    }) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final DeviceHolder holder = DeviceHolder(
        open: () async => cpuDevice(),
        offered: offered,
        openBackend: (BackendId id) async => cpuDevice(),
      );
      await tester.pumpWidget(ShowcaseApp(holder: holder));
      await tester.pump();
      return holder;
    }

    Future<void> visit(WidgetTester tester, String title) async {
      await tester.tap(find.textContaining(title).first);
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets('the home chip narrows the pages to the release', (
      tester,
    ) async {
      // Mutation: ignore the chip. The PBR page, which this release did not
      // touch, would still be listed.
      await open(tester);
      final Finder chip = find.textContaining('New in rc.3');
      expect(chip, findsOneWidget);
      expect(find.textContaining('PBR metal and rough'), findsWidgets);
      await tester.tap(chip);
      await tester.pump();
      final Finder home = find.byType(ListView).last;
      expect(
        find.descendant(
          of: home,
          matching: find.textContaining('PBR metal and rough'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: home,
          matching: find.textContaining('Rectangle area lights'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a changed page wears the updated badge, others do not', (
      tester,
    ) async {
      // Mutation: drop the badge from the header. The area light page would
      // not say this release changed it.
      await open(tester);
      await visit(tester, 'Rectangle area lights');
      expect(find.text('updated in rc.3'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
      await open(tester);
      await visit(tester, 'PBR metal and rough');
      expect(find.text('updated in rc.3'), findsNothing);
    });

    testWidgets('the header switches backend where there are two', (
      tester,
    ) async {
      // Mutation: show the chip without its menu. Picking another backend
      // would be impossible and the generation would stay 0.
      final DeviceHolder holder = await open(
        tester,
        offered: const <BackendId>[BackendId.impeller, BackendId.cpu],
      );
      await visit(tester, 'PBR metal and rough');
      expect(find.byType(PopupMenuButton<BackendId>), findsOneWidget);
      await tester.tap(find.byType(PopupMenuButton<BackendId>));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('impeller').last);
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      expect(holder.generation, 1);
    });

    testWidgets('one backend, no menu; the quality is picked in the header', (
      tester,
    ) async {
      // Mutation: write the segmented button's choice nowhere. The holder
      // would stay at High, and no page would see Low.
      final DeviceHolder holder = await open(tester);
      await visit(tester, 'PBR metal and rough');
      expect(find.byType(PopupMenuButton<BackendId>), findsNothing);
      await tester.tap(find.text('Low'));
      await tester.pump();
      expect(holder.quality.value, QualityPreset.low);
    });
  });
}
