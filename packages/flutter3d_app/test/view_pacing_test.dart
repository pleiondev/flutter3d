/// A view hands the pacing it was given to its renderer before each frame:
/// the frames in flight a phone's game asks for, set where the game sets
/// everything else about its view.
///
///     flutter test test/view_pacing_test.dart
library;

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_hardware/testing.dart' show FakeBackend;
import 'package:flutter_test/flutter_test.dart';

Widget _noPresenter(
  GraphicsDevice device,
  TextureHandle frame, {
  BoxFit fit = BoxFit.fill,
  FilterQuality quality = FilterQuality.none,
}) => const SizedBox.expand();

Widget _view(FakeBackend device, ViewSettings view, List<EngineFrame> frames) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox(
        width: 32,
        height: 24,
        child: Flutter3dView(
          device: DeviceSettings(device: device, presenter: _noPresenter),
          view: view,
          onFrame: frames.add,
        ),
      ),
    );

/// Pumps [count] refreshes and answers how many of the frames after them
/// were drawn rather than held.
Future<int> _drawn(
  WidgetTester tester,
  List<EngineFrame> frames,
  int count,
) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(microseconds: 16667));
  }
  return frames
      .map((EngineFrame f) => f.frame.result)
      .whereType<FrameResult>()
      .where((FrameResult r) => !r.held)
      .map((FrameResult r) => r.frame)
      .toSet()
      .length;
}

void main() {
  testWidgets('a view\'s pacing reaches its renderer, and holds frames '
      'sooner with fewer in flight', (tester) async {
    // Mutation: leave `onBeforeDraw` empty in `Flutter3dView`, and the
    // renderer keeps three frames in flight whatever the view asked for.
    final device = FakeBackend()..completesImmediately = false;
    final frames = <EngineFrame>[];
    const pacing = FramePacing(framesInFlight: 1);
    await tester.pumpWidget(
      _view(device, const ViewSettings(pacing: pacing, warmUp: false), frames),
    );
    final drawn = await _drawn(tester, frames, 8);
    expect(frames.last.engine.renderer.pacing, pacing);
    expect(frames.last.engine.renderer.heldFrames, greaterThan(0));
    // One frame in flight behaves as two: the third waits on the first.
    expect(drawn, 2);
  });

  testWidgets('a view without a pacing leaves the renderer\'s own', (
    tester,
  ) async {
    final device = FakeBackend()..completesImmediately = false;
    final frames = <EngineFrame>[];
    await tester.pumpWidget(
      _view(device, const ViewSettings(warmUp: false), frames),
    );
    final drawn = await _drawn(tester, frames, 8);
    expect(frames.last.engine.renderer.pacing, const FramePacing());
    expect(drawn, 3);
  });

  test('the pacing is part of the settings\' equality and copy', () {
    // Mutation: leave `pacing` out of `ViewSettings.==`, and a view rebuilt
    // with another pacing compares equal to the one before.
    ViewSettings at(int frames) =>
        ViewSettings(pacing: FramePacing(framesInFlight: frames));
    expect(at(2), at(2));
    expect(at(2).hashCode, at(2).hashCode);
    expect(at(2), isNot(at(3)));
    expect(at(2), isNot(const ViewSettings()));
    expect(at(2).copyWith().pacing, at(2).pacing);
    expect(at(2).copyWith(clearPacing: true).pacing, isNull);
    expect(
      const ViewSettings().copyWith(pacing: const FramePacing()).pacing,
      const FramePacing(),
    );
  });
}
