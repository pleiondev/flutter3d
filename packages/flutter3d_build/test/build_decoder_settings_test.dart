/// A plugin's model decoder in the asset build: its files are planned, and
/// the decoder reads its own `<pluginId>.<option>` keys of the rule that
/// matched the file through `ModelDecodeContext.settingsOf`.
///
///     dart test test/build_decoder_settings_test.dart
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d_build/flutter3d_build.dart';
import 'package:flutter3d_core/formats.dart';
import 'package:flutter3d_core/geometry.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// A `.tri` file, whatever its bytes: one triangle as wide as the project's
/// `acme_tri.size` says, one metre when it says nothing.
final class _Tri extends ModelDecoder {
  const _Tri();

  @override
  bool handles(ModelProbe probe) => probe.fileName.endsWith('.tri');

  @override
  Future<ModelDocument> decode(ModelDecodeContext context) async {
    final size = (context.settingsOf('acme_tri')['size'] as num?) ?? 1;
    final builder = MeshBuilder(
      VertexLayout.standard,
      reserveVertices: 3,
      reserveIndices: 3,
    );
    for (var i = 0; i < 3; i++) {
      builder.addVertex(
        position: Vector3(i * size / 2, 0.0, 0.0),
        normal: Vector3(0.0, 0.0, 1.0),
        texcoord: Vector2(0.0, 0.0),
        tangent: Vector4(1.0, 0.0, 0.0, 1.0),
        color: LinearColor.white,
      );
    }
    builder.addTriangle(0, 1, 2);
    return PlainModelDocument(
      surfaces: <ModelSurface>[
        ModelSurface(
          name: 'tri',
          mesh: builder.build(),
          transform: Matrix4.identity(),
        ),
      ],
    );
  }
}

void main() {
  late Directory project;

  setUp(() {
    project = Directory.systemTemp.createTempSync('f3d_decoder_settings_');
    File('${project.path}/assets_src/wide/part.tri')
      ..createSync(recursive: true)
      ..writeAsBytesSync(<int>[0]);
    File('${project.path}/assets_src/plain.tri').writeAsBytesSync(<int>[0]);
  });

  tearDown(() => project.deleteSync(recursive: true));

  void manifest(String size) =>
      File('${project.path}/flutter3d_assets.yaml').writeAsStringSync('''
format: 2
rules:
  - glob: "wide/*.tri"
    acme_tri.size: $size
    other_plugin.size: 100
''');

  double widthOf(String generated) {
    final bytes = File(
      '${project.path}/flutter3d_generated/$generated',
    ).readAsBytesSync();
    final bounds = F3dDocument.parse(
      bytes,
    ).surfaces.single.mesh.computeBounds();
    return bounds.max.x - bounds.min.x;
  }

  Future<AssetBuildReport> build(List<ModelDecoder> decoders) {
    final sink = File('${project.path}/log.txt').openWrite();
    return runAssetBuild(
      project,
      log: sink,
      decoders: decoders,
    ).whenComplete(sink.close);
  }

  test('a file a decoder claims is converted, and the decoder reads its '
      'own keys of the rule that matched the file', () async {
    manifest('4');
    final report = await build(const <ModelDecoder>[_Tri()]);
    expect(report.converted, hasLength(2));
    expect(widthOf('wide/part.f3d'), closeTo(4.0, 1e-6));
    expect(widthOf('plain.f3d'), closeTo(1.0, 1e-6));
  });

  test('a change to those keys converts the file again', () async {
    manifest('4');
    await build(const <ModelDecoder>[_Tri()]);
    manifest('6');
    final report = await build(const <ModelDecoder>[_Tri()]);
    expect(report.converted, <String>[
      '${project.path}/assets_src/wide/part.tri',
    ]);
    expect(widthOf('wide/part.f3d'), closeTo(6.0, 1e-6));
  });

  test('without the decoder the files are not planned at all', () async {
    manifest('4');
    final report = await build(const <ModelDecoder>[]);
    expect(report.dependencies, isEmpty);
  });

  test('settingsOf answers only the plugin asked for, without its id', () {
    final context = ModelDecodeContext(
      bytes: Uint8List(0),
      request: ModelLoadRequest(
        source: const _Nowhere(),
        importSettings: const <String, Object?>{
          'acme_tri.size': 4,
          'acme_tri.look': <String, Object?>{'tint': 'red'},
          'acme_trio.size': 9,
        },
      ),
      resolveUri: const _Nowhere().resolveUri,
    );
    expect(context.settingsOf('acme_tri'), <String, Object?>{
      'size': 4,
      'look': <String, Object?>{'tint': 'red'},
    });
    expect(context.settingsOf('nobody'), isEmpty);
  });

  test('a registry hands the request its settings on', () {
    final request = ModelDecoders().withDecoders(
      const ModelLoadRequest(
        source: _Nowhere(),
        importSettings: <String, Object?>{'acme_tri.size': 4},
      ),
    );
    expect(request.importSettings, <String, Object?>{'acme_tri.size': 4});
  });
}

/// A source nothing reads.
final class _Nowhere extends AssetSource {
  const _Nowhere();

  @override
  String get key => 'nowhere';

  @override
  Future<Uint8List> read(AssetRead request) async => Uint8List(0);

  @override
  AssetUriResolver get resolveUri =>
      (AssetRequest request) async => Uint8List(0);
}
