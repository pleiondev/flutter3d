// A turned shape is the same bytes on every machine.
//
// The modeler's frame goldens are drawn by the software rasteriser on a
// developer's Mac and on a Linux runner, and the rasteriser is only as
// deterministic as the vertices it is handed. A cylinder, a sphere and a torus
// used to come out of `toMeshData()` with different bytes on the two, three
// floats of a sphere's thousands apart: MikkTSpace weighed each corner by
// `math.acos` of its angle, macOS's libm and glibc disagree on the last bit of
// it, and a tangent component that nearly cancels to zero keeps only that
// bit. The pixels happened not to move; the next mesh need not be so lucky.
// The lathe's `sin`/`cos` and the normals' `atan2` go through `Portable` for
// the same reason, though on these shapes the float32 rounding hid them.
//
// The digests were taken on x86-64 Ubuntu 24.04 (glibc 2.39) and on
// macOS-arm64, and are the same. Before the change, macOS failed `turned
// profile`, `sphere` and `torus`, and Linux failed `cut cylinder`, `sphere`
// and `torus`. Mutation: put `math.acos` back in `mikktspace.dart`.
import 'dart:typed_data';

import 'package:flutter3d_mesh/flutter3d_mesh.dart';
import 'package:flutter3d_mesh/testing.dart';
import 'package:test/test.dart';

/// FNV-1a over the vertex floats' bytes, as hex.
String _digest(Float32List floats) {
  final bytes = floats.buffer.asUint8List(
    floats.offsetInBytes,
    floats.lengthInBytes,
  );
  final hash = bytes.fold<int>(
    0xcbf29ce484222325,
    (h, b) => ((h ^ b) * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF,
  );
  return [
    hash >>> 32,
    hash & 0xFFFFFFFF,
  ].map((half) => half.toRadixString(16).padLeft(8, '0')).join();
}

void main() {
  final pinned = <String, _Pinned>{
    'cut cylinder': const _Pinned(cutCylinder, 'b400ad0cd8a39f68'),
    'turned profile': const _Pinned(turnedProfile, '1dc76210bf5c072e'),
    'mirrored vase': const _Pinned(mirroredVase, 'b7e094b1238563a9'),
    'sphere': _Pinned(
      () => const ParametricSphere().toEditMesh(),
      'e86240a2ef55f522',
    ),
    'torus': _Pinned(
      () => const ParametricTorus().toEditMesh(),
      '800d474a215a1c44',
    ),
  };

  for (final MapEntry(key: name, value: _Pinned(:make, :digest))
      in pinned.entries) {
    test('$name has the same vertex bytes on every platform', () {
      expect(_digest(make().toMeshData().vertices), digest);
    });
  }
}

/// A mesh builder and the digest its vertex bytes must hash to.
final class _Pinned {
  const _Pinned(this.make, this.digest);

  final EditMesh Function() make;
  final String digest;
}
