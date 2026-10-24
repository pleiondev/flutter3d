/// The lesson beside a laboratory run elsewhere, on the relay's observer
/// path: the viewer asks for the published state, whatever the laboratory
/// runs, and shows its probes' readings over the lesson.
///
///     flutter test test/lesson_observer_test.dart
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_lesson_viewer/main.dart';
import 'package:flutter3d_lesson_viewer/src/lesson_observer.dart';
import 'package:flutter3d_lesson_viewer/src/lesson_theme.dart';
import 'package:flutter3d_lesson_viewer/src/observed_readings.dart';
import 'package:flutter3d_net/flutter3d_net.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';

/// A pendulum's worth of laboratory: one probe reading a swinging angle, on
/// the accurate profile, fed to the party's slot 0.
final class _Lab {
  _Lab(this.party)
    : loop = EngineLoop(
        input: InputState(),
        profile: SimulationProfile.accurate,
      ) {
    loop
      ..addSystem('lab.swing', LoopPhase.physics, (context) {
        _angle = 0.1 * (1.0 - context.dt * loop.step);
      })
      ..probeSamplers.add(
        'lab.angle',
        ProbeSampler.of((_) => Quantity(_angle, Unit.radian)),
      );
    loop.world.set<Probe>(
      loop.world.spawn(),
      Probe(id: 'angle', quantity: 'lab.angle', unit: Unit.radian),
    );
    loop.recorders.add(_recorder);
    feed = ObserverFeed(
      wire: party.wire(0),
      simulation: loop.simulationVersion,
      capture: loop.capture,
    );
  }

  final LoopbackParty party;
  final EngineLoop loop;
  late final ObserverFeed feed;
  final InputTapeRecorder _recorder = InputTapeRecorder(seed: 0);
  double _angle = 0.1;

  void run(int steps) {
    for (var i = 0; i < steps; i++) {
      loop.runSteps(1);
      feed.stepped(_recorder.tape.frames.last, loop.published);
      party.step();
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ObservedLab.parse', () {
    test('reads the relay, the code and the owner', () {
      final lab = ObservedLab.parse(
        'wss://relay.example/?code=K7Q2&owner=t0k3n',
      )!;
      expect(lab.relay, Uri.parse('wss://relay.example/'));
      expect(lab.code, 'K7Q2');
      expect(lab.owner, 't0k3n');
    });

    test('names no laboratory for an empty text or one missing a part', () {
      expect(ObservedLab.parse(''), isNull);
      expect(ObservedLab.parse('wss://relay.example/?code=K7Q2'), isNull);
      expect(ObservedLab.parse('wss://relay.example/?owner=t'), isNull);
    });
  });

  test('the viewer is sent poses and readings, not a tape', () {
    final party = LoopbackParty(2);
    final lab = _Lab(party)..run(1);
    final observer = LessonObserver(party.wire(1));
    addTearDown(observer.close);
    party
      ..step()
      ..step();
    lab.run(3);
    party.step();

    expect(observer.started, isTrue);
    final shown = observer.shown.value!;
    expect(shown.simulation.profile, SimulationProfile.accurate);
    expect(shown.probes.single.probe, 'angle');
    expect(
      shown.probes.single.value.single,
      lab.loop.published.probe('angle')!.value.single,
    );
  });

  testWidgets('the screen shows the laboratory\'s readings over the lesson', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(480, 320)
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    // A tour another test in this process read is cached as a future of
    // that test's zone.
    rootBundle.clear();
    final device = CpuDevice(
      width: 48,
      height: 32,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    addTearDown(device.dispose);
    final party = LoopbackParty(2);
    final lab = _Lab(party)..run(1);

    await tester.pumpWidget(
      MaterialApp(
        home: LessonScreen(
          device: DeviceSettings(device: device),
          observe: () async => party.wire(1),
        ),
      ),
    );
    for (
      var frame = 0;
      frame < 50 && find.byIcon(Icons.arrow_back).evaluate().isEmpty;
      frame++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.text('Waiting for the lab…'), findsOneWidget);

    party
      ..step()
      ..step();
    lab.run(2);
    party.step();
    await tester.pump(const Duration(milliseconds: 16));

    expect(find.textContaining('The lab, at'), findsOneWidget);
    expect(find.textContaining('angle: 0.0'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the readings are one labelled panel at AA contrast', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final shown = ValueNotifier<PublishedState?>(
      PublishedState(
        step: 3,
        seconds: 0.05,
        probes: <ProbeReading>[
          ProbeReading(
            probe: 'angle',
            step: 3,
            value: <double>[0.0998],
            unit: Unit.radian,
          ),
        ],
      ),
    );
    addTearDown(shown.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: LessonTheme.background,
          body: Center(child: ObservedReadings(shown: shown)),
        ),
      ),
    );
    expect(
      find.bySemanticsLabel(RegExp('^Readings from the lab')),
      findsOneWidget,
    );
    expect(find.text('angle: 0.09980 rad'), findsOneWidget);
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    semantics.dispose();
  });
}
