// Names 1.0 took away where `dart fix` cannot follow them, each carried by
// the lints with the resolved code:
//
// * a class renamed inside a creation the analyzer reads as no type at all
//   (`const Shade()`), in an import's `show`, under an import prefix (also
//   as a bare call, `kinds.Shade()`), and
//   where its old name is the Dart SDK's too (`Match`), which the engine's
//   import shadowed; where two classes had one old name (`Seat`), the one
//   whose old class the file did not hide;
// * a member renamed where `dart fix` did not reach it, a member of a
//   renamed class met under the new name, and an implementer's declaration
//   of a renamed member, a getter or a field (with its `this.x`, its
//   named arguments and its uses); a renamed member named in an
//   object pattern; a renamed field of a record typedef, as a read and as a
//   label of a record built where the typedef goes; an extension's getter
//   renamed, matched on the type it extends (`tank.level`);
// * a name moved to another library, imported from there;
// * a static member that is gone (`Board.table()`), a top-level function
//   gone with its arguments handed on (`srgbColor(…)`), an extension's
//   member gone (`events.has<T>()`), a method moved into an extension of
//   another library, which the call needs imported (`meter.settle()`), a
//   static that became an instance's
//   member (`Mode.touch`), and a call whose parameter changed type,
//   rewritten only where it passes the old one;
// * a call of a member that became asynchronous, awaited in an `async` body
//   (a test's callback made `async` for it, and a function that returns
//   nothing, which keeps a TODO; a call that answers nothing now keeps one
//   where its value was held), and elsewhere a TODO at the
//   call and at each read of the variable that holds it;
// * and where nothing can be written, a TODO on the line of each use of a
//   gone function or a gone library's names, at each override of a type
//   whose implementers have something to do, and at a creation of a
//   constructor whose shape changed and each argument it lost or now takes
//   in another type; at a call of a function or a method still there whose
//   answer changed type, and at each read of the variable holding it that
//   the new type does not fit where it goes (a record returned whole).
import 'package:flutter3d_build/src/migrate/lints_table.dart';
import 'package:test/test.dart';

import 'migration_kinds_support.dart';

void main() {
  test('a class rename and a member rename reach the plugin table', () {
    final lints = generateLintsTable([kindTable('gone')], stamp: 's');
    expect(lints, contains('kind: MigrationKind.rename'));
    expect(lints, contains("to: 'KindShade'"));
    expect(lints, contains("member: 'count'"));
    expect(lints, contains("to: 'tally'"));
    expect(lints, contains("receiver: 'Tank'"));
  });

  test('the creations are renamed and the static is rewritten', () async {
    final report = await migrateKindFixture('gone');
    expect(appliedOf(report), <String>[
      'kinds-Shade',
      'kinds-Shade',
      'kinds-Shade',
      'kinds-Board-table',
      'kinds-srgbColor',
      'kinds-srgbColor',
      'kinds-Tally-has',
      'kinds-Mode-touch',
      'kinds-Match',
      'kinds-Match',
      'kinds-Ledger-total',
      'kinds-Ledger-count',
      'kinds-Wrench',
      'kinds-Board-pile',
      'kinds-Store-load',
      'kinds-Store-load',
      'kinds-Store-load',
      'kinds-Store-load',
      'kinds-Store-load',
      'kinds-Store-load',
      'kinds-Ledger-count',
      'kinds-Credit-licence',
      'kinds-Credit-licence',
      'kinds-Shade',
      'kinds-Seat',
      'kinds2-Seat',
      'kinds2-Seat',
      'kinds-Wheel-rolling',
      'kinds-Wheel-rolling',
      'kinds-Wheel-rolling',
      'kinds-Wheel-rolling',
      'kinds-Meter-settle',
      'kinds-TankReading-level',
      'kinds-TankReading-level',
    ]);
    expect(manualOf(report), <String>[
      // Mutation: leave a function still there out of the manual uses, or
      // judge a read inside a record by itself, and the call or the
      // record returned carries no word of what to write.
      'kinds-ringOnce:7',
      'kinds-Bench-attach:10',
      'kinds-Bench-attach:11',
      'kinds-roster:5',
      'kinds-oldHelperGone:24',
      'kinds-roster:25',
      'kinds-Shelf:28',
      'kinds-Shelf:31',
      'kinds-Dial-constructor:37',
      'kinds-Dial-constructor:39',
      'kinds-Dial-constructor:40',
      'kinds-Store-load:59',
      'kinds-Store-load:60',
      'kinds-Store-load:61',
      'kinds-Store-load:62',
      'kinds-Store-load:67',
      'kinds-Store-load:68',
      'kinds-Store-load:69',
      'kinds-Store-load:74',
    ]);
  });
}
