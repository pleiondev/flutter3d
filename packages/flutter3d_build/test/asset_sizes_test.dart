/// The asset build says what took the bytes: every model it carries, its
/// size, and how much of it is geometry, textures, animation and the rest.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d_build/flutter3d_build.dart';
import 'package:flutter3d_core/formats.dart';
import 'package:flutter3d_core/geometry.dart' show MeshData;
import 'package:test/test.dart';

import 'lod_generate_test.dart' show sphereObj;

void main() {
  late Directory scratch;

  setUp(() => scratch = Directory.systemTemp.createTempSync('f3d_sizes_'));
  tearDown(() => scratch.deleteSync(recursive: true));

  test('an .f3d splits into parts that add up to the file, the images and '
      'meshes measured as the reader sees them', () {
    final bytes = File(
      '../flutter3d_core/test/fixtures/v2/everything.f3d',
    ).readAsBytesSync();
    final size = AssetSize.ofF3d(
      path: 'everything.f3d',
      source: 'everything.glb',
      bytes: bytes,
    );
    final document = F3dDocument.parse(bytes);

    expect(size.bytes, bytes.length);
    expect(
      size.geometry + size.textures + size.animation + size.other,
      size.bytes,
    );
    expect(size.other, greaterThan(0), reason: 'the tables are not free');
    expect(document.images, isNotEmpty);
    expect(document.animations, isNotEmpty);
    expect(size.animation, greaterThan(0));
    expect(
      size.textures,
      document.images.fold<int>(0, (sum, i) => sum + i.bytes.length),
    );
    final meshes = <Object>{
      for (final surface in document.surfaces) surface.mesh,
    };
    final meshBytes = meshes.cast<MeshData>().fold<int>(
      0,
      (sum, mesh) =>
          sum + mesh.vertices.lengthInBytes + mesh.indices.lengthInBytes,
    );
    expect(size.geometry, greaterThanOrEqualTo(meshBytes));
    expect(size.geometry, greaterThan(0));
    expect(size.toJson().keys, containsAll(AssetSize.kinds));
  });

  test('bytes that are not an .f3d are all "other"', () {
    final size = AssetSize.ofF3d(
      path: 'x.f3d',
      source: 'x.obj',
      bytes: Uint8List.fromList(List<int>.filled(64, 7)),
    );
    expect(size.byKind, <String, int>{
      'geometry': 0,
      'textures': 0,
      'animation': 0,
      'other': 64,
    });
  });

  test('the build report weighs every model it carries, converted or left '
      'alone, largest first', () async {
    final project = Directory('${scratch.path}/project')..createSync();
    Directory('${project.path}/assets_src').createSync();
    File('${project.path}/assets_src/ball.obj').writeAsStringSync(sphereObj());
    File('${project.path}/assets_src/tri.gltf').writeAsStringSync(
      File('test/fixtures/convert/triangle.gltf').readAsStringSync(),
    );
    final log = _Lines();

    final first = await runAssetBuild(project, log: log);
    expect(first.sizes, hasLength(2));
    expect(first.sizes.first.source, endsWith('ball.obj'));
    expect(first.sizes.first.bytes, greaterThan(first.sizes.last.bytes));
    final ball = first.sizes.first;
    expect(
      ball.bytes,
      File('${project.path}/flutter3d_generated/ball.f3d').lengthSync(),
    );
    expect(ball.geometry, greaterThan(ball.other));
    expect(first.totalBytes, first.sizes.fold<int>(0, (s, e) => s + e.bytes));
    expect(
      first.bytesByKind.values.fold<int>(0, (s, e) => s + e),
      first.totalBytes,
    );
    expect(log.text, contains('of models (geometry'));

    // Nothing changed: nothing converts, and both still ship.
    final again = await runAssetBuild(project, log: _Lines());
    expect(again.converted, isEmpty);
    expect(again.sizes.map((s) => s.bytes), first.sizes.map((s) => s.bytes));
  });
}

final class _Lines implements IOSink {
  final StringBuffer _buffer = StringBuffer();
  String get text => _buffer.toString();

  @override
  void writeln([Object? object = '']) => _buffer.writeln(object);
  @override
  void write(Object? object) => _buffer.write(object);
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
