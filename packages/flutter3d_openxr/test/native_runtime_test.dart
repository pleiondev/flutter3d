/// The native port: the structs laid out as the C header lays them, a frame
/// read out of them, and the refusal on a machine with no OpenXR loader.
///
///     flutter test test/native_runtime_test.dart
library;

import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter3d_openxr/flutter3d_openxr.dart';
import 'package:flutter3d_openxr/src/native/native_runtime.dart';
import 'package:flutter3d_openxr/src/native/openxr_bindings.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the structs are the sizes the C header makes', () {
    // `sizeof` of each, compiled from csrc/f3d_openxr.h with clang for
    // arm64 and x86-64 alike. Mutation: drop `tracked` from F3dXrHand and
    // every joint after it is read four bytes early.
    expect(sizeOf<F3dXrPose>(), 32);
    expect(sizeOf<F3dXrFov>(), 16);
    expect(sizeOf<F3dXrControl>(), 20);
    expect(sizeOf<F3dXrHand>(), 1184);
    expect(sizeOf<F3dXrFrame>(), 2520);
    expect(sizeOf<F3dXrSystem>(), 536);
    expect(sizeOf<F3dXrLayer>(), 168);
    expect(sizeOf<F3dXrDepth>(), 116);
  });

  test("the room's depth is read out of the shim layer by layer", () {
    final depth = calloc<F3dXrDepth>();
    try {
      final d = depth.ref
        ..width = 2
        ..height = 1
        ..view_count = 2
        ..near_z = 0.1
        ..far_z = double.infinity;
      for (var i = 0; i < 2; i++) {
        d.view_poses[i]
          ..px = i == 0 ? -0.03 : 0.03
          ..qw = 1
          ..valid = 1;
        d.view_fovs[i]
          ..left = -1.0
          ..right = 0.9
          ..up = 0.8
          ..down = -1.1;
      }
      // Mutation: cut both layers from the start of the buffer, and the
      // right eye is hidden by the left eye's room.
      final image = NativeOpenXrRuntime.depthOf(
        depth.ref,
        Uint16List.fromList(<int>[1, 2, 3, 4]),
      );
      expect(image.views.map((v) => v.texels), <List<int>>[
        <int>[1, 2],
        <int>[3, 4],
      ]);
      expect(image.farZ, double.infinity);
      expect(image.nearZ, closeTo(0.1, 1e-7));
      expect(image.views[1].pose.position.x, closeTo(0.03, 1e-7));
      expect(image.views[0].fieldOfView.down, closeTo(-1.1, 1e-6));
    } finally {
      calloc.free(depth);
    }
  });

  test('a frame is read out of the shim in the engine types', () {
    final frame = calloc<F3dXrFrame>();
    try {
      final f = frame.ref
        ..display_time = 123456789012
        ..period = 13888888
        ..should_render = 1
        ..view_count = 2;
      for (var i = 0; i < 2; i++) {
        f.view_poses[i]
          ..px = i == 0 ? -0.032 : 0.032
          ..py = 1.5
          ..qw = 1
          ..valid = 1;
        f.view_fovs[i]
          ..left = -0.9
          ..right = 0.8
          ..up = 0.85
          ..down = -0.95;
      }
      f.head
        ..py = 1.5
        ..qw = 1
        ..valid = 1;
      final right = f.hands[1];
      right.grip
        ..px = 0.25
        ..qw = 1
        ..valid = 1;
      // The aim was not located: no pose, rather than a pose at the origin.
      right.aim.valid = 0;
      const profile = 'oculus-touch-v3';
      for (var i = 0; i < profile.length; i++) {
        right.profile[i] = profile.codeUnitAt(i);
      }
      right.controls[XrControl.trigger.index()]
        ..pressed = 1
        ..value = 0.75;
      final left = f.hands[0]..tracked = 1;
      left.joints[XrHandJoint.indexTip.index]
        ..px = -0.2
        ..qw = 1
        ..valid = 1;

      final data = NativeOpenXrRuntime.frameOf(frame.ref);
      expect(data.displayTimeNanos, 123456789012);
      expect(data.periodNanos, 13888888);
      expect(data.shouldRender, isTrue);
      expect(data.views, hasLength(2));
      expect(data.views[1].pose.position.x, closeTo(0.032, 1e-7));
      expect(data.views[0].fieldOfView.down, closeTo(-0.95, 1e-7));
      expect(data.head!.position.y, 1.5);
      final hand = data.hands[XrHand.right]!;
      expect(hand.profile, profile);
      expect(hand.grip!.position.x, 0.25);
      expect(hand.aim, isNull);
      expect(hand.controls[XrControl.trigger]!.pressed, isTrue);
      expect(hand.controls[XrControl.trigger]!.value, 0.75);
      expect(hand.joints, isNull);
      final tracked = data.hands[XrHand.left]!;
      expect(tracked.profile, isNull);
      expect(tracked.joints, hasLength(26));
      expect(
        tracked.joints![XrHandJoint.indexTip.index]!.position.x,
        closeTo(-0.2, 1e-7),
      );
      expect(tracked.joints![XrHandJoint.palm.index], isNull);
    } finally {
      calloc.free(frame);
    }
  });

  test(
    'a machine with no OpenXR loader refuses at open',
    () {
      final runtime = OpenXrRuntime.native();
      // Mutation: hand back a null instance and the session's first call
      // crashes in C instead of saying why.
      expect(
        () => runtime.create(
          const OpenXrOpenRequest(applicationName: 'native test'),
        ),
        throwsA(
          isA<OpenXrException>().having(
            (e) => e.result,
            'result',
            OpenXrException.runtimeUnavailable,
          ),
        ),
      );
    },
    skip: Platform.isMacOS
        ? false
        : 'a desktop with a runtime installed would open one',
  );
}

extension on XrControl {
  /// Its place in the shim's array: `XrControl.values` order.
  int index() => XrControl.values.indexOf(this);
}
