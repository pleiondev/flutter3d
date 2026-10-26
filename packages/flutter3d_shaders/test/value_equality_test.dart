/// `ShaderSet` and `WebGlSectionSources` are equal by what their maps hold,
/// not by which map objects they were given.
///
///     dart test test/value_equality_test.dart
///
/// Mutation: compare the maps with `==` again and two sets built from equal
/// maps, or a section decoded twice, come out different.
library;

import 'package:flutter3d_shaders/compile.dart';
import 'package:test/test.dart';

void main() {
  test('two shader sets of equal maps are equal, in any order', () {
    ShaderSet build({bool reversed = false}) {
      final sources = <String, String>{
        'a.vert': 'void main() {}',
        'b.frag': 'void main() {}',
      };
      final stages = <String, ManifestStage>{
        'A': const ManifestStage(file: 'a.vert', fragment: false),
        'B': const ManifestStage(file: 'b.frag', fragment: true),
      };
      return ShaderSet(
        root: '/shaders',
        sources: reversed
            ? Map<String, String>.fromEntries(sources.entries.toList().reversed)
            : sources,
        stages: stages,
      );
    }

    final first = build();
    final second = build(reversed: true);
    expect(first, second);
    expect(first.hashCode, second.hashCode);
    expect(
      first,
      isNot(
        ShaderSet(
          root: '/shaders',
          sources: const <String, String>{'a.vert': 'void main() {}'},
          stages: first.stages,
        ),
      ),
    );
  });

  test('a section decoded twice is the same sources', () {
    final section = encodeWebGlSection(
      vertex: const <String, String>{},
      fragment: const <String, String>{
        'Glow': '#version 300 es\nvoid main() {}',
      },
    );
    final first = decodeWebGlSection(section);
    final second = decodeWebGlSection(section);
    expect(first, second);
    expect(first.hashCode, second.hashCode);
    expect(
      first,
      isNot(
        const WebGlSectionSources(
          vertex: <String, String>{},
          fragment: <String, String>{'Glow': 'something else'},
        ),
      ),
    );
  });
}
