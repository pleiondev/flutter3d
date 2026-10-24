/// A genre installed before it has a run to step, compiled as a shipped web
/// build compiles it.
///
///     dart test test/genre_before_run_test.dart
///     dart test -p chrome --dart2js-args=-O4 test/genre_before_run_test.dart
///
/// **The second line is the one that matters.** dart2js at `-O3` and above —
/// and `flutter build web` uses `-O4` — decided that a field declared `S?`
/// in a generic class was never null once something had assigned it a
/// value, and folded away the `run == null` that guarded it. A game builds
/// its loop first and stages its level after, so its genre was installed
/// with no run, the install called the missing run's `publishTo` and threw,
/// and the plugin manager switched the genre off with the reason kept and
/// nothing printed. The race on the site sat at "3" forever and the
/// platformer's clock at 0:00, while every test passed: on the VM, and in
/// the browser at the test runner's default `-O1`.
///
/// So this file is run twice by tool/ci.sh: once with the rest of the
/// package, and once in Chrome at `-O4`. The genre here has the shape that
/// was miscompiled — a `publishEvents` that calls into the run, a run
/// assigned only after the install — so taking out `GenrePlugin`'s `Object?`
/// field brings the failure back at `-O4` and only there.
library;

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:test/test.dart';

/// A run that counts its steps and knows the bus its events go to.
final class _Run {
  int steps = 0;
  EventRegistry? bus;

  Registration publishTo(EventRegistry to) {
    bus = to;
    return Registration(() => bus = null);
  }

  Snapshot save() => Snapshot(<String, Object?>{'steps': steps});

  void restore(Snapshot state) => steps = state.data.integer('steps');
}

final class _Genre extends GenrePlugin<_Run> {
  @override
  PluginManifest get manifest => PluginManifest(
    id: 'test.before_run',
    apiVersion: PluginApiVersion.current,
    touches: PluginTouches.simulation,
  );

  @override
  String get systemName => 'test.step';

  @override
  void stepSimulation(GenreStepContext<_Run> step) {
    final simulation = step.simulation;
    simulation.steps++;
  }

  @override
  Registration? publishEvents(GenrePublishContext<_Run> publish) {
    final simulation = publish.simulation;
    return simulation.publishTo(publish.bus);
  }

  @override
  Snapshot captureSimulation(_Run simulation) => simulation.save();

  @override
  void restoreSimulation(GenreRestoreContext<_Run> restore) {
    final simulation = restore.simulation;
    simulation.restore(restore.state);
  }
}

void main() {
  test('a genre installed before its run is installed, and steps the run '
      'it is given later', () {
    final genre = _Genre();
    final loop = EngineLoop(
      input: InputState(),
      plugins: <Flutter3dPlugin>[genre],
    );
    final status = loop.plugins.statuses.single;
    expect(status.reason, isNull);
    expect(status.enabled, isTrue);

    final run = _Run();
    genre.simulation = run;
    expect(run.bus, isNotNull, reason: "the run's events reach the bus");
    loop.runSteps(3);
    expect(run.steps, 3);
  });

  test('a rewind with the run taken away restores nothing and throws '
      'nothing', () {
    final genre = _Genre();
    final loop = EngineLoop(
      input: InputState(),
      plugins: <Flutter3dPlugin>[genre],
    );
    final run = _Run();
    genre.simulation = run;
    loop.runSteps(2);
    final atTwo = loop.capture();
    genre.simulation = null;
    expect(run.bus, isNull);
    loop.rewindTo(2, state: atTwo);
    expect(loop.step, 2);
  });
}
