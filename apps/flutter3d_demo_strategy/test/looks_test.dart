/// The looks: the ground laid in tiles by a splat map, grass where it is
/// green, mist in the valley — and none of them touching the match.
///
///     flutter test test/looks_test.dart
///
/// Counted, not a golden, for `frame_test.dart`'s reason. Every look is off
/// by default on a phone, and a test's platform is a phone, so the games'
/// other tests draw the map as it was drawn before the looks existed.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/testing.dart';
import 'package:flutter3d_demo_strategy/src/ground_paint.dart';
import 'package:flutter3d_demo_strategy/src/kit.dart' show pondLevel;
import 'package:flutter3d_demo_strategy/src/level_document.dart';
import 'package:flutter3d_demo_strategy/src/looks.dart';
import 'package:flutter3d_demo_strategy/src/map_world.dart' show mapAWater;
import 'package:flutter3d_demo_strategy/src/options.dart';
import 'package:flutter3d_demo_strategy/src/staging.dart';
import 'package:flutter3d_game_strategy/flutter3d_game_strategy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' as vm;

Rgba8Image _solid(int side, int r, int g, int b) {
  final pixels = Uint8List(side * side * 4);
  for (var i = 0; i < pixels.length; i += 4) {
    pixels
      ..[i] = r
      ..[i + 1] = g
      ..[i + 2] = b
      ..[i + 3] = 255;
  }
  return Rgba8Image(width: side, height: side, pixels: pixels);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the splat map is the painting\'s weights: earth at a hall, rock on '
      'a cliff, and grass where neither is', () async {
    final StrategySimulation simulation = openMatch(
      await StrategyMap.load(),
    ).simulation;
    final Building hall = simulation.buildings.first;
    final Rgba8Image splat = await paintSplat(
      ground: simulation.ground,
      wear: <Wear>[
        (
          x: hall.center.x,
          z: hall.center.z,
          halfWidth: hall.width / 2.0,
          halfDepth: hall.depth / 2.0,
          spread: 7.0,
        ),
      ],
      waterLevel: pondLevel,
      size: 256,
    );
    expect(
      grassWeightAt(splat, simulation.ground, hall.center.x, hall.center.z),
      lessThan(0.05),
    );
    // The ridge's crown is gentle and dry, a long way from any hall.
    expect(
      grassWeightAt(splat, simulation.ground, theRidge.x, theRidge.z),
      greaterThan(0.9),
    );
    // Somewhere steep enough to be rock, found rather than named.
    var steepest = 0;
    for (var i = 1; i < splat.pixels.length; i += 4) {
      if (splat.pixels[i] > steepest) steepest = splat.pixels[i];
    }
    expect(steepest, greaterThan(200));
  });

  test('the atlas holds the four tiles in the corners the material reads', () {
    final Rgba8Image atlas = layerAtlas(
      grass: _solid(4, 10, 200, 10),
      earth: _solid(4, 120, 80, 40),
      rock: _solid(4, 128, 128, 128),
      sand: _solid(4, 230, 210, 150),
    );
    int red(int x, int y) => atlas.pixels[(y * atlas.width + x) * 4];
    expect(atlas.width, 8);
    expect(
      <int>[red(1, 1), red(6, 1), red(1, 6), red(6, 6)],
      <int>[10, 120, 128, 230],
    );
  });

  test('the mist lies along the river, low, in boxes the fog marches', () {
    final StrategySimulation simulation = openMatch(
      StrategyMap.parse(_mapText),
    ).simulation;
    final List<FogVolumeNode> mist = valleyMist(mapAWater, simulation.ground);
    expect(mist, hasLength(5));
    expect(mist.length, lessThanOrEqualTo(FogVolumeNode.maxDrawn));
    for (final FogVolumeNode volume in mist) {
      final vm.Vector3 at = volume.readPosition();
      expect(at.z, inInclusiveRange(55.0, 64.0));
      expect(
        at.y - simulation.ground.heightAt(at.x, at.z),
        lessThan(3.0),
        reason: 'mist lies on the valley floor, not over the hills',
      );
      expect(volume.density, greaterThan(0.0));
    }
  });

  test('a map staged with every look is laid in layers, and its match is '
      'the match staged with none', () async {
    final it = cpuTestDevice(width: 32, height: 24);
    final StrategyMap map = await StrategyMap.load();
    final Staged plain = await stage(device: it.device, map: map, workers: 4);
    final Staged dressed = await stage(
      device: it.device,
      map: map,
      workers: 4,
      looks: const StrategyLooks.all(),
    );
    expect(plain.splat, isNull);
    expect(dressed.splat, isNotNull);
    MeshNode ground(Staged staged) {
      final scene = Scene();
      staged.visuals.addTo(scene);
      return scene.meshes.firstWhere((MeshNode it) => it.name == 'ground');
    }

    // Mutation: the kit ignoring the looks leaves the painted ground.
    expect(ground(dressed).material.lighting, LightingModel.terrainLayers);
    expect(ground(plain).material.lighting, LightingModel.pbr);
    for (var i = 0; i < 30; i++) {
      plain.match.step(1.0 / 60.0);
      dressed.match.step(1.0 / 60.0);
    }
    expect(
      jsonEncode(dressed.match.save().toJson()),
      jsonEncode(plain.match.save().toJson()),
    );
  });

  test('the valley drawn with its mist is not the valley without it, and '
      'grass grows on the green', () async {
    const width = 48, height = 32;
    final it = cpuTestDevice(width: width, height: height);
    final renderer = Renderer.create(device: it.device);
    final StrategySimulation simulation = openMatch(
      StrategyMap.parse(_mapText),
    ).simulation;
    final scene = Scene(name: 'valley')
      ..add(
        LightNode(type: LightType.directional, name: 'sun')
          ..lookAt(vm.Vector3(0.35, -1.0, 0.5)),
      )
      ..add(
        MeshNode(
          DeviceMesh.upload(
            it.device,
            PlaneShape(width: 200, depth: 200).build(),
          ),
          RenderMaterial(lighting: LightingModel.pbr),
          name: 'floor',
        )..setPosition(80.0, simulation.ground.heightAt(80.0, 60.0), 60.0),
      );
    final camera = scene.add(CameraNode(name: 'camera'))
      ..setPosition(80.0, 30.0, 95.0)
      ..lookAt(vm.Vector3(80.0, 6.0, 60.0));

    Future<int> brightness() async {
      final result = renderer.render(
        width: width,
        height: height,
        scene: scene,
        views: <CameraView>[CameraView(camera: camera)],
        settings: const RenderSettings(volumetricFog: mistFog),
      );
      final Uint8List pixels = (await it.device.readback(
        result.frame,
      )).buffer.asUint8List();
      var sum = 0;
      for (var i = 0; i < pixels.length; i += 4) {
        sum += pixels[i] + pixels[i + 1] + pixels[i + 2];
      }
      return sum;
    }

    final int clear = await brightness();
    valleyMist(mapAWater, simulation.ground).forEach(scene.add);
    // Mutation: the volumes not added, or added with no density, and the
    // two frames are the same.
    expect(await brightness(), isNot(clear));

    final grass = grassOver(
      it.device,
      ground: simulation.ground,
      splat: _uniformGreen,
      waterLevel: pondLevel,
    )..update(vm.Vector3(theRidge.x, 30.0, theRidge.z));
    expect(grass.drawn, greaterThan(0));
    final none = grassOver(
      it.device,
      ground: simulation.ground,
      splat: _bare,
      waterLevel: pondLevel,
    )..update(vm.Vector3(theRidge.x, 30.0, theRidge.z));
    // Mutation: the splat map not asked, and grass grows on bare earth.
    expect(none.drawn, 0);
  });
}

final String _mapText = File('assets/levels/map_a.json').readAsStringSync();

/// A splat map that is grass everywhere, and one that is earth everywhere.
final Rgba8Image _uniformGreen = _solid(8, 0, 0, 0);
final Rgba8Image _bare = _solid(8, 255, 0, 0);
