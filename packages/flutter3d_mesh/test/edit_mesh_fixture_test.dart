/// The edit mesh's bytes of every version still read: each
/// `test/fixtures/v<N>/cube.f3dmesh` is `EditMesh.cuboid().toBytes()` as
/// version N wrote it, minted once and never rewritten.
///
/// **The format inside a project file, held on its own.** A `.f3dproj`
/// carries its meshes in these bytes, and its fixtures cover the version
/// they were minted with; a bump of the mesh's own version is held here, so
/// it cannot ride along inside the project without a file of its own.
///
///     dart test test/edit_mesh_fixture_test.dart
library;

import 'dart:io';

import 'package:flutter3d_mesh/flutter3d_mesh.dart';
import 'package:test/test.dart';

void main() {
  test('version 1 of the edit mesh reads as the cube it was', () {
    // Mutation: refuse a file older than the current version, and this
    // throws.
    final mesh = EditMesh.fromBytes(
      File('test/fixtures/v1/cube.f3dmesh').readAsBytesSync(),
    );
    expect(mesh.vertexCount, 8);
    expect(mesh.faceCount, 6);
    expect(mesh.edgeCount, 12);
    expect(mesh.toBytes(), EditMesh.cuboid().toBytes());
  });
}
