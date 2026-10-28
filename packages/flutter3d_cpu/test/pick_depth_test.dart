/// A pick reads the depth of the surface it names off the frame that
/// answered it, and the contributors' hits are held to the same picture: the
/// section cut takes away what it cut and a mesh in front hides what is
/// behind it. Through the software rasteriser.
///
///     dart test test/pick_depth_test.dart
///
/// Each test was written by breaking what it covers; the mutation is named.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _width = 96;
const int _height = 64;

/// A contributor that draws nothing and answers every question with one hit
/// [distance] along the ray, as [clippable] and [occludable] say.
final class _Answer extends PassContributor {
  _Answer({
    this.distance,
    this.position,
    this.clippable = true,
    this.occludable = true,
  });

  final double? distance;
  final Vector3? position;
  final bool clippable;
  final bool occludable;

  @override
  void encode(ContributorFrame frame) {}

  @override
  ContributorHit? hitTest(ContributorHitContext context) => ContributorHit(
    this,
    element: 0,
    distance: distance,
    point: position,
    clippable: clippable,
    occludable: occludable,
  );
}

final class _Stage {
  _Stage({
    Projection? projection,
    bool depthStage = true,
    int maxColorAttachments = 3,
  }) {
    final shaders = builtinCpuShaders();
    if (!depthStage) shaders.remove('ObjectIdDepth');
    device = CpuDevice(
      width: _width,
      height: _height,
      shaders: CpuShaderLibrary(shaders),
      maxColorAttachments: maxColorAttachments,
    );
    camera = CameraNode(
      projection:
          projection ??
          const PerspectiveProjection(fieldOfView: 1.0, near: 0.1, far: 100.0),
    );
    // A box whose near face is two and a half metres out, square to the view.
    box = MeshNode(
      DeviceMesh.upload(device, CuboidShape(size: Vector3.all(1.0)).build()),
      RenderMaterial(name: 'box', lighting: LightingModel.unlit),
      name: 'box',
    )..setPosition(0.0, 0.0, -3.0);
    scene = Scene()
      ..add(camera)
      ..add(box);
    renderer = Renderer.create(device: device);
  }

  late final CpuDevice device;
  late final CameraNode camera;
  late final MeshNode box;
  late final Scene scene;
  late final Renderer renderer;

  void render([RenderSettings? settings]) => renderer.render(
    width: _width,
    height: _height,
    scene: scene,
    views: <CameraView>[CameraView(camera: camera)],
    settings: settings ?? const RenderSettings(),
  );
}

/// Keeps what is nearer than five metres along −Z, and cuts the rest.
final ClippingSettings _nearerThanFive = ClippingSettings(
  planes: <ClipPlane>[
    ClipPlane(
      normal: Vector3(0.0, 0.0, 1.0),
      point: const WorldPosition(0.0, 0.0, -5.0),
    ),
  ],
);

void main() {
  test('a pick reads the depth and the position of the surface', () async {
    // The ray from the near plane, 0.1 m out, to the face at 2.5 m: 2.4 m,
    // a hair more for the half pixel off the axis. Mutation: leave the
    // depth target out of the readback — no depth; read the depth on the
    // view axis as a distance — still 2.4 here, so the second pick is off
    // the axis, where the two part.
    final it = _Stage();
    final middle = it.renderer.pick(const PickRequest(0.5, 0.5));
    final aside = it.renderer.pick(const PickRequest(0.6, 0.6));
    it.render();

    final hit = (await middle)!;
    expect(identical(hit.node, it.box), isTrue);
    expect(hit.depth, closeTo(2.4, 1e-3));
    expect(hit.point!.z, closeTo(-2.5, 1e-5), reason: 'on the face');
    // Half a pixel off the axis: about two centimetres at this distance.
    expect(hit.point!.x.abs(), lessThan(0.03));

    final off = (await aside)!;
    expect(off.point!.z, closeTo(-2.5, 1e-5), reason: 'on the face too');
    expect(off.point!.x, greaterThan(0.05), reason: 'right of the middle');
    expect(off.point!.y, lessThan(-0.05), reason: 'below it');
    // Along a ray that leans, the distance is longer than the depth.
    expect(off.depth, greaterThan(2.4 + 1e-3));
  });

  test('a pick answers the world position beside the scene point', () async {
    // The origin moved a kilometre along X: the scene point moves with it
    // and the world position stays where the face is. Mutation: build the
    // position from the point alone — it reads a kilometre off.
    final it = _Stage();
    it.scene.shiftOrigin(const WorldPosition(1000.0, 0.0, 0.0));
    final middle = it.renderer.pick(const PickRequest(0.5, 0.5));
    it.render();

    final hit = (await middle)!;
    expect(hit.point!.x, closeTo(-1000.0, 0.05), reason: 'scene-relative');
    expect(hit.position!.x, closeTo(0.0, 0.05), reason: 'in the world');
    expect(hit.position!.z, closeTo(-2.5, 1e-4));
  });

  test('through an orthographic lens the depth is the same plane', () async {
    // Parallel rays from the near plane: every pixel of the face is 2.5 m
    // less the near plane away. Mutation: measure from the eye as a point —
    // a pixel off the middle reads farther.
    final it = _Stage(
      projection: const OrthographicProjection(
        height: 4.0,
        near: 0.5,
        far: 100.0,
      ),
    );
    final aside = it.renderer.pick(const PickRequest(0.55, 0.55));
    it.render();

    final hit = (await aside)!;
    expect(hit.depth, closeTo(2.0, 1e-5));
    expect(hit.point!.z, closeTo(-2.5, 1e-5));
  });

  test('a pick that finds nothing has no depth to read', () async {
    // Mutation: answer the clear — zero bytes — as a depth.
    final it = _Stage();
    final corner = it.renderer.pick(const PickRequest(0.02, 0.02));
    it.render();
    expect(await corner, isNull);
  });

  test('a bundle without the depth stage picks without a depth', () async {
    // Mutation: require the stage — the pick fails.
    final it = _Stage(depthStage: false);
    final middle = it.renderer.pick(const PickRequest(0.5, 0.5));
    it.render();
    final hit = (await middle)!;
    expect(identical(hit.node, it.box), isTrue);
    expect(hit.depth, isNull);
    expect(hit.point, isNull);
  });

  test('a device of one colour attachment picks without a depth', () async {
    // Impeller's OpenGL ES path opens one attachment, and the depth sits in
    // a second. Mutation: take the depth stage whatever the limit — the id
    // pass asks for two attachments, beginRenderPass refuses, and the pick
    // fails instead of answering.
    final it = _Stage(maxColorAttachments: 1);
    final middle = it.renderer.pick(const PickRequest(0.5, 0.5));
    it.render();
    final hit = (await middle)!;
    expect(identical(hit.node, it.box), isTrue);
    expect(hit.depth, isNull);
    expect(hit.point, isNull);
  });

  test('a contributor behind the mesh is hidden by it', () async {
    // Mutation: skip the comparison — the far answer is kept; compare
    // without the slack — the answer on the face is lost to a rounding.
    final it = _Stage();
    final far = _Answer(distance: 5.0);
    final onFace = _Answer(distance: 2.4);
    final near = _Answer(distance: 1.0);
    final placed = _Answer(position: Vector3(0.0, 0.0, -7.0));
    final through = _Answer(distance: 6.0, occludable: false);
    final unplaced = _Answer();
    for (final contributor in <PassContributor>[
      far,
      onFace,
      near,
      placed,
      through,
      unplaced,
    ]) {
      it.renderer.renderSteps.addContributor(contributor);
    }
    final hits = ContributorHits();
    final mesh = it.renderer.pick(PickRequest(0.5, 0.5, contributors: hits));
    it.render();

    expect(identical((await mesh)?.node, it.box), isTrue);
    expect(
      <PassContributor>[for (final hit in hits.all) hit.contributor],
      <PassContributor>[near, onFace, through, unplaced],
      reason:
          'the far and the placed answers are behind the box; one drawn '
          'through it and one that cannot be placed stay',
    );
  });

  test('with no mesh under the point nothing hides a contributor', () async {
    // Mutation: hide a hit when the depth is missing.
    final it = _Stage();
    final far = _Answer(distance: 50.0);
    it.renderer.renderSteps.addContributor(far);
    final hits = ContributorHits();
    final mesh = it.renderer.pick(PickRequest(0.02, 0.02, contributors: hits));
    it.render();
    expect(await mesh, isNull);
    expect(hits.all.map((ContributorHit hit) => hit.contributor), <Object>[
      far,
    ]);
  });

  test('the section cut takes away what it cut', () async {
    // The box hidden, so only the cut is at work. Mutation: ignore the cut
    // — the far answer comes back; ignore `clippable` — the uncut answer is
    // lost.
    final it = _Stage();
    it.box.isVisible = false;
    final cut = _Answer(distance: 8.0);
    final placed = _Answer(position: Vector3(0.0, 0.0, -9.0));
    final kept = _Answer(distance: 3.0);
    final uncut = _Answer(distance: 8.0, clippable: false);
    for (final contributor in <PassContributor>[cut, placed, kept, uncut]) {
      it.renderer.renderSteps.addContributor(contributor);
    }
    final hits = ContributorHits();
    final mesh = it.renderer.pick(PickRequest(0.5, 0.5, contributors: hits));
    it.render(RenderSettings(clipping: _nearerThanFive));
    expect(await mesh, isNull);
    expect(
      <PassContributor>[for (final hit in hits.all) hit.contributor],
      <PassContributor>[kept, uncut],
    );
  });

  test('a point in the cut-away part of a cloud is not answered', () async {
    // A cloud's point six metres out, past the cut. Mutation: hand the hit
    // over without its node's `clippable` — a cloud that opts out of the
    // cut loses its point anyway.
    final it = _Stage();
    it.box.isVisible = false;
    final cloud = PointCloudNode.live(capacity: 1, pointSize: 10.0)
      ..write(Float32List.fromList(<double>[0.0, 0.0, -6.0]));
    it.scene.add(cloud);
    final points = PointCloudContributor(cloud);
    it.renderer.renderSteps.addContributor(points);

    Future<List<ContributorHit>> pick() async {
      final hits = ContributorHits();
      final mesh = it.renderer.pick(PickRequest(0.5, 0.5, contributors: hits));
      it.render(RenderSettings(clipping: _nearerThanFive));
      await mesh;
      return hits.all;
    }

    expect(await pick(), isEmpty, reason: 'the cut took the point away');
    cloud.clippable = false;
    expect((await pick()).map((ContributorHit hit) => hit.element), <int>[
      0,
    ], reason: 'a cloud the cut does not reach answers whole');
  });
}
