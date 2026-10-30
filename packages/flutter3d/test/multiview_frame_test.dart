/// A stereo pair drawn in one scene pass, against the same pair drawn a
/// viewport at a time.
///
///     flutter test test/multiview_frame_test.dart
///
/// **The claim is `stereo_test.dart`'s, made of the other path**: a view
/// drawn beside another is the picture that view drawn alone, and drawing
/// both in the layers of one multiview pass must not change either eye.
/// The second eye is reached through a transform of the first eye's clip
/// space rather than through its own matrix, and on this scene the two
/// paths still agree byte for byte; the eyes are held to each other by
/// being different at all.
///
/// The software rasteriser with multiview switched on, which draws each
/// recorded draw once per view into its own layer: the backend that shares
/// nothing with a GPU is the one that cannot make the paths agree by
/// accident.
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_hardware/testing.dart' show FakeBackend, FakePass;
import 'package:flutter_test/flutter_test.dart';

const int _eyeWidth = 48;
const int _eyeHeight = 48;
const double _halfIpd = 0.032;

Projection _eye({required bool left}) => OffAxisProjection(
  tanLeft: left ? -1.19 : -1.0,
  tanRight: left ? 1.0 : 1.19,
  tanDown: -1.19,
  tanUp: 1.19,
  near: 0.1,
  far: 100.0,
);

/// Boxes near, middle and far, off to the sides, and a floor: the two eyes
/// see different pictures.
({Scene scene, CameraNode left, CameraNode right}) _world() {
  final uploads = CpuDevice(
    width: 4,
    height: 4,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final scene = Scene();
  void box(Vector3 at, Vector3 size, LinearColor color) => scene.add(
    MeshNode(
      DeviceMesh.upload(uploads, CuboidShape(size: size).build()),
      RenderMaterial(baseColor: color, lighting: LightingModel.unlit),
    )..setPosition(at.x, at.y, at.z),
  );
  box(
    Vector3(-0.25, 0.0, -0.9),
    Vector3.all(0.3),
    LinearColor.fromSrgb(1.0, 0.2, 0.2),
  );
  box(
    Vector3(0.4, -0.1, -2.2),
    Vector3.all(0.6),
    LinearColor.fromSrgb(0.2, 1.0, 0.3),
  );
  box(
    Vector3(-1.6, 0.3, -5.0),
    Vector3(1.4, 1.4, 0.4),
    LinearColor.fromSrgb(0.3, 0.4, 1.0),
  );
  box(
    Vector3(0.0, -1.2, -3.0),
    Vector3(8.0, 0.2, 8.0),
    LinearColor.fromSrgb(0.7, 0.7, 0.7),
  );
  final left = scene.add(CameraNode(projection: _eye(left: true)))
    ..setPosition(-_halfIpd, 0.0, 0.0);
  final right = scene.add(CameraNode(projection: _eye(left: false)))
    ..setPosition(_halfIpd, 0.0, 0.0);
  return (scene: scene, left: left, right: right);
}

List<CameraView> _pair(CameraNode left, CameraNode right) => <CameraView>[
  CameraView(
    camera: left,
    viewportFraction: const ViewportRect(0.0, 0.0, 0.5, 1.0),
    clearColor: LinearColor.fromSrgb(0.0, 0.0, 0.0, 1.0),
  ),
  CameraView(
    camera: right,
    viewportFraction: const ViewportRect(0.5, 0.0, 0.5, 1.0),
    clearColor: LinearColor.fromSrgb(0.0, 0.0, 0.0, 1.0),
  ),
];

/// The pair drawn on a device with multiview or without, with
/// `RenderSettings.multiview` on or off, and what the frame said.
Future<({Uint8List pixels, FrameResult result})> _draw({
  required bool deviceMultiview,
  required bool asked,
  void Function(Scene scene)? arrange,
}) async {
  final world = _world();
  arrange?.call(world.scene);
  final device = CpuDevice(
    width: _eyeWidth * 2,
    height: _eyeHeight,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
    multiview: deviceMultiview,
  );
  final renderer = Renderer.create(device: device);
  final result = renderer.render(
    width: _eyeWidth * 2,
    height: _eyeHeight,
    scene: world.scene,
    views: _pair(world.left, world.right),
    settings: RenderSettings(tonemap: false, multiview: asked).forStereo(),
  );
  final bytes = await device.readback(result.frame);
  return (pixels: bytes.buffer.asUint8List(), result: result);
}

/// One half of a pair, as a frame of its own.
Uint8List _half(Uint8List pair, {required bool left}) {
  final out = Uint8List(_eyeWidth * _eyeHeight * 4);
  final row = _eyeWidth * 4;
  for (var y = 0; y < _eyeHeight; y++) {
    out.setRange(y * row, (y + 1) * row, pair, y * row * 2 + (left ? 0 : row));
  }
  return out;
}

int _drawn(Uint8List rgba) {
  var count = 0;
  for (var i = 0; i < rgba.length; i += 4) {
    if (rgba[i] > 8 || rgba[i + 1] > 8 || rgba[i + 2] > 8) count++;
  }
  return count;
}

void main() {
  test('a pair in one pass is the pair drawn a viewport at a time', () async {
    final one = await _draw(deviceMultiview: true, asked: true);
    final apart = await _draw(deviceMultiview: true, asked: false);
    // Mutation: draw the views without their transforms, and the right eye
    // is the left eye's picture.
    expect(one.result.multiviewViews, 2);
    expect(one.result.multiviewDeclined, isNull);
    expect(apart.result.multiviewViews, 0);
    expect(apart.result.multiviewDeclined, isNull, reason: 'not asked');
    final quarter = _eyeWidth * _eyeHeight ~/ 4;
    for (final left in <bool>[true, false]) {
      final mine = _half(one.pixels, left: left);
      expect(_drawn(mine), greaterThan(quarter), reason: 'left: $left');
      final difference = compareFrames(mine, _half(apart.pixels, left: left));
      expect(difference.differing, 0, reason: 'left: $left, $difference');
    }
    final eyes = compareFrames(
      _half(one.pixels, left: true),
      _half(one.pixels, left: false),
    );
    expect(eyes.percent, greaterThan(2.0), reason: 'two eyes, one picture');
    // Each of the four boxes recorded once for both eyes, where apart it is
    // recorded once an eye; the frame's other draws are the same either
    // way. Mutation: walk every view in the multiview pass, and the counts
    // agree.
    expect(apart.result.drawCalls - one.result.drawCalls, 4);
  });

  test(
    'what cannot be drawn in one pass is drawn apart, and says why',
    () async {
      // Mutation: ignore the device's answer, and the pass is refused with
      // `multiview` named.
      final plain = await _draw(deviceMultiview: false, asked: true);
      expect(plain.result.multiviewViews, 0);
      expect(plain.result.multiviewDeclined, contains('no multiview'));

      final cards = await _draw(
        deviceMultiview: true,
        asked: true,
        arrange: (Scene scene) => scene.add(
          BillboardNode(
            DeviceMesh.upload(
              CpuDevice(
                width: 4,
                height: 4,
                shaders: CpuShaderLibrary(builtinCpuShaders()),
              ),
              const PlaneShape().build(),
            ),
            RenderMaterial(lighting: LightingModel.unlit),
          )..setPosition(0.0, 0.0, -3.0),
        ),
      );
      expect(cards.result.multiviewViews, 0);
      expect(cards.result.multiviewDeclined, contains('billboards'));
    },
  );

  test('a device that multisamples a multiview pass keeps the edges', () {
    /// The scene pass a recording device opened for the pair, and what the
    /// frame said, with `multiviewMultisample` or without it.
    ({RenderPassDescriptor pass, FrameResult result}) scene({
      required bool multisamples,
    }) {
      final world = _world();
      final device = FakeBackend(
        maxMultiviewViews: 2,
        extraFeatures: <DeviceFeature>[
          DeviceFeature.multiview,
          DeviceFeature.textureArrays,
          DeviceFeature.textureCopy,
          DeviceFeature.renderToArrayLayer,
          DeviceFeature.textureWrites,
          if (multisamples) DeviceFeature.multiviewMultisample,
        ],
      );
      final result = Renderer.create(device: device).render(
        width: _eyeWidth * 2,
        height: _eyeHeight,
        scene: world.scene,
        views: _pair(world.left, world.right),
        settings: const RenderSettings(
          tonemap: false,
          multiview: true,
        ).forStereo(),
      );
      return (
        pass: device.passes
            .firstWhere((FakePass p) => p.descriptor.viewMask != null)
            .descriptor,
        result: result,
      );
    }

    // Mutation: leave the layered target single-sampled whatever the device
    // says, and a headset's eyes are drawn with stair-stepped edges.
    final kept = scene(multisamples: true);
    expect(kept.result.multiviewViews, 2);
    final color = kept.pass.colors.single;
    expect(color.texture.sampleCount, 4);
    expect(color.texture.depthOrArrayLayers, 2);
    expect(color.storeAction, StoreAction.multisampleResolve);
    expect(color.resolveTexture!.sampleCount, 1);
    expect(color.resolveTexture!.depthOrArrayLayers, 2);
    expect(kept.pass.depth!.texture.sampleCount, 4);
    expect(kept.result.antiAliasing.msaaSamples, 4);
    expect(kept.result.antiAliasing.msaaDeclined, isNull);

    // Without it, one sample a pixel, and the frame says why.
    final plain = scene(multisamples: false);
    expect(plain.result.multiviewViews, 2);
    expect(plain.pass.colors.single.texture.sampleCount, 1);
    expect(plain.pass.colors.single.resolveTexture, isNull);
    expect(plain.pass.depth!.texture.sampleCount, 1);
    expect(plain.result.antiAliasing.msaaSamples, 1);
    expect(
      plain.result.antiAliasing.msaaDeclined,
      contains('cannot multisample'),
    );
  });

  test('a multisampled multiview pass is refused by a device without it', () {
    // Mutation: drop the check from `checkFeatures`, and the pass reaches a
    // backend whose multiview has no multisampled form.
    final device = FakeBackend(
      extraFeatures: <DeviceFeature>[
        DeviceFeature.multiview,
        DeviceFeature.textureArrays,
        DeviceFeature.textureWrites,
      ],
    );
    TextureHandle layers({int samples = 1}) => device.createTexture(
      TextureDescriptor(
        width: 4,
        height: 4,
        format: TextureFormat.r8g8b8a8UNormInt,
        dimension: TextureDimension.d2Array,
        depthOrArrayLayers: 2,
        sampleCount: samples,
        usage: TextureUsage.renderTarget,
      ),
    );
    expect(
      () => device.beginRenderPass(
        RenderPassDescriptor(
          colors: <ColorTarget>[
            ColorTarget(
              texture: layers(samples: 4),
              resolveTexture: layers(),
              storeAction: StoreAction.multisampleResolve,
            ),
          ],
          viewMask: 0x3,
        ),
      ),
      throwsA(
        isA<UnsupportedCapabilityException>().having(
          (e) => e.feature,
          'feature',
          DeviceFeature.multiviewMultisample,
        ),
      ),
    );
    // One sample a pixel is still drawn.
    device
        .beginRenderPass(
          RenderPassDescriptor(
            colors: <ColorTarget>[ColorTarget(texture: layers())],
            viewMask: 0x3,
          ),
        )
        .submit();
  });

  test('asked for, and off unless asked', () {
    expect(const RenderSettings().multiview, isFalse);
    const on = RenderSettings(multiview: true);
    expect(on.copyWith().multiview, isTrue);
    expect(on, isNot(const RenderSettings()));
    expect(on.copyWith(multiview: false), const RenderSettings());
  });
}
