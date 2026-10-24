/// A ray cast against the real world, on the session's base: refused by
/// name where the runtime finds no surfaces, answered nearest first where
/// it does, and an answer that becomes an anchor where it hit.
///
///     flutter test test/xr_hit_test_test.dart
library;

import 'dart:async';

import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_app/xr_testing.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show RigidPose, UnsupportedCapabilityException;
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' show Quaternion, Vector3;

void main() {
  test('a runtime written before hit tests refuses one by name', () async {
    // Mutation: give `XrSession.hitTest` no body, or a body that answers
    // an empty list — `_Bare` then fails to compile, or a phone app reads
    // "nothing there" where the truth is "this runtime cannot look".
    final bare = _Bare();
    await expectLater(
      bare.hitTest(XrHitTestRequest()),
      throwsA(
        isA<UnsupportedCapabilityException>()
            .having((e) => e.feature, 'feature', XrCapability.hitTest)
            .having((e) => e.backend, 'backend', 'bare'),
      ),
    );
    unawaited(bare.end());
  });

  test('the capability is named, appended and found by name', () {
    expect(XrCapability.byName('hitTest'), XrCapability.hitTest);
    expect(XrCapability.values.last, XrCapability.hitTest);
    expect(XrCapability.hitTest.askedBy, '`XrSession.capabilities`');
  });

  test('a ray from the eyes finds the floor ahead, nearest first', () async {
    final session = FakeXrSession();
    await session.start(
      const XrSessionRequest(
        mode: XrCapability.immersiveAr,
        optional: <XrCapability>{XrCapability.hitTest},
      ),
    );
    await session.waitFrame();
    // Looking down 45 degrees from a head at 1.6 m: the floor is 1.6 m
    // ahead, and the ray travels 1.6 times root two to it.
    final hits = await session.hitTest(
      XrHitTestRequest(direction: Vector3(0.0, -1.0, -1.0)),
    );
    final hit = hits.single;
    expect(hit.space, XrSpace.localFloor);
    expect(hit.pose.position.x, closeTo(0.0, 1e-6));
    expect(hit.pose.position.y, closeTo(0.0, 1e-6));
    expect(hit.pose.position.z, closeTo(-1.6, 1e-6));
    expect(hit.distance, closeTo(1.6 * 1.4142135623730951, 1e-6));
    // The pose's +y is the surface's normal: the floor's points up.
    final up = hit.pose.orientation.rotated(Vector3(0.0, 1.0, 0.0));
    expect(up.y, closeTo(1.0, 1e-6));

    // A ray that never reaches the floor finds nothing, and says so with
    // an empty answer rather than a refusal.
    final none = await session.hitTest(
      XrHitTestRequest(direction: Vector3(0.0, 1.0, 0.0)),
    );
    expect(none, isEmpty);

    // Where it hit is where an anchor goes.
    final anchor = await session.placeAnchor(hit.anchor);
    expect(anchor.pose.position.z, closeTo(-1.6, 1e-6));
    expect(anchor.space, hit.space);
  });

  test('a runtime without hit tests refuses them while it starts others', () {
    final session = FakeXrSession(
      capabilities: <XrCapability>{XrCapability.immersiveAr},
    );
    expect(
      session.hitTest(XrHitTestRequest()),
      throwsA(
        isA<UnsupportedCapabilityException>().having(
          (e) => e.feature,
          'feature',
          XrCapability.hitTest,
        ),
      ),
    );
  });

  test('a test answers a ray with what it scripts', () async {
    final table = XrHit(
      pose: RigidPose(
        position: Vector3(0.2, 0.75, -0.6),
        orientation: Quaternion.identity(),
      ),
      space: XrSpace.local,
      distance: 0.9,
      planeId: 'table',
    );
    final session = FakeXrSession(
      hitTest: (session, request) => <XrHit>[table],
    );
    final hits = await session.hitTest(XrHitTestRequest());
    expect(hits.single.planeId, 'table');
    expect(hits.single.anchor.space, XrSpace.local);
  });

  test('a request keeps its own copies and a unit direction', () {
    final direction = Vector3(0.0, 0.0, -4.0);
    final request = XrHitTestRequest(direction: direction);
    direction.setValues(1.0, 0.0, 0.0);
    expect(request.direction.z, closeTo(-1.0, 1e-6));
    expect(request.origin.length, 0.0);
    request.direction.setValues(9.0, 9.0, 9.0);
    expect(request.direction.z, closeTo(-1.0, 1e-6));
    expect(
      () => XrHitTestRequest(direction: Vector3.zero()),
      throwsArgumentError,
    );
  });
}

/// A runtime that implements only what it must, as one written against
/// rc.2's contract does.
final class _Bare extends XrSession {
  @override
  String get runtimeName => 'bare';

  @override
  Set<XrCapability> get capabilities => const <XrCapability>{
    XrCapability.inline,
  };

  @override
  XrSessionState get state => XrSessionState.idle;

  @override
  Stream<XrSessionState> get states => const Stream<XrSessionState>.empty();

  @override
  Future<void> start(XrSessionRequest request) async =>
      requireCapabilities(request);

  @override
  Future<XrFrame> waitFrame() => Completer<XrFrame>().future;

  @override
  void endFrame(XrFrameEnd end) {}

  @override
  Future<void> end() async {}
}
