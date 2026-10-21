// Sets that will grow are open classes with constants, not enums: a value
// added in a minor release must not break an exhaustive `switch` outside.
// Each keeps a stable wire name, which is what a file or a tool writes, so a
// rename of a constant never changes a file.
import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart' show LightType;
import 'package:test/test.dart';

void main() {
  final sets = <String, _OpenSet>{
    'LightType': _OpenSet(LightType.values, <String>[
      'directional',
      'point',
      'spot',
      'area',
    ], (v) => (v as LightType).name),
    'ShadowCastingMode': _OpenSet(ShadowCastingMode.values, <String>[
      'on',
      'off',
      'doubleSided',
      'shadowsOnly',
    ], (v) => (v as ShadowCastingMode).name),
    'MaterialAlphaMode': _OpenSet(MaterialAlphaMode.values, <String>[
      'opaque',
      'mask',
      'blend',
      'hashed',
    ], (v) => (v as MaterialAlphaMode).name),
    'AnimationBlend': _OpenSet(AnimationBlend.values, <String>[
      'override',
      'additive',
    ], (v) => (v as AnimationBlend).name),
    'DiffuseModel': _OpenSet(DiffuseModel.values, <String>[
      'lambert',
      'eon',
    ], (v) => (v as DiffuseModel).name),
    'SortMode': _OpenSet(SortMode.values, <String>[
      'stateThenDepth',
      'backToFront',
      'frontToBack',
      'manual',
      'none',
    ], (v) => (v as SortMode).name),
    'TangentMethod': _OpenSet(TangentMethod.values, <String>[
      'mikkTSpace',
      'lengyel',
    ], (v) => (v as TangentMethod).name),
  };

  for (final MapEntry(key: type, value: _OpenSet(:values, :names, :nameOf))
      in sets.entries) {
    test('$type is an open class with its wire names', () {
      for (final value in values) {
        expect(value, isNot(isA<Enum>()), reason: '$value');
        expect('$value', '$type.${nameOf(value)}');
      }
      expect(values.map(nameOf), names);
    });
  }
}

/// The values, their wire names in order, and the name of one.
final class _OpenSet {
  const _OpenSet(this.values, this.names, this.nameOf);

  final List<Object> values;
  final List<String> names;
  final String Function(Object) nameOf;
}
