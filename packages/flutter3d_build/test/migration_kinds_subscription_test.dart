// The `subscription` kind: a slot that held one handler is a method
// answering a `Registration`. A handler set becomes a call of the method;
// a `null` set, which cancelled, is a TODO, as is a value that may be null,
// and a call of the method is left as it is.
import 'package:flutter3d_build/src/migrate/guide.dart';
import 'package:flutter3d_build/src/migrate/lints_table.dart';
import 'package:test/test.dart';

import 'migration_kinds_support.dart';

void main() {
  test('the plugin table and the guide carry it', () {
    final table = kindTable('subscription');
    final lints = generateLintsTable([table], stamp: 's');
    expect(lints, contains('kind: MigrationKind.subscription'));
    expect(lints, contains("to: 'onBlow'"));
    expect(
      generateGuideTable([table]),
      contains('`x.onBlow = handler` becomes `x.onBlow(handler)`'),
    );
  });

  test('a handler set, through a cascade or not, is subscribed; a null set '
      'is a TODO; a call of the method is left', () async {
    // Mutation: subscribe a `null` set as well, and `fuse.onBlow(null)`
    // does not compile where the slot was cleared. Or ask that the
    // receiver's own class be the engine's, and the project's subclasses of
    // `Breaker` (`HouseBreaker`, the `MainBreaker` a `Board` holds) keep
    // `breaker.onTrip = log`, which no longer compiles. Or subscribe a
    // value that may be null, and `fuse.onBlow(on ? log : null)` passes a
    // null the method does not take.
    final report = await migrateKindFixture('subscription', passes: 2);
    expect(manualOf(report), <String>[
      'kinds-Fuse-onBlow:12',
      'kinds-Fuse-onBlow:48',
    ]);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
