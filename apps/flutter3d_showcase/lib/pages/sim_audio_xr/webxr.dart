// Not a fixed step: `notARepeatedApp` in tool/structure/repository.dart
// says why for this application.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// Placing a product on the floor in AR: a session asked for hit testing,
/// a ray from the phone into the room, a reticle where it meets the floor,
/// and an anchor that keeps the product there.
///
/// Quoted by `webxr.md` and shown whole in the Source tab.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_app/xr_testing.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `webxr` page: a room seen from beside the person holding the phone,
/// the reticle where the phone's ray meets the floor and the lamp anchored
/// there. Its check is that the reticle stands where the ray meets the
/// floor, facing up, and that the lamp stands on the anchor it was placed
/// at.
final class WebXrDemo extends ShowcaseDemo {
  /// How far below level the phone points, in degrees, 15 to 75.
  double aimDegrees = 35.0;

  /// Whether the lamp is placed; switching it on places it at the reticle.
  bool placed = true;

  late final FakeXrSession _session;
  late final MeshNode _reticle;
  late final MeshNode _lamp;
  late final MeshNode _beam;
  XrHit? _hit;
  XrAnchor? _anchor;
  double _askedFor = double.nan;
  String _browser = '';

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 5.5
      ..yaw = 1.2
      ..pitch = 0.3;
    context.orbit.target.setValues(0.0, 0.8, -1.4);
  }

  // #region session
  /// The session: immersive AR in the floor's space, hit testing required
  /// and anchors where the runtime has them. On a phone the session is a
  /// `WebXrSession`, begun from a button's `onPressed`; this page runs the
  /// same calls on `FakeXrSession`, whose room is a floor at y = 0, so it
  /// works on a desktop with no camera.
  static XrSessionRequest get _request => XrSessionRequest(
    mode: XrCapability.immersiveAr,
    required: <XrCapability>{XrCapability.hitTest},
    optional: <XrCapability>{XrCapability.anchors},
  );

  @override
  Future<void> prepare(DemoContext context) async {
    _session = FakeXrSession(
      capabilities: <XrCapability>{
        XrCapability.immersiveAr,
        XrCapability.hitTest,
        XrCapability.anchors,
      },
    );
    await _session.start(_request);
    await _session.waitFrame();
    // #endregion session

    // #region browser
    // What this browser offers, asked before a button is shown: false and
    // nothing off the web.
    final Set<XrCapability> offered = WebXrSession.isAvailable
        ? await WebXrSession.query()
        : const <XrCapability>{};
    _browser = WebXrSession.isAvailable
        ? 'This browser has WebXR: '
              'immersive AR ${offered.contains(XrCapability.immersiveAr) ? 'yes' : 'no'}, '
              'immersive VR ${offered.contains(XrCapability.immersiveVr) ? 'yes' : 'no'}.'
        : 'No WebXR here: the room below is the test session\'s.';
    // #endregion browser

    await _aim();
    await _place();
  }

  // #region aim
  /// The ray from the phone, tilted [aimDegrees] below straight ahead, in
  /// the viewer's space: what a reticle in the middle of the screen asks.
  XrHitTestRequest get _ray {
    final double a = aimDegrees * math.pi / 180.0;
    return XrHitTestRequest(
      direction: Vector3(0.0, -math.sin(a), -math.cos(a)),
    );
  }

  /// Casts [_ray] into the room; the nearest hit is the reticle's.
  Future<void> _aim() async {
    _askedFor = aimDegrees;
    final List<XrHit> hits = await _session.hitTest(_ray);
    _hit = hits.isEmpty ? null : hits.first;
  }
  // #endregion aim

  // #region place
  /// Keeps the spot the reticle is on as an anchor, which the runtime
  /// keeps fixed to the room as it learns it.
  Future<void> _place() async {
    final XrHit? hit = _hit;
    _anchor = hit == null ? null : await _session.placeAnchor(hit.anchor);
  }
  // #endregion place

  @override
  Scene build(DemoContext context) {
    final RenderMaterial white = RenderMaterial(
      name: 'reticle',
      baseColor: LinearColor.fromSrgb(0.0, 0.0, 0.0, 1.0),
      emissive: LinearColor(1.5, 1.5, 1.5),
    );
    _reticle = MeshNode(
      DeviceMesh.upload(
        context.device,
        const TorusShape(radius: 0.45, tubeRadius: 0.025).build(),
      ),
      white,
      name: 'reticle',
    );
    // The ray itself, a metre-long rod stretched from the phone to the hit.
    _beam = MeshNode(
      DeviceMesh.upload(
        context.device,
        const CylinderShape(radiusTop: 0.01, radiusBottom: 0.01).build(),
      ),
      white,
      name: 'ray',
    );
    _lamp = MeshNode(
      DeviceMesh.upload(
        context.device,
        const CylinderShape(
          radiusTop: 0.12,
          radiusBottom: 0.3,
          height: 0.6,
        ).build(),
      ),
      RenderMaterial(
        name: 'lamp',
        baseColor: LinearColor.fromSrgb(0.85, 0.65, 0.3, 1.0),
        metallic: 1.0,
        roughness: 0.35,
      ),
      name: 'lamp',
    );
    final MeshNode phone = MeshNode(
      DeviceMesh.upload(
        context.device,
        CuboidShape(size: Vector3(0.16, 0.3, 0.02)).build(),
      ),
      RenderMaterial(
        name: 'phone',
        baseColor: LinearColor.fromSrgb(0.1, 0.1, 0.12, 1.0),
      ),
      name: 'phone',
    )..setPosition(0.0, 1.6, 0.0);
    return Scene()
      ..ambientIntensity = 0.4 * LightNode.legacyUnit
      ..add(
        LightNode(name: 'sun', intensity: 9000.0)
          ..setPosition(2.0, 4.0, 1.0)
          ..lookAt(Vector3.zero()),
      )
      ..add(
        MeshNode(
          DeviceMesh.upload(
            context.device,
            const PlaneShape(width: 8, depth: 8).build(),
          ),
          RenderMaterial(
            name: 'floor',
            baseColor: LinearColor.fromSrgb(0.45, 0.42, 0.38, 1.0),
            roughness: 0.9,
          ),
          name: 'floor',
        ),
      )
      ..add(phone)
      ..add(_reticle)
      ..add(_beam)
      ..add(_lamp);
  }

  @override
  void update(DemoContext context, double dt) {
    // #region follow
    // A new aim asks again; the answer moves the reticle when it comes.
    if (aimDegrees != _askedFor) _aim();
    final XrHit? hit = _hit;
    _reticle.isVisible = hit != null;
    _beam.isVisible = hit != null;
    if (hit != null) {
      final Vector3 at = hit.pose.position;
      _reticle
        ..setPosition(at.x, at.y + 0.005, at.z)
        ..setRotation(hit.pose.orientation);
      final Vector3 phone = Vector3(0.0, 1.6, 0.0);
      final Vector3 along = at - phone;
      final Vector3 middle = phone + along * 0.5;
      _beam
        ..setPosition(middle.x, middle.y, middle.z)
        ..setRotation(
          Quaternion.fromTwoVectors(Vector3(0.0, 1.0, 0.0), along.normalized()),
        )
        ..setScale(1.0, along.length, 1.0);
    }
    final XrAnchor? anchor = placed ? _anchor : null;
    _lamp.isVisible = anchor != null;
    if (anchor != null) {
      final Vector3 at = anchor.pose.position;
      _lamp.setPosition(at.x, at.y + 0.3, at.z);
    }
    // #endregion follow
  }

  @override
  Widget viewportOverlay(BuildContext buildContext, DemoContext context) =>
      Align(
        alignment: Alignment.bottomLeft,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xCC101014),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                _browser,
                style: const TextStyle(color: Color(0xFFE8E8EC), fontSize: 12),
              ),
            ),
          ),
        ),
      );

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    SliderControl(
      'Aim below level',
      min: 15,
      max: 75,
      value: () => aimDegrees,
      onChanged: (double v) => aimDegrees = v,
      format: (double v) => '${v.round()} degrees',
    ),
    ToggleControl(
      'Place the lamp at the reticle',
      value: () => placed,
      onChanged: (bool v) {
        placed = v;
        if (v) _place();
      },
    ),
  ];

  @override
  void dispose() => _session.end();

  @override
  void verify(Scene scene, FrameResult frame) {
    // #region check
    // Where the ray meets the floor, from the phone 1.6 m up.
    final XrHit? hit = _hit;
    final double a = aimDegrees * math.pi / 180.0;
    final double ahead = 1.6 / math.tan(a);
    if (hit == null ||
        hit.pose.position.distanceTo(Vector3(0.0, 0.0, -ahead)) > 1e-6) {
      throw StateError('the reticle is not where the ray meets the floor');
    }
    final Vector3 up = hit.pose.orientation.rotated(Vector3(0.0, 1.0, 0.0));
    if (up.distanceTo(Vector3(0.0, 1.0, 0.0)) > 1e-6) {
      throw StateError('the hit does not face up off the floor');
    }
    if (_reticle.readPosition().distanceTo(Vector3(0.0, 0.005, -ahead)) >
        1e-6) {
      throw StateError('the reticle did not move to the hit');
    }
    final XrAnchor? anchor = _anchor;
    if (placed &&
        (anchor == null ||
            !_session.anchorStore.containsKey(anchor.id) ||
            !_lamp.isVisible)) {
      throw StateError('the lamp is not on an anchor the runtime keeps');
    }
    // #endregion check
    if (frame.drawCalls < 3) throw StateError('the room was not drawn');
  }
}
