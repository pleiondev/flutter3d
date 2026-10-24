/// A product in your room, from a web page: WebXR on a phone's browser.
///
///     flutter run -d chrome -t lib/web_xr.dart        # the page
///     flutter build web -t lib/web_xr.dart            # served over https
///
/// **The page a product viewer needs first.** A button that is offered only
/// where the browser can do AR, a session begun inside the tap on it (a
/// browser grants nothing outside a gesture), and a box that sits on the
/// floor where the phone points when the screen is tapped: a ray from the
/// eyes (`XrSession.hitTest`) and an anchor where it landed. The same page
/// in a headset's browser enters immersive VR instead, and the box waits
/// a metre ahead.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart'
    show GameAction, XrActionSource;

void main() => runApp(
  const MaterialApp(
    title: 'flutter3d in your room',
    debugShowCheckedModeBanner: false,
    home: _WebXrPage(),
  ),
);

class _WebXrPage extends StatefulWidget {
  const _WebXrPage();

  @override
  State<_WebXrPage> createState() => _WebXrPageState();
}

class _WebXrPageState extends State<_WebXrPage> {
  /// What the browser said it can do, once asked.
  Set<XrCapability>? _found;

  /// The session entered, and how.
  (WebXrSession, XrSessionRequest)? _entered;
  Object? _refused;

  @override
  void initState() {
    super.initState();
    unawaited(
      WebXrSession.query().then((found) {
        if (mounted) setState(() => _found = found);
      }),
    );
  }

  /// Begins the session inside the tap, before anything is awaited.
  void _enter(XrCapability mode) {
    final session = WebXrSession();
    final request = XrSessionRequest(
      mode: mode,
      optional: const <XrCapability>{
        XrCapability.hitTest,
        XrCapability.anchors,
        XrCapability.hands,
      },
    );
    unawaited(
      session
          .begin(request)
          .then(
            (_) {
              if (mounted) setState(() => _entered = (session, request));
            },
            onError: (Object error) {
              if (mounted) setState(() => _refused = error);
            },
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_entered case (final session, final request)?) {
      return _Room(
        session: session,
        request: request,
        onEnded: () => setState(() => _entered = null),
      );
    }
    final found = _found;
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (!WebXrSession.isAvailable)
              const Text('This browser has no WebXR, or the page is not https.')
            else if (found == null)
              const CircularProgressIndicator()
            else ...<Widget>[
              if (found.contains(XrCapability.immersiveAr))
                FilledButton(
                  onPressed: () => _enter(XrCapability.immersiveAr),
                  child: const Text('View in your room'),
                ),
              if (found.contains(XrCapability.immersiveVr))
                FilledButton(
                  onPressed: () => _enter(XrCapability.immersiveVr),
                  child: const Text('Enter VR'),
                ),
              if (!found.contains(XrCapability.immersiveAr) &&
                  !found.contains(XrCapability.immersiveVr))
                const Text('This browser offers no immersive session.'),
            ],
            if (_refused case final refused?)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text('$refused'),
              ),
          ],
        ),
      ),
    );
  }
}

/// The session's view: a box a metre ahead until a tap puts it on the
/// floor where the phone points.
class _Room extends StatefulWidget {
  const _Room({
    required this.session,
    required this.request,
    required this.onEnded,
  });

  final WebXrSession session;
  final XrSessionRequest request;
  final VoidCallback onEnded;

  @override
  State<_Room> createState() => _RoomState();
}

class _RoomState extends State<_Room> {
  MeshNode? _box;
  bool _wasHeld = false;
  bool _asking = false;
  StreamSubscription<XrSessionState>? _states;

  @override
  void initState() {
    super.initState();
    _states = widget.session.states.listen((state) {
      if (state == XrSessionState.ended) widget.onEnded();
    });
  }

  @override
  void dispose() {
    unawaited(_states?.cancel());
    super.dispose();
  }

  void _created(Flutter3dEngine engine) {
    // Nothing behind the box in AR: the room shows where the frame is
    // transparent.
    engine.scene.add(
      _box = MeshNode(
        DeviceMesh.upload(
          engine.device,
          CuboidShape(size: Vector3.all(0.3)).build(),
        ),
        RenderMaterial(
          baseColor: LinearColor.fromSrgb(0.9, 0.42, 0.28),
          roughness: 0.4,
        ),
        name: 'product',
      )..setPosition(0.0, 0.15, -1.0),
    );
  }

  /// A tap or a trigger, held this frame and not the last: cast a ray from
  /// the eyes and stand the box where it meets the floor.
  void _frame(EngineFrame frame) {
    final held = frame.engine.loop.input.held(GameAction.use);
    final tapped = held && !_wasHeld;
    _wasHeld = held;
    final session = widget.session;
    if (!tapped ||
        _asking ||
        !session.capabilities.contains(XrCapability.hitTest)) {
      return;
    }
    _asking = true;
    unawaited(
      session
          .hitTest(XrHitTestRequest())
          .then((hits) async {
            if (hits.isEmpty) return;
            final hit = hits.first;
            final at = session.capabilities.contains(XrCapability.anchors)
                ? (await session.placeAnchor(hit.anchor)).pose
                : hit.pose;
            final p = at.position;
            _box
              ?..setPosition(p.x, p.y + 0.15, p.z)
              ..setRotation(at.orientation);
          })
          .whenComplete(() => _asking = false),
    );
  }

  @override
  Widget build(BuildContext context) => Flutter3dView(
    xr: XrSettings(
      session: widget.session,
      request: widget.request,
      actions: <String, InputAction<Object>>{
        for (final hand in <XrHand>[XrHand.none, XrHand.left, XrHand.right])
          XrActionSource.sourceId(hand, XrControl.trigger): GameAction.use,
      },
    ),
    onCreated: _created,
    onFrame: _frame,
  );
}
