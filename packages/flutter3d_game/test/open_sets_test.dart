// Sets that will grow are classes with constants, not enums: a value added
// in a minor release must not break an exhaustive `switch` outside. Each
// keeps the name its enum had, which is what a file, a snapshot or a tool
// writes, and `byName` reads it back.
import 'package:flutter3d_game/flutter3d_game.dart';
import 'package:test/test.dart';

/// The values, their names in order, the name of one, and `byName`.
final class _OpenSet {
  const _OpenSet(this.values, this.names, this.nameOf, this.byName);

  final List<Object> values;
  final List<String> names;
  final String Function(Object) nameOf;
  final Object? Function(String) byName;
}

void main() {
  final sets = <String, _OpenSet>{
    'CompositePart': _OpenSet(
      CompositePart.values,
      <String>['negative', 'positive', 'up', 'down', 'left', 'right'],
      (v) => (v as CompositePart).name,
      CompositePart.byName,
    ),
    'ConflictPolicy': _OpenSet(
      ConflictPolicy.values,
      <String>['steal', 'swap', 'refuse'],
      (v) => (v as ConflictPolicy).name,
      ConflictPolicy.byName,
    ),
    'GamepadAxis': _OpenSet(
      GamepadAxis.values,
      <String>[
        'leftStickX',
        'leftStickY',
        'rightStickX',
        'rightStickY',
        'triggerLeft',
        'triggerRight',
      ],
      (v) => (v as GamepadAxis).name,
      GamepadAxis.byName,
    ),
  };

  for (final MapEntry(
        key: type,
        value: _OpenSet(:values, :names, :nameOf, :byName),
      )
      in sets.entries) {
    test('$type is an open class that keeps its wire names', () {
      expect(values.map(nameOf), names);
      for (final value in values) {
        expect(value, isNot(isA<Enum>()), reason: '$value');
        expect(
          value.toString(),
          '$type.${nameOf(value)}',
          reason: 'toString prints what the enum printed',
        );
        expect(byName(nameOf(value)), same(value));
      }
      expect(byName('not-a-$type'), isNull);
    });
  }
}
