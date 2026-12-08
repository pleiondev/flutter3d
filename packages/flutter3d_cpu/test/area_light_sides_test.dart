// A test, not a fixed step: it may time itself and check a result with
// the machine's own math.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// A rectangle light lights one face of the world, the whole of what lies
/// above a surface's horizon, and a clear coat by its own integral — `L7`.
///
///     dart test test/area_light_sides_test.dart
///
/// Three corrections to `gfx-77n`'s panel, each checked here against what it
/// used to get wrong: light through the panel's back, a panel on the horizon
/// read as dark, and a coat whose reflection of the panel was brighter than a
/// mirror's.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_cpu/src/cpu_shaders_builtin.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart' show Vector3, Vector4;

const int _size = 48;

/// The irradiance a rectangle of unit radiance delivers to the origin with
/// normal [n], by midpoint quadrature over [steps]² patches of it: each patch
/// is `cos(surface) · cos(panel) / r²` times its area, with both cosines
/// clamped, which is what a form factor is the closed form of.
double _integrate(
  Vector3 n, {
  required Vector3 center,
  required Vector3 halfWidth,
  required Vector3 halfHeight,
  int steps = 400,
}) {
  final panelNormal = halfWidth.cross(halfHeight)..normalize();
  final patchArea =
      (halfWidth.length * 2.0 / steps) * (halfHeight.length * 2.0 / steps);
  var total = 0.0;
  for (var i = 0; i < steps; i++) {
    final u = (i + 0.5) / steps * 2.0 - 1.0;
    for (var j = 0; j < steps; j++) {
      final v = (j + 0.5) / steps * 2.0 - 1.0;
      final point = center + halfWidth * u + halfHeight * v;
      final distance2 = point.length2;
      final direction = point.normalized();
      final cosSurface = n.dot(direction);
      final cosPanel = -panelNormal.dot(direction);
      if (cosSurface <= 0.0 || cosPanel <= 0.0) continue;
      total += cosSurface * cosPanel / distance2 * patchArea;
    }
  }
  return total;
}

/// The corners `SampleLight` builds for a panel seen from the origin.
List<Vector3> _corners(Vector3 center, Vector3 halfWidth, Vector3 halfHeight) =>
    <Vector3>[
      center - halfWidth - halfHeight,
      center + halfWidth - halfHeight,
      center + halfWidth + halfHeight,
      center - halfWidth + halfHeight,
    ];

/// The HDR frame of [objects] under [light], seen by [camera], with no
/// ambient and no environment: whatever is lit, the panel lit.
Float32List _render(
  List<MeshNode> Function(CpuDevice device) objects, {
  required LightNode? light,
  required CameraNode camera,
}) {
  final device = CpuDevice(
    width: _size,
    height: _size,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final scene = Scene()..ambientIntensity = 0.0;
  for (final node in objects(device)) {
    scene.add(node);
  }
  if (light != null) scene.add(light);
  scene.add(camera);
  final result = Renderer.create(device: device).render(
    width: _size,
    height: _size,
    scene: scene,
    views: <CameraView>[CameraView(camera: camera)],
    settings: const RenderSettings(
      tonemap: false,
      bloom: BloomSettings(enabled: false),
    ),
  );
  return device.readHdrPixels(result.frame);
}

/// A square panel [size] metres across, [height] metres up, facing down.
LightNode _panel({
  double height = 2.0,
  double size = 1.0,
  double intensity = 12.0,
}) =>
    LightNode(type: LightType.area, intensity: intensity * LightNode.legacyUnit)
      ..width = size
      ..height = size
      ..setPosition(0.0, height, 0.0)
      ..setRotationYawPitchRoll(0.0, -math.pi / 2.0, 0.0);

/// The brightest green value in [hdr].
double _peakGreen(Float32List hdr) {
  var peak = 0.0;
  for (var i = 1; i < hdr.length; i += 4) {
    peak = math.max(peak, hdr[i]);
  }
  return peak;
}

void main() {
  group('the diffuse is clipped to the horizon', () {
    // The receiver at the origin looking up; each panel faces it and crosses
    // its horizon somewhere. Unclipped, the part below cancels the part above.
    final up = Vector3(0.0, 1.0, 0.0);
    final cases = <_Panel>[
      _Panel(
        // Symmetric about the horizon: the old sum read exactly nought.
        name: 'a wall panel centred on the horizon',
        n: up,
        center: Vector3(0.0, 0.0, -1.5),
        halfWidth: Vector3(0.8, 0.0, 0.0),
        halfHeight: Vector3(0.0, 0.5, 0.0),
      ),
      _Panel(
        name: 'a wall panel mostly above it',
        n: up,
        center: Vector3(0.3, 0.3, -1.2),
        halfWidth: Vector3(0.8, 0.0, 0.0),
        halfHeight: Vector3(0.0, 0.5, 0.0),
      ),
      _Panel(
        // The side of a sphere under a ceiling panel, near its terminator.
        name: 'a ceiling panel seen from a steep slope',
        n: Vector3(math.sin(1.3), math.cos(1.3), 0.0),
        center: Vector3(-0.4, 1.0, 0.0),
        halfWidth: Vector3(1.0, 0.0, 0.0),
        halfHeight: Vector3(0.0, 0.0, 0.6),
      ),
    ];

    for (final it in cases) {
      test(it.name, () {
        final reference = _integrate(
          it.n,
          center: it.center,
          halfWidth: it.halfWidth,
          halfHeight: it.halfHeight,
        );
        final closed = rectangleFormFactor(
          _corners(it.center, it.halfWidth, it.halfHeight),
          it.n,
        );
        // Mutation: count every edge whole, as the unclipped sum did, and the
        // first case reads nought against 0.046, the second eight per cent
        // short and the third less than half.
        expect(reference, greaterThan(0.02));
        expect(
          (closed - reference).abs() / reference,
          lessThan(0.005),
          reason: 'closed form $closed against reference $reference',
        );
      });
    }

    test('a panel wholly below the horizon delivers nothing', () {
      final closed = rectangleFormFactor(
        _corners(
          Vector3(0.0, -1.0, 0.0),
          Vector3(0.5, 0.0, 0.0),
          Vector3(0.0, 0.0, -0.5),
        ),
        up,
      );
      expect(closed, 0.0);
    });
  });

  group('the panel lights one face of the world', () {
    // A slab above a ceiling panel, its top facing away from the panel's
    // dark back: the floor of the room upstairs.
    List<MeshNode> upstairs(CpuDevice device) => <MeshNode>[
      MeshNode(
        DeviceMesh.upload(
          device,
          CuboidShape(size: Vector3(6.0, 0.4, 6.0)).build(),
        ),
        RenderMaterial(
          baseColor: LinearColor.fromSrgb(0.8, 0.8, 0.8, 1.0),
          roughness: 0.4,
        ),
      )..setPosition(0.0, 3.2, 0.0),
    ];
    CameraNode camera() => CameraNode()
      ..setPosition(0.0, 6.0, -4.0)
      ..lookAt(Vector3(0.0, 3.4, 0.0));

    // What the slab reads with no light on it, and what the background
    // behind it reads, is under a tenth; lit, its top is near one.
    test('the room above a downward panel stays dark', () {
      final below = _render(upstairs, light: _panel(), camera: camera());
      // Mutation: drop both the side test in `sampleLight` and the horizon
      // clip, and the slab's top peaks near two, as lit as if the panel
      // faced it. Either alone keeps it dark: the clipped sum is never
      // positive from behind, and with the clip dropped the side test still
      // turns the point away.
      expect(_peakGreen(below), lessThan(0.15));
    });

    test('and lights it from above', () {
      final above = _render(
        upstairs,
        light: _panel(height: 5.0),
        camera: camera(),
      );
      expect(_peakGreen(above), greaterThan(0.5));
    });
  });

  group('a clear coat reflects a panel by its own integral', () {
    // A floor under a large panel, seen where it mirrors the panel.
    List<MeshNode> Function(CpuDevice) floor(RenderMaterial material) =>
        (device) => <MeshNode>[
          MeshNode(
            DeviceMesh.upload(
              device,
              CuboidShape(size: Vector3(12.0, 0.4, 12.0)).build(),
            ),
            material,
          )..setPosition(0.0, -0.2, 0.0),
        ];
    CameraNode camera() => CameraNode()
      ..setPosition(0.0, 1.0, -2.5)
      ..lookAt(Vector3(0.0, 0.0, 0.0));
    LightNode light() => _panel(size: 3.0);

    test('the coat adds a few per cent of what a mirror reflects', () {
      // The calibration: a white metal as smooth as the model allows
      // reflects the panel whole.
      final mirror = _peakGreen(
        _render(
          floor(
            RenderMaterial(
              lighting: LightingModel.pbrLayered,
              baseColor: LinearColor.fromSrgb(1.0, 1.0, 1.0, 1.0),
              metallic: 1.0,
              roughness: 0.0,
            ),
          ),
          light: light(),
          camera: camera(),
        ),
      );
      RenderMaterial paint({required double coat}) => RenderMaterial(
        lighting: LightingModel.pbrLayered,
        baseColor: LinearColor.fromSrgb(0.02, 0.02, 0.02, 1.0),
        roughness: 0.8,
        extensions: MaterialExtensions(
          clearcoat: coat,
          clearcoatRoughness: 0.0,
        ),
      );
      final bare = _render(
        floor(paint(coat: 0.0)),
        light: light(),
        camera: camera(),
      );
      final coated = _render(
        floor(paint(coat: 1.0)),
        light: light(),
        camera: camera(),
      );
      final added = Iterable<int>.generate(
        bare.length ~/ 4,
        (pixel) => pixel * 4 + 1,
      ).fold(0.0, (peak, i) => math.max(peak, coated[i] - bare[i]));
      // A dielectric of index 1.5 reflects four per cent head-on and more
      // towards grazing, which this view is not far from: about a sixth of
      // the mirror here. Mutation: evaluate the coat at the representative
      // point again, and it adds nineteen times the mirror's whole
      // reflection.
      expect(mirror, greaterThan(0.1));
      expect(added, greaterThan(0.02 * mirror));
      expect(added, lessThan(0.25 * mirror));
    });
  });

  test('the sheen sees the direction to a panel, not its form factor', () {
    // A floor seen at a grazing angle, and a panel whose representative point
    // is 37 degrees off its normal. Under a rectangle `nDotL` is the form
    // factor; the loop multiplies by it, so the lobe must not read it too.
    final view = Vector3(0.0, 0.3, -math.sqrt(1.0 - 0.09));
    final surface = Surface(
      Vector3.all(0.5),
      1.0,
      Vector3(0.0, 1.0, 0.0),
      Vector3.zero(),
      Vector3.zero(),
      0.0,
      0.8,
      view,
      0.3,
      Vector4(1.0, 0.0, 0.0, 1.0),
    );
    final l = Vector3(0.0, 0.8, 0.6);
    final h = (l + view)..normalize();
    LightSample panel(double nDotL) => LightSample(
      direction: l,
      radiance: Vector3.all(1.0),
      nDotL: nDotL,
      nDotH: h.y,
      vDotH: view.dot(h),
    );
    final cosine = PbrShader.sheenLobe(0.5, surface, panel(0.8));
    // Mutation: hand `light.nDotL` to `_vNeubelt` again. A near panel, form
    // factor 2.5, darkens the lobe to under half; a far one, 0.05, brightens it
    // two and a half times.
    expect(cosine, greaterThan(0.0));
    for (final formFactor in <double>[0.05, 2.5]) {
      expect(
        PbrShader.sheenLobe(0.5, surface, panel(formFactor)),
        closeTo(cosine, cosine * 1e-9),
      );
    }
  });
}

/// One panel the test lights from: its name, the surface normal and the panel.
final class _Panel {
  const _Panel({
    required this.name,
    required this.n,
    required this.center,
    required this.halfWidth,
    required this.halfHeight,
  });

  final String name;
  final Vector3 n;
  final Vector3 center;
  final Vector3 halfWidth;
  final Vector3 halfHeight;
}
