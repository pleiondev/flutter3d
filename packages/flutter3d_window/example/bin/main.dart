/// A lit floor and a turning cube in a window of their own, drawn by wgpu:
///
///     dart run
///
/// WASD or the arrows walk, shift runs, space and C rise and sink; click to
/// look around with the mouse, Escape to let the mouse go, Escape again to
/// quit. A gamepad's sticks walk and look. The window's title counts the
/// frames shown each second.
///
/// `--seconds N` closes it after N seconds and says on stdout how many
/// frames were shown; `--resize WxH` resizes the window to W by H a second
/// in, as dragging its corner would, and says how many were shown after;
/// `--on-top` keeps it above the other windows once it is up: how a script
/// takes its picture while the user works on.
library;

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show LinearColor, Portable;
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart' show LoopPhase;
import 'package:flutter3d_sim/flutter3d_sim.dart' show GameAction, KeyCode;
import 'package:flutter3d_window/flutter3d_window.dart';
import 'package:vector_math/vector_math.dart';

/// How fast the camera walks, in metres a second; twice that running.
const double _walk = 3.0;

/// How far the look turns for a screen coordinate of mouse movement, in
/// radians.
const double _turn = 0.003;

/// The cube's turn, in radians a second.
const double _spin = 0.8;

/// Sinking, which the engine's actions do not name: C, beside space's
/// rising.
const GameAction _sink = GameAction('sink');

Future<void> main(List<String> arguments) async {
  final at = arguments.indexOf('--seconds');
  final seconds = at >= 0 && at + 1 < arguments.length
      ? double.tryParse(arguments[at + 1])
      : null;
  final sized = arguments.indexOf('--resize');
  final resizeTo = sized >= 0 && sized + 1 < arguments.length
      ? switch (arguments[sized + 1].split('x').map(int.tryParse).toList()) {
          [final int width, final int height] => (width, height),
          _ => null,
        }
      : null;
  try {
    await runWindowed(
      window: WindowSettings(
        title: 'flutter3d — wgpu, no Flutter',
        isAlwaysOnTop: arguments.contains('--on-top'),
      ),
      keys: <int, GameAction>{
        ...WindowInput.defaultKeys,
        KeyCode.of('C'): _sink,
      },
      setup: (app) => _setUp(app, closeAfter: seconds, resizeTo: resizeTo),
    );
  } on WindowUnavailableException catch (refused) {
    stderr.writeln('no window: ${refused.message}');
    exitCode = 2;
  }
}

void _setUp(WindowedApp app, {double? closeAfter, (int, int)? resizeTo}) {
  final device = app.device;
  final floor = MeshNode(
    DeviceMesh.upload(
      device,
      const PlaneShape(width: 24.0, depth: 24.0).build(),
    ),
    RenderMaterial(
      name: 'floor',
      baseColor: LinearColor.fromSrgb(0.32, 0.34, 0.38),
      roughness: 0.9,
    ),
    name: 'floor',
  );
  final cube = MeshNode(
    DeviceMesh.upload(device, CuboidShape(size: Vector3.all(1.2)).build()),
    RenderMaterial(
      name: 'cube',
      baseColor: LinearColor.fromSrgb(0.85, 0.25, 0.12),
      roughness: 0.35,
    ),
    name: 'cube',
  )..setPosition(0.0, 1.1, 0.0);
  final sun = LightNode(name: 'sun')
    ..setPosition(4.0, 8.0, 3.0)
    ..lookAt(Vector3.zero());
  final lamp = LightNode.lumens(
    900.0,
    color: const LinearColor(0.6, 0.75, 1.0),
    range: 10.0,
    name: 'lamp',
  )..setPosition(-2.5, 1.5, 1.5);
  app.scene
    ..add(floor)
    ..add(cube)
    ..add(sun)
    ..add(lamp);

  var yaw = 0.35;
  var pitch = -0.25;
  final eye = Vector3(2.0, 1.8, 5.0);
  void aim() {
    app.camera
      ..setPosition(eye.x, eye.y, eye.z)
      ..setRotation(
        Quaternion.axisAngle(Vector3(0.0, 1.0, 0.0), yaw) *
            Quaternion.axisAngle(Vector3(1.0, 0.0, 0.0), pitch),
      );
  }

  aim();
  var angle = 0.0;
  app.loop
    ..addSystem('demo.spin', LoopPhase.rules, (context) {
      angle += _spin * context.dt;
      cube.setRotation(
        Quaternion.axisAngle(Vector3(0.0, 1.0, 0.0), angle) *
            Quaternion.axisAngle(Vector3(1.0, 0.0, 0.0), angle * 0.5),
      );
    })
    ..addSystem('demo.walk', LoopPhase.rules, (context) {
      final input = app.input;
      final look = input.lookDelta;
      yaw -= look.x * _turn;
      pitch = (pitch - look.y * _turn).clamp(-1.5, 1.5);
      final move = input.moveAxis;
      final speed =
          _walk * (input.held(GameAction.sprint) ? 2.0 : 1.0) * context.dt;
      final forward = Vector3(-Portable.sin(yaw), 0.0, -Portable.cos(yaw));
      final right = Vector3(Portable.cos(yaw), 0.0, -Portable.sin(yaw));
      eye
        ..addScaled(forward, move.y * speed)
        ..addScaled(right, move.x * speed);
      if (input.held(GameAction.jump)) eye.y += speed;
      if (input.held(_sink)) eye.y = math.max(0.2, eye.y - speed);
      aim();
    });
  // The frames shown each second, in the title.
  var shown = 0;
  var clock = 0.0;
  var elapsed = 0.0;
  int? shownAtResize;
  app.loop.addSystem('demo.title', LoopPhase.ui, (context) {
    clock += context.dt;
    elapsed += context.dt;
    if (resizeTo case (final width, final height)
        when shownAtResize == null && elapsed >= 1.0) {
      shownAtResize = app.framesShown;
      app.window.resize(width, height);
    }
    if (closeAfter != null &&
        elapsed >= closeAfter &&
        !app.window.isCloseRequested) {
      final window = app.window;
      final resized = switch (shownAtResize) {
        final int at => ', ${app.framesShown - at} of them after the resize',
        null => '',
      };
      stdout.writeln(
        '${app.framesShown} frames shown in ${elapsed.toStringAsFixed(1)} s'
        '$resized; framebuffer '
        '${window.framebufferWidth}x${window.framebufferHeight}',
      );
      app.quit();
    }
    if (clock < 1.0) return;
    app.window.title =
        'flutter3d — wgpu, no Flutter — ${app.framesShown - shown} fps';
    shown = app.framesShown;
    clock = 0.0;
  });
}
