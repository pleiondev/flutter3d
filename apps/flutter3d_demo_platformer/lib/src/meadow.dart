/// Grass over the outdoor floors: the ground painted in terrain layers, and
/// blades standing where it is painted green.
///
/// **Read off the level as it is.** A meadow is a moss floor — a slab of the
/// `moss` material a hundred square metres or more, no thicker than a metre
/// and a half, with no roof over its middle — so no level document changes,
/// and a level's hash and every tape recorded in it stay what they were.
/// Grass does not grow under what stands on the floor (a wall, a crate's
/// pedestal, a ramp), and between those it thins into bare patches.
///
/// **One rule for the paint and the blades.** [MeadowPatch.weightAt] is the
/// grass layer's weight at a point: the splat map the ground's
/// `LightingModel.terrainLayers` material reads is drawn from it, and the
/// `GrassField` over the patch takes it as its mask, so blades stand on the
/// green and the bare earth between is bare.
///
/// Drawn only. The floor's collider is the level's brush, untouched; the
/// painted skin lies a centimetre over its top.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_game_kit/world.dart'
    show GrassField, GrassGround, GrassSettings, grassBladeMesh;
import 'package:flutter3d_sim/flutter3d_sim.dart' show Brush, Level;

/// A rectangle of the floor, in the XZ plane.
typedef FloorRect = ({double x0, double z0, double x1, double z1});

/// One meadow: the top of a moss floor, and what stands on it.
final class MeadowPatch {
  /// The floor [rect] at height [top], with grass kept off [standing].
  MeadowPatch({
    required this.rect,
    required this.top,
    required List<FloorRect> standing,
    this.seed = 0,
  }) : standing = List<FloorRect>.unmodifiable(standing);

  /// The floor's top face.
  final FloorRect rect;

  /// The height of the floor's top, m.
  final double top;

  /// The footprints of what stands on the floor, widened by a hand's
  /// breadth: no grass grows in them.
  final List<FloorRect> standing;

  /// What the bare patches are keyed on.
  final int seed;

  /// The material a meadow's floor is made of.
  static const String material = 'moss';

  /// The smallest floor that is a meadow, m².
  static const double smallest = 100.0;

  /// How far round what stands on the floor the grass keeps back, m.
  static const double margin = 0.25;

  /// The meadows of [level], in the order its brushes list their floors.
  static List<MeadowPatch> of(Level level) {
    final brushes = level.brushes;
    return <MeadowPatch>[
      for (final (i, floor) in brushes.indexed)
        if (_isMeadow(floor, brushes))
          MeadowPatch(
            rect: _rect(floor, 0.0),
            top: _top(floor),
            seed: i,
            standing: <FloorRect>[
              for (final other in brushes)
                if (!identical(other, floor) && _standsOn(other, floor))
                  _rect(other, margin),
            ],
          ),
    ];
  }

  static double _top(Brush b) => b.center.y + 0.5 * b.size.y;
  static double _bottom(Brush b) => b.center.y - 0.5 * b.size.y;

  static FloorRect _rect(Brush b, double grow) => (
    x0: b.center.x - 0.5 * b.size.x - grow,
    z0: b.center.z - 0.5 * b.size.z - grow,
    x1: b.center.x + 0.5 * b.size.x + grow,
    z1: b.center.z + 0.5 * b.size.z + grow,
  );

  static bool _overlaps(FloorRect a, FloorRect b) =>
      a.x0 < b.x1 && b.x0 < a.x1 && a.z0 < b.z1 && b.z0 < a.z1;

  /// Whether [other] stands on [floor]: over it, its foot within a metre of
  /// the floor's top, and rising above it.
  static bool _standsOn(Brush other, Brush floor) {
    final top = _top(floor);
    return _overlaps(_rect(other, 0.0), _rect(floor, 0.0)) &&
        _bottom(other) <= top + 1.0 &&
        _top(other) > top + 0.02;
  }

  static bool _isMeadow(Brush floor, List<Brush> all) {
    if (floor.material != material || floor.size.y > 1.5) return false;
    if (floor.size.x * floor.size.z < smallest) return false;
    // A roof over the middle makes it a room, whatever it is floored with.
    final x = floor.center.x, z = floor.center.z, top = _top(floor);
    return !all.any(
      (b) =>
          !identical(b, floor) &&
          _bottom(b) > top + 2.0 &&
          (b.center.x - x).abs() <= 0.5 * b.size.x &&
          (b.center.z - z).abs() <= 0.5 * b.size.z,
    );
  }

  /// Whether `(x, z)` is on the floor's top face.
  bool covers(double x, double z) =>
      x >= rect.x0 && x <= rect.x1 && z >= rect.z0 && z <= rect.z1;

  /// The grass layer's weight at `(x, z)`, nought to one: nought off the
  /// floor and under what stands on it, the bare patches thinning towards
  /// nought, one in the open.
  double weightAt(double x, double z) {
    if (!covers(x, z)) return 0.0;
    for (final r in standing) {
      if (x >= r.x0 && x <= r.x1 && z >= r.z0 && z <= r.z1) return 0.0;
    }
    // Bare earth where the noise is low, softened over a band of it.
    final n = _noise(x / 6.0, z / 6.0);
    return ((n - 0.28) / 0.16).clamp(0.0, 1.0);
  }

  /// Smooth value noise in [0, 1], from a hash of the lattice and [seed].
  double _noise(double x, double z) {
    final xi = x.floor(), zi = z.floor();
    final fx = x - xi, fz = z - zi;
    final ux = fx * fx * (3.0 - 2.0 * fx), uz = fz * fz * (3.0 - 2.0 * fz);
    final a = _hash(xi, zi), b = _hash(xi + 1, zi);
    final c = _hash(xi, zi + 1), d = _hash(xi + 1, zi + 1);
    return (a + (b - a) * ux) + ((c + (d - c) * ux) - (a + (b - a) * ux)) * uz;
  }

  double _hash(int x, int z) {
    var h = (x * 374761393 + z * 668265263 + seed * 2147483647) & 0x7fffffff;
    h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff;
    return (h & 0xffff) / 0xffff;
  }
}

/// A [MeadowPatch] drawn: the painted ground and the grass over it.
final class MeadowLook {
  MeadowLook._(this.patch, this.ground, this.grass, this._grassMaterial);

  /// [patch] drawn on [device].
  factory MeadowLook.build(GraphicsDevice device, MeadowPatch patch) {
    final r = patch.rect;
    final width = r.x1 - r.x0, depth = r.z1 - r.z0;
    final ground = MeshNode(
      DeviceMesh.upload(device, _skin(width, depth)),
      RenderMaterial(
        name: 'meadow ground',
        lighting: LightingModel.terrainLayers,
        parameters: MaterialParameters.over(<String, Float32List>{
          // Grass everywhere, and the bare earth (layer three) laid over it
          // by the mask alone.
          'layer0': Float32List.fromList(<double>[0.20, 0.36, 0.11, 0.95]),
          'layer3': Float32List.fromList(<double>[0.33, 0.25, 0.16, 0.9]),
          'soften': Float32List.fromList(<double>[0.4, 0.08, 1.0, 0.0]),
        }),
        extraTextures: <String, TextureHandle>{
          'material_layer_mask': _mask(device, patch),
        },
      ),
      name: 'meadow ground',
    )..setPosition(r.x0, patch.top + 0.01, r.z0);
    final material = RenderMaterial(
      name: 'meadow grass',
      lighting: LightingModel.grass,
      baseColor: LinearColor.fromSrgb(0.42, 0.66, 0.26, 1.0),
      roughness: 0.7,
      doubleSided: true,
      parameters: MaterialParameters.over(<String, Float32List>{
        // The kit's blade is a metre tall before its instance scales it.
        'bladeHeight': Float32List.fromList(<double>[1.0]),
        'wind': Float32List.fromList(<double>[1.0, 0.3, 0.1, 1.5]),
        'eye': Float32List(3),
        'time': Float32List(1),
      }),
    );
    final grass = GrassField(
      ground: GrassGround(
        height: (double x, double z) => patch.top,
        slope: (double x, double z) => 0.0,
        mask: patch.weightAt,
      ),
      blade: DeviceMesh.upload(device, grassBladeMesh(width: 0.09)),
      material: material,
      settings: const GrassSettings(
        density: 9.0,
        viewDistance: 28.0,
        fullDensityDistance: 9.0,
        minBladeHeight: 0.18,
        maxBladeHeight: 0.42,
      ),
      seed: patch.seed,
      name: 'meadow grass',
    );
    return MeadowLook._(patch, ground, grass, material);
  }

  /// The patch drawn.
  final MeadowPatch patch;

  /// The painted skin over the floor.
  final MeshNode ground;

  /// The blades.
  final GrassField grass;

  final RenderMaterial _grassMaterial;

  /// Both nodes, to add to the scene's root.
  List<SceneNode> get nodes => <SceneNode>[ground, grass.node];

  /// Streams the grass round [eye] and moves its wind on to [time] seconds.
  void update(Vector3 eye, double time) {
    grass.update(eye);
    final parameters = _grassMaterial.parameters;
    parameters['eye'] = <double>[eye.x, eye.y, eye.z];
    parameters['time'] = <double>[time];
  }

  /// A grid over [width] × [depth] metres from its corner at the origin,
  /// facing up, its coordinate running nought to one across it.
  static MeshData _skin(double width, double depth) {
    final nx = math.max(1, (width / 2.0).ceil());
    final nz = math.max(1, (depth / 2.0).ceil());
    final stride = VertexLayout.standard.floatsPerVertex;
    final vertices = Float32List((nx + 1) * (nz + 1) * stride);
    var at = 0;
    for (var j = 0; j <= nz; j++) {
      for (var i = 0; i <= nx; i++) {
        final u = i / nx, v = j / nz;
        vertices.setAll(at, <double>[
          u * width, 0.0, v * depth, //
          0.0, 1.0, 0.0,
          u, v,
          1.0, 0.0, 0.0, 1.0,
          1.0, 1.0, 1.0, 1.0,
        ]);
        at += stride;
      }
    }
    return MeshData(
      layout: VertexLayout.standard,
      vertices: vertices,
      indices: Uint32List.fromList(<int>[
        for (var j = 0; j < nz; j++)
          for (var i = 0; i < nx; i++) ...<int>[
            j * (nx + 1) + i,
            (j + 1) * (nx + 1) + i,
            j * (nx + 1) + i + 1,
            j * (nx + 1) + i + 1,
            (j + 1) * (nx + 1) + i,
            (j + 1) * (nx + 1) + i + 1,
          ],
      ]),
    );
  }

  /// The splat map: bare earth in blue, as much as the grass is missing,
  /// a texel to the metre up to 256 a side.
  static TextureHandle _mask(GraphicsDevice device, MeadowPatch patch) {
    final r = patch.rect;
    final w = (r.x1 - r.x0).ceil().clamp(2, 256);
    final h = (r.z1 - r.z0).ceil().clamp(2, 256);
    final pixels = Uint8List(w * h * 4);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final px = r.x0 + (x + 0.5) / w * (r.x1 - r.x0);
        final pz = r.z0 + (y + 0.5) / h * (r.z1 - r.z0);
        final bare = 1.0 - patch.weightAt(px, pz);
        final at = (y * w + x) * 4;
        pixels
          ..[at + 2] = (bare * 255.0).round()
          ..[at + 3] = 255;
      }
    }
    return device.createTextureFromPixels(
      width: w,
      height: h,
      format: TextureFormat.r8g8b8a8UNormInt,
      pixels: ByteData.sublistView(pixels),
    );
  }
}
