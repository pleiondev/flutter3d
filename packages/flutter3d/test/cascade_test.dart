// A test, not a fixed step: it may time itself and check a result with
// the machine's own math.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// Cascaded directional shadows, drawn without a GPU.
///
///     flutter test test/cascade_test.dart
///
/// One directional map fitted to the whole scene spends its resolution on
/// ground nobody can see. On a level a hundred and twenty metres across that is
/// about fourteen centimetres of world per texel, and a character's own shadow
/// comes out as a blurred slab beside them — it was reported, in those words, as
/// the character being drawn twice.
///
/// Cascades put the nearest map around the camera instead. What has to stay
/// true while they do:
///
///   * one cascade is exactly the old behaviour, so every golden holds;
///   * three cascades shadow the *same things* — a nearer map must not move a
///     shadow, only sharpen it;
///   * the near cascade really is denser, which is the whole point;
///   * nothing is left unshadowed by a gap between volumes.
library;

import 'dart:math' as math;

import 'package:flutter3d/flutter3d.dart';
// The parity fixtures are the engine's own test scene, not its API.
// ignore: implementation_imports
import 'package:flutter3d_core/src/engine/render/parity_scene.dart';
// ignore: implementation_imports
import 'package:flutter3d_core/src/engine/render/renderer.dart'
    show RendererInternals;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_cpu/testing.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter_test/flutter_test.dart';

const int _width = 96;
const int _height = 72;

({CpuDevice device, Renderer renderer}) _engine() {
  final it = cpuTestDevice(width: _width, height: _height);
  return (
    device: it.device,
    renderer: Renderer.create(
      device: it.device,
      fallbackAlbedo: it.albedo,
      fallbackNormal: it.normal,
    ),
  );
}

/// A long floor with a post standing on it, and the sun across it.
///
/// Long on purpose: the whole argument for cascades is that fitting one map to
/// a large scene wastes it, and a scene that fits in one map cannot show that.
({Scene scene, CameraNode camera}) _longRoom({double length = 160.0}) {
  final scene = Scene();
  final device = CpuDevice(
    width: 4,
    height: 4,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );

  MeshNode block(Vector3 size, Vector3 at, {String name = 'block'}) => MeshNode(
    DeviceMesh.upload(device, CuboidShape(size: size).build()),
    RenderMaterial(
      name: name,
      baseColor: LinearColor.fromSrgb(0.8, 0.8, 0.8, 1.0),
      lighting: LightingModel.pbr,
    ),
    name: name,
  )..setPosition(at.x, at.y, at.z);

  scene.add(
    block(
      Vector3(40.0, 1.0, length),
      Vector3(0.0, -0.5, length * 0.4),
      name: 'floor',
    ),
  );
  // A slab held over the floor, not a post standing on it: a thin caster at
  // this distance throws a shadow a few cells wide, and a few cells is not
  // enough to tell "moved" from "sharpened". The first draft used a post and
  // the frame it produced had no dark cells in it at all.
  scene.add(
    block(Vector3(10.0, 0.6, 6.0), Vector3(0.0, 5.0, 10.0), name: 'canopy'),
  );

  scene.add(
    LightNode(
      type: LightType.directional,
      // Low enough that the lit floor is not saturated: a floor at the top of
      // the tone curve is a floor whose shadow cannot be seen, which is what
      // made the first version of these tests pass with no shadow in shot.
      intensity: 1.1 * LightNode.legacyUnit,
      castsShadow: true,
      name: 'sun',
    )..setLocalForward(Vector3(-0.2, -0.95, 0.25)),
  );

  final camera = CameraNode()
    ..setPosition(0.0, 3.0, -8.0)
    ..lookAt(Vector3(0.0, 1.0, 8.0));
  return (scene: scene, camera: camera);
}

Future<List<int>> _grid(
  ({CpuDevice device, Renderer renderer}) engine,
  ({Scene scene, CameraNode camera}) room,
  ShadowSettings shadows,
) async {
  final frame = engine.renderer.render(
    width: _width,
    height: _height,
    scene: room.scene,
    views: <CameraView>[CameraView(camera: room.camera)],
    settings: RenderSettings(
      shadows: shadows,
      bloom: const BloomSettings(enabled: false),
    ),
  );
  final pixels = await engine.device.readback(frame.frame);
  return parityGrid(pixels.buffer.asUint8List(), _width, _height);
}

/// The cells that are floor lying in shadow: darker than lit floor, and
/// brighter than the background behind it.
Set<int> _shadowed(List<int> grid) => <int>{
  for (var i = 0; i < grid.length; i++)
    if (grid[i] > 20 && grid[i] < 170) i,
};

/// A floor two hundred metres square — a level far larger than any frame
/// that looks down on part of it — with a post every six metres round the
/// middle, so there is a shadow in every corner of such a frame.
Scene _postYard() {
  final scene = Scene();
  final device = CpuDevice(
    width: 4,
    height: 4,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  MeshNode block(Vector3 size, Vector3 at) => MeshNode(
    DeviceMesh.upload(device, CuboidShape(size: size).build()),
    RenderMaterial(baseColor: LinearColor.fromSrgb(0.8, 0.8, 0.8, 1.0)),
  )..setPositionFrom(at);
  scene.add(block(Vector3(200.0, 1.0, 200.0), Vector3(0.0, -0.5, 0.0)));
  for (var x = -24.0; x <= 24.0; x += 6.0) {
    for (var z = -24.0; z <= 24.0; z += 6.0) {
      scene.add(block(Vector3(0.8, 3.0, 0.8), Vector3(x, 1.5, z)));
    }
  }
  scene.add(
    LightNode(
      type: LightType.directional,
      intensity: 1.1 * LightNode.legacyUnit,
      castsShadow: true,
    )..setLocalForward(Vector3(-0.5, -0.8, 0.3)),
  );
  return scene;
}

void main() {
  test('the default is three tiles of a thousand, not one of two', () {
    // These two numbers only mean anything together, which is why one test
    // asserts both. The atlas is `resolution × cascades` wide, so the default
    // is 3072 × 1024 of HDR — 25 MB, against the 33 MB that one 2048 tile cost
    // and the 100 MB that three of them would. The default got better *and*
    // cheaper, and it is the arithmetic rather than taste that says so.
    //
    // This test used to assert `cascades == 1`, and its reason was that every
    // golden in the repository had been recorded against that path. That reason
    // is spent: both sets were re-recorded deliberately, in a commit about this
    // and nothing else, and the six shadowed scenes that moved were read first.
    //
    // Mutation: raise the tile back to 2048 while leaving three cascades. The
    // picture is fine and the atlas is a hundred megabytes.
    expect(const ShadowSettings().cascades, 3);
    expect(const ShadowSettings().resolution, 1024);
  });

  test('three cascades shadow the same things as one', () async {
    // A nearer map must *move* nothing. Cascades that are fitted wrongly put
    // the shadow somewhere else entirely, and the frame still looks plausible
    // until you compare it with the one that was right.
    //
    // Mutation: drop the texel snapping, or fit a cascade around the camera
    // rather than along its line of sight — the post's shadow slides.
    final room = _longRoom();
    // Both counts spelled out, neither taken from the default. When the default
    // was one, `const ShadowSettings()` stood for the single-cascade side here;
    // the day it became three this test would have compared three against three
    // and passed by having nothing to say.
    final single = await _grid(
      _engine(),
      room,
      const ShadowSettings(cascades: 1),
    );
    final many = await _grid(
      _engine(),
      room,
      const ShadowSettings(cascades: 3),
    );

    // Loose, because a denser map genuinely draws a crisper edge and the point
    // of the change is that the two are not identical. What is asserted is that
    // no cell is *lit differently* — a moved shadow shows up as a cell that was
    // dark and is now bright, which is a difference of a hundred and more.
    // Which cells are floor-in-shadow: darker than lit floor, brighter than the
    // background. Comparing *sets of shadowed cells* rather than a worst-delta,
    // because a worst-delta over a mostly-empty frame is satisfied by almost
    // anything — the first version of this passed with the cascade fitted
    // around the camera instead of ahead of it, and with the texel snapping
    // deleted.
    final wasDark = _shadowed(single);
    final isDark = _shadowed(many);

    expect(wasDark, isNotEmpty, reason: 'there was no shadow to compare');
    expect(
      isDark.difference(wasDark).length,
      lessThanOrEqualTo(2),
      reason: 'the shadow reaches cells it did not before: it moved',
    );
    expect(
      wasDark.difference(isDark).length,
      lessThanOrEqualTo(2),
      reason: 'the shadow left cells it used to cover: it moved',
    );
  });

  test('the near cascade covers metres where one map covers tens', () async {
    // The measurement the whole change exists for, made where it can be made
    // honestly: the renderer reports what it fitted.
    //
    // Mutation: give every cascade the scene's radius — the near one stops
    // being near and the numbers converge.
    final room = _longRoom(length: 400.0);
    final engine = _engine();
    await _grid(engine, room, const ShadowSettings(cascades: 3));

    final near = engine.renderer.debugCascadeRadii.first;
    final far = engine.renderer.debugCascadeRadii.last;

    expect(
      near,
      lessThan(far / 3.0),
      reason: 'the near cascade covers $near m and the far one $far m',
    );
  });

  test('a camera that creeps does not make the shadows crawl', () async {
    // **What the texel snapping is for**, tested where it can be seen. A single
    // frame cannot show shimmer: the artefact is that a shadow *edge* redraws
    // itself somewhere slightly different on every frame, and what a still
    // picture shows is one of those frames. Two earlier versions of this test
    // compared pictures — one on the luminance grid and one on pixels — and
    // neither could fail.
    //
    // So it asserts the mechanism directly: as the camera creeps, the fitted
    // centre of the near cascade must take a *small number of distinct values*
    // rather than a new one every frame. That is what snapping does, and it is
    // the property the artefact is the absence of.
    //
    // Mutation: delete the snapping. Every step gets its own centre and the
    // count goes from a handful to one per frame. (An earlier mutation run
    // reported this same test passing against a snapping that was a no-op —
    // the light frame was built *from* the centre being snapped, so its
    // coordinates were always zero. The defect was real and this is what found
    // it.)
    final room = _longRoom();
    final engine = _engine();
    const shadows = ShadowSettings(cascades: 3, resolution: 256);

    // Measured rather than assumed, because the answer depends on how big the
    // near cascade is — and it got smaller the day `viewDistance` arrived,
    // which broke the version of this test that counted distinct places against
    // a hand-picked threshold. What snapping actually promises does not depend
    // on the texel's size: **a camera that moves less than a texel must not
    // move the shadow at all.**
    room.camera.setPosition(0.0, 3.0, -8.0);
    await _grid(engine, room, shadows);
    final texel =
        engine.renderer.debugCascadeRadii.first *
        2.0 *
        shadows.depthPadding /
        shadows.resolution;

    String center() {
      final near = engine.renderer.debugCascadeCentres.first;
      return '${near.x.toStringAsFixed(5)},${near.y.toStringAsFixed(5)},'
          '${near.z.toStringAsFixed(5)}';
    }

    final creeping = <String>{};
    for (var step = 0; step < 6; step++) {
      room.camera.setPosition(step * texel / 10.0, 3.0, -8.0);
      await _grid(engine, room, shadows);
      creeping.add(center());
    }

    // At most two: half a texel of travel crosses a texel boundary at most
    // once, and where it falls depends on where the camera started.
    expect(
      creeping.length,
      lessThanOrEqualTo(2),
      reason:
          'six frames within half a texel produced ${creeping.length} '
          'different centres, so the shadow is sliding with the camera',
    );

    // And the other half of the claim, without which the above passes on a
    // centre that never moves at all: a whole texel of travel does move it.
    final before = center();
    room.camera.setPosition(4.0 * texel, 3.0, -8.0);
    await _grid(engine, room, shadows);
    expect(
      center(),
      isNot(before),
      reason: 'four texels of travel and the cascade did not follow',
    );
  });

  test('the near cascade is sized by the camera, not by the level', () async {
    // **The defect the user reported twice, in the same words: the character is
    // drawn twice.** It is not — it is their own shadow, drawn at a texel so
    // coarse that a staircase of blocks reads as a second body. The cause was
    // that the cascades were split across the *scene*, so the near map grew
    // with the level: at 22 × 118 m the near cascade was 14.5 m of radius,
    // which is 3.4 cm of world per texel at 1024, and a penguin is 90 cm wide.
    //
    // So the claim is a number, not a picture: however long the level is, the
    // near cascade covers about the same few metres.
    //
    // Mutation: take `viewDistance` back out of the `far` used for the splits.
    // The two radii below stop matching and the long one grows without bound.
    final short = _engine();
    await _grid(
      short,
      _longRoom(length: 120.0),
      const ShadowSettings(cascades: 3),
    );
    final near = short.renderer.debugCascadeRadii.first;

    final long = _engine();
    await _grid(
      long,
      _longRoom(length: 900.0),
      const ShadowSettings(cascades: 3),
    );
    final alsoNear = long.renderer.debugCascadeRadii.first;

    expect(
      alsoNear,
      closeTo(near, 0.5),
      reason:
          'the level got seven times longer and the near cascade went '
          'from $near m to $alsoNear m, so the player\'s own shadow is '
          'coarser for reasons that have nothing to do with the player',
    );

    // And tight enough to be worth having. A metre of world per centimetre of
    // texel is the working number: at 1024 this is under two centimetres, which
    // is what a 90 cm caster needs to read as a shadow rather than as a shape.
    const resolution = 1024;
    final perTexel =
        near * 2.0 * const ShadowSettings().depthPadding / resolution;
    expect(
      perTexel,
      lessThan(0.025),
      reason:
          'the near cascade is ${(perTexel * 100).toStringAsFixed(1)} cm '
          'of world per texel',
    );
  });

  test('copyWith carries the cascade settings', () {
    // The trap `copyWith`'s own comment warns about, sprung again: it listed
    // every field it knew about when it was written, and `cascades` arrived
    // afterwards. A caller who set three and went through `copyWith` got one
    // back, silently, once a frame.
    //
    // Mutation: drop any of the three lines. This says which.
    const asked = ShadowSettings(
      cascades: 3,
      cascadeSplit: 0.4,
      viewDistance: 25.0,
    );
    final through = asked.copyWith(bias: 0.001);

    expect(through.cascades, 3);
    expect(through.cascadeSplit, 0.4);
    expect(through.viewDistance, 25.0);
  });

  test('nothing falls between the volumes', () async {
    // A frame with a shadow in it, which the first version of this file did not
    // have: the light was bright enough to saturate the floor, so every cell was
    // either background or white and the assertion below passed on the
    // difference between those two.
    //
    // **The fall-through between cascades is deliberately not covered here**,
    // and saying so is better than a comment claiming a mutation that does not
    // fire. Turning it off — `return 1.0` instead of trying the next cascade —
    // changes nothing in this scene or any other that was tried: the spheres
    // are fitted generously enough that the cascade chosen by distance really
    // does contain the fragment. It is a belt-and-braces path against a fit
    // that is wrong, and a test for it would have to contrive a wrong fit.
    final room = _longRoom();
    final engine = _engine();
    final grid = await _grid(engine, room, const ShadowSettings(cascades: 3));

    // The floor is lit and the post's shadow is on it: somewhere in the frame
    // must be dark, and somewhere must be bright. A frame with no dark cells is
    // a frame with no shadow at all.
    final low = grid.reduce((int a, int b) => a < b ? a : b);
    final high = grid.reduce((int a, int b) => a > b ? a : b);
    expect(high - low, greaterThan(25), reason: 'there is no shadow in it');
  });

  test('a caster beyond the near cascade still shadows inside it', () async {
    // A low sun behind a tower forty metres off: the tower's top is far out
    // towards the light from anything the near cascade was fitted around, and
    // its shadow runs all the way back to the camera's feet. The near
    // cascade's depth used to start at its own sphere's edge, so the tower
    // was cut by its near plane, and the floor in front of the camera, which
    // that cascade shades, came back lit while one whole-scene map had the
    // shadow there.
    //
    // Mutation: drop the reach towards the furthest caster in
    // `_renderShadowMap`, leaving each near cascade its own depth.
    ({Scene scene, CameraNode camera}) towerRoom() {
      final room = _longRoom();
      for (final node in room.scene.meshes.toList()) {
        if (node.name == 'canopy') room.scene.remove(node);
      }
      for (final light in room.scene.lights) {
        light.setLocalForward(Vector3(0.0, -0.35, -0.94)..normalize());
      }
      final device = CpuDevice(
        width: 4,
        height: 4,
        shaders: CpuShaderLibrary(builtinCpuShaders()),
      );
      room.scene.add(
        MeshNode(
          DeviceMesh.upload(
            device,
            CuboidShape(size: Vector3(3.0, 20.0, 3.0)).build(),
          ),
          RenderMaterial(
            name: 'tower',
            baseColor: LinearColor.fromSrgb(0.8, 0.8, 0.8, 1.0),
            lighting: LightingModel.pbr,
          ),
          name: 'tower',
        )..setPosition(0.0, 10.0, 40.0),
      );
      return room;
    }

    final one = _shadowed(
      await _grid(_engine(), towerRoom(), const ShadowSettings(cascades: 1)),
    );
    final three = _shadowed(
      await _grid(_engine(), towerRoom(), const ShadowSettings(cascades: 3)),
    );
    // The lower third of the frame is the floor nearest the camera: the near
    // cascade's ground.
    final near = <int>{
      for (
        var i = kParityGrid * kParityGrid * 2 ~/ 3;
        i < kParityGrid * kParityGrid;
        i++
      )
        i,
    };
    expect(
      one.intersection(near),
      isNotEmpty,
      reason: 'the tower does not reach the near floor even in one map',
    );
    expect(
      three.intersection(near),
      one.intersection(near),
      reason:
          'the near floor is shadowed by one whole-scene map and lit by the '
          'near cascade: the tower is cut by that cascade\'s near plane',
    );
  });

  test('a near cascade reaching far keeps a bias the map can store', () {
    // A low sun and a caster two hundred metres off along it: the near
    // cascade reaches back to it, and the bias, kept in metres, shrinks in
    // stored depth by the same factor. Below a half-float step (1/2048,
    // what the map is stored in) a lit floor compared against its own
    // rounded depth shadowed itself in diagonal bands: River Sortie's
    // valley on Metal. The software backend keeps full floats, so only the
    // bias itself shows it.
    //
    // Mutation: drop the floor in `publishShadowParams`, leaving the
    // scaled bias alone.
    final device = FakeBackend();
    TextureHandle texel() => device.createTexture(
      const RenderTargetDescriptor(
        width: 1,
        height: 1,
        format: TextureFormat.r8g8b8a8UNormInt,
      ),
    );
    final scene = Scene();
    MeshNode block(Vector3 size, Vector3 at) => MeshNode(
      DeviceMesh.upload(device, CuboidShape(size: size).build()),
      RenderMaterial(name: 'block', lighting: LightingModel.pbr),
    )..setPosition(at.x, at.y, at.z);
    scene
      ..add(block(Vector3(40.0, 1.0, 400.0), Vector3(0.0, -0.5, 190.0)))
      ..add(block(Vector3(3.0, 20.0, 3.0), Vector3(0.0, 10.0, 200.0)))
      ..add(
        LightNode(type: LightType.directional, castsShadow: true, name: 'sun')
          ..setLocalForward(Vector3(0.0, -0.35, -0.94)..normalize()),
      );
    final camera = CameraNode()
      ..setPosition(0.0, 3.0, -8.0)
      ..lookAt(Vector3(0.0, 1.0, 8.0));
    scene.add(camera);

    Renderer.create(
      device: device,
      fallbackAlbedo: texel(),
      fallbackNormal: texel(),
    ).render(
      width: 64,
      height: 48,
      scene: scene,
      views: <CameraView>[CameraView(camera: camera)],
      settings: const RenderSettings(),
    );

    final lit = <RecordedUniformBlock>[
      for (final pass in device.passes)
        ...pass.recordedOf<RecordedUniformBlock>().where(
          (b) => b.block == 'FragInfo',
        ),
    ];
    expect(lit, isNotEmpty, reason: 'nothing in the frame was lit');
    final bias = lit.last.members['shadow_bias']!;
    expect(device.hdrColorFormat, TextureFormat.r16g16b16a16Float);
    for (var i = 0; i < 3; i++) {
      expect(bias[i], greaterThanOrEqualTo(1.0 / 2048.0), reason: 'cascade $i');
    }
  });

  group('through an orthographic lens — P7', () {
    ({Scene scene, CameraNode camera}) orthoRoom() {
      final room = _longRoom(length: 400.0);
      room.camera.projection = const OrthographicProjection(height: 14.0);
      return room;
    }

    test(
      'the cascades are slabs of the view, not of the air before it',
      () async {
        // Mutation: size the orthographic cascades by distance from the eye, as
        // the perspective ones are, and the near ones shrink to a few metres
        // round a point the view is far wider than: the frame's corners fall
        // through to the scene's whole map.
        final room = orthoRoom();
        final engine = _engine();
        await _grid(engine, room, const ShadowSettings(cascades: 3));
        final radii = engine.renderer.debugCascadeRadii;
        final centers = engine.renderer.debugCascadeCentres;
        expect(radii, hasLength(3));

        // Every near slab is at least as wide as the frame's half-diagonal,
        // seven metres high at this aspect, and far narrower than the scene.
        final across = 7.0 * math.sqrt(1.0 + math.pow(_width / _height, 2));
        for (final radius in radii.take(2)) {
          expect(radius, greaterThanOrEqualTo(across - 1e-6));
          expect(radius, lessThan(radii.last));
        }

        // And they stand one after the other along the view axis.
        final forward = room.camera.readForward();
        final eye = room.camera.readScenePosition();
        final depth0 = (centers[0] - eye).dot(forward);
        final depth1 = (centers[1] - eye).dot(forward);
        expect(depth0, greaterThan(0.0));
        expect(depth1, greaterThan(depth0));
      },
    );

    test('stepping the camera back along its axis changes nothing', () async {
      // The property that makes a lens orthographic, held to under cascades:
      // the slabs are cut from what the frame shows and the shader picks one
      // by depth along the axis, so where the eye stands on that axis moves
      // nothing in the world. Picked by distance from the eye instead, a
      // fragment towards a corner of the frame counts as further away the
      // nearer the camera stands, and crosses into the next cascade.
      //
      // Mutation: pick by distance in `cpu_shaders_shadow_directional.dart`
      // (and `shadow.glsl`) through an orthographic lens.
      final scene = _postYard();
      const shadows = ShadowSettings(cascades: 3, viewDistance: 24.0);
      // Looking almost straight down on the middle of the yard from six
      // metres up: the frame is twenty-five metres to a corner and the posts'
      // tops three metres away, so distance from the eye and depth along the
      // axis part company at the corners — and the floor is near enough
      // square to the axis that nothing in the frame is behind the near
      // plane at either stand.
      final axis = Vector3(0.1, -1.0, 0.1)..normalize();
      final clear = Vector3(0.0, 6.0, 0.0);
      final camera = CameraNode();
      scene.add(camera);
      Future<List<int>> from(double back) async {
        final eye = clear - axis.scaled(back);
        camera
          ..projection = const OrthographicProjection(height: 30.0, far: 400.0)
          ..setPositionFrom(eye)
          ..lookAt(eye + axis);
        final engine = _engine();
        final frame = engine.renderer.render(
          width: _width,
          height: _height,
          scene: scene,
          views: <CameraView>[CameraView(camera: camera)],
          settings: const RenderSettings(
            shadows: shadows,
            bloom: BloomSettings(enabled: false),
          ),
        );
        return (await engine.device.readback(frame.frame)).buffer.asUint8List();
      }

      final near = await from(0.0);
      final far = await from(40.0);
      var moved = 0;
      for (var i = 0; i < near.length; i++) {
        if ((near[i] - far[i]).abs() > 8) moved++;
      }
      expect(moved, lessThanOrEqualTo(4));
    });

    test('a small pan or a caster rising leaves the near slabs where they '
        'were', () async {
      // The slabs are fitted to where the frame meets the casters, which
      // slides with every pan and with every caster that rises or falls. The
      // shadow pass snaps each map to whole texels of its radius, so a radius
      // or a slab end that moves every frame is a texel grid that rescales
      // every frame, and the shadow edges crawl. On a grid of their own size
      // they stay put until the fit has moved by a whole step.
      //
      // Mutation: drop the rounding of the slab ends and the radii in the
      // shadow pass's orthographic branch, and a centimetre's pan moves both.
      final scene = _postYard();
      final post = MeshNode(
        DeviceMesh.upload(
          CpuDevice(
            width: 4,
            height: 4,
            shaders: CpuShaderLibrary(builtinCpuShaders()),
          ),
          CuboidShape(size: Vector3(0.8, 7.0, 0.8)).build(),
        ),
        RenderMaterial(baseColor: LinearColor.fromSrgb(0.8, 0.8, 0.8, 1.0)),
      )..setPosition(3.0, 3.5, 3.0);
      scene.add(post);
      const shadows = ShadowSettings(cascades: 3, viewDistance: 400.0);
      final axis = Vector3(0.3, -1.0, 0.2)..normalize();
      final camera = CameraNode()
        ..projection = const OrthographicProjection(height: 30.0, far: 400.0);
      scene.add(camera);
      Future<(List<double>, List<double>)> slabs(Vector3 eye) async {
        camera
          ..setPositionFrom(eye)
          ..lookAt(eye + axis);
        final engine = _engine();
        engine.renderer.render(
          width: _width,
          height: _height,
          scene: scene,
          views: <CameraView>[CameraView(camera: camera)],
          settings: const RenderSettings(
            shadows: shadows,
            bloom: BloomSettings(enabled: false),
          ),
        );
        return (
          engine.renderer.debugCascadeRadii.take(2).toList(),
          engine.renderer.debugCascadeSplits,
        );
      }

      final eye = Vector3(0.0, 20.0, 0.0) - axis.scaled(10.0);
      final (radii, depths) = await slabs(eye);
      final up = Vector3(0.0, 1.0, 0.0);
      final (pannedRadii, pannedDepths) = await slabs(eye + up.scaled(0.01));
      expect(pannedRadii, radii, reason: 'a centimetre up moved the radii');
      expect(pannedDepths, depths, reason: 'a centimetre up moved the slabs');

      post.setPosition(3.0, 3.55, 3.0);
      final (risenRadii, risenDepths) = await slabs(eye);
      expect(risenRadii, radii, reason: 'a caster rising moved the radii');
      expect(risenDepths, depths, reason: 'a caster rising moved the slabs');
    });

    test('three cascades shadow the same things as one', () async {
      // Mutation: give the orthographic cascades the perspective path's
      // spheres, and the slab a fragment stands in is not one any cascade
      // covers but the last: the shadow moves or goes.
      final room = orthoRoom();
      final single = await _grid(
        _engine(),
        room,
        const ShadowSettings(cascades: 1),
      );
      final many = await _grid(
        _engine(),
        room,
        const ShadowSettings(cascades: 3),
      );
      final wasDark = _shadowed(single);
      final isDark = _shadowed(many);
      expect(wasDark, isNotEmpty, reason: 'there was no shadow to compare');
      expect(isDark.difference(wasDark).length, lessThanOrEqualTo(2));
      expect(wasDark.difference(isDark).length, lessThanOrEqualTo(2));
    });
  });
}
