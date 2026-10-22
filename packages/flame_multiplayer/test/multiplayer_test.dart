/// The four ways two machines share a game, each over a `LoopbackTransport`
/// that is late and, where the way allows it, loses messages.
///
///     dart test
library;

import 'dart:convert';

import 'package:flame_multiplayer/flame_multiplayer.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:test/test.dart';

/// A game's simulation at genre version [n].
SimulationVersion _sim(int n) =>
    SimulationVersion(genre: 'walk', genreVersion: n);

/// A game small enough to read and still worth rolling back: two players
/// walking along a line, each by what their hands say, and a shared counter
/// every step adds both positions to — so a wrong guess about either hand
/// shows in the sum from then on.
final class _Walk {
  final List<int> at = <int>[0, 0];
  int sum = 0;
  int steps = 0;

  void step(List<Map<String, Object?>> hands) {
    for (var slot = 0; slot < 2; slot++) {
      at[slot] += (hands[slot]['move'] as int?) ?? 0;
    }
    sum += at[0] * 3 + at[1];
    steps++;
  }

  Map<String, Object?> save() => <String, Object?>{
    'at': List<int>.of(at),
    'sum': sum,
    'steps': steps,
  };

  void restore(Map<String, Object?> from) {
    final to = from['at']! as List<Object?>;
    at[0] = to[0]! as int;
    at[1] = to[1]! as int;
    sum = from['sum']! as int;
    steps = from['steps']! as int;
  }
}

/// Player [slot]'s hands on step [i]: different for each, changing often.
Map<String, Object?> _hands(int slot, int i) => <String, Object?>{
  'move': ((i ~/ (7 + slot * 4)) + slot).isEven ? 1 : -1,
};

void main() {
  group('PeerRoom', () {
    test('meets a machine that joined late, and hears what it plays', () {
      final LoopbackPair(first: wireA, second: wireB) = LoopbackWire.pair(
        delaySteps: 3,
        lossRate: 0.5,
        seed: 2,
      );
      final host = PeerRoom(wireA, slot: 0, about: {'plays': 'elf'});
      // The host has been saying hello for a second into a room nobody
      // else is in yet.
      for (var i = 0; i < 60; i++) {
        host.step(1 / 60);
        wireA.step();
        wireB.step();
      }
      expect(host.hasMet, isFalse);

      final guest = PeerRoom(wireB, slot: 1, about: {'plays': 'wizard'});
      for (var i = 0; i < 600 && !(host.hasMet && guest.hasMet); i++) {
        host.step(1 / 60);
        guest.step(1 / 60);
        wireA.step();
        wireB.step();
      }
      expect(host.peer, {'plays': 'wizard'});
      expect(guest.peer, {'plays': 'elf'});
      expect(host.otherSlot, 1);
      expect(guest.isHost, isFalse);
    });

    test('a channel hears only what was said on it', () {
      final LoopbackPair(first: wireA, second: wireB) = LoopbackWire.pair();
      final a = PeerRoom(wireA, slot: 0);
      final b = PeerRoom(wireB, slot: 1);
      final heardOne = <Object?>[];
      final heardTwo = <Object?>[];
      b.channel('level:one').listen((m) => heardOne.add(m['n']));
      b.channel('level:two').listen((m) => heardTwo.add(m['n']));

      a.channel('level:one').send(PeerSend(message: {'n': 1}));
      a.channel('level:two').send(PeerSend(message: {'n': 2}));
      a.channel('nobody').send(PeerSend(message: {'n': 3}));
      wireB.step();

      expect(heardOne, <Object?>[1]);
      expect(heardTwo, <Object?>[2]);
    });

    test('machines on the same simulation version meet, and each hears the '
        'other\'s versions', () {
      final LoopbackPair(first: wireA, second: wireB) = LoopbackWire.pair(
        delaySteps: 2,
      );
      final a = PeerRoom(wireA, slot: 0, simulation: _sim(3));
      final b = PeerRoom(wireB, slot: 1, simulation: _sim(3));
      for (var i = 0; i < 60 && !(a.hasMet && b.hasMet); i++) {
        a.step(1 / 60);
        b.step(1 / 60);
        wireA.step();
        wireB.step();
      }
      expect(a.hasMet && b.hasMet, isTrue);
      expect(a.refusal, isNull);
      // Mutation: the versions left out of the hello — the other side reads
      // protocol 0.0 and refuses a machine it could have played with.
      expect(b.peerHello, WireHello(simulation: _sim(3)));
    });

    test('machines on different simulation versions refuse each other, say '
        'which to update to, and fall quiet', () {
      final LoopbackPair(first: wireA, second: wireB) = LoopbackWire.pair(
        delaySteps: 2,
      );
      final sentA = _Counting(wireA);
      final sentB = _Counting(wireB);
      final older = PeerRoom(sentA, slot: 0, simulation: _sim(2));
      final newer = PeerRoom(sentB, slot: 1, simulation: _sim(3));
      final heard = <Object?>[];
      newer.channel('play').listen((m) => heard.add(m['n']));
      for (var i = 0; i < 300; i++) {
        older.step(1 / 60);
        newer.step(1 / 60);
        wireA.step();
        wireB.step();
      }
      // Mutation: the simulation version not compared — the two meet and
      // their rollback drifts apart.
      expect(older.hasMet, isFalse);
      expect(newer.hasMet, isFalse);
      // Mutation: the side to update named the wrong way round — the newer
      // build told to go back.
      expect(older.refusal, contains('update this game'));
      expect(older.refusal, contains('walk 3'));
      expect(newer.refusal, contains('update the other game'));
      // Mutation: a refusal answered with a hello that says it has not
      // heard — the two answer each other every tick for as long as the
      // wire is up.
      expect(sentA.hellos + sentB.hellos, lessThan(10));

      // Mutation: channels open to a refused machine — its frames land in a
      // simulation they do not belong to.
      older.channel('play').send(PeerSend(message: {'n': 1}));
      for (var i = 0; i < 5; i++) {
        wireB.step();
      }
      expect(heard, isEmpty);
    });
  });

  group('WireHello', () {
    test('a lower minor of the same major plays, on the minor both speak', () {
      final ours = WireHello(simulation: _sim(1), protocolMinor: 4);
      final theirs = WireHello(simulation: _sim(1), protocolMinor: 2);
      // Mutation: minors compared like majors — a build one minor behind is
      // refused although the protocol only grew.
      expect(ours.refusal(theirs), isNull);
      expect(theirs.refusal(ours), isNull);
      // Mutation: the higher minor taken — the newer machine sends what the
      // older one cannot read.
      expect(ours.sharedMinor(theirs), 2);
      expect(theirs.sharedMinor(ours), 2);
    });

    test('another major is refused, naming the major to update to', () {
      final ours = WireHello(simulation: _sim(1), protocolMajor: 2);
      final next = WireHello(simulation: _sim(1), protocolMajor: 3);
      // Mutation: majors not compared — two protocols that changed a
      // message under each other play on and misread it.
      expect(ours.refusal(next), contains('update this game to protocol 3'));
      expect(
        next.refusal(ours),
        contains(
          'update the other game to '
          'protocol 3',
        ),
      );
    });

    test(
      'a hello from before versions reads as protocol 0.0 and is refused',
      () {
        final old = WireHello.read(const <String, Object?>{
          'tag': 'hello',
          'met': false,
          'body': <String, Object?>{},
        });
        // Mutation: a missing protocol read as this build's — a peer that
        // never said what it speaks is taken at its word.
        expect(old.protocol, '0.0');
        expect(
          WireHello(simulation: _sim(1)).refusal(old),
          contains(
            'update the other game to protocol '
            '${WireHello.currentProtocolMajor}',
          ),
        );
      },
    );

    test('what it writes it reads back', () {
      final hello = WireHello(
        simulation: _sim(9),
        protocolMajor: 2,
        protocolMinor: 3,
      );
      // Mutation: a field dropped from toJson — the other side reads it as
      // nought.
      expect(WireHello.read(hello.toJson()), hello);
    });
  });

  group('RollbackSession for two', () {
    test('both machines settle every step on the run that was played, and '
        'on the same ending', () {
      final LoopbackPair(first: wireA, second: wireB) = LoopbackWire.pair(
        delaySteps: 6,
        lossRate: 0.1,
        seed: 5,
      );
      final games = <_Walk>[_Walk(), _Walk()];
      final settled = <Map<int, String>>[<int, String>{}, <int, String>{}];
      final captured = <int>[0, 0];
      final plays = <RollbackSession<Map<String, Object?>>>[
        for (final slot in <int>[0, 1])
          RollbackSession<Map<String, Object?>>(
            wire: slot == 0 ? wireA : wireB,
            localSlot: slot,
            captureLocalFrame: () => _hands(slot, captured[slot]++),
            applyAndStep: (step) => games[slot].step(_bySlot(step.frames)),
            save: games[slot].save,
            restore: games[slot].restore,
            inputDelay: 3,
            maxRollbackFrames: 20,
            endsAt: (after) => (after['steps']! as int) >= 300,
            onSettled: (s) => settled[slot][s.step] = jsonEncode(s.after),
          ),
      ];

      for (var i = 0; i < 400; i++) {
        plays[0].stepOnce();
        plays[1].stepOnce();
        wireA.step();
        wireB.step();
      }

      // What a machine that never guessed would have run: each player's
      // hands on the step they apply, `inputDelay` after they were
      // captured.
      final truth = _Walk();
      final truthSettled = <int, String>{};
      for (var s = 0; s < 400; s++) {
        truth.step(<Map<String, Object?>>[
          for (final slot in <int>[0, 1])
            s >= 3 ? _hands(slot, s - 3) : const <String, Object?>{},
        ]);
        truthSettled[s] = jsonEncode(truth.save());
      }

      final common = settled[0].keys.where(settled[1].containsKey).toList();
      expect(common.length, greaterThan(300));
      for (final step in common) {
        expect(settled[0][step], settled[1][step], reason: 'step $step');
        expect(settled[0][step], truthSettled[step], reason: 'step $step');
      }
      expect(plays.every((p) => p.isConnected), isTrue);
      final ends = <AgreedEnding<Map<String, Object?>>>[
        plays[0].agreedEnd!,
        plays[1].agreedEnd!,
      ];
      expect(ends[0].step, ends[1].step);
      expect(jsonEncode(ends[0].after), jsonEncode(ends[1].after));
    });

    test('hands the frames over by slot, the same on both machines', () {
      final LoopbackPair(first: wireA, second: _) = LoopbackWire.pair();
      final seen = <List<Map<String, Object?>>>[];
      final game = _Walk();
      RollbackSession<Map<String, Object?>>(
        wire: wireA,
        localSlot: 1,
        captureLocalFrame: () => {'move': 1},
        applyAndStep: (step) => seen.add(_bySlot(step.frames)),
        save: game.save,
        restore: game.restore,
        inputDelay: 0,
      ).stepOnce();
      // This machine is slot one: its own hands are second.
      expect(seen.single, <Map<String, Object?>>[
        <String, Object?>{},
        {'move': 1},
      ]);
    });
  });

  group('BatonStream', () {
    test('the watcher replays a turn in order and at its pace, and the '
        'turn goes across with its state', () {
      final LoopbackPair(first: wireA, second: wireB) = LoopbackWire.pair(
        delaySteps: 6,
      );
      final watched = <String>[];
      Map<String, Object?>? handedB;
      Map<String, Object?>? handedA;
      final a = BatonStream(
        wireA,
        holding: true,
        onBatonFrame: (f) => fail('the one playing is shown no frames'),
        onEvent: (e) => watched.add('A heard ${e['what']}'),
        onBaton: (s) => handedA = s,
      );
      final perStep = <int>[];
      final b = BatonStream(
        wireB,
        holding: false,
        onBatonFrame: (f) => watched.add('frame ${f['n']}'),
        onEvent: (e) => watched.add('event ${e['what']}'),
        onBaton: (s) => handedB = s,
      );

      for (var n = 0; n < 30; n++) {
        a.tellFrame({'n': n});
        if (n == 10) a.tellEvent({'what': 'tanker down'});
        a.step();
        final before = watched.length;
        b.step();
        perStep.add(watched.length - before);
        wireA.step();
        wireB.step();
      }
      a.pass({'player': 1, 'score': 90});
      for (var i = 0; i < 12; i++) {
        a.step();
        b.step();
        wireA.step();
        wireB.step();
      }

      final frames = watched.where((w) => w.startsWith('frame'));
      expect(frames.length, 30);
      // Every frame in the order it was flown, the event among them where
      // it happened.
      expect(
        watched.indexOf('event tanker down'),
        watched.indexOf('frame 10') + 1,
      );
      expect(frames, <String>[for (var n = 0; n < 30; n++) 'frame $n']);
      // Paced: never more than one frame in a step while it keeps up.
      expect(perStep.every((n) => n <= 2), isTrue);
      expect(handedB, {'player': 1, 'score': 90});
      expect(b.isHolding, isTrue);
      expect(a.isHolding, isFalse);
      expect(handedA, isNull);

      // The new holder's word reaches the old one.
      b.tellEvent({'what': 'again'});
      for (var i = 0; i < 6; i++) {
        wireA.step();
      }
      a.step();
      expect(watched.last, 'A heard again');
    });

    test('a watcher far behind catches up rather than staying late', () {
      final LoopbackPair(first: wireA, second: wireB) = LoopbackWire.pair();
      final shown = <Object?>[];
      final a = BatonStream(
        wireA,
        holding: true,
        onBatonFrame: (_) {},
        onEvent: (_) {},
        onBaton: (_) {},
      );
      final b = BatonStream(
        wireB,
        holding: false,
        onBatonFrame: (f) => shown.add(f['n']),
        onEvent: (_) {},
        onBaton: (_) {},
        catchUpAfter: 4,
      );
      // A stall: twenty frames arrive at once.
      for (var n = 0; n < 20; n++) {
        a.tellFrame({'n': n});
      }
      wireB.step();
      b.step();
      expect(shown.length, 17, reason: 'down to the last few in one step');
      b.step();
      expect(shown.length, 18);
      expect(shown, <int>[for (var n = 0; n < 18; n++) n]);
    });
  });

  group('PeerFeed', () {
    test('keeps the latest word, and sends every so many steps', () {
      final LoopbackPair(first: wireA, second: wireB) = LoopbackWire.pair(
        delaySteps: 3,
        lossRate: 0.3,
        seed: 9,
      );
      final a = PeerFeed(wireA, every: 2);
      final b = PeerFeed(wireB);
      expect(b.latest, isNull);
      var built = 0;
      for (var i = 0; i < 100; i++) {
        a.tell(() {
          built++;
          return {'x': i};
        });
        wireA.step();
        wireB.step();
      }
      for (var i = 0; i < 10; i++) {
        wireB.step();
      }
      expect(built, 50, reason: 'a state not sent is not built');
      final x = b.latest!['x']! as int;
      expect(x.isEven, isTrue);
      expect(x, greaterThan(80));
    });

    test('a game\'s message and a turn on the same wire are not the other '
        'machine\'s word, nor its word a turn', () {
      final LoopbackPair(first: wireA, second: wireB) = LoopbackWire.pair();
      final feed = PeerFeed(wireB);
      final turns = <Map<String, Object?>>[];
      final baton = BatonStream(
        wireB,
        holding: true,
        onBatonFrame: turns.add,
        onEvent: turns.add,
        onBaton: turns.add,
      );
      // Mutation: the feed and the turns back on bare `n` and `body` — the
      // game's message is shown as the ghost, and taken for event 0.
      wireA.send(
        PeerSend(
          message: <String, Object?>{
            'k': 'e',
            'n': 0,
            'body': <String, Object?>{'chat': 'hi'},
          },
        ),
      );
      BatonStream(
        wireA,
        holding: true,
        onBatonFrame: (_) {},
        onEvent: (_) {},
        onBaton: (_) {},
      ).tellEvent(<String, Object?>{'went': 'down'});
      wireB.step();
      baton.step();
      expect(feed.latest, isNull);
      expect(turns, <Map<String, Object?>>[
        <String, Object?>{'went': 'down'},
      ]);
      PeerFeed(wireA).tell(() => <String, Object?>{'x': 1});
      wireB.step();
      baton.step();
      expect(feed.latest, <String, Object?>{'x': 1});
      expect(turns, hasLength(1));
    });
  });

  test('a turn arriving out of order is replayed in the order it was '
      'played', () {
    final wire = _Swapping();
    final shown = <Object?>[];
    final host = BatonStream(
      wire.a,
      holding: true,
      onBatonFrame: (_) {},
      onEvent: (_) {},
      onBaton: (_) {},
    );
    final guest = BatonStream(
      wire.b,
      holding: false,
      onBatonFrame: (f) => shown.add(f['n']),
      onEvent: (e) => shown.add(e['what']),
      onBaton: (_) {},
      catchUpAfter: 100,
    );
    for (var n = 0; n < 10; n++) {
      host.tellFrame({'n': n});
      if (n == 4) host.tellEvent({'what': 'hit'});
    }
    wire.flush();
    for (var i = 0; i < 20; i++) {
      guest.step();
    }
    expect(shown, <Object?>[0, 1, 2, 3, 4, 'hit', 5, 6, 7, 8, 9]);
  });

  test('the loopback loses unreliable messages only', () {
    final LoopbackPair(first: a, second: b) = LoopbackWire.pair(
      lossRate: 0.5,
      seed: 4,
    );
    final heard = <Object?>[];
    b.listen((m) => heard.add(m['n']));
    for (var n = 0; n < 200; n++) {
      a.send(PeerSend(message: {'n': n}, reliable: n.isEven));
    }
    b.step();
    expect(heard.whereType<int>().where((n) => n.isEven), hasLength(100));
    expect(a.lost, inInclusiveRange(30, 70));
    expect(heard, hasLength(200 - a.lost));
  });
}

/// A wire that keeps every message and delivers each pair of them the wrong
/// way round, as a jittery transport can.
final class _Swapping {
  late final _End a = _End(this, toB: true);
  late final _End b = _End(this, toB: false);
  final List<Map<String, Object?>> _toB = <Map<String, Object?>>[];

  void flush() {
    for (var i = 0; i + 1 < _toB.length; i += 2) {
      final first = _toB[i];
      _toB[i] = _toB[i + 1];
      _toB[i + 1] = first;
    }
    for (final message in _toB) {
      b.deliver(PeerDelivery(message: message));
    }
    _toB.clear();
  }
}

final class _End extends PeerWire {
  _End(this._wire, {required this.toB});

  final _Swapping _wire;
  final bool toB;
  @override
  void send(PeerSend context) {
    final message = context.message;
    if (toB) _wire._toB.add(message);
  }
}

/// A wire that counts the hellos sent through it.
final class _Counting extends PeerWire {
  _Counting(this._inner);

  final PeerWire _inner;
  int hellos = 0;

  @override
  int get slot => _inner.slot;

  @override
  void send(PeerSend context) {
    final message = context.message;
    final reliable = context.reliable;
    if (message['tag'] == 'hello') hellos++;
    _inner.send(PeerSend(message: message, reliable: reliable));
  }

  @override
  Registration listenFrom(void Function(PeerMessage message) onMessage) =>
      _inner.listenFrom(onMessage);
}

/// Two slots' frames as the list `_Walk.step` reads.
List<Map<String, Object?>> _bySlot(Map<int, Map<String, Object?>> frames) =>
    <Map<String, Object?>>[
      frames[0] ?? const <String, Object?>{},
      frames[1] ?? const <String, Object?>{},
    ];
