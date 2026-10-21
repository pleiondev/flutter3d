import 'dart:developer' as developer;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:vector_math/vector_math.dart' as vm;

import '../scene/camera_node.dart';
import '../scene/projection.dart';
import '../scene/scene.dart';
import 'frame_graph.dart';
import 'frame_plan.dart';
import 'pass_contributor.dart' show SceneEncodeRequest;
import 'render_node.dart';

/// Draws the first-person view model over the finished scene.
///
/// Its own command buffer, because Metal allows one open encoder per buffer
/// and the encoder offers no way to end a pass — the same rule that already
/// governs the shadow and post passes.
///
/// **It cannot simply be a second `CameraView`.** Every view shares one depth
/// buffer, so a weapon held at arm's length shares no depth with the world:
/// every doorway would slice the barrel off, and the model would be buried the
/// moment the player walked up to a wall. Its own pass with the depth cleared
/// is what puts it reliably in front, and that is the whole reason the stage
/// exists.
final class ViewModelNode extends RenderNode {
  /// A stage drawing [scene], what is in the player's hands, through [camera].
  ViewModelNode({required this.scene, required this.camera});

  /// Holds only what is in the player's hands. Kept apart from the world so
  /// culling, picking and the shadow pass never see it.
  Scene scene;

  /// Usually around 55 degrees against the world camera's 90.
  ///
  /// The narrow field of view is the point rather than a detail. The main
  /// camera is wide enough to see a room, and a model rendered at that angle a
  /// few centimetres from the eye is grotesquely distorted at the edges.
  CameraNode camera;

  @override
  String get name => 'view model';

  /// Reads the finished scene and draws over it, which is a read and a write of
  /// the same resource — a link in the chain rather than a consumer of one.
  @override
  List<ResourceId> get reads => const <ResourceId>[FrameResourceIds.hdrColor];

  /// No shadow maps, directional or point. This scene is lit by its own
  /// lights — `encodeScene` gathers them from the scene it is handed — and
  /// the world's atlases were assigned to the world's lights, so its slot
  /// rows mean nothing here and the encoder binds the no-shadow table for
  /// any scene that is not the frame's own.
  ///
  /// An earlier revision declared the point atlases, reasoning that a weapon
  /// held in a shadowed room is in shadow. It never was: the same mismatch
  /// that kept the studio's lights unbound made those reads index the wrong
  /// scene's rows, and a weapon lit by its own studio has nothing for a
  /// torch's atlas to occlude.
  @override
  List<ResourceId> get optionalReads => const <ResourceId>[];

  @override
  List<ResourceId> get writes => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  bool get isActive => scene.meshes.isNotEmpty;

  /// Once a frame: it draws through its own [camera] over the whole
  /// picture, not through the frame's views.
  @override
  ViewRuns get viewRuns => ViewRuns.once;

  /// Its own pass, so nothing the scene left is believed.
  ///
  /// The weapon is drawn over a finished scene with its own depth buffer, which
  /// is what stops the world clipping through a model held a few centimetres
  /// from the camera.
  static const PassState _kViewModelState = PassState(
    primitiveType: PrimitiveType.triangle,
    depthWrite: true,
    depthCompare: CompareFunction.less,
  );

  @override
  void execute(RenderFrame frame) {
    final hdr = frame.sceneColor;
    if (hdr == null) return;
    developer.Timeline.startSync('ViewModelNode.encode');

    final width = frame.width;
    final height = frame.height;

    // Straight into the resolved target, without MSAA, whatever the scene
    // used. Loading a multisampled attachment would mean loading the resolved
    // image back into it, which the API does not offer — and a weapon is a
    // handful of large, close triangles whose silhouette is mostly off screen,
    // the one case where the resolve buys least.
    final encoder = frame.device.beginRenderPass(
      RenderPassDescriptor(
        colors: <ColorTarget>[
          ColorTarget(texture: hdr, loadAction: LoadAction.load),
        ],
        // Its own depth, not the scene's: attachments in one target must agree
        // on sample count, and the scene's is four-sample whenever MSAA is on.
        // Cleared, so nothing in the world can occlude what is in the player's
        // hands.
        depth: DepthTarget(texture: _depthFor(frame.device, width, height)),
      ),
    );

    final full = ScreenRect(width: width, height: height);
    encoder.setState(
      _kViewModelState.copyWith(
        viewport: PassViewport.ofRect(full),
        scissor: full,
      ),
    );

    // Nothing is bound in a new pass, so the state has to forget what the
    // scene pass left it believing.
    frame.state.invalidatePipeline();

    final aspect = height == 0 ? 1.0 : width / height;
    camera.readViewOrigin(_cameraPosition);

    frame.services.encodeScene(
      SceneEncodeRequest(
        frame: frame,
        encoder: encoder,
        scene: scene,
        // Through toDepthRange, like every other projection in the frame.
        // This was the one that was not, so the weapon was drawn in the
        // engine's depth convention on a backend that does not use it —
        // right on one and silently compressed into half the depth buffer on
        // the other.
        viewProjection: toDepthRange(
          camera.viewProjection(aspect),
          frame.device.depthRange,
        ),
        cameraPosition: _cameraPosition,
      ),
    );

    encoder.submit();
    developer.Timeline.finishSync();
  }

  /// The pass's own depth buffer, made on demand and kept until the size
  /// changes.
  ///
  /// From the device it was handed rather than from a global, which is what
  /// lets this node run against a fake.
  TextureHandle _depthFor(GraphicsDevice device, int width, int height) {
    _executions++;
    // Buffers a resize replaced, given back once no frame in flight can still
    // be drawing with them — the renderer's own ring length, counted in this
    // node's executions since the node has no ring of its own to join.
    while (_retired.isNotEmpty && _retired.first.releaseAt <= _executions) {
      device.releaseTexture(_retired.removeAt(0).texture);
    }

    final previous = _depth;
    if (previous != null && _depthWidth == width && _depthHeight == height) {
      return previous;
    }
    // Retired rather than dropped: a resize used to leave the old buffer to
    // the collector, which is a free on one backend and a leaked driver object
    // per window drag on WebGL2.
    if (previous != null) {
      _retired.add(_RetiredDepth(previous, _executions + _kFramesInFlight));
    }
    _depth = device.createTexture(
      RenderTargetDescriptor(
        width: width,
        height: height,
        format: device.defaultDepthStencilFormat,
        storageMode: StorageMode.deviceTransient,
      ),
    );
    _depthWidth = width;
    _depthHeight = height;
    return _depth!;
  }

  TextureHandle? _depth;
  int _depthWidth = 0;
  int _depthHeight = 0;

  /// How many times [_depthFor] has been asked, which is once a frame.
  int _executions = 0;

  /// Replaced depth buffers, each with the execution it may be released at.
  final List<_RetiredDepth> _retired = <_RetiredDepth>[];

  /// Frames a submitted pass may still be in flight for — the same three the
  /// renderer's deferred-release ring waits out.
  static const int _kFramesInFlight = 3;
  final vm.Vector3 _cameraPosition = vm.Vector3.zero();
}

/// A depth buffer a resize replaced, and the execution it may be released at.
final class _RetiredDepth {
  const _RetiredDepth(this.texture, this.releaseAt);

  final TextureHandle texture;
  final int releaseAt;
}
