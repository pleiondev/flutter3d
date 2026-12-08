// A test, not a fixed step: it may time itself and check a result with
// the machine's own math.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// WebXR's words in the engine's, checked on the VM: what a `WebXrSession`
/// asks the browser for, and how it reads what comes back.
///
///     flutter test test/web_xr_words_test.dart
library;

import 'dart:math' as math;

import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_app/src/xr/web_xr_words.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show UnsupportedCapabilityException;
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';

/// A column-major off-axis projection, as WebXR's views carry one.
List<double> _projection({
  required double left,
  required double right,
  required double down,
  required double up,
  double near = 0.1,
  double far = 100.0,
}) {
  final l = near * math.tan(left);
  final r = near * math.tan(right);
  final b = near * math.tan(down);
  final t = near * math.tan(up);
  return <double>[
    2 * near / (r - l), 0, 0, 0, //
    0, 2 * near / (t - b), 0, 0, //
    (r + l) / (r - l), (t + b) / (t - b), -(far + near) / (far - near), -1,
    0, 0, -2 * far * near / (far - near), 0,
  ];
}

const _up = (pressed: false, touched: false, value: 0.0);

void main() {
  test(
    'off the web the session compiles, is not offered and refuses',
    () async {
      expect(WebXrSession.isAvailable, isFalse);
      expect(await WebXrSession.query(), isEmpty);
      final session = WebXrSession();
      expect(session.runtimeName, 'WebXR');
      await expectLater(
        session.begin(const XrSessionRequest(mode: XrCapability.immersiveAr)),
        throwsA(
          isA<UnsupportedCapabilityException>().having(
            (e) => e.feature,
            'feature',
            XrCapability.immersiveAr,
          ),
        ),
      );
      await expectLater(
        session.hitTest(XrHitTestRequest()),
        throwsA(isA<UnsupportedCapabilityException>()),
      );
    },
  );

  test('a view\'s projection gives back its four angles', () {
    // A headset's left eye: wider to the left than to the right.
    // Mutation: swap `m8 - 1` and `m8 + 1` and left and right trade.
    final fov = webXrFieldOfView(
      _projection(left: -0.94, right: 0.79, down: -0.96, up: 0.87),
    );
    expect(fov.left, closeTo(-0.94, 1e-9));
    expect(fov.right, closeTo(0.79, 1e-9));
    expect(fov.down, closeTo(-0.96, 1e-9));
    expect(fov.up, closeTo(0.87, 1e-9));
    expect(() => webXrFieldOfView(const <double>[1, 2]), throwsArgumentError);
  });

  test('modes, features and spaces are asked for in WebXR\'s names', () {
    expect(webXrMode(XrCapability.immersiveAr), 'immersive-ar');
    expect(webXrMode(XrCapability.immersiveVr), 'immersive-vr');
    expect(webXrMode(XrCapability.inline), 'inline');
    expect(webXrMode(XrCapability.hands), isNull);
    expect(webXrFeature(XrCapability.hitTest), 'hit-test');
    expect(webXrFeature(XrCapability.anchors), 'anchors');
    expect(webXrFeature(XrCapability.hands), 'hand-tracking');
    expect(webXrFeature(XrCapability.planes), 'plane-detection');
    expect(webXrFeature(XrCapability.depthOcclusion), 'depth-sensing');
    // Not asked by a feature: what this session does not implement is not
    // asked for at all, and is refused before the browser is.
    expect(webXrFeature(XrCapability.eyeGaze), isNull);
    expect(webXrReferenceSpace(XrSpace.stage), 'bounded-floor');
    expect(webXrReferenceSpace(XrSpace.localFloor), 'local-floor');
    expect(webXrSpaceFeature(XrSpace.local), isNull);
    expect(webXrSpaceFeature(XrSpace.unbounded), 'unbounded');
  });

  test('what the browser granted is what the session says it has', () {
    final granted = webXrGranted(XrCapability.immersiveAr, const <String>[
      'viewer',
      'local',
      'hit-test',
      'anchors',
    ]);
    expect(granted, <XrCapability>{
      XrCapability.immersiveAr,
      XrCapability.haptics,
      XrCapability.passthrough,
      XrCapability.hitTest,
      XrCapability.anchors,
    });
    expect(webXrGranted(XrCapability.inline, const <String>[]), <XrCapability>{
      XrCapability.inline,
    });
    expect(
      webXrFeatureCapabilities(ar: false),
      isNot(contains(XrCapability.passthrough)),
    );
  });

  test('the room\'s depth is asked for on the CPU and read in metres', () {
    // Mutation: ask without `depthSensing`, and the browser refuses the
    // session; offer depth in VR, and a VR request that names it is let
    // through to be refused by the browser.
    expect(webXrDepthSensing()['usagePreference'], <String>['cpu-optimized']);
    expect(
      webXrFeatureCapabilities(ar: true),
      contains(XrCapability.depthOcclusion),
    );
    expect(
      webXrFeatureCapabilities(ar: false),
      isNot(contains(XrCapability.depthOcclusion)),
    );
    expect(
      webXrGranted(XrCapability.immersiveAr, const <String>['depth-sensing']),
      contains(XrCapability.depthOcclusion),
    );
    // Millimetres in sixteen bits, nought where nothing was measured.
    // Mutation: keep nought as a distance, and the unmeasured texel
    // hides everything behind the camera.
    final metres = webXrDepthMeters(const <int>[1500, 0, 250], 0.001);
    expect(metres[0], closeTo(1.5, 1e-6));
    expect(metres[1], double.infinity);
    expect(metres[2], closeTo(0.25, 1e-6));
    // A depth image turned a quarter and shifted, column-major: u' = 1 - v
    // and v' = u. Mutation: read the matrix row-major, and the turn goes
    // the other way.
    final fromView = webXrDepthFromView(const <double>[
      0, 1, 0, 0, //
      -1, 0, 0, 0, //
      0, 0, 1, 0, //
      1, 0, 0, 1, //
    ]);
    expect(fromView, <double>[0, -1, 1, 1, 0, 0]);
    expect(() => webXrDepthFromView(const <double>[1, 0]), throwsArgumentError);
  });

  test('an xr-standard gamepad reads as the engine\'s controls', () {
    final controls = webXrControls(
      hand: XrHand.left,
      mapping: 'xr-standard',
      buttons: const <WebXrButton>[
        (pressed: true, touched: true, value: 1.0),
        (pressed: false, touched: false, value: 0.25),
        _up,
        (pressed: false, touched: true, value: 0.0),
        (pressed: true, touched: true, value: 1.0),
        _up,
      ],
      axes: const <double>[0.0, 0.0, 0.5, -1.0],
    );
    expect(controls[XrControl.trigger]!.pressed, isTrue);
    expect(controls[XrControl.squeeze]!.value, 0.25);
    // The stick pushed forward is a gamepad's −1 and a reading's +1.
    expect(controls[XrControl.thumbstick]!.x, 0.5);
    expect(controls[XrControl.thumbstick]!.y, 1.0);
    expect(controls[XrControl.thumbstick]!.touched, isTrue);
    // The left hand's face buttons are X and Y.
    expect(controls[XrControl.buttonX]!.pressed, isTrue);
    expect(controls, isNot(contains(XrControl.buttonA)));
    final right = webXrControls(
      hand: XrHand.right,
      mapping: 'xr-standard',
      buttons: const <WebXrButton>[_up, _up, _up, _up, _up],
      axes: const <double>[],
    );
    expect(right, contains(XrControl.buttonA));
    expect(right, isNot(contains(XrControl.buttonB)));
    // A screen tap on a phone: one button, no mapping.
    final tap = webXrControls(
      hand: XrHand.none,
      mapping: '',
      buttons: const <WebXrButton>[(pressed: true, touched: true, value: 1.0)],
      axes: const <double>[],
    );
    expect(tap.keys.single, XrControl.trigger);
  });

  test('every joint of a WebXR hand has the engine\'s name', () {
    final names = <String>[
      'wrist',
      'thumb-metacarpal',
      'thumb-phalanx-proximal',
      'thumb-phalanx-distal',
      'thumb-tip',
      for (final finger in <String>['index', 'middle', 'ring', 'pinky']) ...[
        '$finger-finger-metacarpal',
        '$finger-finger-phalanx-proximal',
        '$finger-finger-phalanx-intermediate',
        '$finger-finger-phalanx-distal',
        '$finger-finger-tip',
      ],
    ];
    final joints = <XrHandJoint?>[for (final name in names) webXrJoint(name)];
    expect(joints, everyElement(isNotNull));
    // Twenty-five: WebXR names every joint OpenXR does but the palm.
    expect(joints.toSet(), hasLength(25));
    expect(webXrJoint('pinky-finger-tip'), XrHandJoint.littleTip);
    expect(
      webXrJoint('index-finger-phalanx-intermediate'),
      XrHandJoint.indexIntermediate,
    );
    expect(webXrJoint('elbow'), isNull);
    expect(webXrHand('left'), XrHand.left);
    expect(webXrHand('none'), XrHand.none);
    expect(
      webXrPlaneOrientation('horizontal'),
      XrPlaneOrientation.horizontalUp,
    );
  });
}
