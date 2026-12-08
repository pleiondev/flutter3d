// Not a fixed step: `notARepeatedApp` in tool/structure/repository.dart
// says why for this application.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// Stills of a product with the background cut out (`PhotoAlpha.keep`),
/// beside the same still on a backdrop, and the turn of it that
/// `flutter3d render --turntable` writes for a catalogue, drawn here frame
/// by frame.
///
/// Quoted by `transparent_stills.md` and shown whole in the Source tab.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart' hide Matrix4;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart'
    show CpuDevice, CpuShaderLibrary, builtinCpuShaders;
import 'package:flutter3d_model_core/flutter3d_model_core.dart'
    show ModelStudio, encodeTurntable;
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `transparent-stills` page: a bottle photographed with its
/// background kept transparent and on a backdrop, over a checkerboard that
/// shows which is which, and a turntable of cut-outs. Its check is that the
/// cut-out is clear where nothing was drawn and solid on the bottle, that
/// the backdrop still is solid everywhere, and that every frame of the turn
/// is a cut-out of a different view.
final class TransparentStillsDemo extends ShowcaseDemo {
  /// Whether the large still keeps its background transparent.
  bool cutOut = true;

  /// How many frames the turn has.
  int frames = 12;

  late final Renderer _renderer;
  late final Scene _scene;
  final CameraNode _still = CameraNode(name: 'still');

  /// The frames the check reads, taken while the page opens.
  late final Uint8List _keptPixels;
  late final Uint8List _opaquePixels;
  late final List<Uint8List> _turnPixels;

  /// The catalogue's turn of a sample model, as `ModelStudio` makes it:
  /// the frames and the animated PNG written from them.
  late final (List<Uint8List>, Uint8List) _catalogue;

  static const int _checkSize = 64;
  static const int _catalogueSize = 48;

  /// The backdrop of a still that is not a cut-out: a studio's grey.
  static LinearColor get _backdrop =>
      LinearColor.fromSrgb(0.78, 0.8, 0.83, 1.0);

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 2.4
      ..pitch = 0.35;
    context.orbit.target.setValues(0.0, 0.45, 0.0);
  }

  // #region product
  /// A perfume bottle on nothing: a product shot has no floor, so what is
  /// not the bottle is the background a cut-out takes away.
  Scene _bottle(GraphicsDevice device) {
    MeshNode part(MeshData mesh, RenderMaterial material, double y) =>
        MeshNode(DeviceMesh.upload(device, mesh), material)
          ..setPosition(0.0, y, 0.0);
    return Scene()
      ..ambientColor = LinearColor(0.7, 0.72, 0.78)
      ..ambientIntensity = 0.4 * LightNode.legacyUnit
      ..add(
        part(
          CuboidShape(size: Vector3(0.5, 0.6, 0.3)).build(),
          RenderMaterial(
            name: 'glass',
            baseColor: LinearColor.fromSrgb(0.55, 0.78, 0.86, 1.0),
            roughness: 0.15,
          ),
          0.3,
        ),
      )
      ..add(
        part(
          SphereShape(radius: 0.14, segments: 32, rings: 16).build(),
          RenderMaterial(
            name: 'cap',
            baseColor: LinearColor.fromSrgb(0.85, 0.7, 0.35, 1.0),
            metallic: 1.0,
            roughness: 0.3,
          ),
          0.72,
        ),
      )
      ..add(
        LightNode(name: 'key', intensity: 3.5 * LightNode.legacyUnit)
          ..setLocalForward(Vector3(-0.5, -0.8, -0.6)),
      );
  }
  // #endregion product

  // #region aim
  /// The still's camera, `yaw` round the bottle at one distance, so a turn
  /// made of these stills does not breathe.
  void _aim(double yaw) {
    const double distance = 2.2;
    const double pitch = 0.3;
    _still
      ..setPosition(
        math.sin(yaw) * math.cos(pitch) * distance,
        0.45 + math.sin(pitch) * distance,
        math.cos(yaw) * math.cos(pitch) * distance,
      )
      ..lookAt(Vector3(0.0, 0.45, 0.0));
  }
  // #endregion aim

  // #region rows
  /// One still as RGBA bytes, from the rows `capturePhoto` hands out: with
  /// [alpha] [PhotoAlpha.keep] the background stays transparent and the
  /// colour is premultiplied by it.
  Future<Uint8List> _shoot(int size, PhotoAlpha alpha) async {
    final Uint8List pixels = Uint8List(size * size * 4);
    await capturePhoto(
      renderer: _renderer,
      scene: _scene,
      camera: _still,
      width: size,
      height: size,
      tileWidth: 256,
      tileHeight: 256,
      clearColor: identical(alpha, PhotoAlpha.keep)
          ? LinearColor.transparent
          : _backdrop,
      alpha: alpha,
      onRows: (PhotoRows rows) =>
          pixels.setAll(rows.top * rows.width * 4, rows.bytes),
    );
    return pixels;
  }
  // #endregion rows

  @override
  Future<void> prepare(DemoContext context) async {
    _renderer = context.renderer;
    _scene = _bottle(context.device)..add(_still);
    _aim(math.pi / 5);
    _keptPixels = await _shoot(_checkSize, PhotoAlpha.keep);
    _opaquePixels = await _shoot(_checkSize, PhotoAlpha.opaque);
    _turnPixels = <Uint8List>[
      for (var i = 0; i < 4; i++) await _turnFrame(i, 4, _checkSize),
    ];
    _aim(math.pi / 5);
    _catalogue = await _catalogueTurn(
      await loadModelByPath(
        'packages/flutter3d_samples/assets/BoxTextured.glb',
      ),
    );
  }

  // #region catalogue
  /// What `flutter3d render --turntable` does for each model of a
  /// catalogue: the decoded file put in a `ModelStudio` on the software
  /// device, turned once round as cut-outs, and the frames written as one
  /// looping animated PNG.
  static Future<(List<Uint8List>, Uint8List)> _catalogueTurn(
    ModelDocument document,
  ) async {
    const int size = _catalogueSize;
    final CpuDevice device = CpuDevice(
      width: size,
      height: size,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    try {
      final ModelStudio studio = await ModelStudio.open(
        document,
        device: device,
        width: size,
        height: size,
      );
      try {
        final List<Uint8List> frames = await studio.turntable(frames: 4);
        return (frames, encodeTurntable(frames, width: size, height: size));
      } finally {
        studio.dispose();
      }
    } finally {
      device.dispose();
    }
  }
  // #endregion catalogue

  // #region turntable
  /// Frame [i] of a turn of [count]: the same cut-out from `i / count` of
  /// the way round, the last one step short of the first so the loop has
  /// no repeated frame at its seam, as `flutter3d render --turntable`
  /// makes it.
  Future<Uint8List> _turnFrame(int i, int count, int size) {
    _aim(2 * math.pi * i / count);
    return _shoot(size, PhotoAlpha.keep);
  }
  // #endregion turntable

  @override
  Scene build(DemoContext context) => _scene;

  // #region image
  /// The large still as a `ui.Image`, the form a widget draws:
  /// `capturePhotoImage` is `capturePhoto` gathered and decoded once.
  Future<ui.Image> _largeStill() {
    _aim(math.pi / 5);
    return capturePhotoImage(
      renderer: _renderer,
      scene: _scene,
      camera: _still,
      width: 320,
      height: 320,
      clearColor: cutOut ? LinearColor.transparent : _backdrop,
      alpha: cutOut ? PhotoAlpha.keep : PhotoAlpha.opaque,
    );
  }
  // #endregion image

  Future<List<ui.Image>> _turn() async {
    final List<ui.Image> images = <ui.Image>[];
    for (var i = 0; i < frames; i++) {
      final Uint8List rgba = await _turnFrame(i, frames, 160);
      final Completer<ui.Image> decoded = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        rgba,
        160,
        160,
        ui.PixelFormat.rgba8888,
        decoded.complete,
      );
      images.add(await decoded.future);
    }
    return images;
  }

  @override
  Widget? customBody(BuildContext buildContext, DemoContext context) => _Stills(
    key: ValueKey<(bool, int)>((cutOut, frames)),
    still: _largeStill,
    turn: _turn,
  );

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    ToggleControl(
      'Cut out the background',
      value: () => cutOut,
      onChanged: (bool v) => cutOut = v,
    ),
    SliderControl(
      'Frames in the turn',
      min: 4,
      max: 24,
      divisions: 5,
      value: () => frames.toDouble(),
      onChanged: (double v) => frames = v.round(),
      format: (double v) => '${v.round()}',
    ),
  ];

  /// The frame count of [png]'s `acTL` chunk, or null when it has none.
  static int? _animationFrames(Uint8List png) {
    final ByteData data = ByteData.sublistView(png);
    // Chunks after the eight-byte signature: length, type, data, CRC.
    for (var at = 8; at + 12 <= png.length;) {
      final int length = data.getUint32(at);
      if (String.fromCharCodes(png, at + 4, at + 8) == 'acTL') {
        return data.getUint32(at + 8);
      }
      at += 12 + length;
    }
    return null;
  }

  /// The alpha of the pixel at [x], [y] of a [_checkSize] still.
  static int _alpha(Uint8List rgba, int x, int y) =>
      rgba[(y * _checkSize + x) * 4 + 3];

  @override
  void verify(Scene scene, FrameResult frame) {
    if (frame.drawCalls < 1) throw StateError('the bottle was not drawn');
    // #region check
    const int c = _checkSize ~/ 2;
    // The cut-out is clear in a corner, where nothing was drawn, and solid
    // on the bottle in the middle.
    if (_alpha(_keptPixels, 0, 0) != 0 || _alpha(_keptPixels, c, c) != 255) {
      throw StateError('the cut-out kept no background, or lost the bottle');
    }
    // The still on a backdrop is solid everywhere.
    if (_alpha(_opaquePixels, 0, 0) != 255) {
      throw StateError('the backdrop still has a hole in it');
    }
    // Every frame of the turn is a cut-out, and each is another view.
    for (var i = 0; i < _turnPixels.length; i++) {
      final Uint8List f = _turnPixels[i];
      if (_alpha(f, 0, 0) != 0 || _alpha(f, c, c) != 255) {
        throw StateError('frame $i of the turn is not a cut-out');
      }
      final Uint8List next = _turnPixels[(i + 1) % _turnPixels.length];
      var differ = 0;
      for (var p = 3; p < f.length; p += 4) {
        if (f[p] != next[p]) differ++;
      }
      if (differ == 0) throw StateError('frames $i and ${i + 1} are one view');
    }
    // The catalogue's turn is four cut-outs of the model, written as an
    // animated PNG that says it has four frames.
    final (List<Uint8List> turn, Uint8List apng) = _catalogue;
    const int m = _catalogueSize ~/ 2;
    for (final Uint8List f in turn) {
      if (f[3] != 0 || f[(m * _catalogueSize + m) * 4 + 3] != 255) {
        throw StateError('a frame of the catalogue turn is not a cut-out');
      }
    }
    if (_animationFrames(apng) != turn.length || turn.length != 4) {
      throw StateError('the animated PNG does not hold the turn');
    }
    // #endregion check
  }
}

/// The large still over a checkerboard and the turn playing beside it.
final class _Stills extends StatefulWidget {
  const _Stills({super.key, required this.still, required this.turn});

  final Future<ui.Image> Function() still;
  final Future<List<ui.Image>> Function() turn;

  @override
  State<_Stills> createState() => _StillsState();
}

final class _StillsState extends State<_Stills> {
  ui.Image? _still;
  List<ui.Image> _turn = const <ui.Image>[];
  int _frame = 0;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    unawaited(_take());
  }

  Future<void> _take() async {
    final ui.Image still = await widget.still();
    if (!mounted) return still.dispose();
    setState(() => _still = still);
    final List<ui.Image> turn = await widget.turn();
    if (!mounted) {
      for (final ui.Image image in turn) {
        image.dispose();
      }
      return;
    }
    setState(() => _turn = turn);
    // Twelve frames a second, the pace the animated PNG plays at.
    _ticker = Timer.periodic(const Duration(milliseconds: 83), (_) {
      setState(() => _frame = (_frame + 1) % _turn.length);
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _still?.dispose();
    for (final ui.Image image in _turn) {
      image.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFF14161A),
    child: Center(
      child: Wrap(
        spacing: 24.0,
        runSpacing: 24.0,
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          _Checkered(size: 240.0, image: _still),
          _Checkered(
            size: 160.0,
            image: _turn.isEmpty ? null : _turn[_frame % _turn.length],
          ),
        ],
      ),
    ),
  );
}

/// [image] over a grey checkerboard, the way an image editor shows where
/// a picture is transparent.
final class _Checkered extends StatelessWidget {
  const _Checkered({required this.size, required this.image});

  final double size;
  final ui.Image? image;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _CheckerPainter(image)),
  );
}

final class _CheckerPainter extends CustomPainter {
  _CheckerPainter(this.image);

  final ui.Image? image;

  @override
  void paint(Canvas canvas, Size size) {
    const double cell = 12.0;
    final Paint light = Paint()..color = const Color(0xFF9A9EA6);
    final Paint dark = Paint()..color = const Color(0xFF6C7078);
    for (var y = 0; y * cell < size.height; y++) {
      for (var x = 0; x * cell < size.width; x++) {
        canvas.drawRect(
          Rect.fromLTWH(x * cell, y * cell, cell, cell),
          (x + y).isEven ? light : dark,
        );
      }
    }
    final ui.Image? picture = image;
    if (picture == null) return;
    canvas.drawImageRect(
      picture,
      Rect.fromLTWH(0, 0, picture.width.toDouble(), picture.height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_CheckerPainter oldDelegate) =>
      !identical(oldDelegate.image, image);
}
