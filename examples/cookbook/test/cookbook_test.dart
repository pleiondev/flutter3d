/// Every recipe builds its scene and draws it on the software rasteriser,
/// which is what a test without Impeller opens; and every recipe stays a
/// recipe, forty lines of code or fewer.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide Matrix4;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cookbook/arrows_from_a_field.dart';
import 'package:flutter3d_cookbook/buy_button.dart';
import 'package:flutter3d_cookbook/campfire.dart';
import 'package:flutter3d_cookbook/clothing_on_a_body.dart';
import 'package:flutter3d_cookbook/colour_by_data.dart';
import 'package:flutter3d_cookbook/cut_out_still.dart';
import 'package:flutter3d_cookbook/day_and_night.dart';
import 'package:flutter3d_cookbook/decal_on_a_wall.dart';
import 'package:flutter3d_cookbook/falling_crates.dart';
import 'package:flutter3d_cookbook/follow_a_ball.dart';
import 'package:flutter3d_cookbook/instanced_particles.dart';
import 'package:flutter3d_cookbook/label_follows_a_part.dart';
import 'package:flutter3d_cookbook/level_from_a_file.dart';
import 'package:flutter3d_cookbook/light_up_on_hover.dart';
import 'package:flutter3d_cookbook/load_and_orbit.dart';
import 'package:flutter3d_cookbook/many_lamps.dart';
import 'package:flutter3d_cookbook/material_ladder.dart';
import 'package:flutter3d_cookbook/measure_between_taps.dart';
import 'package:flutter3d_cookbook/pendulum_slider.dart';
import 'package:flutter3d_cookbook/placeholder_while_loading.dart';
import 'package:flutter3d_cookbook/play_a_clip.dart';
import 'package:flutter3d_cookbook/read_a_probe.dart';
import 'package:flutter3d_cookbook/render_in_an_isolate.dart';
import 'package:flutter3d_cookbook/runner_at_60.dart';
import 'package:flutter3d_cookbook/scene_without_widgets.dart';
import 'package:flutter3d_cookbook/scenes_in_a_list.dart';
import 'package:flutter3d_cookbook/see_through_view.dart';
import 'package:flutter3d_cookbook/show_one_floor.dart' as floor;
import 'package:flutter3d_cookbook/skeleton_as_lines.dart';
import 'package:flutter3d_cookbook/sun_and_shadow.dart';
import 'package:flutter3d_cookbook/tap_a_bare_view.dart';
import 'package:flutter3d_cookbook/tap_to_pick.dart';
import 'package:flutter3d_cookbook/ten_times_faster.dart';
import 'package:flutter3d_cookbook/text_in_the_scene.dart';
import 'package:flutter3d_cookbook/twin_over_rest.dart';
import 'package:flutter3d_cookbook/video_on_a_screen.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_hub/flutter3d_hub.dart';
import 'package:flutter_test/flutter_test.dart';

/// Each recipe by its file's name, as the widget its `main` runs.
final Map<String, Widget Function()> recipes = <String, Widget Function()>{
  'arrows_from_a_field': ArrowsFromAField.new,
  'buy_button': BuyButton.new,
  'campfire': Campfire.new,
  'clothing_on_a_body': ClothingOnABody.new,
  'colour_by_data': ColourByData.new,
  'cut_out_still': CutOutStill.new,
  'day_and_night': DayAndNight.new,
  'decal_on_a_wall': DecalOnAWall.new,
  'falling_crates': FallingCrates.new,
  'follow_a_ball': FollowABall.new,
  'instanced_particles': InstancedParticles.new,
  'label_follows_a_part': LabelFollowsAPart.new,
  'level_from_a_file': LevelFromAFile.new,
  'light_up_on_hover': LightUpOnHover.new,
  'load_and_orbit': LoadAndOrbit.new,
  'many_lamps': ManyLamps.new,
  'material_ladder': MaterialLadder.new,
  'measure_between_taps': MeasureBetweenTaps.new,
  'pendulum_slider': PendulumSlider.new,
  'placeholder_while_loading': PlaceholderWhileLoading.new,
  'play_a_clip': PlayAClip.new,
  'read_a_probe': ReadAProbe.new,
  'render_in_an_isolate': RenderInAnIsolate.new,
  'runner_at_60': RunnerAt60.new,
  'scene_without_widgets': SceneWithoutWidgets.new,
  'scenes_in_a_list': ScenesInAList.new,
  'see_through_view': SeeThroughView.new,
  'show_one_floor': floor.ShowOneFloor.new,
  'skeleton_as_lines': SkeletonAsLines.new,
  'sun_and_shadow': SunAndShadow.new,
  'tap_a_bare_view': TapABareView.new,
  'tap_to_pick': TapToPick.new,
  'ten_times_faster': TenTimesFaster.new,
  'text_in_the_scene': TextInTheScene.new,
  'twin_over_rest': TwinOverRest.new,
  'video_on_a_screen': VideoOnAScreen.new,
};

/// The recipes that show a picture they made rather than a view: drawn in an
/// isolate, where no view reaches. Their own tests below check the picture.
const Set<String> withoutAView = <String>{'render_in_an_isolate'};

/// The lines of [source] that are code: not blank, not a comment.
int linesOfCode(String source) => source
    .split('\n')
    .where((line) => line.trim().isNotEmpty && !line.trim().startsWith('//'))
    .length;

/// Builds [recipe] in a small frame and lets it draw a few frames.
Future<void> show(WidgetTester tester, Widget recipe) async {
  // A small frame: the software rasteriser pays for every pixel.
  await tester.pumpWidget(
    MaterialApp(
      home: Center(child: SizedBox(width: 200, height: 120, child: recipe)),
    ),
  );
  await settle(tester);
}

/// Lets the view draw a few frames.
Future<void> settle(WidgetTester tester) async {
  // The device opens, the models decode on an isolate, and a frame's
  // pixels are turned into an image: each of them real time, not the
  // test's clock.
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// Takes the recipe away, and runs out every timer it started: a source
/// polled once a minute is asked one last time and stops.
Future<void> leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(minutes: 2));
}

/// The last frame on the screen, as straight RGBA bytes from the top left,
/// with its width.
Future<(ByteData, int)> lastFrame(WidgetTester tester) async {
  final image = tester
      .widgetList<RawImage>(find.byType(RawImage))
      .map((frame) => frame.image)
      .nonNulls
      .last;
  final bytes = await tester.runAsync(
    () => image.toByteData(format: ui.ImageByteFormat.rawStraightRgba),
  );
  return (bytes!, image.width);
}

/// The RGB of the pixel at ([x], [y]) of [frame].
List<int> rgbAt((ByteData, int) frame, int x, int y) {
  final (bytes, width) = frame;
  final at = (y * width + x) * 4;
  return <int>[for (var c = 0; c < 3; c++) bytes.getUint8(at + c)];
}

/// The robot on the hub: the reference the recipes load it by.
const String robotOnHub = 'hub:78dc9583-8811-4f31-b9de-33c49f928f92@1';

/// The SHA-256 of `assets_src/models/RobotExpressive.glb`, the file the hub
/// serves for [robotOnHub]. A client refuses the file if it is wrong.
const String robotHash =
    '047f5e5fb3bb6d378bd1df16ca6137f2a596c99b3a1b5690b4020c05aaf6f319';

/// The hub, as the client's HTTP layout puts it, serving the robot from
/// this checkout: what the recipes load from in a test.
MemoryHubTransport hubOnDisk() {
  final hub = Uri.parse('https://models.pleion.dev/');
  final reference = HubReference.parse(robotOnHub.substring('hub:'.length));
  final robot = File('assets_src/models/RobotExpressive.glb').readAsBytesSync();
  Uint8List json(Object value) =>
      Uint8List.fromList(utf8.encode(jsonEncode(value)));
  return MemoryHubTransport(
    files: <Uri, Uint8List>{
      hub.resolve('hello.json'): json(<String, Object?>{
        'protocol': '1.0',
        'server': 'models.pleion.dev',
      }),
      hub.resolve('models/${reference.uuid}/${reference.version}.json'): json(
        <String, Object?>{
          'protocol': '1.0',
          'uuid': reference.uuid,
          'version': reference.version,
          'sha256': robotHash,
          'bytes': robot.length,
          'format': 'glb',
          'url': '../../files/$robotHash.glb',
          'license': 'CC0-1.0',
          'author': 'Tomás Laulhé, morph targets by Don McCurdy',
          'name': 'RobotExpressive',
        },
      ),
      hub.resolve('files/$robotHash.glb'): robot,
    },
  );
}

/// A client of [transport]'s hub, with no mirror, keeping files in [cache].
HubClient hubClient(MemoryHubTransport transport, HubCache cache) => HubClient(
  server: HttpHubServer(HubClient.defaultServer, transport: transport),
  mirrors: const <HubServer>[],
  transport: transport,
  cache: cache,
);

void main() {
  // Every recipe that loads the robot loads it from the hub; here the hub is
  // this checkout's copy, through the same client and the same checks.
  final hub = hubOnDisk();
  final cache = MemoryHubCache();
  setUpAll(() => HubClient.shared = hubClient(hub, cache));

  test('every recipe that loads a model names it on the hub', () {
    // Mutation: put a recipe back on `assets_src/models/…`.
    for (final file in Directory('lib').listSync().whereType<File>()) {
      final source = file.readAsStringSync();
      if (file.path.endsWith('render_in_an_isolate.dart')) continue;
      expect(
        source,
        isNot(contains('assets_src/models/')),
        reason: '${file.path} loads a model from the checkout',
      );
      for (final match in RegExp(r"'hub:[^']*'").allMatches(source)) {
        expect(match[0], "'$robotOnHub'", reason: file.path);
      }
    }
  });

  testWidgets('load_and_orbit draws the robot from the hub, and again from '
      'a warm cache with the network off', (tester) async {
    await show(tester, const LoadAndOrbit());
    expect(tester.takeException(), isNull);
    expect(
      hub.requests.map((uri) => uri.path),
      contains('/files/$robotHash.glb'),
    );
    expect(cache.files, contains(robotHash));
    await leave(tester);

    // A program started again with the network off: a new client, the
    // same cache.
    final offline = hubOnDisk()..offline = true;
    HubClient.shared = hubClient(offline, cache);
    addTearDown(() => HubClient.shared = hubClient(hub, cache));
    await show(tester, const LoadAndOrbit());
    expect(tester.takeException(), isNull);
    expect(find.byType(Flutter3dView), findsWidgets);
    expect(offline.requests, isEmpty);
    await leave(tester);
  });

  test('the cookbook is thirty-six recipes, each one listed here', () {
    final files = Directory('lib')
        .listSync()
        .whereType<File>()
        .map((file) => file.uri.pathSegments.last.replaceAll('.dart', ''))
        .toSet();
    expect(files, recipes.keys.toSet());
    expect(files, hasLength(36));
  });

  test('the README lists every recipe and no other', () {
    final listed = RegExp(r'\(lib/(\w+)\.dart\)')
        .allMatches(File('README.md').readAsStringSync())
        .map((match) => match[1])
        .toSet();
    expect(listed, recipes.keys.toSet());
  });

  for (final MapEntry(key: name, value: recipe) in recipes.entries) {
    test('$name opens with the paragraph that says what it does', () {
      expect(
        File('lib/$name.dart').readAsLinesSync().first,
        startsWith('/// '),
      );
    });

    test('$name is forty lines of code or fewer', () {
      expect(
        linesOfCode(File('lib/$name.dart').readAsStringSync()),
        lessThanOrEqualTo(40),
      );
    });

    testWidgets('$name builds its scene and draws it', (tester) async {
      await show(tester, recipe());
      expect(tester.takeException(), isNull);
      if (!withoutAView.contains(name)) {
        expect(find.byType(Flutter3dView), findsWidgets);
        final frames = tester.widgetList<RawImage>(find.byType(RawImage));
        expect(
          frames.where((frame) => frame.image != null),
          isNotEmpty,
          reason: 'no frame reached the screen',
        );
      }
      await leave(tester);
    });
  }

  testWidgets('buy_button shows the robot in a viewer and pins its label to '
      'the head', (tester) async {
    // Mutation: put the page back on a bare Scene3D, or drop the hotspot.
    await show(tester, const BuyButton());
    final viewer = find.byType(ModelViewer3D);
    for (
      var i = 0;
      i < 20 && find.text('Waves hello').evaluate().isEmpty;
      i++
    ) {
      await settle(tester);
    }
    expect(viewer, findsOneWidget);
    // A hotspot shows only once the model is in the scene.
    expect(find.text('Waves hello'), findsOneWidget);
    // The label stands inside the robot's bounds, in their top tenth: on
    // its head, in the model's own space.
    final spot = tester.widget<ModelViewer3D>(viewer).hotspots.single.point;
    final bounds = (await tester.runAsync(() async {
      final device = CpuDevice(
        width: 1,
        height: 1,
        shaders: CpuShaderLibrary(builtinCpuShaders()),
      );
      final asset = await ModelAsset.fromDocument(
        await decodeModel(
          ModelLoadRequest(
            source: FileAssetSource('assets_src/models/RobotExpressive.glb'),
          ),
        ),
        device: device,
      );
      return asset.instantiate(Scene()).root.subtreeBounds;
    }))!;
    final height = bounds.max.y - bounds.min.y;
    expect(spot.y, inInclusiveRange(bounds.max.y - height * 0.1, bounds.max.y));
    expect(spot.x, inInclusiveRange(bounds.min.x, bounds.max.x));
    expect(spot.z, inInclusiveRange(bounds.min.z, bounds.max.z));
    await leave(tester);
  });

  testWidgets('colour_by_data draws the ends of its table', (tester) async {
    await show(tester, const ColourByData());
    final frame = await lastFrame(tester);
    final (_, width) = frame;
    // The plate is colder than lo at the left edge and warmer than hi at
    // the right; the frame's middle row crosses it.
    final middle = frame.$1.lengthInBytes ~/ 4 ~/ width ~/ 2;
    expect(rgbAt(frame, 2, middle), _near(blue.take(3)));
    expect(rgbAt(frame, width - 3, middle), _near(red.take(3)));
    await leave(tester);
  });

  test('many_lamps never has a light past the budget', () {
    final scene = Scene();
    for (var i = 0; i < LightNode.maxLights; i++) {
      scene.add(LightNode(type: LightType.point));
    }
    final camera = CameraNode();
    // A step at a time for once round the circle and a little more.
    for (var turn = 0.0; turn < 7.0; turn += 0.05) {
      follow(scene, camera, turn);
      expect(scene.overflowingLights, 0);
      // And every light sits on a lamp, one of the eight nearest the camera.
      final eye = camera.sceneMatrix.getTranslation();
      final nearest = <Vector3>[...lamps]
        ..sort((a, b) => a.distanceTo(eye).compareTo(b.distanceTo(eye)));
      for (final light in scene.lights) {
        final at = light.sceneMatrix.getTranslation();
        expect(
          nearest.take(LightNode.maxLights).any((l) => l.distanceTo(at) < 1e-6),
          isTrue,
        );
      }
    }
  });

  testWidgets('render_in_an_isolate makes a PNG of the model', (tester) async {
    final png = (await tester.runAsync(
      () => renderPng('assets_src/models/RobotExpressive.glb'),
    ))!;
    // The PNG signature, and an image of the size asked for.
    expect(png.take(4), <int>[0x89, 0x50, 0x4e, 0x47]);
    final image = (await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(png);
      return (await codec.getNextFrame()).image;
    }))!;
    expect((image.width, image.height), (96, 96));
    // Something was drawn: the frame is not one colour from corner to centre.
    final rgba = (await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawStraightRgba),
    ))!;
    final frame = (rgba, image.width);
    expect(rgbAt(frame, 48, 48), isNot(rgbAt(frame, 1, 1)));
  });

  test('instanced_particles puts each spark where it is at that time', () {
    final device = CpuDevice(
      width: 1,
      height: 1,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    final batch = InstancedMeshNode(
      DeviceMesh.upload(device, CuboidShape().build()),
      RenderMaterial(),
      capacity: sparks,
    )..count = sparks;
    fly(batch, 1.0);
    final placed = Matrix4.zero();
    for (final i in <int>[0, 7, sparks - 1]) {
      batch.readTransform(i, placed);
      expect(
        placed.getTranslation().distanceTo(sparkAt(i, 1.0)),
        lessThan(1e-5),
      );
    }
    // A thrown spark comes back: the same place one life later.
    expect(sparkAt(7, 1.0).distanceTo(sparkAt(7, 1.0 + life)), lessThan(1e-9));
  });

  testWidgets('clothing_on_a_body wears the gloves on the body\'s joints', (
    tester,
  ) async {
    await show(tester, const ClothingOnABody());
    // Two copies of the robot decode; give them the time they take.
    for (var i = 0; i < 20 && (body == null || garment == null); i++) {
      await settle(tester);
    }
    final (wearer, clothes) = (body!, garment!);
    final skins = wearer.skeletons.map((skin) => skin.joints).toList();
    final gloves = clothes.meshes.where((mesh) => mesh.isVisible).toList();
    expect(gloves, isNotEmpty);
    for (final glove in gloves) {
      expect(glove.isVisibleInHierarchy, isTrue);
      expect(glove.material, same(cloth));
      // The glove's joints are one of the body's skins, node for node: the
      // nodes the walk moves, not the garment's copy, which stands at rest.
      expect(
        skins,
        contains(
          pairwiseCompare(glove.skeleton!.joints, identical, 'the same node'),
        ),
      );
    }
    // And the body's own hands, which the gloves cover, are not drawn.
    for (final mesh in wearer.meshes) {
      expect(mesh.isVisible, mesh.skeleton == null);
    }
    await leave(tester);
  });

  test('arrows_from_a_field points each arrow along its field', () {
    final device = CpuDevice(
      width: 1,
      height: 1,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    final arrows = InstancedMeshNode(
      DeviceMesh.upload(device, const ConeShape().build()),
      RenderMaterial(),
      capacity: side * side,
    )..count = side * side;
    aim(arrows);
    final placed = Matrix4.zero();
    for (final i in <int>[0, 37, side * side - 1]) {
      arrows.readTransform(i, placed);
      final at = gridPoint(i);
      expect(placed.getTranslation().distanceTo(at), lessThan(1e-5));
      // The cone's tip, its +Y, turned onto the field's direction there.
      final tip = placed.getRotation().transformed(Vector3(0, 1, 0));
      final want = flow(at.x, at.z).normalized();
      expect(tip.normalized().distanceTo(want), lessThan(1e-4));
    }
  });

  testWidgets('skeleton_as_lines draws a line from each joint to its parent', (
    tester,
  ) async {
    await show(tester, const SkeletonAsLines());
    for (var i = 0; i < 20 && bones.isEmpty; i++) {
      await settle(tester);
    }
    expect(bones, isNotEmpty);
    await settle(tester);
    for (final (joint, line) in bones) {
      final ends = line.points;
      expect(ends, hasLength(2));
      final parent = joint.parent!.sceneMatrix.getTranslation();
      expect(ends.first.distanceTo(parent), lessThan(1e-4));
      expect(
        ends.last.distanceTo(joint.sceneMatrix.getTranslation()),
        lessThan(1e-4),
      );
    }
    await leave(tester);
  });

  testWidgets('show_one_floor shows one storey alone, then all of them', (
    tester,
  ) async {
    floor.robot = null;
    await show(tester, const floor.ShowOneFloor());
    for (var i = 0; i < 20 && floor.robot == null; i++) {
      await settle(tester);
    }
    final meshes = floor.robot!.meshes;
    floor.show('Head');
    final shown = meshes.where((mesh) => mesh.isVisible).toList();
    expect(shown, isNotEmpty);
    expect(shown.length, lessThan(meshes.length));
    for (final mesh in shown) {
      expect(mesh.name, startsWith('Head'));
    }
    floor.show('All');
    expect(meshes.every((mesh) => mesh.isVisible), isTrue);
    await leave(tester);
  });

  testWidgets('see_through_view shows what is behind where nothing is drawn', (
    tester,
  ) async {
    final boundary = GlobalKey();
    await show(
      tester,
      RepaintBoundary(key: boundary, child: const SeeThroughView()),
    );
    // The software rasteriser says so in a banner over the view, wrapped
    // taller than this small frame and its cross below the edge, so the
    // cross is pressed by its handler; closed, the composite is the view's
    // and what stands behind it.
    tester
        .widget<GestureDetector>(
          find
              .ancestor(
                of: find.text('✕'),
                matching: find.byType(GestureDetector),
              )
              .first,
        )
        .onTap!();
    await settle(tester);
    final render =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final picture = (await tester.runAsync(() async {
      final image = await render.toImage();
      return (
        (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!,
        image.width,
      );
    }))!;
    final behindRgb = <int>[
      for (final c in <double>[behind.r, behind.g, behind.b]) (c * 255).round(),
    ];
    // A corner, where the box is not: what stands behind the view, exactly.
    expect(rgbAt(picture, 1, 1), behindRgb);
    // The middle, where the box is: the scene, drawn over it.
    expect(rgbAt(picture, 100, 60), isNot(_near(behindRgb)));
    await leave(tester);
  });
}

/// Within two levels of [rgb] in every channel: an eight-bit round trip.
Matcher _near(Iterable<int> rgb) => pairwiseCompare(
  rgb,
  (int want, int got) => (want - got).abs() <= 2,
  'within two levels of',
);
