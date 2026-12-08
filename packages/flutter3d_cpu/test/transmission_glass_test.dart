// A test, not a fixed step: it may time itself and check a result with
// the machine's own math.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// Glass that shows the scene behind it — `M3`, `transmission-glass`.
///
///     dart test test/transmission_glass_test.dart
///
/// A frame that holds a transmissive draw splits the scene around a copy of
/// itself: the opaque half, `scene color copy`, then `transparent` with the
/// glass reading the copy. Read off the scene target and the copy on the
/// software rasteriser, whose textures keep the floats a shader wrote, by a
/// node of the test's own that reads them after the composite.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_hardware/testing.dart';
// The generated uniform tables are shared by the engine and its backends,
// released together, and are nobody else's API since 1.0.
// ignore: implementation_imports
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_shaders/backend.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart' show Vector4;

const int _size = 48;

/// The wall's two halves, unlit, so the scene target holds them exactly —
/// authored in sRGB, as a base colour is.
final Vector4 _red = Vector4(0.8, 0.1, 0.1, 1.0);
final Vector4 _blue = Vector4(0.1, 0.2, 0.9, 1.0);

/// [srgb] as the scene target holds it: linear light.
Vector4 _linear(Vector4 srgb) {
  double channel(double c) =>
      c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  return Vector4(channel(srgb.x), channel(srgb.y), channel(srgb.z), srgb.w);
}

/// Copies [id] out as floats each frame it runs, after the composite.
final class _Probe extends RenderNode {
  _Probe(this._device, this.id);

  final CpuDevice _device;
  final ResourceId id;
  Float32List? last;
  int width = 0;

  @override
  String get name => 'probe ${id.name}';

  @override
  RenderAnchor get defaultAnchor => RenderAnchor.beforePresent;

  @override
  List<ResourceId> get reads => <ResourceId>[FrameResourceIds.frame, id];

  @override
  List<ResourceId> get writes => const <ResourceId>[FrameResourceIds.frame];

  @override
  void execute(RenderFrame frame) {
    final texture = frame.resources.texture(id);
    last = _device.readHdrPixels(texture);
    width = texture.width;
    frame.resources.provide(
      FrameResourceIds.frame,
      frame.resources.texture(FrameResourceIds.frame),
    );
  }
}

/// A pane of the layered model, facing the camera unless [yaw] turns it.
MeshNode _glass(
  DeviceMesh quad, {
  double transmission = 1.0,
  double roughness = 0.0,
  double thickness = 0.0,
  double yaw = 0.0,
  double clearcoat = 0.0,
}) =>
    MeshNode(
        quad,
        RenderMaterial(
          lighting: LightingModel.pbrLayered,
          baseColor: LinearColor.fromSrgb(1.0, 1.0, 1.0, 1.0),
          roughness: roughness,
          extensions: MaterialExtensions(
            transmission: transmission,
            thickness: thickness,
            clearcoat: clearcoat,
          ),
          doubleSided: true,
        ),
      )
      ..setPosition(0.0, 0.0, -2.0)
      ..setRotationYawPitchRoll(yaw, math.pi / 2, 0.0);

/// A drawn frame: its HDR pixels, the result, and the copy of what lay
/// behind the pane when the copy was read.
final class _Frame {
  const _Frame({required this.hdr, required this.result, required this.copy});

  final Float32List hdr;
  final FrameResult result;
  final Float32List? copy;
}

/// A pixel of the frame, by column and row.
final class _Pixel {
  const _Pixel({required this.x, required this.y});

  final int x;
  final int y;

  @override
  String toString() => '($x, $y)';
}

/// A pixel, and the wall colour seen through the pane there.
final class _Through {
  const _Through(this.pixel, this.wall);

  final _Pixel pixel;
  final Vector4 wall;
}

/// The wall — red left of [seam], blue right of it — two metres behind a
/// pane, drawn with [settings] and read back.
_Frame _render({
  MeshNode Function(DeviceMesh quad)? pane,
  RenderSettings settings = const RenderSettings(
    bloom: BloomSettings(enabled: false),
  ),
  int size = _size,
  double seam = 0.0,
  bool readCopy = false,
  Set<RenderStep> stepsOff = const <RenderStep>{},
  List<MeshNode Function(DeviceMesh quad)> extra =
      const <MeshNode Function(DeviceMesh)>[],
}) {
  final device = CpuDevice(
    width: size,
    height: size,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final quad = DeviceMesh.upload(
    device,
    const PlaneShape(width: 1.2, depth: 1.2).build(),
  );
  final half = DeviceMesh.upload(
    device,
    const PlaneShape(width: 3.0, depth: 6.0).build(),
  );
  MeshNode wall(double x, Vector4 color) =>
      MeshNode(
          half,
          RenderMaterial(
            lighting: LightingModel.unlit,
            baseColor: _fromSrgb(color),
          ),
        )
        ..setPosition(x, 0.0, -4.0)
        ..setRotationYawPitchRoll(0.0, math.pi / 2, 0.0);
  final camera = CameraNode();
  final scene = Scene()
    ..add(camera)
    ..add(wall(seam - 1.5, _red))
    ..add(wall(seam + 1.5, _blue));
  if (pane != null) scene.add(pane(quad));
  for (final node in extra) {
    scene.add(node(quad));
  }
  final hdr = _Probe(device, FrameResourceIds.hdrColor);
  final copy = _Probe(device, FrameResourceIds.sceneColor);
  final renderer = Renderer.create(device: device)..renderSteps.addNode(hdr);
  if (readCopy) renderer.renderSteps.addNode(copy);
  final result = renderer.render(
    width: size,
    height: size,
    scene: scene,
    views: <CameraView>[CameraView(camera: camera)],
    settings: settings.without(stepsOff),
  );
  return _Frame(hdr: hdr.last!, result: result, copy: copy.last);
}

Vector4 _at(Float32List hdr, int x, int y, {int width = _size}) {
  final i = (y * width + x) * 4;
  return Vector4(hdr[i], hdr[i + 1], hdr[i + 2], hdr[i + 3]);
}

/// Pixels in the pane's middle, well inside it: left over the red half and
/// right over the blue.
const _Pixel _left = _Pixel(x: 17, y: 24);
const _Pixel _right = _Pixel(x: 31, y: 24);

void main() {
  test('transmission-glass: the pane shows the wall behind it', () {
    // Mutation: bind black in the copy's place in `_encodeNode`. Both
    // halves of the pane read nothing and come out black.
    final frame = _render(pane: _glass);
    // Head-on through clear glass: all of the wall, less the four and a
    // half per cent the dielectric reflects at this angle.
    for (final _Through(:pixel, :wall) in <_Through>[
      _Through(_left, _linear(_red)),
      _Through(_right, _linear(_blue)),
    ]) {
      final seen = _at(frame.hdr, pixel.x, pixel.y);
      for (var c = 0; c < 3; c++) {
        expect(
          seen[c],
          closeTo(wall[c] * 0.955, 0.01),
          reason: 'pixel $pixel channel $c',
        );
      }
    }
  });

  test('the frame is split around the copy only when it holds glass', () {
    List<String> ran(FrameResult result) =>
        result.passes.map((p) => p.name).toList();
    final glass = _render(pane: _glass).result;
    expect(
      ran(glass).where(
        (n) => <String>{'scene', 'scene color copy', 'transparent'}.contains(n),
      ),
      <String>['scene', 'scene color copy', 'transparent'],
    );

    // A layered pane with no transmission: the two nodes are registered,
    // culled, and the scene is drawn in one pass.
    final plain = _render(
      pane: (q) => _glass(q, transmission: 0.0, clearcoat: 1),
    );
    expect(ran(plain.result), isNot(contains('scene color copy')));
    expect(ran(plain.result), isNot(contains('transparent')));
    expect(
      plain.result.skipped.map((s) => s.name),
      containsAll(<String>['scene color copy', 'transparent']),
    );
  });

  test('a frame without glass draws the bytes it drew before', () {
    // The default path: the same frame with the two steps switched off is
    // the frame as it was before they existed.
    MeshNode coated(DeviceMesh q) =>
        _glass(q, transmission: 0.0, clearcoat: 1.0);
    final now = _render(pane: coated).hdr;
    final before = _render(
      pane: coated,
      stepsOff: const <RenderStep>{
        RenderStep.sceneColorCopy,
        RenderStep.transparent,
      },
    ).hdr;
    expect(now, before);
  });

  test('switched off, the glass reads the environment as it did', () {
    // Mutation: ignore `RenderStep.transparent` in `_SceneNode` (split on
    // `transparent.active`). The frame throws or shows the wall.
    final frame = _render(
      pane: _glass,
      stepsOff: const <RenderStep>{RenderStep.transparent},
    );
    expect(frame.result.skipReasonOf('transparent'), PassSkip.switchedOff);
    // No environment and no copy: both halves see the same flat ambient.
    final left = _at(frame.hdr, _left.x, _left.y);
    final right = _at(frame.hdr, _right.x, _right.y);
    for (var c = 0; c < 3; c++) {
      expect(left[c], closeTo(right[c], 1e-6));
    }
    expect(left.x, lessThan(_linear(_red).x * 0.5));
  });

  test('the copy switched off keeps the split, reading the environment', () {
    // Mutation: drop `RenderStep.sceneColorCopy.isOn` from the copy node's
    // `active`. The copy runs, and the glass shows the wall behind it.
    final frame = _render(
      pane: _glass,
      stepsOff: const <RenderStep>{RenderStep.sceneColorCopy},
    );
    final ran = frame.result.passes.map((p) => p.name);
    expect(ran, contains('transparent'));
    expect(ran, isNot(contains('scene color copy')));
    expect(frame.result.skipReasonOf('scene color copy'), PassSkip.switchedOff);
    final left = _at(frame.hdr, _left.x, _left.y);
    final right = _at(frame.hdr, _right.x, _right.y);
    for (var c = 0; c < 3; c++) {
      expect(left[c], closeTo(right[c], 1e-6));
    }
  });

  test('each level of the copy is the mean of the scene under it', () {
    // Mutation: halve the columns' offsets in `SceneColorCopyShader`. A
    // block then averages the wrong texels, and the one on the seam shows.
    const size = 64;
    // The seam off every level's block boundaries, so a block that averages
    // the wrong texels straddles it and shows.
    final frame = _render(pane: _glass, size: size, seam: 0.37, readCopy: true);
    final copy = frame.copy!;
    final width = size + size ~/ 2;
    // The base: the scene as the opaque half left it, glass not yet drawn.
    final base = List<Vector4>.generate(
      size * size,
      (i) => _at(copy, i % size, i ~/ size, width: width),
    );
    expect(base[24 * size + 16].x, closeTo(_linear(_red).x, 1e-6));
    var top = 0;
    for (var level = 1; level <= 5; level++) {
      final side = size >> level;
      final scale = 1 << level;
      for (var y = 0; y < side; y++) {
        for (var x = 0; x < side; x++) {
          final mean = Vector4.zero();
          for (var j = 0; j < scale; j++) {
            for (var i = 0; i < scale; i++) {
              mean.add(base[(y * scale + j) * size + x * scale + i]);
            }
          }
          mean.scale(1.0 / (scale * scale));
          final texel = _at(copy, size + x, top + y, width: width);
          for (var c = 0; c < 3; c++) {
            expect(
              texel[c],
              closeTo(mean[c], 1e-4),
              reason: 'level $level texel ($x, $y) channel $c',
            );
          }
        }
      }
      top += side;
    }
  });

  test('rough glass reads a blurred level of the copy', () {
    // Mutation: drop the roughness from the level `SceneBehind` chooses.
    // Rough glass reads the sharp base and keeps the seam.
    double contrast(Float32List hdr) =>
        (_at(hdr, _left.x, _left.y).x - _at(hdr, _right.x, _right.y).x).abs();
    final clear = _render(pane: _glass).hdr;
    final frosted = _render(pane: (q) => _glass(q, roughness: 1.0)).hdr;
    expect(contrast(clear), greaterThan(0.4));
    expect(contrast(frosted), lessThan(contrast(clear) * 0.5));
  });

  test('frosted glass blurs by the width of the frame, not the chain', () {
    // Mutation: scale the level `sceneBehind` chooses by the chain's length
    // (`top`) rather than log2 of its base width. At half roughness a
    // 128-texel frame then reads level 2.5, a blur of under six texels,
    // where log2(128) * 0.5 reads 3.5, about eleven.
    const size = 128;
    final frame = _render(pane: (q) => _glass(q, roughness: 0.5), size: size);
    // Across the pane's middle row: how many pixels the seam's red takes to
    // fall from nine tenths of its drop to one tenth.
    final row = <double>[
      for (var x = 48; x <= 80; x++)
        _at(frame.hdr, x, size ~/ 2, width: size).x,
    ];
    final high = row.reduce(math.max);
    final low = row.reduce(math.min);
    final spread = row
        .where(
          (r) => r < low + 0.9 * (high - low) && r > low + 0.1 * (high - low),
        )
        .length;
    // Ten on this frame, four with the old slope.
    expect(spread, greaterThanOrEqualTo(8));
  });

  test('a thick pane bends what is behind it and a thin one does not', () {
    // Mutation: leave the thickness out of the exit point in
    // `sceneBehind`. The turned pane reads straight through either way.
    MeshNode turned(DeviceMesh q, double thickness) =>
        _glass(q, thickness: thickness, yaw: 0.6);
    final thin = _render(pane: (q) => turned(q, 0.0)).hdr;
    final thick = _render(pane: (q) => turned(q, 1.5)).hdr;
    var moved = 0;
    for (var i = 0; i < thin.length; i += 4) {
      if ((thin[i] - thick[i]).abs() > 0.05) moved++;
    }
    expect(moved, greaterThan(10));
    // Outside the pane nothing changes: the wall's corners are the wall.
    expect(_at(thick, 1, 1).x, closeTo(_linear(_red).x, 1e-6));
    expect(_at(thick, _size - 2, 1).z, closeTo(_linear(_blue).z, 1e-6));
  });

  test('a transparent pane in front still lands over the glass', () {
    // The transparent half moves to the second pass with the glass, sorted
    // and under weighted blended transparency both.
    MeshNode veil(DeviceMesh q) =>
        MeshNode(
            q,
            RenderMaterial(
              lighting: LightingModel.unlit,
              baseColor: LinearColor.fromSrgb(0.0, 1.0, 0.0, 0.5),
              alphaMode: MaterialAlphaMode.blend,
              doubleSided: true,
            ),
          )
          ..setPosition(0.0, 0.0, -1.5)
          ..setRotationYawPitchRoll(0.0, math.pi / 2, 0.0);
    for (final mode in TransparencyMode.values) {
      final settings = RenderSettings(
        bloom: const BloomSettings(enabled: false),
        transparency: mode,
      );
      final frame = _render(
        pane: _glass,
        extra: <MeshNode Function(DeviceMesh)>[veil],
        settings: settings,
      );
      final seen = _at(frame.hdr, _left.x, _left.y);
      // Half the veil's green over half the glass's red.
      expect(seen.y, greaterThan(0.4), reason: '$mode');
      expect(
        seen.x,
        closeTo(_linear(_red).x * 0.955 * 0.5, 0.02),
        reason: '$mode',
      );
    }
  });

  test('a thin blended pane shows the glass behind it, not the copy', () {
    // A tinted volume behind a thin pane that blends. Both transmit, so
    // neither is in the copy; the pane lets the target through instead,
    // and the target by then holds the volume.
    MeshNode volume(DeviceMesh quad) =>
        MeshNode(
            quad,
            RenderMaterial(
              lighting: LightingModel.pbrLayered,
              baseColor: LinearColor.fromSrgb(1.0, 1.0, 1.0, 1.0),
              roughness: 0.0,
              extensions: MaterialExtensions(
                transmission: 1.0,
                thickness: 0.1,
                attenuationColor: LinearColor(0.1, 0.9, 0.1),
                attenuationDistance: 0.1,
              ),
              doubleSided: true,
            ),
          )
          ..setPosition(0.0, 0.0, -2.5)
          ..setRotationYawPitchRoll(0.0, math.pi / 2, 0.0);
    MeshNode pane(DeviceMesh quad) =>
        MeshNode(
            quad,
            RenderMaterial(
              lighting: LightingModel.pbrLayered,
              baseColor: LinearColor.fromSrgb(1.0, 1.0, 1.0, 0.2),
              roughness: 0.0,
              alphaMode: MaterialAlphaMode.blend,
              extensions: MaterialExtensions(transmission: 1.0),
              doubleSided: true,
            ),
          )
          ..setPosition(0.0, 0.0, -1.5)
          ..setRotationYawPitchRoll(0.0, math.pi / 2, 0.0);
    final bare = _at(_render(pane: volume).hdr, _left.x, _left.y);
    final paned = _at(
      _render(pane: volume, extra: [pane]).hdr,
      _left.x,
      _left.y,
    );
    // Mutation: read the copy for a thin pane as before. A fifth of the
    // red wall comes back over the green, and red more than doubles.
    for (var c = 0; c < 3; c++) {
      expect(paned[c], closeTo(bare[c], 0.01), reason: 'channel $c');
    }
    // And the volume is there to be seen: it takes most of the wall's red.
    expect(bare.x, lessThan(_linear(_red).x * 0.2));
  });

  test('a convex volume is thinner where it is crossed at a slant', () {
    // The same tinted pane as a slab and as a convex body. Head-on the ray
    // crosses all of either; turned, the body's path is shortened by how
    // squarely the bent ray meets it and the slab's is not.
    MeshNode Function(DeviceMesh) tinted({
      required bool convex,
      double yaw = 0.0,
    }) =>
        (quad) =>
            MeshNode(
                quad,
                RenderMaterial(
                  lighting: LightingModel.pbrLayered,
                  baseColor: LinearColor.fromSrgb(1.0, 1.0, 1.0, 1.0),
                  roughness: 0.0,
                  extensions: MaterialExtensions(
                    transmission: 1.0,
                    ior: 1.5,
                    thickness: 0.2,
                    convexVolume: convex,
                    attenuationColor: LinearColor(0.2, 0.2, 0.2),
                    attenuationDistance: 0.2,
                  ),
                  doubleSided: true,
                ),
              )
              ..setPosition(0.0, 0.0, -2.0)
              ..setRotationYawPitchRoll(yaw, math.pi / 2, 0.0);
    Vector4 seen(bool convex, double yaw) => _at(
      _render(
        pane: tinted(convex: convex, yaw: yaw),
        seam: 1.0,
      ).hdr,
      _size ~/ 2,
      _size ~/ 2,
    );
    expect(seen(true, 0.0).x, closeTo(seen(false, 0.0).x, 0.005));
    // Turned by 0.9 the bent ray meets the body at a cosine of 0.85, so it
    // keeps 0.2^0.85 of the red where the slab keeps 0.2: 1.27 times as much.
    // Mutation: drop the `convexVolume` lane in `_encodeNode`, and the two
    // turned panes are the same.
    expect(seen(true, 0.9).x, greaterThan(seen(false, 0.9).x * 1.2));
  });

  test('every declared slot is bound on a split frame', () {
    // `scene_color_texture` is the layered stage's sixteenth sampler; a
    // draw that left it unbound is a crash on Metal.
    final device = FakeBackend(stageBindings: stageBindings);
    final quad = DeviceMesh.upload(
      device,
      const PlaneShape(width: 1.2, depth: 1.2).build(),
    );
    final camera = CameraNode();
    final scene = Scene()
      ..add(camera)
      ..add(_glass(quad));
    final result = Renderer.create(device: device).render(
      width: 32,
      height: 32,
      scene: scene,
      views: <CameraView>[CameraView(camera: camera)],
    );
    expect(device.bindingViolations, isEmpty);
    expect(result.passes.map((p) => p.name), contains('transparent'));
    // Multisampled targets are tile memory, and the second pass cannot load
    // them: the frame says why it drew with one sample.
    expect(result.antiAliasing.msaaDeclined, contains('transmissive'));
  });
}

/// A `Vector4` holding a colour sRGB-encoded, as the linear colour it names.
LinearColor _fromSrgb(Vector4 c) => LinearColor.fromSrgb(c.x, c.y, c.z, c.w);
