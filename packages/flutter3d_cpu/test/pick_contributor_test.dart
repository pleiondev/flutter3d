/// One pick asks the meshes and the contributors: the mesh under the point
/// answers as a `PickResult`, what a contributor drew there as a
/// `ContributorHit` in the request's `ContributorHits`, through the software
/// rasteriser.
///
///     dart test test/pick_contributor_test.dart
///
/// Each test was written by breaking what it covers; the mutation is named.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

const int _width = 96;
const int _height = 64;

/// A contributor that draws nothing, writes down every question and
/// answers each with element 7 at [distance].
final class _Recorder extends PassContributor {
  _Recorder({this.distance = 1.0});

  final double distance;
  final List<ContributorHitContext> asked = <ContributorHitContext>[];
  bool active = true;

  @override
  bool get isActive => active;

  @override
  void encode(ContributorFrame frame) {}

  @override
  ContributorHit? hitTest(ContributorHitContext context) {
    asked.add(context);
    return ContributorHit(this, element: 7, distance: distance);
  }
}

final class _Stage {
  _Stage() {
    device = CpuDevice(
      width: _width,
      height: _height,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    camera = CameraNode(
      projection: const PerspectiveProjection(
        fieldOfView: 1.0,
        near: 0.1,
        far: 100.0,
      ),
    );
    // One point straight ahead six metres out, drawn ten pixels across.
    cloud = PointCloudNode.live(capacity: 1, pointSize: 10.0)
      ..write(Float32List.fromList(<double>[0.0, 0.0, -6.0]));
    points = PointCloudContributor(cloud);
    scene = Scene()
      ..add(camera)
      ..add(cloud);
    renderer = Renderer.create(device: device)
      ..renderSteps.addContributor(points);
  }

  late final CpuDevice device;
  late final CameraNode camera;
  late final PointCloudNode cloud;
  late final PointCloudContributor points;
  late final Scene scene;
  late final Renderer renderer;

  void render([List<CameraView>? views]) => renderer.render(
    width: _width,
    height: _height,
    scene: scene,
    views: views ?? <CameraView>[CameraView(camera: camera)],
  );
}

void main() {
  test('a pick names the point of a cloud beside the mesh it found', () async {
    // Mutation: leave the holder unfilled in the id pass — nothing answers;
    // fill it after the readback is asked — the holder is still empty when
    // a backend answers at once.
    final it = _Stage();
    final hits = ContributorHits();
    final mesh = it.renderer.pick(PickRequest(0.5, 0.5, contributors: hits));
    it.render();

    expect(await mesh, isNull, reason: 'a point is not a mesh');
    expect(hits.wasAnswered, isTrue);
    final hit = hits.nearest!;
    expect(identical(hit.contributor, it.points), isTrue);
    expect(identical(hit.node, it.cloud), isTrue);
    expect(hit.element, 0);
    expect(hit.distance, closeTo(5.9, 1e-3));
  });

  test('a pick that asks no contributor asks none', () async {
    // Mutation: ask every contributor on every pick — the recorder hears
    // a question no one put.
    final it = _Stage();
    final recorder = _Recorder();
    it.renderer.renderSteps.addContributor(recorder);
    final miss = ContributorHits();
    final mesh = it.renderer.pick(const PickRequest(0.5, 0.5));
    final aside = it.renderer.pick(PickRequest(0.1, 0.1, contributors: miss));
    recorder.active = false;
    it.render();

    expect(await mesh, isNull);
    await aside;
    expect(
      recorder.asked,
      isEmpty,
      reason:
          'one pick asked none, one ran '
          'while the recorder was inactive',
    );
    expect(miss.wasAnswered, isTrue);
    expect(miss.all, isEmpty, reason: 'the corner is far off the point');
  });

  test('the mesh and the contributor answer side by side', () async {
    // A box in front of the cloud, and a recorder answering in front of the
    // box. Mutation: drop the contributors' answer when a mesh is found — the
    // holder is empty; make the mesh's pick a contributor's — the PickResult
    // names no mesh; skip the depth test — the cloud's point behind the box
    // answers too.
    final it = _Stage();
    final box = MeshNode(
      DeviceMesh.upload(it.device, CuboidShape(size: Vector3.all(1.0)).build()),
      RenderMaterial(name: 'box', lighting: LightingModel.unlit),
      name: 'box',
    )..setPosition(0.0, 0.0, -3.0);
    it.scene.add(box);
    final recorder = _Recorder(distance: 0.5);
    it.renderer.renderSteps.addContributor(recorder);
    final hits = ContributorHits();
    final mesh = it.renderer.pick(PickRequest(0.5, 0.5, contributors: hits));
    it.render();

    expect(identical((await mesh)?.node, box), isTrue);
    expect(
      <PassContributor>[for (final hit in hits.all) hit.contributor],
      <PassContributor>[recorder],
      reason: 'the point six metres out is behind the box',
    );
  });

  test(
    'the contributor is asked along the ray of the view under the point',
    () async {
      // Two views side by side, the right one's camera turned to look down
      // +X. Mutation: always ask in the first view — the ray runs down −Z;
      // unproject across the whole frame — the ray leans off the right
      // view's axis.
      final it = _Stage();
      final right = CameraNode(
        projection: const PerspectiveProjection(
          fieldOfView: 1.0,
          near: 0.1,
          far: 100.0,
        ),
      )..lookAt(Vector3(1.0, 0.0, 0.0));
      it.scene.add(right);
      final recorder = _Recorder();
      it.renderer.renderSteps.addContributor(recorder);
      final hits = ContributorHits();
      final mesh = it.renderer.pick(PickRequest(0.75, 0.5, contributors: hits));
      it.render(<CameraView>[
        CameraView(
          camera: it.camera,
          viewportFraction: const ViewportRect(0.0, 0.0, 0.5, 1.0),
        ),
        CameraView(
          camera: right,
          viewportFraction: const ViewportRect(0.5, 0.0, 0.5, 1.0),
        ),
      ]);
      expect(await mesh, isNull);

      final context = recorder.asked.single;
      expect(context.viewIndex, 1);
      expect(identical(context.view.camera, right), isTrue);
      expect(context.viewportWidth, _width / 2);
      expect(context.viewportHeight, _height.toDouble());
      // The pixel's centre is half a pixel off the view's middle, so the ray
      // leans by a few hundredths at most.
      expect(context.ray.direction.x, closeTo(1.0, 1e-3));
      expect(context.ray.direction.y.abs(), lessThan(0.02));
      expect(context.ray.direction.z.abs(), lessThan(0.02));
      expect(context.ray.direction.length, closeTo(1.0, 1e-6));
      expect(hits.all.map((ContributorHit hit) => hit.contributor), <Object>[
        recorder,
      ], reason: 'the cloud is behind the right camera');
    },
  );
}
