/// `SystemSettings`, the value `LoopRegistry.addSystem` takes.
///
///     dart test test/system_settings_test.dart
///
/// Each test was written by breaking what it covers; the mutation is named.
library;

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:test/test.dart';

void main() {
  test('settings compare by their names, not by identity', () {
    // Mutation: drop `==`, and two settings built apart differ.
    final a = SystemSettings(after: <String>['physics'], reads: <String>['x']);
    final b = SystemSettings(after: <String>['physics'], reads: <String>['x']);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a == const SystemSettings(after: <String>['physics']), isFalse);
    // Mutation: compare lengths only, and the order of names is lost.
    expect(
      const SystemSettings(after: <String>['a', 'b']) ==
          const SystemSettings(after: <String>['b', 'a']),
      isFalse,
    );
  });

  test('copyWith replaces only what it is given', () {
    // Mutation: let copyWith drop `writes`, and the copy forgets them.
    const base = SystemSettings(
      after: <String>['a'],
      before: <String>['b'],
      reads: <String>['r'],
      writes: <String>['w'],
    );
    final moved = base.copyWith(after: <String>['z']);
    expect(moved.after, <String>['z']);
    expect(moved.before, <String>['b']);
    expect(moved.reads, <String>['r']);
    expect(moved.writes, <String>['w']);
    expect(base.copyWith(), base);
  });
}
