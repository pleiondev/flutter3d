/// The fifth backend: wgpu-native on Vulkan, Direct3D 12 or Metal, drawing
/// the same WGSL the browser's WebGPU does, tried on Linux and Windows after
/// Impeller and before the software rasteriser.
///
/// Quoted by `backend_wgpu.md` and shown whole in the Source tab.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `backend-wgpu` page: the lit ball, and what this platform's registry
/// would try and the open device answers. Its check is that wherever the
/// registry offers wgpu, it comes after Impeller and before the software
/// rasteriser.
final class BackendWgpuDemo extends ShowcaseDemo {
  late final GraphicsDevice _device;

  @override
  Scene build(DemoContext context) {
    _device = context.device;
    final MeshNode ball = MeshNode(
      DeviceMesh.upload(
        context.device,
        SphereShape(segments: 24, rings: 12).build(),
      ),
      RenderMaterial(
        name: 'enamel',
        baseColor: LinearColor.fromSrgb(0.3, 0.55, 0.75, 1.0),
        roughness: 0.4,
      ),
      name: 'ball',
    );
    return Scene()
      ..add(ball)
      ..add(
        LightNode(name: 'sun', intensity: 3.0 * LightNode.legacyUnit)
          ..setLocalForward(Vector3(-0.4, -1.0, -0.3)),
      );
  }

  // #region order
  /// The backends this platform's registry tries, in order. On Linux and
  /// Windows that is Impeller, then wgpu, then the software rasteriser; on
  /// macOS, iOS and Android, Impeller and the software rasteriser; in a
  /// browser, WebGPU when the build asked for it, WebGL2 and the software
  /// rasteriser.
  static List<BackendId> tried() => platformDevices().backendIds;
  // #endregion order

  // #region choice
  /// Why the open device is the one it is: what it drew on, and each
  /// backend and adapter passed over on the way, with the reason. Null for
  /// a device no registry opened.
  String _choice(GraphicsDevice device) =>
      BackendChoice.of(device)?.describe() ??
      'opened directly as ${device.backendId}, not through a registry';
  // #endregion choice

  // #region elsewhere
  // Anywhere else, wgpu is one call on a registry of your own, before the
  // platform's backends are added so that they are tried first:
  //
  //     final registry = DeviceRegistry<FramePresenter>();
  //     registerWgpuDrawingBackend(registry, stages: () => wgpuEngineStages);
  //     Flutter3dView(device: DeviceSettings(devices: registry), ...);
  //
  // A headset asks for multiview as well: `xrDevices()` tries wgpu first
  // wherever its build can draw both eyes in one pass.
  // #endregion elsewhere

  @override
  Widget? customBody(BuildContext buildContext, DemoContext context) =>
      Container(
        color: const Color(0xFF14161A),
        padding: const EdgeInsets.all(24),
        alignment: Alignment.topLeft,
        child: DefaultTextStyle(
          style: const TextStyle(color: Color(0xFFE8E8EC), fontSize: 16),
          child: SingleChildScrollView(
            child: Text(
              'wgpu is a native WebGPU: the same WGSL the browser draws, '
              'compiled by naga for Vulkan, Direct3D 12 or Metal. It is the '
              'GPU on Linux and Windows desktops where Flutter GPU is off or '
              'young, and its frame reaches the screen by copy, so a runner '
              'needs no code of its own.\n\n'
              'This platform tries: ${tried().join(' > ')}\n\n'
              'The device open now: ${_choice(context.device)}',
            ),
          ),
        ),
      );

  @override
  void verify(Scene scene, FrameResult frame) {
    if (frame.drawCalls < 1) {
      throw StateError('the ball was not drawn');
    }
    final List<BackendId> order = tried();
    if (order.isEmpty || order.last != BackendId.cpu) {
      throw StateError('the software rasteriser is not the last resort');
    }
    final int wgpu = order.indexOf(BackendId.wgpu);
    final int impeller = order.indexOf(BackendId.impeller);
    if (wgpu >= 0 && impeller > wgpu) {
      throw StateError('wgpu is tried before Impeller: $order');
    }
    if (_device.backendId.isEmpty) {
      throw StateError('the open device has no backend id');
    }
  }
}
