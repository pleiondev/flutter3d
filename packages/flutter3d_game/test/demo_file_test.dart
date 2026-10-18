/// The last run's demo is read back as found, refused with a reason, or not
/// there at all, and the three are told apart.
library;

import 'dart:convert';

import 'package:flutter3d_game/flutter3d_game.dart';
import 'package:flutter_test/flutter_test.dart';

Demo _demo() => Demo(
  level: 'assets/levels/a.json',
  levelHash: 'deadbeef',
  start: const Snapshot(<String, Object?>{'random': 1}),
  tape: InputTape(seed: 1, frames: const <InputFrame>[InputFrame()]),
  buildStamp: 'test',
  checkpoints: DigestTrace(every: 1),
);

void main() {
  late MemoryStorage storage;
  late List<Issue> said;
  late DemoFile file;

  setUp(() {
    storage = MemoryStorage();
    said = <Issue>[];
    file = DemoFile(appName: 'test', storage: storage, onIssue: said.add);
  });

  test('no demo kept is null, and nothing is said', () async {
    expect(await file.read(), isNull);
    expect(said, isEmpty);
  });

  test('a demo written is found again', () async {
    await file.write(_demo());

    final read = await file.read();

    expect(read, isA<DemoFound>());
    expect(read!.demo!.levelHash, 'deadbeef');
  });

  test('a demo that does not read is refused with its reason', () async {
    // Mutation: answer null for it, as for a missing demo, and a player who
    // attached a broken file is told there is nothing to send.
    storage.documents['demo${Demo.fileExtension}'] = '[1, 2]';

    final read = await file.read();

    expect(read, isA<DemoNotRead>());
    expect(read!.demo, isNull);
    expect((read as DemoNotRead).reason, contains('not an object'));
    expect(read.newer, isFalse);
    expect(said, hasLength(1));
  });

  test('a demo from a newer build is refused as newer', () async {
    final json = _demo().toJson()..['version'] = Demo.formatVersion + 1;
    storage.documents['demo${Demo.fileExtension}'] = jsonEncode(json);

    final read = await file.read();

    // Mutation: drop `newer`, and the build that wrote it is never named as
    // the one that can open it.
    expect(read, isA<DemoNotRead>());
    expect((read! as DemoNotRead).newer, isTrue);
  });
}
