/// Display-referred surfaces — `A3`: a material whose colour reaches the
/// screen past the exposure, the tone curve and the grade.
///
///     dart test test/display_referred_test.dart
///
/// Held on the software rasteriser, whose finished frame keeps the floats
/// the composite wrote, so a colour can be compared with the sRGB value it
/// was authored as rather than with a byte rounded from it.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:test/test.dart';

const int _size = 16;

/// The swatch, as a person picked it: bytes 230, 90, 30.
const List<double> _swatch = <double>[230 / 255, 90 / 255, 30 / 255];

/// ACES, a stop over, a grade on top: every step between the light and the
/// display that a chosen colour must not go through.
const RenderSettings _graded = RenderSettings(
  exposure: 2.0,
  tonemapCurve: TonemapCurve.aces,
  bloom: BloomSettings(enabled: false),
  look: LookSettings(dither: 0.0, contrast: 1.3, saturation: 0.6),
);

/// An unlit card of [srgb] at [z], wide enough to fill the frame.
MeshNode _card(
  GraphicsDevice device,
  List<double> srgb, {
  required double z,
  bool displayReferred = false,
  MaterialAlphaMode alphaMode = MaterialAlphaMode.opaque,
  double alpha = 1.0,
}) =>
    MeshNode(
        DeviceMesh.upload(device, CuboidShape().build()),
        RenderMaterial(
          lighting: LightingModel.unlit,
          baseColor: LinearColor.fromSrgb(srgb[0], srgb[1], srgb[2], alpha),
          alphaMode: alphaMode,
          displayReferred: displayReferred,
        ),
      )
      ..setPosition(0.0, 0.0, z)
      ..setScale(4.0, 4.0, 0.1);

/// The frame's middle pixel, as the composite left it, and the result.
({List<double> rgba, FrameResult result}) _draw(
  List<MeshNode> Function(GraphicsDevice device) cards, {
  RenderSettings settings = _graded,
  LinearColor? clear,
}) {
  final device = CpuDevice(
    width: _size,
    height: _size,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final camera = CameraNode();
  final scene = Scene()..add(camera);
  for (final card in cards(device)) {
    scene.add(card);
  }
  final result = Renderer.create(device: device).render(
    width: _size,
    height: _size,
    scene: scene,
    views: <CameraView>[CameraView(camera: camera, clearColor: clear)],
    settings: settings,
  );
  final Float32List frame = device.readHdrPixels(result.frame);
  final i = (_size ~/ 2 * _size + _size ~/ 2) * 4;
  return (rgba: frame.sublist(i, i + 4), result: result);
}

/// Each channel of [rgb] within half a byte of the swatch.
void _expectSwatch(List<double> rgb) {
  for (var c = 0; c < 3; c++) {
    expect(rgb[c], closeTo(_swatch[c], 0.5 / 255), reason: 'channel $c');
  }
}

void main() {
  test('a display-referred card keeps its exact colour under ACES', () {
    // Mutation: leave `displayReferred` out of the scene pass's split in
    // `renderer_scene_pass.dart` — the card is drawn as light, exposed a
    // stop, curved and graded, and comes out nothing like the swatch.
    final shown = _draw(
      (device) => <MeshNode>[
        _card(device, _swatch, z: -1.0, displayReferred: true),
      ],
    );
    _expectSwatch(shown.rgba);
    expect(shown.rgba[3], closeTo(1.0, 1e-6));
  });

  test('the same card as scene light is moved by the curve', () {
    // The control: without the flag the frame is what it always was, and
    // the graded settings above really do move the colour.
    final lit = _draw((device) => <MeshNode>[_card(device, _swatch, z: -1.0)]);
    final red = lit.rgba[0];
    final green = lit.rgba[1];
    expect(
      (red - _swatch[0]).abs() + (green - _swatch[1]).abs(),
      greaterThan(0.05),
    );
  });

  test('the scene in front of it hides it, by the scene depth', () {
    // Mutation: draw the layer with the depth test `always` — the label
    // shows through the product standing in front of it.
    const grey = <double>[0.5, 0.5, 0.5];
    final hidden = _draw(
      (device) => <MeshNode>[
        _card(device, _swatch, z: -2.0, displayReferred: true),
        _card(device, grey, z: -1.0),
      ],
    );
    final plain = _draw((device) => <MeshNode>[_card(device, grey, z: -1.0)]);
    // Within half a byte, not to the float: a blend over the finished
    // picture reads the eight-bit target back, rounded, even where the
    // layer above it is empty.
    for (var c = 0; c < 4; c++) {
      expect(hidden.rgba[c], closeTo(plain.rgba[c], 0.5 / 255));
    }
  });

  test('in front of the scene it lies over the curved picture', () {
    final shown = _draw(
      (device) => <MeshNode>[
        _card(device, const <double>[0.5, 0.5, 0.5], z: -2.0),
        _card(device, _swatch, z: -1.0, displayReferred: true),
      ],
    );
    _expectSwatch(shown.rgba);
  });

  test('a blended one covers by its alpha, premultiplied over', () {
    // Half covering black: the colour reaches the screen at half its
    // light, and the frame's alpha is what a cut-out still keeps.
    final shown = _draw(
      (device) => <MeshNode>[
        _card(
          device,
          const <double>[1.0, 1.0, 1.0],
          z: -1.0,
          displayReferred: true,
          alphaMode: MaterialAlphaMode.blend,
          alpha: 0.5,
        ),
      ],
      clear: LinearColor.transparent,
    );
    expect(shown.rgba[3], closeTo(0.5, 1e-3));
    expect(shown.rgba[0], greaterThan(0.45));
    expect(shown.rgba[0], lessThanOrEqualTo(1.0));
  });

  test('off by default, and carried by a copy', () {
    final material = RenderMaterial();
    expect(material.displayReferred, isFalse);
    material.displayReferred = true;
    expect(material.copy().displayReferred, isTrue);
  });
}
