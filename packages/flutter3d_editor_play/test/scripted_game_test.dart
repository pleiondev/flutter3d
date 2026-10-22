/// `ScriptedPlayedGame` keeps the contract the panel reads `FlutterRun` and
/// `AttachedRun` by.
library;

import 'package:flutter3d_editor_play/attach.dart';
import 'package:test/test.dart';

void main() {
  test('starts through starting to running, and stops to stopped', () async {
    final game = ScriptedPlayedGame();
    final states = <PlayState>[];
    game.state.changes.listen(states.add);
    await game.start();
    await game.start();
    expect(await game.hotSwap(), game.swapReply);
    await game.stop();
    await game.start();
    await pumpEventQueue();
    expect(states.map((PlayState s) => s.runtimeType), <Type>[
      PlayStarting,
      PlayRunning,
      PlayStopped,
      PlayStarting,
      PlayRunning,
    ]);
    expect((states[2] as PlayStopped).exitCode, 0);
    await game.close();
  });

  test('a run that cannot start says why and stops at -1', () async {
    // Mutation: leave the refusal out of the console — the panel shows a
    // stopped run with no reason.
    final game = ScriptedPlayedGame()..refusal = 'no flutter on PATH';
    await game.start();
    expect((game.state.value as PlayStopped).exitCode, -1);
    expect(game.console.value, <String>['no flutter on PATH']);
    expect(await game.hotRestart(), isNull);
  });

  test('an attached game is let go of, with the reason', () async {
    final game = ScriptedPlayedGame(ownsTheGame: false);
    await game.start();
    await game.stop();
    expect((game.state.value as PlayStopped).reason, isNotNull);
  });

  test(
    'events are numbered on across runs, and the console is capped',
    () async {
      final game = ScriptedPlayedGame()..post('level.up');
      await game.stop();
      await game.start();
      game.post('player.died', data: <String, Object?>{'at': 3});
      expect(game.events.value.map((PostedEvent e) => e.sequence), <int>[1, 2]);
      for (var i = 0; i <= ScriptedPlayedGame.consoleLimit; i++) {
        game.print('line $i');
      }
      expect(game.console.value, hasLength(ScriptedPlayedGame.consoleLimit));
      expect(game.console.value.first, 'line 1');
    },
  );
}
