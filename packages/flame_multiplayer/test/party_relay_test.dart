// A test, not a fixed step: it may time itself and check a result with
// the machine's own math.
// ignore_for_file: flutter3d_lints/step_reads_no_clock

/// N14 over real sockets: a party of four on the relay, rolling back into
/// agreement, a spectator played the settled tape, and the relay saying
/// who left.
///
///     dart test test/party_relay_test.dart
///
/// The relay is `flutter3d_net`'s, compiled once and started for each test.
@TestOn('vm')
library;

import 'package:flame_multiplayer/flame_multiplayer.dart';
import 'package:flutter3d_net/flutter3d_net.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:test/test.dart';

import '../../flutter3d_net/test/relay_process.dart';

List<int> _step(List<int> at, Map<int, Map<String, Object?>> frames) {
  final next = List<int>.of(at);
  for (final MapEntry(:key, :value) in frames.entries) {
    next[key] += (value['dx'] as int?) ?? 0;
  }
  next[0] += next.last % 3;
  return next;
}

int _input(int slot, int n) => ((n * 7 + slot * 13) % 5) - 2;

/// Waits until [ready], failing with [what] if it is not within [limit].
Future<void> _until(
  bool Function() ready,
  String Function() what, {
  Duration limit = const Duration(seconds: 30),
}) async {
  final waited = Stopwatch()..start();
  while (!ready()) {
    if (waited.elapsed > limit) fail('waited $limit for ${what()}');
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}

void main() {
  setUpAll(compileRelay);

  test('a party of four rolls back into agreement over the relay, a spectator '
      'watches it, and a machine leaving is said', () async {
    final relay = await startRelay();
    addTearDown(() => relay.process.kill());
    final base = Uri.parse('ws://127.0.0.1:${relay.port}/');
    final code = 'party-${DateTime.now().microsecondsSinceEpoch}';

    const players = 4;
    final left = <int>[];
    final seats = <PartySeat>[
      for (var i = 0; i < players; i++)
        await joinParty(base, code, size: players, onLeft: left.add),
    ];
    // The relay hands out the slots, in the order the machines came.
    expect(seats.map((s) => s.slot), <int>[0, 1, 2, 3]);
    // A fifth player is turned away; it can watch instead.
    await expectLater(
      joinParty(base, code, timeout: const Duration(seconds: 3)),
      throwsA(anything),
    );

    final settled = List<Map<int, List<int>>>.generate(
      players,
      (_) => <int, List<int>>{},
    );
    final tape = PartyTape<List<int>>(wire: seats[0].wire, encode: (s) => s);
    final machines = <RollbackSession<List<int>>>[];
    for (final seat in seats) {
      var at = List<int>.filled(players, 0);
      var captures = 0;
      machines.add(
        RollbackSession<List<int>>(
          wire: seat.wire,
          players: players,
          captureLocalFrame: () => <String, Object?>{
            'dx': _input(seat.slot, captures++),
          },
          applyAndStep: (step) => at = _step(at, step.frames),
          save: () => List<int>.of(at),
          restore: (state) => at = List<int>.of(state),
          onSettled: (s) {
            settled[seat.slot][s.step + 1] = s.after;
            if (seat.slot == 0) tape.settled(s);
          },
          onMessage: seat.slot == 0 ? tape.hear : null,
        ),
      );
    }

    // Only the host is told the party's owner token, and only with it is a
    // spectator let in.
    expect(seats[0].owner, isNotNull);
    expect(seats.skip(1).map((s) => s.owner), everyElement(isNull));
    // Mutation: let anybody with the code watch, as before 1.0. A stranger
    // who tries five letters hears every frame and speaks to every player.
    await expectLater(
      joinParty(base, code, watching: true),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('takes the token its owner was welcomed with'),
        ),
      ),
    );
    await expectLater(
      joinParty(base, code, watching: true, owner: '${seats[0].owner}x'),
      throwsA(isA<StateError>()),
    );
    final watching = await joinParty(
      base,
      code,
      watching: true,
      owner: seats[0].owner,
    );
    expect(watching.slot, players);
    var watched = <int>[];
    final watcher = PartyTapeWatcher<List<int>>(
      wire: watching.wire,
      decode: (encoded) => List<int>.from(encoded! as List),
      restore: (state) => watched = state,
      applyAndStep: (step) => watched = _step(watched, step.frames),
    );

    // The latest step each machine has heard a frame for, by sender.
    final heard = List<Map<int, int>>.generate(players, (_) => <int, int>{});
    for (final seat in seats) {
      seat.wire.listenFrom((PeerMessage message) {
        if (message.message[PeerWire.engineKey] !=
            RollbackSession.messageKind) {
          return;
        }
        final frames = message.message['frames']! as Map;
        final latest = frames.keys
            .map((key) => int.parse('$key'))
            .fold(
              heard[seat.slot][message.from] ?? -1,
              (int most, int at) => at > most ? at : most,
            );
        heard[seat.slot][message.from] = latest;
      });
    }
    // Whether every machine has the frames of the step its next tick takes
    // out of the window. A step leaves the window settled on whatever it
    // ran on, a guess included, and a guess settled differs between
    // machines by design ([RollbackStats.settledOnGuess]); so the party
    // waits for the relay rather than assuming it is quicker than eight
    // ticks, which a loaded machine's relay is not.
    bool windowHeard() => <bool>[
      for (final (slot, machine) in machines.indexed)
        for (var other = 0; other < players; other++)
          if (other != slot)
            (heard[slot][other] ?? -1) >=
                machine.step - machine.maxRollbackFrames,
    ].every((bool it) => it);

    for (var tick = 0; tick < 240; tick++) {
      await _until(
        windowHeard,
        () => 'the frames of step ${machines[0].step - 8}: heard $heard',
      );
      for (final machine in machines) {
        machine.stepOnce();
      }
      if (tick > 60) {
        watcher
          ..ask()
          ..step();
      }
      // Real sockets: let the messages move.
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }

    // Every machine settled the same states, step for step.
    for (var slot = 1; slot < players; slot++) {
      for (final MapEntry(key: step, value: state) in settled[slot].entries) {
        if (settled[0][step] case final List<int> host) {
          expect(state, host, reason: 'slot $slot, step $step');
        }
      }
    }
    // Mutation: tick on without waiting for the relay — on a loaded
    // machine a step settles on a guess about a frame still on its way.
    // Only the first steps, before any machine's hands can reach them, run
    // on a guess, the same empty one everywhere.
    for (final machine in machines) {
      expect(
        machine.stats.settledOnGuess,
        (players - 1) * machine.inputDelay,
        reason: 'slot ${machine.localSlot}: ${machine.stats}',
      );
      expect(machine.droppedCorrections, 0);
    }
    expect(watcher.next, isNotNull);
    expect(watched, settled[0][watcher.next!]);

    // One goes; the others are told which.
    await seats[2].socket.close();
    await _until(() => left.contains(2), () => 'slot 2 said gone: $left');
    for (final seat in seats) {
      await seat.socket.close();
    }
    await watching.socket.close();
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('strangers asking for a race of four meet in one party, the fifth '
      'starts the next, and two games never mix', () async {
    final relay = await startRelay();
    addTearDown(() => relay.process.kill());
    final base = Uri.parse('ws://127.0.0.1:${relay.port}/');

    final seats = <PartySeat>[
      for (var i = 0; i < 4; i++)
        await findParty(base, game: 'racing/ring', size: 4),
    ];
    // Mutation: a fresh party for every ask, or the slots not handed out
    // in turn — four parties of one, or two machines in one car.
    expect(seats.map((seat) => seat.code).toSet(), hasLength(1));
    expect(seats.map((seat) => seat.slot), <int>[0, 1, 2, 3]);
    expect(seats.map((seat) => seat.size), <int>[4, 4, 4, 4]);
    // Mutation: `full` never said — every machine waits here forever.
    await Future.wait(
      seats.map((seat) => seat.full),
    ).timeout(const Duration(seconds: 5));

    // Mutation: a full party still matched — the fifth lands in a race
    // under way, past its last slot.
    final fifth = await findParty(base, game: 'racing/ring', size: 4);
    expect(fifth.code, isNot(seats.first.code));
    expect(fifth.slot, 0);
    // Mutation: the game left out of the key — the other circuit's
    // player joins the fifth's party.
    final other = await findParty(base, game: 'racing/figure8', size: 4);
    expect(other.code, isNot(fifth.code));
    expect(other.slot, 0);

    // A matched party still takes a friend by its code.
    final friend = await joinParty(base, fifth.code);
    expect(friend.code, fifth.code);
    expect(friend.slot, 1);

    for (final seat in <PartySeat>[...seats, fifth, other, friend]) {
      await seat.socket.close();
    }
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('a party is held to the terms its first player asked for, and '
      'matchmaking never seats strangers on other terms together', () async {
    final relay = await startRelay();
    addTearDown(() => relay.process.kill());
    final base = Uri.parse('ws://127.0.0.1:${relay.port}/');
    final code = 'terms-${DateTime.now().microsecondsSinceEpoch}';

    final host = await joinParty(base, code, terms: 'physics=native');
    // Mutation: terms not compared — the machine on the other physics
    // takes slot one. And without the close read, this waits out the
    // timeout instead of failing with the relay's reason.
    await expectLater(
      joinParty(base, code, terms: 'physics=dart'),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          allOf(contains('"physics=native"'), contains('"physics=dart"')),
        ),
      ),
    );
    final friend = await joinParty(base, code, terms: 'physics=native');
    expect(friend.slot, 1);

    // Mutation: terms left out of the match key — the second stranger
    // lands in the first one's party.
    final native = await findParty(
      base,
      game: 'racing/ring',
      terms: 'physics=native',
    );
    final dart = await findParty(
      base,
      game: 'racing/ring',
      terms: 'physics=dart',
    );
    expect(dart.code, isNot(native.code));
    expect(dart.slot, 0);

    for (final seat in <PartySeat>[host, friend, native, dart]) {
      await seat.socket.close();
    }
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('a party runs one simulation version: a machine on another is told '
      'which to update to, and matchmaking keeps the versions apart', () async {
    final relay = await startRelay();
    addTearDown(() => relay.process.kill());
    final base = Uri.parse('ws://127.0.0.1:${relay.port}/');
    final code = 'simulation-${DateTime.now().microsecondsSinceEpoch}';

    final host = await joinParty(base, code, simulation: _sim(4));
    // Mutation: the simulation version not compared — the older build
    // takes slot one, and the two drift apart a few seconds into the race.
    await expectLater(
      joinParty(base, code, simulation: _sim(3)),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('update to simulation engine 1, racing 4'),
        ),
      ),
    );
    // Mutation: the newer build told to update itself — the reason names
    // the version the party already runs, which is the older one.
    await expectLater(
      joinParty(base, code, simulation: _sim(5)),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains(
            'its players have to update to simulation engine 1, racing 5',
          ),
        ),
      ),
    );
    final friend = await joinParty(base, code, simulation: _sim(4));
    expect(friend.slot, 1);

    // Mutation: the simulation version left out of the match key — the
    // stranger on version 3 lands in the party running 4.
    final newer = await findParty(
      base,
      game: 'racing/ring',
      simulation: _sim(4),
    );
    final older = await findParty(
      base,
      game: 'racing/ring',
      simulation: _sim(3),
    );
    expect(older.code, isNot(newer.code));
    expect(older.slot, 0);
    final same = await findParty(
      base,
      game: 'racing/ring',
      simulation: _sim(4),
    );
    expect(same.code, newer.code);

    for (final seat in <PartySeat>[host, friend, newer, older, same]) {
      await seat.socket.close();
    }
  }, timeout: const Timeout(Duration(minutes: 1)));
}

/// A racing game's simulation at genre version [n], as the relay is asked.
SimulationVersion _sim(int n) =>
    SimulationVersion(genre: 'racing', genreVersion: n);
