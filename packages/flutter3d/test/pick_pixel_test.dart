/// Picking by pixel: the pass the renderer builds on a frame something asked,
/// and nothing on the frames nothing did.
///
///     flutter test test/pick_pixel_test.dart
///
/// Against the fake device, which draws nothing and records everything, so the
/// questions here are about what the pass *is*: which target, cleared to
/// what, which id each draw was handed, and which pixel was read back. That a
/// real backend answers with the right node is
/// `flutter3d/test/cpu_pick_pixel_test.dart` — moved here from
/// `flutter3d_cpu/test/` once that package went flat (mcp-02n).
library;

import 'dart:typed_data';

import 'package:flutter3d_core/geometry.dart';
import 'package:flutter3d_core/src/engine/geometry/device_mesh.dart';
import 'package:flutter3d_core/src/engine/render/frame_graph.dart';
import 'package:flutter3d_core/src/engine/render/frame_plan.dart';
import 'package:flutter3d_core/src/engine/render/material.dart';
import 'package:flutter3d_core/src/engine/render/render_node.dart';
import 'package:flutter3d_core/src/engine/render/render_view.dart';
import 'package:flutter3d_core/src/engine/render/renderer.dart';
import 'package:flutter3d_core/src/engine/scene/camera_node.dart';
import 'package:flutter3d_core/src/engine/scene/mesh_node.dart';
import 'package:flutter3d_core/src/engine/scene/scene.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter_test/flutter_test.dart';

const int _width = 64;
const int _height = 48;

/// An application node that fails. Registered in the overlay phase, it runs
/// after the id pass, and it is quarantined: the frame goes on, and the
/// question the device has already been handed is the device's to answer.
final class _FailingNode extends RenderNode {
  const _FailingNode();

  @override
  String get name => 'failing overlay';

  @override
  List<ResourceId> get reads => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  List<ResourceId> get writes => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  void execute(RenderFrame frame) => throw StateError('the overlay went wrong');
}

/// An application node whose `isActive` throws. The compile asks it before
/// any pass has run, and the failure is no declaration the renderer can
/// quarantine the node for — so by the time the frame fails, the question
/// was taken off the renderer and no pass ever handed it to the device.
final class _UndecidedNode extends RenderNode {
  const _UndecidedNode();

  @override
  String get name => 'undecided overlay';

  @override
  bool get isActive => throw StateError('the overlay cannot decide');

  @override
  List<ResourceId> get writes => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  void execute(RenderFrame frame) {}
}

/// One pixel's worth of bytes carrying [id].
ByteData _pixelWith(int id) {
  final bytes = Uint8List(4);
  bytes[0] = id & 0xFF;
  bytes[1] = (id >> 8) & 0xFF;
  bytes[2] = (id >> 16) & 0xFF;
  bytes[3] = 255;
  return ByteData.sublistView(bytes);
}

void main() {
  late FakeBackend device;
  late Renderer renderer;
  late Scene scene;
  late CameraView view;
  late MeshNode left;
  late MeshNode right;

  setUp(() {
    device = FakeBackend();
    renderer = Renderer.create(device: device);
    left = MeshNode(
      DeviceMesh.upload(device, CuboidShape().build()),
      RenderMaterial(),
      name: 'left',
    )..setPosition(-1.5, 0.0, -5.0);
    right = MeshNode(
      DeviceMesh.upload(device, CuboidShape().build()),
      RenderMaterial(),
      name: 'right',
    )..setPosition(1.5, 0.0, -5.0);
    scene = Scene()
      ..add(left)
      ..add(right)
      ..add(CameraNode());
    view = CameraView(camera: scene.cameras.single);
  });

  void frame() => renderer.render(
    width: _width,
    height: _height,
    scene: scene,
    views: <CameraView>[view],
  );

  /// The pass drawing ids: the only one whose first colour attachment is
  /// frame-sized and eight-bit with a depth attachment beside it — and, for
  /// a pick of a point, the depth target as its second.
  Iterable<FakePass> idPasses() => device.passes.where(
    (FakePass pass) =>
        pass.descriptor.colors.isNotEmpty &&
        pass.descriptor.depth != null &&
        pass.descriptor.colors.first.texture.format ==
            TextureFormat.r8g8b8a8UNormInt &&
        pass.descriptor.colors.first.texture.width == _width,
  );

  test('costs nothing on a frame nobody asked', () {
    // Mutation: make the node active always — every frame draws the scene
    // twice and reads nothing back.
    frame();
    expect(idPasses(), isEmpty);
    expect(device.readbacks, isEmpty);
  });

  test('draws every mesh as its own number and reads one pixel back, with '
      'its depth', () async {
    final asked = renderer.pickPixel(0.75, 0.5);
    frame();

    final pass = idPasses().single;
    expect(pass.submitted, isTrue);
    expect(pass.descriptor.colors.first.clearValue?.channels, <double>[
      0.0,
      0.0,
      0.0,
      0.0,
    ], reason: 'zero is the id nothing has');
    expect(
      pass.descriptor.depth!.texture.storageMode,
      StorageMode.deviceTransient,
    );
    expect(
      pass.recordedOf<RecordedBlend>().map((RecordedBlend b) => b.state),
      everyElement(isNull),
      reason: 'an id is not a colour and half of one is nothing',
    );

    // One IdInfo block per draw, numbered from one in draw order. Mutation:
    // start the ids at zero — the first mesh becomes indistinguishable from
    // the clear.
    final ids = pass
        .recordedOf<RecordedUniformBlock>()
        .where((RecordedUniformBlock b) => b.block == 'IdInfo')
        .map((RecordedUniformBlock b) => b.members['id']!)
        .toList();
    expect(ids, hasLength(2));
    expect(ids[0][0], closeTo(1 / 255, 1e-6));
    expect(ids[1][0], closeTo(2 / 255, 1e-6));
    expect(ids[0][1], 0.0);
    expect(ids[0][3], 1.0);
    expect(pass.drawCount, 2);

    // The pixel three quarters across and half way down, and only that, of
    // the ids and of the depths beside them. Mutation: read the whole target
    // — a frame of bytes per click; leave the depth target out of the pass —
    // the pick has no depth to read.
    final depths = pass.descriptor.colors[1];
    expect(depths.texture.format, TextureFormat.r8g8b8a8UNormInt);
    expect(depths.texture.width, _width);
    expect(depths.clearValue?.channels, <double>[
      0.0,
      0.0,
      0.0,
      0.0,
    ], reason: 'zero is the depth of no surface');
    expect(device.readbacks.map((FakeReadback r) => r.texture), <TextureHandle>[
      pass.descriptor.colors.first.texture,
      depths.texture,
    ]);
    expect(
      device.readbacks.map((FakeReadback r) => r.region).toSet().single,
      const ScreenRect(
        x: _width * 3 ~/ 4,
        y: _height ~/ 2,
        width: 1,
        height: 1,
      ),
    );
    // The view's axis, for the depth stage, with every draw.
    final axes = pass
        .recordedOf<RecordedUniformBlock>()
        .where((RecordedUniformBlock b) => b.block == 'PickDepthInfo')
        .map((RecordedUniformBlock b) => b.members['forward']!)
        .toList();
    expect(axes, hasLength(2));
    expect(axes.first.sublist(0, 3), <double>[0.0, 0.0, -1.0]);

    // The fake answers zeros, which is the clear: nothing there.
    expect(await asked, isNull);
  });

  test('maps the number that comes back to the node that was drawn', () async {
    // Mutation: index the list by the id rather than by the id less one — the
    // second draw's number names the first.
    device.answerReadback = (_, _) => _pixelWith(2);
    final asked = renderer.pickPixel(0.5, 0.5);
    frame();
    expect(identical(await asked, right), isTrue);

    device.answerReadback = (_, _) => _pixelWith(1);
    final again = renderer.pickPixel(0.5, 0.5);
    frame();
    expect(identical(await again, left), isTrue);
  });

  test('pick answers the same node inside a PickResult', () async {
    // Mutation: hand `pick` the id less two — the second draw reads as the
    // first and the identity fails.
    device.answerReadback = (_, _) => _pixelWith(2);
    final asked = renderer.pick(const PickRequest(0.5, 0.5));
    frame();
    expect(identical((await asked)?.node, right), isTrue);

    device.answerReadback = (_, _) => _pixelWith(0);
    final nothing = renderer.pick(const PickRequest(0.5, 0.5));
    frame();
    expect(await nothing, isNull);
  });

  test('answers nothing for a number no draw had', () async {
    // A stale texture, a driver that wrote garbage: a number past the list is
    // not a node, and guessing one would be worse than none.
    device.answerReadback = (_, _) => _pixelWith(7);
    final asked = renderer.pickPixel(0.5, 0.5);
    frame();
    expect(await asked, isNull);
  });

  test('clamps a point outside the frame to its edge', () async {
    renderer.pickPixel(1.5, -0.5).ignore();
    frame();
    expect(
      device.readbacks.map((FakeReadback r) => r.region).toSet().single,
      const ScreenRect(x: _width - 1, y: 0, width: 1, height: 1),
    );
  });

  test('answers several questions from one pass', () async {
    renderer.pickPixel(0.1, 0.1).ignore();
    renderer.pickPixel(0.9, 0.9).ignore();
    frame();
    expect(idPasses(), hasLength(1));
    expect(device.readbacks, hasLength(4), reason: 'an id and a depth each');
  });

  test('hands the id stage a masked material\'s texture and cutoff', () async {
    // A fence: a texture with holes in it, masked at a third, tinted to half
    // opacity. The scene pass discards under the cutoff; the id stage has to
    // be handed the same three numbers — texture, cutoff, tint alpha — or a
    // click through a hole answers with the fence. Mutation: bind −1 for
    // every material — the stage never discards; leave the tint alpha out —
    // a half-opaque fence's holes move.
    final holes = device.createTextureFromPixels(
      width: 1,
      height: 1,
      format: TextureFormat.r8g8b8a8UNormInt,
      pixels: ByteData(4),
    );
    left.material
      ..albedo = holes
      ..alphaMode = MaterialAlphaMode.mask
      ..alphaCutoff = 0.3
      ..baseColor = left.material.baseColor.withAlpha(0.5);
    renderer.pickPixel(0.5, 0.5).ignore();
    frame();

    final pass = idPasses().single;
    final masks = pass
        .recordedOf<RecordedUniformBlock>()
        .where((RecordedUniformBlock b) => b.block == 'IdInfo')
        .map((RecordedUniformBlock b) => b.members['mask']!)
        .toList();
    expect(masks, hasLength(2));
    expect(masks[0][0], closeTo(0.3, 1e-6), reason: 'the fence\'s cutoff');
    expect(masks[0][1], closeTo(0.5, 1e-6), reason: 'and its tint\'s alpha');
    expect(masks[1][0], -1.0, reason: 'an unmasked material is not masked');

    // Every draw binds the slot — the stage declares it, and a sampler
    // nothing was bound to is undefined — and the fence binds its own.
    final bound = pass
        .recordedOf<RecordedTexture>()
        .where((RecordedTexture t) => t.slot == 'base_color_texture')
        .map((RecordedTexture t) => t.texture)
        .toList();
    expect(bound, hasLength(2));
    expect(identical(bound[0], holes), isTrue);
    expect(identical(bound[1], renderer.fallbackAlbedo), isTrue);
  });

  test(
    'a question whose frame fails to build is answered with the failure',
    () async {
      // The compile fails on a node that cannot say whether it runs, before
      // any pass has: no id pass, no readback, nothing that could ever answer
      // the question but the frame itself. Mutation: take the questions off the
      // renderer outside the `try` that builds the frame — the completer is
      // on no list anybody finishes, and this test hangs on the await until
      // the runner gives up on it.
      renderer.renderSteps.addNode(const _UndecidedNode());
      final asked = renderer.pickPixel(0.5, 0.5);
      expect(frame, throwsA(isA<StateError>()));
      expect(idPasses(), isEmpty, reason: 'no pass ran');
      expect(device.readbacks, isEmpty);
      await expectLater(asked, throwsA(isA<StateError>()));
    },
  );

  test(
    'a device that refuses on the spot fails the question, not the frame',
    () async {
      // A refusal is synchronous by contract — `readbackRegionOf` throws
      // before a future exists — and a backend refuses on its own account the
      // same way: a WebGL2 context that has been lost gives no fence, and
      // flutter_gpu throws rather than returning false when a copy is turned
      // down. What that must cost is the two questions and nothing else.
      //
      // Mutation: ask the device bare rather than through `Future.sync` — the
      // throw comes out of the id node, `render` fails the whole frame, and
      // the second question is never even asked, so the picture is lost over
      // a click.
      device.answerReadback = (_, _) =>
          throw StateError('the context refused a fence for the readback');
      final first = renderer.pickPixel(0.25, 0.5);
      final second = renderer.pickPixel(0.75, 0.5);
      frame();
      expect(idPasses(), hasLength(1), reason: 'the pass ran');
      // Each question's id is asked and refused, and its depth never asked.
      expect(device.readbacks, hasLength(2), reason: 'both were asked');
      await expectLater(first, throwsStateError);
      await expectLater(second, throwsStateError);
    },
  );

  test(
    'a question asked of a renderer that is disposed is answered null',
    () async {
      final asked = renderer.pickPixel(0.5, 0.5);
      renderer.dispose();
      expect(await asked, isNull);
    },
  );

  test(
    'a question whose frame fails is answered with the failure, once',
    () async {
      // The id pass has run and handed its readback to the device by the time
      // the device refuses a pass of the engine's after it, so the question
      // is answered twice over: by the frame's catch, with the failure, and a
      // microtask later by the device, with a pixel. The engine's own pass
      // ends the frame; an application's would be quarantined instead.
      // Mutation: drop the `isCompleted` check in the pick pass — the second
      // answer throws "Future already completed" from inside a `then`, which
      // is an unhandled error nobody's `await` sees.
      device.onBeginRenderPass = (_) {
        if (device.readbacks.isNotEmpty) {
          throw StateError('the device went away');
        }
      };
      final asked = renderer.pickPixel(0.5, 0.5);
      expect(frame, throwsStateError);
      expect(device.readbacks, hasLength(2), reason: 'the id pass had run');
      await expectLater(asked, throwsStateError);
      // The device's answer, arriving at a completer already finished.
      await pumpEventQueue();
    },
  );

  test('an overlay of the application\'s that throws is quarantined, and the '
      'question is answered with a pixel, once', () async {
    // Mutation: rethrow from the per-node catch in `Renderer.render` for
    // the application's nodes too — the frame fails, and the question is
    // answered with the overlay's failure rather than with the mesh.
    device.answerReadback = (_, _) => _pixelWith(2);
    renderer.renderSteps.addNode(const _FailingNode());
    final asked = renderer.pickPixel(0.5, 0.5);
    final drawn = renderer.render(
      width: _width,
      height: _height,
      scene: scene,
      views: <CameraView>[view],
    );
    final failure = drawn.nodeFailures.single;
    expect(failure.node, 'failing overlay');
    expect(failure.owner, 'the application');
    expect(failure.error, isStateError);
    expect(device.readbacks, hasLength(2), reason: 'the id pass ran');
    expect(identical(await asked, right), isTrue);
    await pumpEventQueue();
  });
}
