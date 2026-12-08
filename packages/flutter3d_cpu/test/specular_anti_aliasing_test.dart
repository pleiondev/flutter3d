// A test, not a fixed step: it may time itself and check a result with
// the machine's own math.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// Fine metal ridges stop shimmering by default — `A6`, geometric specular
/// anti-aliasing.
///
///     dart test test/specular_anti_aliasing_test.dart
///
/// A polished plane corrugated finer than a pixel, its normals swinging from
/// one side to the other every column of vertices, slid across the frame a
/// quarter of a pixel at a time. Each pixel's light jumps between frames as
/// a highlight the size of a ridge lands on or off it; widening the lobe by
/// how fast the normal turns across the pixel is what stops it.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';

const int _size = 48;

/// A one-metre plane in [segments] columns whose vertex normals lean
/// [lean] radians left and right in turn, or straight up when [lean] is 0.
MeshData _ridges({required int segments, required double lean}) {
  final mesh = PlaneShape(widthSegments: segments).build();
  final layout = mesh.layout;
  final stride = layout.floatsPerVertex;
  final position = layout.floatOffsetOf(VertexLayout.position.name);
  final normal = layout.floatOffsetOf(VertexLayout.normal.name);
  final vertices = Float32List.fromList(mesh.vertices);
  for (var v = 0; v < mesh.vertexCount; v++) {
    final base = v * stride;
    final column = ((vertices[base + position] + 0.5) * segments).round();
    final side = column.isEven ? 1.0 : -1.0;
    vertices[base + normal] = math.sin(lean) * side;
    vertices[base + normal + 1] = math.cos(lean);
    vertices[base + normal + 2] = 0.0;
  }
  return MeshData(layout: layout, vertices: vertices, indices: mesh.indices);
}

/// The frame's luminance, pixel by pixel, with the plane moved [shift]
/// metres along x.
List<double> _frame({
  required MeshData mesh,
  required double shift,
  required RenderSettings settings,
}) {
  final device = CpuDevice(
    width: _size,
    height: _size,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final camera = CameraNode()
    ..setPosition(0.0, 1.2, 0.0)
    ..setRotationYawPitchRoll(0.0, -math.pi / 2, 0.0);
  final plane = MeshNode(
    DeviceMesh.upload(device, mesh),
    RenderMaterial(
      baseColor: LinearColor.fromSrgb(0.95, 0.93, 0.88, 1.0),
      metallic: 1.0,
      roughness: 0.08,
    ),
  )..setPosition(shift, 0.0, 0.0);
  final light = LightNode(intensity: 4.0 * LightNode.legacyUnit)
    ..setRotationYawPitchRoll(math.pi / 2, -1.2, 0.0);
  final scene = Scene()
    ..add(plane)
    ..add(light)
    ..add(camera);
  final result = Renderer.create(device: device).render(
    width: _size,
    height: _size,
    scene: scene,
    views: <CameraView>[CameraView(camera: camera)],
    settings: settings.copyWith(
      tonemap: false,
      bloom: const BloomSettings(enabled: false),
    ),
  );
  final Float32List hdr = device.readHdrPixels(result.frame);
  return <double>[
    for (var i = 0; i < hdr.length; i += 4)
      hdr[i] * 0.2126 + hdr[i + 1] * 0.7152 + hdr[i + 2] * 0.0722,
  ];
}

/// How much each pixel's light moves across four frames a quarter of a
/// pixel apart, averaged over the pixels, over the mean light: nought for a
/// picture that holds still as the surface slides.
double _shimmer(MeshData mesh, RenderSettings settings) {
  // The plane fills about 2 · 1.2 · tan(22.5°) ≈ 1 metre of the view, so a
  // pixel is a forty-eighth of a metre.
  const pixel = 1.0 / _size;
  final frames = <List<double>>[
    for (var k = 0; k < 4; k++)
      _frame(mesh: mesh, shift: pixel * 0.25 * k, settings: settings),
  ];
  var spread = 0.0;
  var light = 0.0;
  for (var p = 0; p < frames.first.length; p++) {
    final values = <double>[for (final f in frames) f[p]];
    final mean = values.reduce((a, b) => a + b) / values.length;
    var variance = 0.0;
    for (final v in values) {
      variance += (v - mean) * (v - mean);
    }
    spread += math.sqrt(variance / values.length);
    light += mean;
  }
  return spread / math.max(light, 1e-9);
}

void main() {
  final ridged = _ridges(segments: 96, lean: 0.5);

  test('on by default, with a switch to turn it off', () {
    expect(const RenderSettings().specularAntiAliasing, isTrue);
    expect(
      const RenderSettings().copyWith(specularAntiAliasing: false),
      isNot(const RenderSettings()),
    );
  });

  test('fine ridges shimmer far less with it on', () {
    final off = _shimmer(
      ridged,
      const RenderSettings(specularAntiAliasing: false),
    );
    final on = _shimmer(ridged, const RenderSettings());
    // Mutation: leave the roughness as the material gave it. The two come
    // back equal.
    expect(off, greaterThan(0.0));
    expect(on, lessThan(off * 0.6), reason: 'off $off, on $on');
  });

  test('a flat surface draws exactly as before', () {
    final flat = _ridges(segments: 96, lean: 0.0);
    final off = _frame(
      mesh: flat,
      shift: 0.0,
      settings: const RenderSettings(specularAntiAliasing: false),
    );
    final on = _frame(mesh: flat, shift: 0.0, settings: const RenderSettings());
    expect(on, off);
  });
}
