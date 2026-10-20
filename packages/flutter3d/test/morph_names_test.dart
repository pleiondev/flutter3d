/// Morph targets by name, from the file to the node that wears them.
///
///     flutter test test/morph_names_test.dart
///
/// glTF names a mesh's targets in `extras.targetNames`, and the decoder keeps
/// them on `MorphTarget.name`; the weights an app drives live on the node's
/// `MorphState`, which used to know the targets by number only. A face rig
/// table (`jawOpen`, `eyeBlinkLeft`) and a garment following a body's shape
/// keys both speak names.
///
/// Mutation: drop `morphTargetNames:` from the `ModelPart` the upload builds
/// and every name reads null, so `setWeight('blink', 1)` refuses.
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter_test/flutter_test.dart';

MorphTarget _target(String name, double dx) => MorphTarget(
  vertexCount: 4,
  name: name,
  positions: Float32List.fromList(<double>[
    for (var v = 0; v < 4; v++) ...<double>[dx, 0, 0],
  ]),
);

MeshData _quad(List<MorphTarget> targets) => MeshData(
  layout: VertexLayout.standard,
  vertices: Float32List.fromList(<double>[
    -1,
    -1,
    0,
    0,
    0,
    1,
    0,
    0,
    1,
    0,
    0,
    1,
    1,
    1,
    1,
    1,
    1,
    -1,
    0,
    0,
    0,
    1,
    1,
    0,
    1,
    0,
    0,
    1,
    1,
    1,
    1,
    1,
    1,
    1,
    0,
    0,
    0,
    1,
    1,
    1,
    1,
    0,
    0,
    1,
    1,
    1,
    1,
    1,
    -1,
    1,
    0,
    0,
    0,
    1,
    0,
    1,
    1,
    0,
    0,
    1,
    1,
    1,
    1,
    1,
  ]),
  indices: Uint32List.fromList(<int>[0, 1, 2, 0, 2, 3]),
  morphTargets: targets,
);

/// A one-quad model with [names] for targets, written out as a GLB and read
/// back, so the names arrive the way a file brings them.
Future<MorphState> _wearing(List<String> names) async {
  final source = PlainModelDocument(
    surfaces: <ModelSurface>[
      ModelSurface(
        mesh: _quad(<MorphTarget>[
          for (final (i, name) in names.indexed) _target(name, 0.1 * (i + 1)),
        ]),
        materialIndex: 0,
      ),
    ],
    materials: <SurfaceMaterial>[SurfaceMaterial()],
    nodes: <ModelNode>[
      ModelNode(name: 'face', surfaces: <int>[0]),
    ],
  );
  final document = await GltfLoader().load(GltfWriter(source).writeGlb());
  final asset = await ModelAsset.fromDocument(document, device: FakeBackend());
  expect(asset.parts.single.morphTargetNames, names);
  return asset.instantiate(Scene()).meshes.single.morph!;
}

void main() {
  test('a node knows its targets by the names the file gave them', () async {
    final state = await _wearing(<String>['smile', 'blink']);
    expect(state.targetNames, <String>['smile', 'blink']);
    expect(state.indexOfTarget('blink'), 1);
    expect(state.indexOfTarget('jawOpen'), isNull);

    final before = state.version;
    expect(state.setWeight('blink', 1.0), isTrue);
    expect(state.weights, <double>[0.0, 1.0]);
    expect(state.version, greaterThan(before));

    expect(state.setWeight('jawOpen', 1.0), isFalse);
    expect(state.weights, <double>[0.0, 1.0]);
  });

  test('a garment copies the body\'s weights for the shapes it has', () async {
    final body = await _wearing(<String>['belly', 'chest']);
    final garment = await _wearing(<String>['belly']);
    body.setWeights(<double>[0.7, 0.2]);

    expect(garment.copyWeightsFrom(body), 1);
    expect(garment.weights, <double>[0.7]);
  });

  test('a state built without names answers null for each target', () {
    final state = MorphState(
      texture: FakeBackend().createTextureFromPixels(
        width: 1,
        height: 1,
        format: TextureFormat.r32g32b32a32Float,
        pixels: ByteData(16),
      ),
      targetCount: 2,
    );
    expect(state.targetNames, <String?>[null, null]);
    expect(state.setWeight('smile', 1.0), isFalse);
  });
}
