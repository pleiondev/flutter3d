/// The captions a spoken table shows, and the clock that takes them down.
///
///     flutter test test/access/caption_clock_test.dart
library;

import 'package:flutter3d_game/flutter3d_game.dart' show CaptionLog;
import 'package:flutter3d_game_ui/access.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_plugin_api/testing.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Found extends BusEvent {
  const _Found();

  @override
  String get name => 'test.found';
}

final class _Frame extends LoopContext {
  _Frame(this.step);

  @override
  final int step;

  @override
  LoopPhase get phase => LoopPhase.animate;

  @override
  double get dt => 1 / 60;

  @override
  double get realDt => 1 / 60;

  @override
  double get alpha => 0.0;

  @override
  bool get isResimulated => false;

  @override
  void publish(BusEvent event) {}
}

void main() {
  test('a caption goes once its hold is over, with no call from the game', () {
    // Mutation: leave the clock out of `install` and a line said once stays
    // on screen for the rest of the run.
    final log = CaptionLog(holdSteps: 30);
    final plugin = SpokenEvents(
      <Spoken<BusEvent>>[Spoken<_Found>((_) => '[A door opens]')],
      announce: (_) {},
      captions: log,
    );
    final host = PluginTestHost()..install(<Flutter3dPlugin>[plugin]);
    final clock = host.loop.systems['${plugin.id}.captions']!;
    expect(clock.phase, LoopPhase.animate, reason: 'the view\'s, not a step');

    host.events.show(const _Found(), step: 100);
    clock.system(_Frame(100));
    expect(log.lines.single.text, '[A door opens]');

    clock.system(_Frame(129));
    expect(log.lines, hasLength(1));
    clock.system(_Frame(130));
    expect(log.lines, isEmpty);
  });

  test('a table without captions keeps no clock', () {
    final plugin = SpokenEvents(<Spoken<BusEvent>>[], announce: (_) {});
    final host = PluginTestHost()..install(<Flutter3dPlugin>[plugin]);
    expect(host.loop.systems, isEmpty);
  });
}
