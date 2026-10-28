/// `Environment3D`: the scene's environment as a widget, from a source,
/// turned and scaled by what the widget says.
///
///     flutter test test/environment3d_test.dart
///
/// The claims are about the scene underneath: which cube lights it, in
/// which format, turned how far, and what is left when the widget goes.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_core/formats.dart' show encodeCompressedPng;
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

Widget _scene(
  CpuDevice device,
  List<Widget> children, {
  void Function(Scene3DController)? onCreated,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: Center(
    child: SizedBox(
      width: _width.toDouble(),
      height: _height.toDouble(),
      child: Scene3D(
        device: DeviceSettings(device: device, presenter: _noPresenter),
        view: const ViewSettings(frames: FrameDemand.onRequest),
        onCreated: onCreated,
        children: children,
      ),
    ),
  ),
);

/// A small studio: a sky of a half and one bright column.
HdrImage _studio() {
  const w = 16;
  const h = 8;
  final rgb = Float32List(w * h * 3);
  for (var i = 0; i < w * h; i++) {
    final value = i % w == 8 ? 50.0 : 0.5;
    rgb
      ..[i * 3] = value
      ..[i * 3 + 1] = value
      ..[i * 3 + 2] = value;
  }
  return HdrImage(width: w, height: h, rgb: rgb);
}

/// A Radiance file of eight by four pixels, each 2.0 in every channel,
/// written flat (no run-length coding below eight pixels a row).
Uint8List _radianceFile() => Uint8List.fromList(<int>[
  ...ascii.encode('#?RADIANCE\nFORMAT=32-bit_rle_rgbe\n\n-Y 4 +X 8\n'),
  for (var i = 0; i < 32; i++) ...<int>[128, 128, 128, 130],
]);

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

  testWidgets('a Radiance image lights the scene in floats, turned and '
      'scaled as the widget says', (tester) async {
    final device = _device();
    Scene3DController? controller;
    EnvironmentCube? loaded;
    await tester.pumpWidget(
      _scene(device, <Widget>[
        Environment3D(
          source: EnvironmentSource.hdr(_studio()),
          rotation: math.pi / 2,
          intensity: 1.5,
          size: 16,
          levels: 3,
          onLoaded: (cube) => loaded = cube,
        ),
      ], onCreated: (c) => controller = c),
    );
    await tester.pump();
    await tester.pump();
    final scene = controller!.scene;
    expect(loaded, isNotNull);
    expect(scene.environment, same(loaded!.texture));
    expect(scene.environmentLevels, loaded!.levels);
    // In floats: the device's HDR format, not the eight-bit one.
    expect(scene.environment!.format, device.hdrColorFormat);
    expect(scene.environmentRotation, math.pi / 2);
    expect(scene.environmentIntensity, 1.5);
  });

  testWidgets('turning it builds nothing; another source builds another '
      'cube; removing it gives the flat ambient back', (tester) async {
    final device = _device();
    Scene3DController? controller;
    final image = _studio();
    final studio = EnvironmentSource.hdr(image);
    Widget at(double rotation, EnvironmentSource source) => _scene(
      device,
      <Widget>[
        Environment3D(source: source, rotation: rotation, size: 16, levels: 2),
      ],
      onCreated: (c) => controller = c,
    );

    await tester.pumpWidget(at(0.0, studio));
    await tester.pump();
    await tester.pump();
    final scene = controller!.scene;
    final first = scene.environment;
    expect(first, isNotNull);

    // Mutation: compare sources by identity in `didUpdateWidget`. An equal
    // source made again then rebuilds the cube on every turn.
    await tester.pumpWidget(at(1.0, EnvironmentSource.hdr(image)));
    await tester.pump();
    expect(scene.environment, same(first));
    expect(scene.environmentRotation, 1.0);

    await tester.pumpWidget(
      at(1.0, const EnvironmentSource.sky(SkySettings(enabled: true))),
    );
    await tester.pump();
    await tester.pump();
    expect(scene.environment, isNot(same(first)));
    expect(scene.environment, isNotNull);
    // The sky's own environment is eight bits.
    expect(scene.environment!.format, TextureFormat.r8g8b8a8UNormInt);

    await tester.pumpWidget(_scene(device, const <Widget>[]));
    await tester.pump();
    expect(scene.environment, isNull);
    expect(scene.environmentLevels, 0);
    expect(scene.environmentRotation, 0.0);
    expect(scene.environmentIntensity, 1.0);
  });

  testWidgets('a Radiance file\'s bytes are read as floats', (tester) async {
    final device = _device();
    Scene3DController? controller;
    EnvironmentCube? loaded;
    await tester.pumpWidget(
      _scene(device, <Widget>[
        Environment3D(
          source: EnvironmentSource.bytes(_radianceFile()),
          size: 8,
          levels: 2,
          onLoaded: (cube) => loaded = cube,
        ),
      ], onCreated: (c) => controller = c),
    );
    // The file is decoded off the calling isolate.
    for (var i = 0; i < 50 && loaded == null; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(loaded, isNotNull);
    expect(controller!.scene.environment!.format, device.hdrColorFormat);
  });

  testWidgets('bytes neither reader takes are told to onError, naming the '
      'source', (tester) async {
    // Mutation: hand onError the bare error, and an error panel for a model
    // and an environment needs two shapes and cannot say which source.
    Environment3DFailure? failure;
    final source = EnvironmentSource.bytes(Uint8List.fromList(<int>[1, 2, 3]));
    await tester.pumpWidget(
      _scene(_device(), <Widget>[
        Environment3D(
          source: source,
          onError: (Environment3DFailure f) => failure = f,
        ),
      ]),
    );
    for (var i = 0; i < 50 && failure == null; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(failure, isNotNull);
    expect(failure!.source, source);
    expect(failure!.error, isNotNull);
  });

  testWidgets('a shadow catcher is a blended floor that casts nothing, its '
      'strength following the widget', (tester) async {
    final device = _device();
    Scene3DController? controller;
    Widget at(double opacity) => _scene(device, <Widget>[
      ShadowCatcher3D(size: 3.0, opacity: opacity, name: 'catcher'),
    ], onCreated: (c) => controller = c);
    await tester.pumpWidget(at(0.8));
    await tester.pump();
    await tester.pump();
    final node = controller!.scene.meshes.singleWhere(
      (m) => m.name == 'catcher',
    );
    expect(node.material.lighting, LightingModel.shadowCatcher);
    expect(node.material.alphaMode, MaterialAlphaMode.blend);
    expect(node.material.baseColor.a, 0.8);
    expect(node.shadowCasting.casts, isFalse);
    final mesh = node.mesh;

    await tester.pumpWidget(at(0.4));
    await tester.pump();
    final again = controller!.scene.meshes.singleWhere(
      (m) => m.name == 'catcher',
    );
    expect(again.material.baseColor.a, 0.4);
    // Mutation: build a new `PlaneShape` on every build. The square is then
    // uploaded again for a change of strength.
    expect(again.mesh, same(mesh));
  });

  testWidgets('a model file\'s own light lights the scene, its turn and '
      'strength on top of the widget\'s', (tester) async {
    final device = _device();
    Scene3DController? controller;
    EnvironmentCube? loaded;
    Uint8List face(int side, int level) {
      final rgba = Uint8List(side * side * 4);
      for (var i = 0; i < side * side; i++) {
        rgba
          ..[i * 4] = 200 - level * 50
          ..[i * 4 + 3] = 255;
      }
      return encodeCompressedPng(side, side, rgba);
    }

    final half = math.sqrt(0.5);
    final document = _Lit(
      images: <EncodedImage>[
        for (var level = 0; level < 2; level++)
          for (var f = 0; f < 6; f++)
            EncodedImage(bytes: face(4 >> level, level)),
      ],
      light: ModelImageLight(
        specularImageSize: 4,
        specularImages: <List<int>>[
          <int>[0, 1, 2, 3, 4, 5],
          <int>[6, 7, 8, 9, 10, 11],
        ],
        rotation: Quaternion(0.0, half, 0.0, half),
        intensity: 2.0,
      ),
    );
    await tester.pumpWidget(
      _scene(device, <Widget>[
        Environment3D(
          source: EnvironmentSource.model(document),
          rotation: 0.5,
          intensity: 1.5,
          onLoaded: (cube) => loaded = cube,
        ),
      ], onCreated: (c) => controller = c),
    );
    // The faces are decoded by the engine's image decoder, off the frame.
    for (var i = 0; i < 100 && loaded == null; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(loaded, isNotNull);
    final scene = controller!.scene;
    expect(scene.environmentLevels, 1);
    expect(scene.environmentRotation, closeTo(0.5 + math.pi / 2, 1e-6));
    expect(scene.environmentIntensity, closeTo(3.0, 1e-9));
  });
}

/// A document holding [images] and one image-based light.
final class _Lit extends ModelDocument {
  _Lit({required this.images, required ModelImageLight light})
    : imageLights = <ModelImageLight>[light];

  @override
  final List<EncodedImage> images;

  @override
  final List<ModelImageLight> imageLights;

  @override
  List<ModelSurface> get surfaces => const <ModelSurface>[];

  @override
  List<SurfaceMaterial> get materials => const <SurfaceMaterial>[];

  @override
  List<String> get warnings => const <String>[];
}
