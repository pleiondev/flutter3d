/// Point clouds: PLY and LAS read into a `PointCloud`, an octree under a
/// point budget, `PointCloudNode.live` written as frames arrive, and the
/// squares `PointCloudContributor` draws for them.
///
///     dart test test/point_cloud_test.dart
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _size = 48;

final class _SceneProbe extends RenderNode {
  _SceneProbe(this._device);

  final CpuDevice _device;
  Float32List? last;

  @override
  String get name => 'scene probe';

  @override
  List<ResourceId> get reads => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  List<ResourceId> get writes => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  void execute(RenderFrame frame) {
    final scene = frame.resources.texture(FrameResourceIds.hdrColor);
    last = _device.readHdrPixels(scene);
    frame.resources.provide(FrameResourceIds.hdrColor, scene);
  }
}

final class _Stage {
  _Stage(this.cloud) {
    device = CpuDevice(
      width: _size,
      height: _size,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    camera = CameraNode()
      ..setPosition(0.0, 0.0, 5.0)
      ..lookAt(Vector3.zero());
    scene = Scene()
      ..add(camera)
      ..add(cloud);
    probe = _SceneProbe(device);
    contributor = PointCloudContributor(cloud);
    renderer = Renderer.create(device: device)..renderSteps.addNode(probe);
    renderer.renderSteps.addContributor(contributor);
  }

  final PointCloudNode cloud;
  late final CpuDevice device;
  late final CameraNode camera;
  late final Scene scene;
  late final _SceneProbe probe;
  late final PointCloudContributor contributor;
  late final Renderer renderer;

  Float32List draw([RenderSettings? settings]) {
    renderer.render(
      width: _size,
      height: _size,
      scene: scene,
      views: <CameraView>[CameraView(camera: camera)],
      settings:
          settings ??
          const RenderSettings(
            bloom: BloomSettings(enabled: false),
            tonemap: false,
          ),
    );
    return probe.last!;
  }
}

Vector4 _at(Float32List frame, int x, int y) {
  final i = (y * _size + x) * 4;
  return Vector4(frame[i], frame[i + 1], frame[i + 2], frame[i + 3]);
}

int _lit(Float32List frame, {double threshold = 0.5}) {
  var n = 0;
  for (var p = 0; p < _size * _size; p++) {
    if (frame[p * 4] > threshold) n++;
  }
  return n;
}

/// A binary PLY of [points] (x, y, z, r, g, b each), little or big endian,
/// with a face element after the vertices that nothing should read.
Uint8List _ply(
  List<List<num>> points, {
  Endian endian = Endian.little,
  bool withFaces = true,
}) {
  final name = endian == Endian.little
      ? 'binary_little_endian'
      : 'binary_big_endian';
  final header = StringBuffer()
    ..writeln('ply')
    ..writeln('format $name 1.0')
    ..writeln('comment written by the test')
    ..writeln('element vertex ${points.length}')
    ..writeln('property double x')
    ..writeln('property double y')
    ..writeln('property double z')
    ..writeln('property uchar red')
    ..writeln('property uchar green')
    ..writeln('property uchar blue');
  if (withFaces) {
    header
      ..writeln('element face 1')
      ..writeln('property list uchar int vertex_indices');
  }
  header.writeln('end_header');
  final head = latin1.encode(header.toString());
  final body = ByteData(points.length * 27 + (withFaces ? 13 : 0));
  var at = 0;
  for (final p in points) {
    body
      ..setFloat64(at, p[0].toDouble(), endian)
      ..setFloat64(at + 8, p[1].toDouble(), endian)
      ..setFloat64(at + 16, p[2].toDouble(), endian)
      ..setUint8(at + 24, p[3].toInt())
      ..setUint8(at + 25, p[4].toInt())
      ..setUint8(at + 26, p[5].toInt());
    at += 27;
  }
  if (withFaces) {
    body.setUint8(at, 3);
    for (var k = 0; k < 3; k++) {
      body.setInt32(at + 1 + k * 4, k, endian);
    }
  }
  return Uint8List.fromList(<int>[...head, ...body.buffer.asUint8List()]);
}

/// A LAS 1.2 file of [points] (x, y, z in metres) in point [format], with
/// colours where the format has them and intensity where not.
Uint8List _las(List<List<double>> points, {int format = 2}) {
  const headerSize = 227;
  final recordLength = switch (format) {
    0 => 20,
    2 => 26,
    3 => 34,
    _ => throw ArgumentError(format),
  };
  final data = ByteData(headerSize + points.length * recordLength);
  for (final (i, c) in 'LASF'.codeUnits.indexed) {
    data.setUint8(i, c);
  }
  data
    ..setUint8(24, 1)
    ..setUint8(25, 2)
    ..setUint16(94, headerSize, Endian.little)
    ..setUint32(96, headerSize, Endian.little)
    ..setUint8(104, format)
    ..setUint16(105, recordLength, Endian.little)
    ..setUint32(107, points.length, Endian.little);
  const scale = 0.001;
  const offset = <double>[500000.0, 6000000.0, 100.0];
  for (var a = 0; a < 3; a++) {
    data
      ..setFloat64(131 + a * 8, scale, Endian.little)
      ..setFloat64(155 + a * 8, offset[a], Endian.little);
  }
  final mins = <double>[
    for (var a = 0; a < 3; a++)
      points.map((p) => p[a]).reduce((x, y) => x < y ? x : y),
  ];
  final maxs = <double>[
    for (var a = 0; a < 3; a++)
      points.map((p) => p[a]).reduce((x, y) => x > y ? x : y),
  ];
  for (var a = 0; a < 3; a++) {
    data
      ..setFloat64(179 + a * 16, maxs[a], Endian.little)
      ..setFloat64(187 + a * 16, mins[a], Endian.little);
  }
  for (final (n, p) in points.indexed) {
    final at = headerSize + n * recordLength;
    for (var a = 0; a < 3; a++) {
      data.setInt32(
        at + a * 4,
        ((p[a] - offset[a]) / scale).round(),
        Endian.little,
      );
    }
    data.setUint16(at + 12, 1000 * (n + 1), Endian.little);
    if (format == 2) {
      data
        ..setUint16(at + 20, 0xFF00, Endian.little)
        ..setUint16(at + 22, 0x8000, Endian.little)
        ..setUint16(at + 24, 0x0000, Endian.little);
    }
  }
  return data.buffer.asUint8List();
}

/// [n] × [n] points on a square [side] metres across at z = 0, all [rgb].
PointCloud _grid(int n, double side, List<int> rgb) {
  final positions = Float32List(n * n * 3);
  final colors = Uint8List(n * n * 4);
  for (var j = 0; j < n; j++) {
    for (var i = 0; i < n; i++) {
      final k = j * n + i;
      positions[k * 3] = (i / (n - 1) - 0.5) * side;
      positions[k * 3 + 1] = (j / (n - 1) - 0.5) * side;
      colors
        ..[k * 4] = rgb[0]
        ..[k * 4 + 1] = rgb[1]
        ..[k * 4 + 2] = rgb[2]
        ..[k * 4 + 3] = 255;
    }
  }
  return PointCloud(positions: positions, colors: colors);
}

void main() {
  group('PLY', () {
    test('binary, both byte orders: positions from an origin, colours', () {
      final points = <List<num>>[
        <num>[1000.25, 2000.5, 3.0, 255, 0, 0],
        <num>[1001.25, 2000.5, 4.0, 0, 255, 0],
      ];
      for (final endian in <Endian>[Endian.little, Endian.big]) {
        final cloud = decodePointPly(_ply(points, endian: endian));
        expect(cloud.count, 2);
        expect(cloud.origin, const WorldPosition(1000.0, 2001.0, 3.0));
        expect(cloud.positions[0], closeTo(0.25, 1e-6));
        expect(cloud.positions[1], closeTo(-0.5, 1e-6));
        expect(cloud.positions[3], closeTo(1.25, 1e-6));
        expect(cloud.positions[5], closeTo(1.0, 1e-6));
        expect(cloud.colors!.sublist(0, 8), <int>[
          255,
          0,
          0,
          255,
          0,
          255,
          0,
          255,
        ]);
      }
    });

    test('ASCII, and intensity as grey when there is no colour', () {
      final text = latin1.encode(
        'ply\nformat ascii 1.0\n'
        'element vertex 2\nproperty float x\nproperty float y\n'
        'property float z\nproperty float intensity\nend_header\n'
        '0 0 0 50\n1 2 3 100\n',
      );
      final cloud = decodePointPly(Uint8List.fromList(text));
      expect(cloud.count, 2);
      expect(cloud.positions.sublist(3), <double>[1, 2, 3]);
      expect(cloud.colors!.sublist(0, 8), <int>[
        128,
        128,
        128,
        255,
        255,
        255,
        255,
        255,
      ]);
    });

    test('refuses what it cannot read, by name', () {
      expect(
        () => decodePointPly(Uint8List.fromList(latin1.encode('solid x'))),
        throwsA(isA<PointCloudFormatException>()),
      );
      final noZ = latin1.encode(
        'ply\nformat ascii 1.0\nelement vertex 1\n'
        'property float x\nproperty float y\nend_header\n0 0\n',
      );
      expect(
        () => decodePointPly(Uint8List.fromList(noZ)),
        throwsA(isA<PointCloudFormatException>()),
      );
    });
  });

  group('LAS', () {
    test('format 2: scaled coordinates from the survey corner, colour', () {
      final cloud = decodeLas(
        _las(<List<double>>[
          <double>[500010.0, 6000020.0, 110.0],
          <double>[500012.5, 6000021.0, 111.0],
        ]),
      );
      expect(cloud.count, 2);
      expect(cloud.origin, const WorldPosition(500010.0, 6000020.0, 110.0));
      expect(cloud.positions[3], closeTo(2.5, 1e-3));
      expect(cloud.positions[4], closeTo(1.0, 1e-3));
      expect(cloud.colors!.sublist(0, 4), <int>[255, 128, 0, 255]);
    });

    test('format 0: intensity as grey; LAZ refused by name', () {
      final cloud = decodeLas(
        _las(<List<double>>[
          <double>[500000.0, 6000000.0, 100.0],
          <double>[500001.0, 6000000.0, 100.0],
        ], format: 0),
      );
      expect(cloud.colors![0], 127);
      expect(cloud.colors![4], 255);
      final laz = _las(<List<double>>[
        <double>[500000.0, 6000000.0, 100.0],
      ])..[104] = 0x82;
      expect(
        () => decodeLas(laz),
        throwsA(
          isA<PointCloudFormatException>().having(
            (e) => e.message,
            'message',
            contains('LAZ'),
          ),
        ),
      );
    });
  });

  group('PointOctree', () {
    test('every point once, each cell one run, leaves within capacity', () {
      final cloud = _grid(60, 10.0, <int>[255, 255, 255]);
      final tree = PointOctree.build(cloud.positions, leafCapacity: 200);
      final seen = List<bool>.filled(cloud.count, false);
      for (final i in tree.order) {
        expect(seen[i], isFalse);
        seen[i] = true;
      }
      expect(seen.every((s) => s), isTrue);
      void check(PointOctreeCell cell) {
        if (cell.isLeaf) {
          expect(cell.count, lessThanOrEqualTo(200));
          return;
        }
        var at = cell.start;
        for (final child in cell.children) {
          expect(child.start, at);
          at += child.count;
          check(child);
        }
        expect(at, cell.start + cell.count);
      }

      check(tree.root);
      expect(tree.root.count, cloud.count);
    });
  });

  group('PointCloudNode', () {
    test('stands at its cloud\'s origin, so its points keep their places', () {
      final cloud = PointCloud(
        positions: Float32List.fromList(<double>[0.5, 0, 0]),
        origin: const WorldPosition(500000.0, 0.0, 10.0),
      );
      final node = PointCloudNode(cloud);
      final scene = Scene()..add(node);
      final p = node.worldPositionOf(0, origin: scene.origin);
      expect(p.x, closeTo(500000.5, 1e-6));
      expect(p.z, closeTo(10.0, 1e-6));
    });

    test('a budget caps what a view selects, and nothing off screen is', () {
      final node = PointCloudNode(
        _grid(200, 4.0, <int>[255, 255, 255]),
        budget: 5000,
        leafCapacity: 512,
      );
      final camera = CameraNode()
        ..setPosition(0.0, 0.0, 3.0)
        ..lookAt(Vector3.zero());
      final runs = <PointRun>[];
      final drawn = node.selectRuns(camera.viewProjection(1.0), 400.0, runs);
      expect(drawn, lessThanOrEqualTo(5000 + runs.length));
      expect(drawn, greaterThan(2500));
      camera.lookAt(Vector3(0.0, 0.0, 10.0));
      expect(node.selectRuns(camera.viewProjection(1.0), 400.0, runs), 0);
    });

    test('draws as squares the size it was asked, in its colour', () {
      // One point, eight pixels across. Mutation: forget the lens — the
      // square is a different size; use the colour bytes without decoding —
      // the red reads 1.0 either way, so the green-blue point checks that.
      final it = _Stage(
        PointCloudNode(
          PointCloud(
            positions: Float32List(3),
            colors: Uint8List.fromList(<int>[255, 0, 0, 255]),
          ),
          pointSize: 8.0,
        ),
      );
      final frame = it.draw();
      expect(_lit(frame), inInclusiveRange(49, 81));
      expect(_at(frame, _size ~/ 2, _size ~/ 2).x, greaterThan(0.99));
      expect(it.contributor.drawnPoints, 1);
    });

    test('a point sized in metres grows as the camera nears it', () {
      final node = PointCloudNode(
        PointCloud(
          positions: Float32List(3),
          colors: Uint8List.fromList(<int>[255, 0, 0, 255]),
        ),
        pointSize: 0.5,
        sizing: PointSizing.metres,
      );
      final it = _Stage(node);
      final far = _lit(it.draw());
      it.camera.setPosition(0.0, 0.0, 2.5);
      final near = _lit(it.draw());
      expect(near, greaterThan(far * 3));
    });

    test('a section cut takes points away on the host', () {
      final it = _Stage(PointCloudNode(_grid(40, 3.0, <int>[255, 0, 0])));
      final whole = _lit(it.draw());
      final halved = _lit(
        it.draw(
          RenderSettings(
            bloom: const BloomSettings(enabled: false),
            tonemap: false,
            clipping: ClippingSettings(
              planes: <ClipPlane>[ClipPlane(normal: Vector3(1.0, 0.0, 0.0))],
            ),
          ),
        ),
      );
      expect(halved, lessThan(whole * 0.6));
      expect(halved, greaterThan(whole * 0.4));
    });

    test('live: a lidar frame of 100k points is written and drawn', () {
      // A hundred thousand points a frame, written in place and drawn whole
      // under a budget that holds them. Mutation: skip the version bump in
      // `write` — the second frame draws the first frame's points.
      final node = PointCloudNode.live(capacity: 100000, pointSize: 1.0);
      final it = _Stage(node);
      final frame = Float32List(100000 * 3);
      for (var i = 0; i < 100000; i++) {
        frame[i * 3] = (i % 316) / 316 * 4.0 - 2.0;
        frame[i * 3 + 1] = (i ~/ 316) / 316 * 4.0 - 2.0;
      }
      final red = Uint8List(100000 * 4);
      for (var i = 0; i < 100000; i++) {
        red
          ..[i * 4] = 255
          ..[i * 4 + 3] = 255;
      }
      node.write(frame, colors: red);
      expect(node.count, 100000);
      final first = it.draw();
      expect(it.contributor.drawnPoints, 100000);
      expect(_at(first, _size ~/ 2, _size ~/ 2).x, greaterThan(0.99));

      final green = Uint8List(100000 * 4);
      for (var i = 0; i < 100000; i++) {
        green
          ..[i * 4 + 1] = 255
          ..[i * 4 + 3] = 255;
      }
      node.write(frame, colors: green);
      final second = it.draw();
      expect(_at(second, _size ~/ 2, _size ~/ 2).y, greaterThan(0.99));
      expect(_at(second, _size ~/ 2, _size ~/ 2).x, lessThan(0.01));

      expect(
        () => node.write(Float32List(3), offset: 100000),
        throwsRangeError,
      );
      node.count = 10;
      expect(node.count, 10);
    });

    test('live: a budget thins evenly rather than dropping the tail', () {
      final node = PointCloudNode.live(capacity: 1000, budget: 100)
        ..write(Float32List(1000 * 3));
      final runs = <PointRun>[];
      final drawn = node.selectRuns(Matrix4.identity(), 100.0, runs);
      expect(drawn, 100);
      expect(runs.single.stride, 10);
    });
  });
}
