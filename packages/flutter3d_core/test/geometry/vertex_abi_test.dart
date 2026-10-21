/// The vertex buffers the engine writes are the formats the shader ABI
/// records (`flutter3d_shaders/api/flutter3d_shaders.abi`).
///
///     dart test test/geometry/vertex_abi_test.dart
///
/// The `.abi` writes each engine vertex stage's attribute with the format
/// its buffer carries it in (`vertex MeshVertex format 4 color float32x4`),
/// and the only-grows rule keeps those lines; this holds the layouts that
/// fill the buffers to them, so a colour packed into four bytes in a minor
/// fails here instead of under every `SkinningHook` written against 1.0.
library;

import 'dart:io';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:test/test.dart';

/// `vertex <stage> format <index> <name> <format>` lines of [stage], in
/// index order.
List<_Format> _formats(String abi, String stage) {
  final lines = <_AbiLine>[
    for (final m in RegExp(
      '^vertex $stage format (\\d+) (\\w+) (\\w+)\$',
      multiLine: true,
    ).allMatches(abi))
      _AbiLine(int.parse(m.group(1)!), _Format(m.group(2)!, m.group(3)!)),
  ]..sort((a, b) => a.position.compareTo(b.position));
  return <_Format>[for (final line in lines) line.format];
}

/// One vertex attribute's name and format, as the ABI file spells them.
final class _Format {
  const _Format(this.name, this.format);

  final String name;
  final String format;

  @override
  bool operator ==(Object other) =>
      other is _Format && other.name == name && other.format == format;

  @override
  int get hashCode => Object.hash(name, format);

  @override
  String toString() => '($name, $format)';
}

/// A `vertex … format` line: the attribute's index and what it holds.
final class _AbiLine {
  const _AbiLine(this.position, this.format);

  final int position;
  final _Format format;
}

/// A mesh stage and the layout its formats must match.
final class _StageLayout {
  const _StageLayout(this.stage, this.layout);

  final String stage;
  final VertexLayout layout;
}

String _floats(int count) => count == 1 ? 'float32' : 'float32x$count';

void main() {
  final abi = File(
    '../flutter3d_shaders/api/flutter3d_shaders.abi',
  ).readAsStringSync();

  test('the standard and skinned layouts are the mesh stages\' formats', () {
    // Mutation: make `VertexLayout.color` three components, or give
    // `mesh.vert` an attribute the layout does not carry.
    for (final _StageLayout(:stage, :layout) in <_StageLayout>[
      _StageLayout('MeshVertex', VertexLayout.standard),
      _StageLayout('MeshLightmappedVertex', VertexLayout.standard),
      _StageLayout('MeshSkinnedVertex', VertexLayout.skinned),
    ]) {
      final formats = _formats(abi, stage);
      expect(formats.take(layout.attributes.length).toList(), <_Format>[
        for (final a in layout.attributes)
          _Format(a.name, _floats(a.componentCount)),
      ], reason: stage);
    }
  });

  test('the instanced layout is the instanced stage\'s formats', () {
    // Mutation: carry `i_color` as four bytes in the instance buffer.
    expect(_formats(abi, 'MeshInstancedVertex'), <_Format>[
      for (final buffer in MeshVertexLayouts.instanced.buffers)
        for (final a in buffer.attributes) _Format(a.name, a.format.name),
    ]);
  });
}
