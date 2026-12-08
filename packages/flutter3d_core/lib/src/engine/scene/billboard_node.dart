// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// Cards that turn to the eye: [BillboardNode], and [SpriteNode] on it.
///
/// **Turned on the host, once per view, before the view's list is built** —
/// the same place a `LodGroup` chooses its level. A card is four vertices and
/// a rotation, and the rotation is the node's own: so it draws through the
/// engine's own vertex stage and any material, is culled and sorted like any
/// mesh, and a ray or a pick meets it where it was drawn. The alternative, a
/// vertex stage that turns the card, is a stage per material and a pick that
/// meets the card as built rather than as seen (see `Raycaster`).
///
/// **One view's turn at a time.** With two views of one scene, each view
/// turns the cards to itself before its list is built; what a ray meets
/// between frames is the card as the last view turned it.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/formats.dart' show LightingModel;
import 'package:flutter3d_core/geometry.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show LinearColor;
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:vector_math/vector_math.dart';

import '../geometry/device_mesh.dart';
import '../render/material.dart';
import 'camera_node.dart';
import 'mesh_node.dart';
import 'projection.dart';
import 'scene.dart';

/// How a [BillboardNode] turns to the camera.
final class BillboardMode {
  const BillboardMode._(this.name);

  /// The stable name.
  final String name;

  /// Parallel to the picture: every card faces out of the screen, so text
  /// reads square wherever it is in the frame and however the camera rolls.
  static const BillboardMode screen = BillboardMode._('screen');

  /// Upright, turned about the world's up axis alone: a tree, a sign on a
  /// post, a person standing — anything that should not lean back when the
  /// camera looks down on it.
  static const BillboardMode axial = BillboardMode._('axial');

  /// Not turned at all: the card stays as its node places it. A label laid on
  /// a wall, or one turned by the application.
  static const BillboardMode fixed = BillboardMode._('fixed');

  /// Every mode, in declaration order.
  static const List<BillboardMode> values = <BillboardMode>[
    screen,
    axial,
    fixed,
  ];

  /// The value called [name], or null for a name this version does not
  /// know.
  static BillboardMode? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  @override
  String toString() => 'BillboardMode.$name';
}

/// A card [width] by [height] in the XY plane facing +Z, with [anchor] — in
/// card units from its lower left, (0.5, 0.5) the middle — at the origin, and
/// texture coordinates [uv] (left, top, right, bottom; v runs down the
/// image).
MeshData billboardQuad({
  /// In metres.
  double width = 1.0,

  /// In metres.
  double height = 1.0,
  Vector2? anchor,
  Vector4? uv,
}) {
  final a = anchor ?? Vector2(0.5, 0.5);
  final t = uv ?? Vector4(0.0, 0.0, 1.0, 1.0);
  final x0 = -a.x * width, x1 = (1.0 - a.x) * width;
  final y0 = -a.y * height, y1 = (1.0 - a.y) * height;
  List<double> corner(double x, double y, double u, double v) => <double>[
    x, y, 0, // position
    0, 0, 1, // normal: towards whoever the card faces
    u, v,
    1, 0, 0, 1, // tangent along +X
    1, 1, 1, 1,
  ];
  return MeshData(
    layout: VertexLayout.standard,
    vertices: Float32List.fromList(<double>[
      ...corner(x0, y0, t.x, t.w),
      ...corner(x1, y0, t.z, t.w),
      ...corner(x1, y1, t.z, t.y),
      ...corner(x0, y1, t.x, t.y),
    ]),
    indices: Uint32List.fromList(<int>[0, 1, 2, 0, 2, 3]),
  );
}

/// The view a [BillboardNode] is turned to: the [camera] it is seen through
/// and the pixels it is drawn into.
///
/// The one argument of [BillboardNode.faceView], so what a later minor
/// tells a card about its view (the eye of a stereo pair, the view itself)
/// arrives as a member and no subclass that overrides it breaks.
final class BillboardView {
  /// [camera], drawn into a view [viewportWidth] by [viewportHeight]
  /// pixels.
  const BillboardView({
    required this.camera,
    required this.viewportWidth,
    required this.viewportHeight,
  });

  /// The camera the card is seen through.
  final CameraNode camera;

  /// The view's width, in pixels.
  final double viewportWidth;

  /// The view's height, in pixels.
  final double viewportHeight;
}

/// A card that turns to the camera as [mode] says, and can keep one size on
/// the screen whatever its distance ([screenHeight]).
///
/// Casts no shadow by default: a card turned to the eye turns its back to
/// the sun, and the shadow passes see it as the last view turned it.
base class BillboardNode extends MeshNode {
  /// [quad] drawn with [material], turned by [mode].
  BillboardNode(
    super.mesh,
    super.material, {
    this.mode = BillboardMode.screen,
    this.screenHeight,
    super.name,
  }) {
    shadowCasting = ShadowCastingMode.off;
  }

  /// How the card turns.
  BillboardMode mode;

  /// When set, the card is scaled each view so that one unit of its own
  /// height spans this many pixels: a label that reads the same at the far
  /// end of a room as at arm's length. Null — the default — keeps the size
  /// the node's scale gives it, in metres.
  double? screenHeight;

  // Scratch for [faceView], so turning a thousand cards allocates nothing.
  final Vector3 _t = Vector3.zero();
  final Quaternion _q = Quaternion.identity();
  final Vector3 _s = Vector3.zero();
  final Vector3 _camT = Vector3.zero();
  final Quaternion _camQ = Quaternion.identity();
  final Vector3 _camS = Vector3.zero();
  final Vector3 _parentT = Vector3.zero();
  final Quaternion _parentQ = Quaternion.identity();
  final Vector3 _parentS = Vector3(1.0, 1.0, 1.0);

  /// Turns the card to [view]'s camera and scales it to [screenHeight] if
  /// set, as it is drawn into the view's pixels.
  ///
  /// The renderer calls this for every card of the scene before each view's
  /// list is built, with one [BillboardView] for every card of that view; a
  /// caller that casts rays before the first frame calls it once itself.
  void faceView(BillboardView view) {
    final BillboardView(:camera, :viewportWidth, :viewportHeight) = view;
    if (mode == BillboardMode.fixed && screenHeight == null) return;
    camera.sceneMatrix.decompose(_camT, _camQ, _camS);
    sceneMatrix.decompose(_t, _q, _s);
    final parentNode = parent;
    if (parentNode != null) {
      parentNode.sceneMatrix.decompose(_parentT, _parentQ, _parentS);
    } else {
      _parentQ.setValues(0.0, 0.0, 0.0, 1.0);
      _parentS.setValues(1.0, 1.0, 1.0);
    }

    if (mode == BillboardMode.screen) {
      setRotation(_parentQ.conjugated() * _camQ);
    } else if (mode == BillboardMode.axial) {
      final dx = _camT.x - _t.x, dz = _camT.z - _t.z;
      if (dx * dx + dz * dz > 1e-12) {
        final yaw = Quaternion.axisAngle(
          Vector3(0.0, 1.0, 0.0),
          math.atan2(dx, dz),
        );
        setRotation(_parentQ.conjugated() * yaw);
      }
    }

    final pixels = screenHeight;
    if (pixels == null || viewportHeight <= 0.0) return;
    final p = camera.projection
        .toMatrix(
          ProjectionRequest(
            aspect: viewportHeight > 0 ? viewportWidth / viewportHeight : 1.0,
          ),
        )
        .storage;
    // Clip w at the card's depth, as `SplatLens` reads it: one per metre
    // through a perspective lens, one flat through an orthographic one.
    final forward = camera.readForward();
    final depth =
        (_t.x - _camT.x) * forward.x +
        (_t.y - _camT.y) * forward.y +
        (_t.z - _camT.z) * forward.z;
    final w = -p[11] * depth + p[15];
    if (w <= 0.0 || p[5] == 0.0) return;
    final metres = pixels * 2.0 * w / (p[5].abs() * viewportHeight);
    final parentScale = _parentS.y.abs() > 1e-12 ? _parentS.y.abs() : 1.0;
    setUniformScale(metres / parentScale);
  }

  @override
  void onAttachedToScene(Scene scene) {
    super.onAttachedToScene(scene);
    scene.registerBillboard(this);
  }

  @override
  void onDetachedFromScene(Scene scene) {
    super.onDetachedFromScene(scene);
    scene.unregisterBillboard(this);
  }
}

/// A picture on a card: a sprite, an icon over a point of interest, a
/// flipbook frame, drawn unlit and blended over the scene.
///
/// [texture] holds [columns] × [rows] frames, read left to right and top to
/// bottom; [frame] picks one, rewriting the card's four texture coordinates
/// in place rather than building anything.
final class SpriteNode extends BillboardNode {
  SpriteNode._(
    this._device,
    DeviceMesh mesh,
    RenderMaterial material,
    this.columns,
    this.rows,
    this._width,
    this._height,
    this._anchor, {
    required super.mode,
    required super.screenHeight,
    super.name,
  }) : super(mesh, material);

  /// A sprite of [texture], [width] by [height] metres (or [screenHeight]
  /// pixels tall), tinted [color], its [anchor] at the node's origin.
  ///
  /// Blended by default; [cutout] draws it masked at half alpha instead,
  /// which writes depth and needs no sorting — for foliage cards and icons
  /// with hard edges.
  factory SpriteNode({
    required GraphicsDevice device,
    required TextureHandle texture,
    double width = 1.0,
    double height = 1.0,
    Vector2? anchor,
    int columns = 1,
    int rows = 1,
    LinearColor color = LinearColor.white,
    bool cutout = false,
    BillboardMode mode = BillboardMode.screen,
    double? screenHeight,
    String? name,
  }) {
    if (columns < 1 || rows < 1) {
      throw ArgumentError('A sprite sheet of $columns by $rows frames.');
    }
    final a = (anchor ?? Vector2(0.5, 0.5)).clone();
    final material = RenderMaterial(
      name: name,
      lighting: LightingModel.unlit,
      albedo: texture,
      baseColor: color,
      alphaMode: cutout ? MaterialAlphaMode.mask : MaterialAlphaMode.blend,
      doubleSided: true,
      fogged: false,
    );
    final mesh = DeviceMesh.upload(
      device,
      billboardQuad(
        width: width,
        height: height,
        anchor: a,
        uv: _frameUv(0, columns, rows),
      ),
    );
    return SpriteNode._(
      device,
      mesh,
      material,
      columns,
      rows,
      width,
      height,
      a,
      mode: mode,
      screenHeight: screenHeight,
      name: name,
    );
  }

  final GraphicsDevice _device;
  final double _width;
  final double _height;
  final Vector2 _anchor;

  /// Frames across the sheet.
  final int columns;

  /// Frames down the sheet.
  final int rows;

  /// The frame shown, from nought; wraps round the sheet.
  int get frame => _frame;
  int _frame = 0;

  set frame(int value) {
    final count = columns * rows;
    final next = ((value % count) + count) % count;
    if (next == _frame) return;
    _frame = next;
    final quad = billboardQuad(
      width: _width,
      height: _height,
      anchor: _anchor,
      uv: _frameUv(next, columns, rows),
    );
    (mesh as DeviceMesh).overwriteVertices(
      _device,
      0,
      ByteData.sublistView(quad.vertices),
    );
  }

  static Vector4 _frameUv(int frame, int columns, int rows) {
    final c = frame % columns, r = frame ~/ columns;
    return Vector4(c / columns, r / rows, (c + 1) / columns, (r + 1) / rows);
  }
}
