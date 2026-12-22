// `print` is what reaches Xcode's console from the headless engine.
// ignore_for_file: avoid_print

// What crosses between the app's render thread and the Dart scene: the C
// structures of Sources/Bridging.h, filled by Swift each frame, and the two
// symbols the app exports to hand them over.
//
// **The render thread waits for Dart.** CompositorServices hands a frame
// to the thread the app runs its loop on; that thread fills an
// [ImmersiveFrame], calls the listener [ImmersiveFrames.attach] registered
// (which posts it to this isolate and returns), and waits until
// f3d_immersive_frame_done names the frame. Then it presents.
import 'dart:ffi';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:vector_math/vector_math.dart';

/// `F3dImmersiveTexture`: one of the drawable's colour textures, with its
/// depth texture.
final class ImmersiveTexture extends Struct {
  /// The `id<MTLTexture>` of the colour.
  external Pointer<Void> color;

  /// The `id<MTLTexture>` of the depth, or null.
  external Pointer<Void> depth;

  /// The textures' size, in pixels.
  @Uint32()
  external int width;

  /// See [width].
  @Uint32()
  external int height;

  /// Its layers: one a view where the layout is layered.
  @Uint32()
  external int layers;

  /// Whether the colour's format is the sRGB one (`bgra8Unorm_srgb`).
  @Uint32()
  external int colorSrgb;
}

/// `F3dImmersiveView`: one eye.
final class ImmersiveView extends Struct {
  /// The eye in the immersive space's origin, column-major: the device
  /// anchor times the view's own transform.
  @Array(16)
  external Array<Float> originFromView;

  /// The view's projection, column-major, as CompositorServices computes
  /// it (right, up, back).
  @Array(16)
  external Array<Float> projection;

  /// Which of the frame's textures the view draws into.
  @Uint32()
  external int texture;

  /// The layer of that texture the view draws into.
  @Uint32()
  external int slice;
}

/// `F3dImmersiveFrame`: what one frame draws.
final class ImmersiveFrame extends Struct {
  /// The frame's number, counted by the render thread: what
  /// f3d_immersive_frame_done names.
  @Uint64()
  external int index;

  /// The near plane of the depth range the compositor was told, in metres.
  @Float()
  external double nearPlane;

  /// The far plane of that range, in metres.
  @Float()
  external double farPlane;

  /// How many of [views] are filled: one in the simulator, two on a device.
  @Uint32()
  external int viewCount;

  /// How many of [textures] are filled: one where the layout is layered.
  @Uint32()
  external int textureCount;

  /// The drawable's textures.
  @Array(2)
  external Array<ImmersiveTexture> textures;

  /// The drawable's views, an eye each.
  @Array(2)
  external Array<ImmersiveView> views;
}

@Native<
  Void Function(Pointer<NativeFunction<Void Function(Pointer<ImmersiveFrame>)>>)
>(symbol: 'f3d_immersive_attach')
external void _attach(
  Pointer<NativeFunction<Void Function(Pointer<ImmersiveFrame>)>> onFrame,
);

@Native<Void Function(Uint64)>(symbol: 'f3d_immersive_frame_done')
external void _done(int index);

/// The frames the compositor asks for, drawn by a callback of Dart's.
abstract final class ImmersiveFrames {
  static NativeCallable<Void Function(Pointer<ImmersiveFrame>)>? _listener;

  /// Has every frame from now on drawn by [draw], on this isolate; the
  /// render thread presents once [draw] returns, or throws.
  static void attach(void Function(ImmersiveFrame frame) draw) {
    _listener?.close();
    final listener = _listener =
        NativeCallable<Void Function(Pointer<ImmersiveFrame>)>.listener((
          Pointer<ImmersiveFrame> frame,
        ) {
          final index = frame.ref.index;
          try {
            draw(frame.ref);
          } on Object catch (error) {
            print('f3d: frame $index not drawn: $error');
          } finally {
            _done(index);
          }
        });
    _attach(listener.nativeFunction);
  }
}

/// Where [view]'s eye is in the space's origin, in metres.
Vector3 eyePosition(ImmersiveView view) => Vector3(
  view.originFromView[12],
  view.originFromView[13],
  view.originFromView[14],
);

/// Puts [camera] where [view]'s eye is, looking through its frustum
/// between [near] and [far]: the pose and the four tangents are read off
/// the compositor's matrices, so the engine draws the picture the
/// compositor expects.
void placeEye(
  CameraNode camera,
  ImmersiveView view, {
  required double near,
  required double far,
}) {
  final pose = Matrix4.fromList(<double>[
    for (var i = 0; i < 16; i++) view.originFromView[i],
  ]);
  final at = pose.getTranslation();
  camera
    ..setPosition(at.x, at.y, at.z)
    ..setRotation(Quaternion.fromRotation(pose.getRotation()));
  // Column-major: entry (row, column) is [column * 4 + row]. A perspective
  // matrix maps x / -z = t to p00 * t - p02, so the edges, at plus and minus
  // one, are at (±1 + p02) / p00; likewise up and down.
  final p = view.projection;
  camera.projection = OffAxisProjection(
    tanLeft: (p[8] - 1.0) / p[0],
    tanRight: (p[8] + 1.0) / p[0],
    tanDown: (p[9] - 1.0) / p[5],
    tanUp: (p[9] + 1.0) / p[5],
    near: near,
    far: far,
  );
}
