/// `PeerRoom`'s hello as an older build says it.
///
///     dart test test/peer_room_test.dart
///
/// Each test was written by breaking what it covers; the mutation is named.
library;

import 'package:flutter3d_net/flutter3d_net.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show SimulationVersion;
import 'package:test/test.dart';

void main() {
  test('a hello with no body is answered, so the older machine hears which '
      'version to update to', () {
    final LoopbackPair(first: ours, second: theirs) = LoopbackWire.pair();
    final room = PeerRoom(ours, slot: 0);
    final heard = <Map<String, Object?>>[];
    theirs.listen(heard.add);

    // What a build from before `about` says: a tag and nothing else, so
    // protocol 0.0 by `WireHello.read`.
    theirs.send(
      PeerSend(message: <String, Object?>{'tag': 'hello', 'met': false}),
    );
    ours.step();
    theirs.step();

    // Mutation: drop a hello without a `body` before reading it, as before
    // 1.0. The room never answers and the older machine waits for ever
    // instead of telling its player to update.
    expect(room.refusal, contains('update the other game to protocol'));
    expect(room.hasMet, isFalse);
    final answer = heard.where((m) => m['tag'] == 'hello').single;
    expect(answer['met'], isTrue);
    expect(answer['protocol'], <int>[
      WireHello.currentProtocolMajor,
      WireHello.currentProtocolMinor,
    ]);
  });

  test('protocol 3.0 is refused by a build of 3.1, naming the minor to '
      'update to', () {
    const major = WireHello.currentProtocolMajor;
    const ours = WireHello(simulation: SimulationVersion.engineOnly);
    const published = WireHello(
      simulation: SimulationVersion.engineOnly,
      protocolMinor: 0,
    );
    const later = WireHello(
      simulation: SimulationVersion.engineOnly,
      protocolMinor: WireHello.currentProtocolMinor + 4,
    );

    // Mutation: minors never compared — 3.0 sent the relay's and the
    // party's messages bare, and the two builds misread each other.
    expect(
      ours.refusal(published),
      allOf(
        contains('protocol $major.0'),
        contains(
          'update the other game to protocol '
          '$major.${WireHello.lowestProtocolMinor}',
        ),
      ),
    );
    expect(
      published.refusal(ours),
      contains(
        'update this game to protocol $major.${WireHello.lowestProtocolMinor}',
      ),
    );
    // Above the floor the minors still play, at the lower of the two.
    expect(ours.refusal(later), isNull);
    expect(ours.sharedMinor(later), WireHello.currentProtocolMinor);
  });

  test('a frame with no body on a channel is dropped, not thrown on', () {
    final LoopbackPair(first: ours, second: theirs) = LoopbackWire.pair();
    final room = PeerRoom(ours, slot: 0);
    final heard = <Map<String, Object?>>[];
    room.channel('play').listen(heard.add);
    theirs.send(PeerSend(message: <String, Object?>{'tag': 'play'}));
    theirs.send(
      PeerSend(
        message: <String, Object?>{
          'tag': 'play',
          'body': <String, Object?>{'n': 1},
        },
      ),
    );
    expect(ours.step, returnsNormally);
    expect(heard, <Map<String, Object?>>[
      <String, Object?>{'n': 1},
    ]);
  });
}
