/// A material's `occlusionAffects` travels through a `.f3d` in a section
/// of its own, which a file whose materials all darken both never writes.
///
///     dart test test/formats/f3d_occlusion_target_test.dart
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d_core/formats.dart';
import 'package:test/test.dart';

F3dDocument _box() =>
    F3dDocument.parse(File('test/fixtures/v1/box.f3d').readAsBytesSync());

/// The box with [materials] in place of its own.
PlainModelDocument _with(List<SurfaceMaterial> materials) {
  final box = _box();
  return PlainModelDocument(
    surfaces: box.surfaces,
    materials: materials,
    images: box.images,
    nodes: box.nodes,
  );
}

/// Every section kind in [bytes]'s directory, as a 0.8 reader walks it.
Set<int> _kinds(Uint8List bytes) {
  final view = ByteData.sublistView(bytes);
  final entryBytes = view.getUint32(4, Endian.little) == 1
      ? f3dSectionEntryBytes
      : view.getUint32(12, Endian.little);
  return <int>{
    for (var i = 0; i < view.getUint32(8, Endian.little); i++)
      view.getUint32(f3dHeaderBytes + i * entryBytes, Endian.little),
  };
}

void main() {
  test('each value comes back from a .f3d, in a file a 0.8 reader opens', () {
    // Fixed for good once a file is written with it.
    expect(F3dSection.materialOcclusion, 39);
    expect(F3dSection.known, contains(39));

    final values = <OcclusionAffects>[
      OcclusionAffects.direct,
      OcclusionAffects.both,
      OcclusionAffects.indirect,
    ];
    final bytes = F3dWriter(
      _with(<SurfaceMaterial>[
        for (final value in values)
          SurfaceMaterial(name: value.name, occlusionAffects: value),
      ]),
    ).write();
    final back = F3dDocument.parse(bytes);

    // Mutation: drop the section from the writer, or key a record by its
    // own position rather than its material, and a value lands on the
    // wrong material or is lost.
    expect(<OcclusionAffects>[
      for (final material in back.materials) material.occlusionAffects,
    ], values);
    // Version 1 and the section unflagged: the 0.8.5 loader skips it and
    // draws every material darkening both. Mutation: flag it as
    // must-understand and the file becomes version 2, which a 0.8 game
    // refuses.
    expect(ByteData.sublistView(bytes).getUint32(4, Endian.little), 1);
    expect(_kinds(bytes), contains(F3dSection.materialOcclusion));
  });

  test('a file whose materials all darken both is the bytes it was', () {
    final bytes = F3dWriter(_box()).write();

    // Mutation: write the section even when empty and this names it.
    expect(_kinds(bytes), isNot(contains(F3dSection.materialOcclusion)));
    expect(
      F3dDocument.parse(bytes).materials.single.occlusionAffects,
      OcclusionAffects.both,
    );
  });

  test('a file written before the section reads every material as both', () {
    // `v1/box.f3d` predates `occlusionAffects`. Mutation: default a
    // material with no record to anything else and this fails.
    final bytes = File('test/fixtures/v1/box.f3d').readAsBytesSync();
    expect(_kinds(bytes), isNot(contains(F3dSection.materialOcclusion)));
    expect(
      F3dDocument.parse(bytes).materials.single.occlusionAffects,
      OcclusionAffects.both,
    );
  });

  test('the fixture opens with its occlusion targets', () {
    // Minted once on 2026-10-21 from `v1/box.f3d`: three surfaces on its
    // mesh, each with a material named for its value. Mutation: read a
    // record at another offset and the names and values part company.
    final sunlit = F3dDocument.parse(
      File('test/fixtures/v1/sunlit.f3d').readAsBytesSync(),
    );
    expect(sunlit.version, 1);
    expect(
      <String?, OcclusionAffects>{
        for (final material in sunlit.materials)
          material.name: material.occlusionAffects,
      },
      <String, OcclusionAffects>{
        'both': OcclusionAffects.both,
        'direct': OcclusionAffects.direct,
        'indirect': OcclusionAffects.indirect,
      },
    );
  });

  test('re-exporting a file keeps its occlusion targets', () {
    final bytes = F3dWriter(
      _with(<SurfaceMaterial>[
        SurfaceMaterial(occlusionAffects: OcclusionAffects.indirect),
      ]),
    ).write();
    final again = F3dWriter.carrying(F3dDocument.parse(bytes)).write();

    expect(
      F3dDocument.parse(again).materials.single.occlusionAffects,
      OcclusionAffects.indirect,
    );
  });
}
