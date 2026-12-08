// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// WebXR's words in the engine's: the modes, the features, the reference
/// spaces, the projection a view carries, a gamepad's buttons and a hand's
/// joints.
///
/// Plain Dart with no browser in it, so every translation `WebXrSession`
/// makes is checked on the VM in a second; the session itself only reads
/// the browser's objects and hands their numbers here.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_sim/flutter3d_sim.dart'
    show XrControl, XrControlReading, XrHand, XrHandJoint, XrPlaneOrientation;

import 'xr_session.dart';

/// The session mode WebXR names [mode] by, or null for a capability that
/// is not a mode.
String? webXrMode(XrCapability mode) => switch (mode) {
  XrCapability.immersiveVr => 'immersive-vr',
  XrCapability.immersiveAr => 'immersive-ar',
  XrCapability.inline => 'inline',
  _ => null,
};

/// The feature descriptor a session asks the browser for to have
/// [capability], or null for one this session does not ask by a feature:
/// a mode, haptics (a gamepad's own), passthrough (what `immersive-ar`
/// is), or one it does not implement yet.
String? webXrFeature(XrCapability capability) => switch (capability) {
  XrCapability.hitTest => 'hit-test',
  XrCapability.anchors => 'anchors',
  XrCapability.hands => 'hand-tracking',
  XrCapability.planes => 'plane-detection',
  XrCapability.depthOcclusion => 'depth-sensing',
  _ => null,
};

/// What a session over WebXR can give beside its mode: every capability
/// with a feature ([webXrFeature]), haptics, and passthrough and the room's
/// depth in `immersive-ar`.
Set<XrCapability> webXrFeatureCapabilities({required bool ar}) =>
    <XrCapability>{
      for (final capability in XrCapability.values)
        if (webXrFeature(capability) != null &&
            (ar || capability != XrCapability.depthOcclusion))
          capability,
      XrCapability.haptics,
      if (ar) XrCapability.passthrough,
    };

/// The `depthSensing` member a session that asks for `depth-sensing` must
/// carry, or the browser refuses it: depth read on the CPU, as floats where
/// the browser has them and as sixteen-bit integers where it has not.
/// Since 1.0.0-rc.3.
Map<String, Object> webXrDepthSensing() => <String, Object>{
  'usagePreference': <String>['cpu-optimized'],
  'dataFormatPreference': <String>['float32', 'luminance-alpha'],
};

/// A depth image the browser handed (`XRCPUDepthInformation`) in metres:
/// each raw value of [raw] times [rawValueToMeters], and nought, which is
/// how WebXR says it measured nothing there, as infinity, which is how
/// `EnvironmentDepth` says it. Since 1.0.0-rc.3.
Float32List webXrDepthMeters(List<num> raw, double rawValueToMeters) =>
    Float32List.fromList(<double>[
      for (final value in raw)
        value > 0 ? value * rawValueToMeters : double.infinity,
    ]);

/// `EnvironmentDepth.fromView` from a depth image's
/// `normDepthBufferFromNormView`, column-major as WebXR hands it: both
/// coordinate systems count from the top left, so the transform's upper
/// two rows, without its z column, are the six numbers. Since 1.0.0-rc.3.
Float32List webXrDepthFromView(List<double> matrix) {
  if (matrix.length != 16) {
    throw ArgumentError.value(
      matrix.length,
      'matrix',
      'a rigid transform\'s matrix has 16 numbers',
    );
  }
  return Float32List.fromList(<double>[
    matrix[0],
    matrix[4],
    matrix[12],
    matrix[1],
    matrix[5],
    matrix[13],
  ]);
}

/// The capabilities a session in [mode] that the browser granted [enabled]
/// features (`XRSession.enabledFeatures`) has.
Set<XrCapability> webXrGranted(XrCapability mode, Iterable<String> enabled) {
  final names = enabled.toSet();
  return <XrCapability>{
    mode,
    if (mode != XrCapability.inline) XrCapability.haptics,
    if (mode == XrCapability.immersiveAr) XrCapability.passthrough,
    for (final capability in XrCapability.values)
      if (webXrFeature(capability) case final feature?)
        if (names.contains(feature)) capability,
  };
}

/// The reference space WebXR names [space] by: `stage` is its
/// `bounded-floor`, and a space this version does not know is `local`.
String webXrReferenceSpace(XrSpace space) => switch (space) {
  XrSpace.viewer => 'viewer',
  XrSpace.local => 'local',
  XrSpace.localFloor => 'local-floor',
  XrSpace.stage => 'bounded-floor',
  XrSpace.unbounded => 'unbounded',
  _ => 'local',
};

/// The feature a reference space other than `viewer` and `local` must be
/// asked for by, or null for one every session has.
String? webXrSpaceFeature(XrSpace space) =>
    switch (webXrReferenceSpace(space)) {
      'viewer' || 'local' => null,
      final other => other,
    };

/// The four angles of the frustum a view's `projectionMatrix` makes,
/// column-major as WebXR hands it.
///
/// An off-axis perspective matrix holds `2n/(r−l)` at 0, `2n/(t−b)` at 5,
/// `(r+l)/(r−l)` at 8 and `(t+b)/(t−b)` at 9; the tangents of the edges
/// follow from those four without the near plane.
XrFieldOfView webXrFieldOfView(List<double> projection) {
  if (projection.length != 16) {
    throw ArgumentError.value(
      projection.length,
      'projection',
      'a projection matrix has 16 numbers',
    );
  }
  final m0 = projection[0];
  final m5 = projection[5];
  final m8 = projection[8];
  final m9 = projection[9];
  return XrFieldOfView(
    left: math.atan((m8 - 1.0) / m0),
    right: math.atan((m8 + 1.0) / m0),
    down: math.atan((m9 - 1.0) / m5),
    up: math.atan((m9 + 1.0) / m5),
  );
}

/// The hand WebXR's `handedness` names.
XrHand webXrHand(String handedness) => switch (handedness) {
  'left' => XrHand.left,
  'right' => XrHand.right,
  _ => XrHand.none,
};

/// One button of a gamepad, as WebXR's `GamepadButton` reads.
typedef WebXrButton = ({bool pressed, bool touched, double value});

/// What each control reads on a gamepad laid out as `xr-standard`: the
/// trigger, the squeeze, the touchpad and the thumbstick at buttons 0 to 3,
/// the face buttons at 4 and 5 (A and B on the right, X and Y on the left),
/// the touchpad's axes at 0 and 1 and the stick's at 2 and 3.
///
/// **An axis forward is up.** A gamepad's y is down-positive; a reading's
/// is forward-positive, so the sign turns here. A button the gamepad does
/// not have is left out; a gamepad with no `xr-standard` mapping gives its
/// first button as the trigger and nothing else.
Map<XrControl, XrControlReading> webXrControls({
  required XrHand hand,
  required List<WebXrButton> buttons,
  required List<double> axes,
  required String mapping,
}) {
  WebXrButton? button(int index) =>
      index < buttons.length ? buttons[index] : null;
  double axis(int index) => index < axes.length ? axes[index] : 0.0;
  XrControlReading read(WebXrButton b, {double x = 0.0, double y = 0.0}) =>
      XrControlReading(
        pressed: b.pressed,
        touched: b.touched,
        value: b.value,
        x: x,
        y: y,
      );
  if (mapping != 'xr-standard') {
    return <XrControl, XrControlReading>{
      if (button(0) case final trigger?) XrControl.trigger: read(trigger),
    };
  }
  final (lower, upper) = hand == XrHand.left
      ? (XrControl.buttonX, XrControl.buttonY)
      : (XrControl.buttonA, XrControl.buttonB);
  return <XrControl, XrControlReading>{
    if (button(0) case final b?) XrControl.trigger: read(b),
    if (button(1) case final b?) XrControl.squeeze: read(b),
    if (button(2) case final b?)
      XrControl.touchpad: read(b, x: axis(0), y: -axis(1)),
    if (button(3) case final b?)
      XrControl.thumbstick: read(b, x: axis(2), y: -axis(3)),
    if (button(4) case final b?) lower: read(b),
    if (button(5) case final b?) upper: read(b),
  };
}

/// The joint WebXR's hand names `name` (`index-finger-tip`,
/// `pinky-finger-phalanx-distal`), or null for one this version does not
/// know. WebXR's `phalanx-proximal`, `-intermediate` and `-distal` are the
/// engine's `Proximal`, `Intermediate` and `Distal`, and its pinky is the
/// little finger.
XrHandJoint? webXrJoint(String name) {
  if (name == 'wrist') return XrHandJoint.wrist;
  final parts = name.split('-')..removeWhere((part) => part == 'finger');
  if (parts.length < 2) return null;
  final finger = parts.first == 'pinky' ? 'little' : parts.first;
  final rest = parts.sublist(1)..removeWhere((part) => part == 'phalanx');
  final joint = StringBuffer(finger);
  for (final part in rest) {
    joint.write(part[0].toUpperCase() + part.substring(1));
  }
  return XrHandJoint.byName(joint.toString());
}

/// Which way a plane WebXR found faces, from its `orientation`.
XrPlaneOrientation webXrPlaneOrientation(String? orientation) =>
    switch (orientation) {
      'horizontal' => XrPlaneOrientation.horizontalUp,
      'vertical' => XrPlaneOrientation.vertical,
      _ => XrPlaneOrientation.arbitrary,
    };
