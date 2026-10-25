/// A `Model3D` animated below the game layer: markers heard, a walk that
/// moves the model by its root, the file's own graph steered through a
/// controller, and a playhead set by rebuilding.
///
///     flutter test test/model3d_animation_test.dart
///
/// The model is one joint, `hips`, walking two metres along +z a second with
/// a footstep at the half — enough to tell a stride from a slide and a
/// marker heard from one missed, with no `flutter3d_game` import anywhere.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter_test/flutter_test.dart';

const int _width = 32;
const int _height = 24;

CpuDevice _device() => CpuDevice(
  width: _width,
  height: _height,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

Widget _noPresenter(
  GraphicsDevice device,
  TextureHandle frame, {
  BoxFit fit = BoxFit.contain,
  FilterQuality quality = FilterQuality.low,
}) => const SizedBox.expand();

Widget _scene(CpuDevice device, List<Widget> children) => Directionality(
  textDirection: TextDirection.ltr,
  child: Center(
    child: SizedBox(
      width: _width.toDouble(),
      height: _height.toDouble(),
      child: Scene3D(
        device: DeviceSettings(device: device, presenter: _noPresenter),
        view: const ViewSettings(frames: FrameDemand.continuous),
        children: children,
      ),
    ),
  ),
);

/// Two metres along +z over a second: the root's real travel.
final List<List<double>> _stride = <List<double>>[
  <double>[0, 0, 0],
  <double>[0, 0, 2],
];

/// The walk, its root either travelling in the clip or — [extracted] — held
/// at its first key with the travel saved where `ExtractRootMotion` saves
/// it.
AnimationClip _walk({bool extracted = false}) => AnimationClip(
  name: 'walk',
  extras: <String, Object?>{
    'markers': <Object?>[
      <String, Object?>{'time': 0.5, 'name': 'step'},
    ],
    if (extracted) rootMotionExtra: _stride,
  },
  tracks: <AnimationTrack>[
    AnimationTrack(
      nodeIndex: 0,
      path: AnimationPath.translation,
      interpolation: AnimationInterpolation.linear,
      times: Float32List.fromList(<double>[0.0, 1.0]),
      values: Float32List.fromList(
        extracted ? <double>[0, 0, 0, 0, 0, 0] : <double>[0, 0, 0, 0, 0, 2],
      ),
      componentCount: 3,
    ),
  ],
);

final class _Walker extends ModelDocument {
  const _Walker(this.clip);

  final AnimationClip clip;

  @override
  List<ModelSurface> get surfaces => const <ModelSurface>[];

  @override
  List<SurfaceMaterial> get materials => const <SurfaceMaterial>[];

  @override
  List<EncodedImage> get images => const <EncodedImage>[];

  @override
  List<ModelNode> get nodes => <ModelNode>[ModelNode(name: 'hips')];

  @override
  List<AnimationClip> get animations => <AnimationClip>[clip];

  @override
  List<String> get warnings => const <String>[];
}

/// A machine that walks, with a state marker of its own at the cycle's
/// start and a `speed` the application writes.
AnimationStateMachine _locomotion() => AnimationStateMachine(
  parameters: AnimationParameterSchema(const <AnimationParameter>[
    AnimationParameter.float('speed'),
  ]),
  entry: 'walk',
  states: const <AnimationState>[
    AnimationState(
      name: 'walk',
      clip: 'walk',
      markers: <AnimationMarker>[AnimationMarker(0.0, 'left')],
    ),
  ],
  transitions: const <AnimationTransition>[],
);

Future<ModelAsset> _asset(
  WidgetTester tester,
  CpuDevice device,
  AnimationClip clip,
) async => (await tester.runAsync(
  () => ModelAsset.fromDocument(_Walker(clip), device: device),
))!;

/// [frames] frames of a tenth of a second each.
Future<void> _play(WidgetTester tester, int frames) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Vector3 _at(SceneNode node) => node.localMatrix.getTranslation();

void main() {
  setUp(() {
    TestWidgetsFlutterBinding
            .instance
            .platformDispatcher
            .views
            .first
            .devicePixelRatio =
        1.0;
  });

  testWidgets('a footstep in the clip is heard by the app', (tester) async {
    // Mutation: leave `onMarker` off the animator, and the clip plays with
    // nobody told of its step.
    final device = _device();
    final asset = await _asset(tester, device, _walk());
    final heard = <PassedMarker>[];
    await tester.pumpWidget(
      _scene(device, <Widget>[
        Model3D(
          load: (GraphicsDevice _) async => asset,
          animation: 'walk',
          onMarker: heard.add,
        ),
      ]),
    );
    await _play(tester, 25);
    expect(heard, isNotEmpty);
    expect(
      heard.first,
      const PassedMarker(state: 'walk', name: 'step', clip: 0),
    );
    // Two and a half seconds of a one-second loop: two steps, not more.
    expect(heard.length, inInclusiveRange(2, 3));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an extracted walk moves the model by its root, and hands the '
      'same travel to a callback', (tester) async {
    // Mutation: drop `root.translate` from `ModelAnimator._travel`, and the
    // walk marks time where the widget put it.
    final device = _device();
    final asset = await _asset(tester, device, _walk(extracted: true));
    ModelInstance? walked;
    final handed = Vector3.zero();
    var handedSeconds = 0.0;
    await tester.pumpWidget(
      _scene(device, <Widget>[
        Model3D(
          load: (GraphicsDevice _) async => asset,
          animation: 'walk',
          rootMotion: const RootMotion.moveNode(),
          onLoaded: (ModelInstance i) => walked = i,
        ),
      ]),
    );
    await _play(tester, 10);
    expect(walked, isNotNull);
    final moved = _at(walked!.root);
    expect(moved.z, greaterThan(1.0), reason: 'about a second of a 2 m/s walk');
    expect(moved.x, closeTo(0.0, 1e-6));
    expect(
      _at(walked!.nodes.first).z,
      0.0,
      reason: 'the joint stays over the model',
    );
    await tester.pumpWidget(const SizedBox());

    ModelInstance? standing;
    final asset2 = await _asset(tester, device, _walk(extracted: true));
    await tester.pumpWidget(
      _scene(device, <Widget>[
        Model3D(
          load: (GraphicsDevice _) async => asset2,
          animation: 'walk',
          rootMotion: RootMotion.callback((RootMotionDelta delta) {
            handed.add(delta.translation);
            handedSeconds += delta.seconds;
            // Travel alone is taken; the turn stays the identity.
            expect(delta.rotation.w, 1.0);
          }),
          onLoaded: (ModelInstance i) => standing = i,
        ),
      ]),
    );
    await _play(tester, 10);
    expect(handed.z, greaterThan(1.0));
    // The delta says how long it took: the travel over its seconds is the
    // 2 m/s walk.
    expect(handedSeconds, greaterThan(0.5));
    expect(handed.z / handedSeconds, closeTo(2.0, 0.25));
    expect(_at(standing!.root).z, 0.0, reason: 'a callback leaves it put');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a graph plays over the clips, its parameters reached through '
      'the controller, its markers heard and its root walking the model', (
    tester,
  ) async {
    // Mutation: build no graph for `animationMachine`, and the controller
    // has no parameters and the model never walks.
    final device = _device();
    final asset = await _asset(tester, device, _walk());
    final controller = Model3DController();
    addTearDown(controller.dispose);
    var notified = 0;
    controller.addListener(() => notified++);
    final heard = <String>[];
    await tester.pumpWidget(
      _scene(device, <Widget>[
        Model3D(
          load: (GraphicsDevice _) async => asset,
          animationMachine: _locomotion(),
          controller: controller,
          onMarker: (PassedMarker m) => heard.add('${m.name} in ${m.state}'),
          rootMotion: const RootMotion.moveNode(joint: 'hips'),
        ),
      ]),
    );
    await _play(tester, 12);
    expect(notified, 1);
    expect(controller.graph?.state, 'walk');
    expect(controller.parameters?.setFloat('speed', 0.5), ParameterWrite.done);
    expect(heard, containsAll(<String>['left in walk', 'step in walk']));
    final instance = controller.instance!;
    expect(_at(instance.root).z, greaterThan(1.0));
    expect(
      _at(instance.nodes.first).z,
      closeTo(0.0, 1e-6),
      reason: 'the graph holds the root over the model as it walks',
    );

    await tester.pumpWidget(const SizedBox());
    expect(controller.instance, isNull, reason: 'the model went');
  });

  testWidgets('the playhead is a parameter: a rebuild seeks, frames do not '
      'move it, and seeking passes no marker', (tester) async {
    // Mutation: skip the seek in `_applyAnimation`, and the slider moves
    // nothing.
    final device = _device();
    final asset = await _asset(tester, device, _walk());
    ModelInstance? loaded;
    final heard = <PassedMarker>[];
    Widget at(Duration time) => _scene(device, <Widget>[
      Model3D(
        key: const ValueKey<String>('walker'),
        load: (GraphicsDevice _) async => asset,
        animation: 'walk',
        time: time,
        onMarker: heard.add,
        onLoaded: (ModelInstance i) => loaded = i,
      ),
    ]);
    await tester.pumpWidget(at(const Duration(milliseconds: 250)));
    await _play(tester, 3);
    expect(_at(loaded!.nodes.first).z, closeTo(0.5, 1e-5));
    await _play(tester, 5);
    expect(_at(loaded!.nodes.first).z, closeTo(0.5, 1e-5), reason: 'held');

    await tester.pumpWidget(at(const Duration(milliseconds: 750)));
    expect(_at(loaded!.nodes.first).z, closeTo(1.5, 1e-5));
    expect(heard, isEmpty, reason: 'scrubbing past the step is not a step');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the graph a glTF keeps in its extras plays by its name', (
    tester,
  ) async {
    // Mutation: read `animationGraph` from nowhere, and a model whose file
    // keeps its locomotion fails to load.
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('model3d_graph'),
    ))!;
    addTearDown(() => tester.runAsync(() => directory.delete(recursive: true)));
    final file = File('${directory.path}/walker.gltf');
    await tester.runAsync(() => file.writeAsString(_walkerGltf()));

    final controller = Model3DController();
    addTearDown(controller.dispose);
    Model3DFailure? failed;
    await tester.pumpWidget(
      _scene(_device(), <Widget>[
        Model3D(
          source: file.path,
          animationGraph: 'locomotion',
          controller: controller,
          onError: (Model3DFailure f) => failed = f,
        ),
      ]),
    );
    for (var i = 0; i < 40 && controller.graph == null && failed == null; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(failed, isNull, reason: '$failed');
    expect(controller.graph?.state, 'walk');
    expect(controller.parameters?.schema.indexOf('speed'), 0);
    await tester.pumpWidget(const SizedBox());
  });
}

/// The walk as a glTF, its locomotion kept in the root `extras` where
/// `AnimationGraphJson.keep` puts it.
String _walkerGltf() {
  final bytes = Float32List.fromList(<double>[0, 1, 0, 0, 0, 0, 0, 2]);
  final data = base64Encode(bytes.buffer.asUint8List());
  return jsonEncode(<String, Object?>{
    'asset': <String, Object?>{'version': '2.0'},
    'extras': AnimationGraphJson.keep(null, <String, AnimationStateMachine>{
      'locomotion': _locomotion(),
    }),
    'scene': 0,
    'scenes': <Object?>[
      <String, Object?>{
        'nodes': <int>[0],
      },
    ],
    'nodes': <Object?>[
      <String, Object?>{'name': 'hips'},
    ],
    'buffers': <Object?>[
      <String, Object?>{
        'byteLength': 32,
        'uri': 'data:application/octet-stream;base64,$data',
      },
    ],
    'bufferViews': <Object?>[
      <String, Object?>{'buffer': 0, 'byteOffset': 0, 'byteLength': 8},
      <String, Object?>{'buffer': 0, 'byteOffset': 8, 'byteLength': 24},
    ],
    'accessors': <Object?>[
      <String, Object?>{
        'bufferView': 0,
        'componentType': 5126,
        'count': 2,
        'type': 'SCALAR',
        'min': <double>[0],
        'max': <double>[1],
      },
      <String, Object?>{
        'bufferView': 1,
        'componentType': 5126,
        'count': 2,
        'type': 'VEC3',
      },
    ],
    'animations': <Object?>[
      <String, Object?>{
        'name': 'walk',
        'channels': <Object?>[
          <String, Object?>{
            'sampler': 0,
            'target': <String, Object?>{'node': 0, 'path': 'translation'},
          },
        ],
        'samplers': <Object?>[
          <String, Object?>{'input': 0, 'output': 1, 'interpolation': 'LINEAR'},
        ],
      },
    ],
  });
}
