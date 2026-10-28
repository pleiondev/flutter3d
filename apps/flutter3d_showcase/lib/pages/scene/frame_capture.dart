/// A frame recorded pass by pass, with the pixels each pass wrote.
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `frame-capture` page: a torus and a probe cube recorded pass by pass.
/// Its check is that the capture holds a lit scene pass.
final class FrameCaptureDemo extends ShowcaseDemo {
  late final FrameCapture _capture;

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 5.0
      ..pitch = 0.2
      ..yaw = 0.4;
  }

  @override
  Future<void> prepare(DemoContext context) async {
    // #region probe
    final Scene probe = Scene()
      ..add(
        MeshNode(
          DeviceMesh.upload(
            context.device,
            CuboidShape(size: Vector3.all(1.2)).build(),
          ),
          RenderMaterial(
            name: 'probe',
            baseColor: LinearColor.fromSrgb(0.85, 0.42, 0.18, 1.0),
          ),
          name: 'probe cube',
        ),
      )
      ..add(
        LightNode(name: 'sun', intensity: 3.0 * LightNode.legacyUnit)
          ..setLocalForward(Vector3(-0.4, -0.8, -0.3)),
      );
    final CameraNode probeCamera = CameraNode()
      ..setPosition(0.0, 0.0, 4.0)
      ..lookAt(Vector3.zero());
    probe.add(probeCamera);
    // #endregion probe

    // #region capture
    final Future<FrameCapture> pending = context.renderer.captureNextFrame();
    context.renderer.render(
      width: 96,
      height: 96,
      scene: probe,
      views: <CameraView>[CameraView(camera: probeCamera)],
      settings: const RenderSettings(),
    );
    _capture = await pending;
    // #endregion capture

    // #region trace
    // Every image the capture kept, checked for NaN, infinity and values out
    // of range where its floats came back, and listed as unchecked, with
    // why, where they did not.
    final ValueTracer tracer = ValueTracer(readFloats: (_) => null);
    _trace = tracer.traceCapture(_capture);

    // What a finding says, on a 2 by 2 picture with one NaN in it.
    final Float32List broken = Float32List(2 * 2 * 4)..[3 * 4 + 1] = double.nan;
    _finding = ValueTracer.scan(broken, width: 2, height: 2);
    // #endregion trace
  }

  late final ValueTrace _trace;
  late final ValueFinding? _finding;

  @override
  Scene build(DemoContext context) {
    // #region scene
    final Scene scene = Scene()
      ..ambientColor = LinearColor(0.42, 0.48, 0.64)
      ..ambientIntensity = 0.16 * LightNode.legacyUnit
      ..add(
        MeshNode(
          DeviceMesh.upload(
            context.device,
            const TorusShape(radius: 1.0, tubeRadius: 0.4).build(),
          ),
          RenderMaterial(
            name: 'torus',
            baseColor: LinearColor.fromSrgb(0.28, 0.62, 0.9, 1.0),
            roughness: 0.4,
          ),
          name: 'torus',
        ),
      )
      ..add(
        LightNode(name: 'sun', intensity: 3.2 * LightNode.legacyUnit)
          ..setLocalForward(Vector3(-0.42, -0.8, -0.34)),
      );
    // #endregion scene
    return scene;
  }

  @override
  void verify(Scene scene, FrameResult frame) {
    // #region check
    final CapturedPass? scenePass = _capture.passNamed('scene');
    final CapturedImage? color = scenePass?.imageOf(
      FrameResourceIds.hdrColor.name,
    );
    if (scenePass == null ||
        !scenePass.active ||
        color == null ||
        color.isBlack ||
        frame.drawCalls < 1) {
      throw StateError('the captured frame did not record a lit scene pass');
    }
    final int images = <CapturedImage>[
      for (final CapturedPass pass in _capture.passes) ...pass.images,
    ].length;
    if (_trace.checked + _trace.unchecked.length != images) {
      throw StateError('the trace did not account for every captured image');
    }
    final ValueFinding? finding = _finding;
    if (finding == null ||
        finding.fault != ValueFault.nan ||
        finding.x != 1 ||
        finding.y != 1 ||
        finding.channel != 1) {
      throw StateError('the scan did not name the NaN at (1, 1), green');
    }
    // #endregion check
  }
}
