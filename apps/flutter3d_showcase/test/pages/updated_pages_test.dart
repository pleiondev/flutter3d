/// Claims of the pages brought up to 1.0.0-rc.3 that the generated loop in
/// `pages_test.dart` cannot make: an answer that arrives after the frame.
///
///     flutter test test/pages/updated_pages_test.dart
@Tags(['golden', 'skip_very_good_optimization'])
library;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_showcase/pages/view_input/pixel_picking.dart';
import 'package:flutter3d_showcase/src/demo/demo_run.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/page_harness.dart';

void main() {
  test(
    'a pick at the middle of the frame says how far away the ball is',
    () async {
      // Mutation: keep only `pickPixel`, as the page did before. The node comes
      // back, but `lastPick` stays null and there is no depth to read.
      final CpuDevice device = cpuDevice();
      final PixelPickingDemo demo = PixelPickingDemo();
      final DemoRun run = await DemoRun.start(device, demo);
      try {
        run.update(1 / 60);
        run.render(320, 180);
        await Future<void>.delayed(Duration.zero);
        final PickResult? pick = demo.lastPick;
        expect(pick?.node.name, 'ball');
        expect(pick?.depth, isNotNull);
        // The camera stands 3.5 from the ball's centre and the ball's radius
        // is half a unit, so its near face is about 3 away, less the near
        // plane the depth is measured from; the point is on its surface.
        expect(pick!.depth!, closeTo(3.0, 0.1));
        expect(pick.point, isNotNull);
        expect(pick.point!.length, closeTo(0.5, 0.05));
      } finally {
        run.dispose();
      }
    },
  );
}
