// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// Photo mode's picture: a frame of any size, drawn in tiles, finished and
/// handed out a strip at a time — `N8`.
///
/// **Strips rather than a frame, because "any resolution" is a promise about
/// memory.** A 16384 × 16384 picture is a gigabyte of RGBA, which a phone does
/// not have and a browser tab will not be given. Drawn a row of tiles at a
/// time and handed to a sink that writes it out — `PngStripWriter` in
/// `flutter3d_cpu` is the one this was written for — the most this holds is
/// one row of tiles, whatever the size of the picture.
///
/// **Everything that knows where the frame's edge is happens here, over the
/// whole frame, and not in the tiles.** A tile does not know it is a tile: its
/// composite would darken its own corners for a vignette and lay its own grain
/// from its own origin, and the stitched picture would have a vignette per
/// tile. So those two are taken out of the tiles' settings and put back by
/// [PhotoFinish], which mirrors the composite's arithmetic at the frame's own
/// pixel coordinates.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show LinearColor;

import '../../formats/srgb.dart';
import '../scene/camera_node.dart';
import '../scene/scene.dart';
import 'render_view.dart';
import 'renderer.dart';

/// A look a player picks in photo mode.
///
/// **A change to the game's own [LookSettings] rather than a pass of its
/// own**, so every filter is drawn by the composite every backend already has
/// and the CPU backend already mirrors — four backends agreeing about a filter
/// costs nothing new. The colour parts work per pixel and so survive tiling as
/// they are; the vignette and the grain do not, and [PhotoFinish] puts them
/// back over the whole frame.
///
/// **Composed onto the game's look, not put in its place**: a game graded
/// cold for a night level stays cold under [warm], only less so. Contrast and
/// saturation multiply, temperature and tint add, the vignette and the grain
/// take the larger of the two, a gain multiplies channel by channel, and a
/// lift replaces the game's because two lifts do not compose into anything a
/// person chose.
final class PhotoFilter {
  /// A filter called [name]; every adjustment left at its default changes
  /// nothing in the game's own look.
  const PhotoFilter({
    required this.name,
    this.contrast = 1.0,
    this.saturation = 1.0,
    this.temperature = 0.0,
    this.tint = 0.0,
    this.vignette = 0.0,
    this.grain = 0.0,
    this.lift,
    this.gain,
  });

  /// What a menu calls it; also how a game saves which one was last picked.
  final String name;

  /// A unitless exponent about mid grey; multiplies the game's own.
  final double contrast;

  /// A unitless multiplier on chroma; multiplies the game's own.
  final double saturation;

  /// Unitless, −1 to 1 as [LookSettings.temperature]; added to the game's own.
  final double temperature;

  /// Unitless, −1 to 1 as [LookSettings.tint]; added to the game's own.
  final double tint;

  /// How far the corners are pulled down, a 0..1 fraction; the larger of it and
  /// the game's own is drawn.
  final double vignette;

  /// Amplitude of per-pixel noise as a fraction of the encoded range; the
  /// larger of it and the game's own is drawn.
  final double grain;

  /// Where black is lifted to, per channel, as [LookSettings.lift]; replaces
  /// the game's own when given.
  final LinearColor? lift;

  /// What is multiplied, per channel, as [LookSettings.gain]; multiplies the
  /// game's own.
  final LinearColor? gain;

  /// No filter: the game's look as it is.
  static const PhotoFilter none = PhotoFilter(name: 'none');

  /// More contrast and much more saturation.
  static const PhotoFilter vivid = PhotoFilter(
    name: 'vivid',
    contrast: 1.15,
    saturation: 1.35,
  );

  /// Warmer colour temperature, a touch more saturated.
  static const PhotoFilter warm = PhotoFilter(
    name: 'warm',
    temperature: 0.35,
    saturation: 1.05,
  );

  /// Cooler colour temperature, with a slight green tint.
  static const PhotoFilter cool = PhotoFilter(
    name: 'cool',
    temperature: -0.35,
    tint: -0.05,
  );

  /// Black and white, slightly harder.
  static const PhotoFilter mono = PhotoFilter(
    name: 'mono',
    saturation: 0.0,
    contrast: 1.1,
  );

  /// Mono with a brown gain — the print rather than the negative.
  static const PhotoFilter sepia = PhotoFilter(
    name: 'sepia',
    saturation: 0.0,
    contrast: 0.95,
    gain: LinearColor(1.08, 0.96, 0.78),
    lift: LinearColor(0.03, 0.02, 0.0),
    vignette: 0.25,
  );

  /// Hard black and white with a heavy vignette and grain.
  static const PhotoFilter noir = PhotoFilter(
    name: 'noir',
    saturation: 0.0,
    contrast: 1.45,
    vignette: 0.55,
    grain: 0.04,
  );

  /// Washed out: lower contrast and saturation, blacks lifted to grey.
  static const PhotoFilter faded = PhotoFilter(
    name: 'faded',
    contrast: 0.85,
    saturation: 0.75,
    lift: LinearColor(0.06, 0.06, 0.06),
  );

  /// Every value this version names, in declaration order. A later
  /// version appends; nothing is removed or renamed within a major.
  static const List<PhotoFilter> values = <PhotoFilter>[
    none,
    vivid,
    warm,
    cool,
    mono,
    sepia,
    noir,
    faded,
  ];

  /// The value called [name], or null for a name this version does not
  /// know, which is what a file written by a later version can carry.
  static PhotoFilter? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The order a menu shows them in.
  static final List<PhotoFilter> all = <PhotoFilter>[
    none,
    vivid,
    warm,
    cool,
    mono,
    sepia,
    noir,
    faded,
  ];

  /// The filter called [name], or [none] for a name no filter has — a saved
  /// choice from a build that had a filter this one does not.
  static PhotoFilter named(String name) =>
      all.firstWhere((filter) => filter.name == name, orElse: () => none);

  /// [look] with this filter on it, for the live view.
  LookSettings applyTo(LookSettings look) => look.copyWith(
    contrast: look.contrast * contrast,
    saturation: look.saturation * saturation,
    temperature: (look.temperature + temperature).clamp(-1.0, 1.0),
    tint: (look.tint + tint).clamp(-1.0, 1.0),
    vignette: math.max(look.vignette, vignette),
    grain: math.max(look.grain, grain),
    lift: lift ?? look.lift,
    gain: _gainOver(look.gain),
  );

  /// [gain] multiplied into [lookGain] channel by channel, or whichever of
  /// the two is there when one is missing.
  LinearColor? _gainOver(LinearColor? lookGain) {
    final filterGain = gain;
    if (lookGain == null || filterGain == null) return filterGain ?? lookGain;
    return LinearColor(
      lookGain.r * filterGain.r,
      lookGain.g * filterGain.g,
      lookGain.b * filterGain.b,
    );
  }
}

/// The vignette and the grain, put over a finished frame at its own
/// coordinates.
///
/// **The composite's arithmetic, moved after the encode.** The composite
/// darkens linear light by `1 − vignette · r` and then encodes; here the
/// encoded byte is decoded, darkened by the same factor and encoded again,
/// which is the same picture to within the rounding of one extra trip through
/// eight bits. The grain is the composite's own hash of the pixel's position,
/// added after the encode as the composite adds it — at the frame's position
/// rather than the tile's, which is the whole reason this exists.
final class PhotoFinish {
  /// A finish for a [width] by [height] picture with the given [vignette],
  /// [roundness] and [grain]; see [PhotoFinish.of] to take them from a look.
  PhotoFinish({
    required this.width,
    required this.height,
    required this.vignette,
    required this.roundness,
    required this.grain,
  });

  /// What [look] asks of the frame's edges, for a frame [width] × [height].
  factory PhotoFinish.of(LookSettings look, int width, int height) =>
      PhotoFinish(
        width: width,
        height: height,
        vignette: look.vignette.clamp(0.0, 1.0),
        roundness: look.vignetteRoundness.clamp(0.0, 1.0),
        grain: math.max(look.grain, 0.0),
      );

  /// Width of the whole picture in pixels.
  final int width;

  /// Height of the whole picture in pixels.
  final int height;

  /// How far the corners are pulled down, a 0..1 fraction.
  final double vignette;

  /// A 0..1 fraction: one keeps the falloff circular, nought follows the frame.
  final double roundness;

  /// Amplitude of per-pixel noise as a fraction of the encoded range.
  final double grain;

  /// Whether the finish changes nothing: no vignette and no grain.
  bool get isNeutral => vignette == 0.0 && grain == 0.0;

  static final Float64List _decode = Float64List.fromList(
    List<double>.generate(256, (i) => srgbToLinear(i / 255.0)),
  );

  /// Applies itself to [rows] rows of RGBA starting at frame row [top].
  void apply(Uint8List rgba, int top, int rows) {
    if (isNeutral) return;
    final aspect = width / height;
    final stretch = 1.0 + (aspect - 1.0) * roundness;
    for (var row = 0; row < rows; row++) {
      final y = top + row;
      final fy = (y + 0.5) / height - 0.5;
      for (var x = 0; x < width; x++) {
        final at = (row * width + x) * 4;
        final fx = ((x + 0.5) / width - 0.5) * stretch;
        final r = math.min(math.sqrt(fx * fx + fy * fy) * 1.41421356, 1.0);
        final keep = 1.0 - vignette * r;
        final noise = grain == 0.0
            ? 0.0
            : (_hash(x + 0.5, y + 0.5) - 0.5) * grain;
        for (var c = 0; c < 3; c++) {
          final encoded = vignette == 0.0
              ? rgba[at + c] / 255.0
              : linearToSrgb(_decode[rgba[at + c]] * keep);
          rgba[at + c] = ((encoded + noise).clamp(0.0, 1.0) * 255.0).round();
        }
      }
    }
  }

  /// `Hash` from `composite.frag`, as the software backend writes it.
  static double _hash(double x, double y) {
    final t = math.sin(x * 12.9898 + y * 78.233) * 43758.5453;
    return t - t.floorToDouble();
  }
}

/// What a photo does with the alpha the frame was drawn with.
///
/// **An open set, as [PhotoFilter] is**: a later minor may add a way, and
/// a sink written against 1.0 that switches on it has a default case.
final class PhotoAlpha {
  const PhotoAlpha._(this.name);

  /// Every pixel opaque, whatever the frame's alpha: a saved photo with the
  /// sky see-through is a picture of the viewer's background. The default.
  static const PhotoAlpha opaque = PhotoAlpha._('opaque');

  /// The frame's alpha kept, and the colour premultiplied by it: a cut-out
  /// still of a product over nothing, to lay over a page or a catalogue.
  ///
  /// **The alpha is coverage**, as the scene drew it before the composite
  /// tone-mapped the colour: one where a surface stands, nought where the
  /// clear shows, and between at an edge the anti-aliasing covered in part.
  /// The background is whatever the clear and the sky leave, so a cut-out
  /// draws no sky; with no clear colour given, the capture clears to
  /// transparent black.
  static const PhotoAlpha keep = PhotoAlpha._('keep');

  /// As [keep], and light over nothing kept as well — `A3`: a product still
  /// with its glow, to composite over a page.
  ///
  /// Bloom, a lens flare and an additive sprite add light where the
  /// coverage is nought, and [keep], premultiplied, clips that light to
  /// the coverage: the halo round a lamp is cut away with the background.
  /// Here the alpha rises to the brightest channel instead, so the light
  /// stays in the rows and survives a PNG, which keeps its colour straight;
  /// laid over a page, the glow lightens it as a screen blend would. The
  /// coverage is raised before the finish, so grain lands on the light and
  /// raises none of its own.
  static const PhotoAlpha glow = PhotoAlpha._('glow');

  /// Every value this version names, in declaration order.
  static const List<PhotoAlpha> values = <PhotoAlpha>[opaque, keep, glow];

  /// The value called [name], or null for one this version does not know.
  static PhotoAlpha? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// What a settings file calls it.
  final String name;

  @override
  String toString() => 'PhotoAlpha.$name';
}

/// One block of a photo's rows, as [capturePhoto] hands it to its sink.
///
/// **A value, not positional parameters**, so a minor adds what a block of
/// rows carries (its format, its alpha mode, a frame index) as fields of
/// this class, and a sink written against 1.0 reads the same fields it did.
final class PhotoRows {
  /// [count] rows of a [width]-pixel-wide photo, starting at row [top].
  const PhotoRows({
    required this.bytes,
    required this.top,
    required this.count,
    required this.width,
    this.alpha = PhotoAlpha.opaque,
  });

  /// The rows' pixels, RGBA with 8 bits a channel, finished: opaque, or
  /// with the colour premultiplied by the alpha where [alpha] keeps it.
  /// `width × count × 4` bytes, the top row first. Owned by the sink once
  /// handed over; the capture writes the next block into a buffer of its own.
  final Uint8List bytes;

  /// What [bytes] did with the frame's alpha: [PhotoAlpha.opaque], every
  /// alpha 255, unless the capture was asked to keep it.
  final PhotoAlpha alpha;

  /// Which row of the photo [bytes] starts at, counted from the top.
  final int top;

  /// How many rows [bytes] holds.
  final int count;

  /// Width of the photo in pixels — and of each row in [bytes].
  final int width;
}

/// What a capture did to the game's settings, and why.
///
/// **Said rather than done quietly.** Each of these is a real difference
/// between the picture on screen and the picture saved, and a player who
/// notices one deserves a sentence rather than a bug report.
final class PhotoCaptureReport {
  /// A report on a [width] by [height] photo drawn as [tilesX] by [tilesY]
  /// tiles.
  const PhotoCaptureReport({
    required this.width,
    required this.height,
    required this.tilesX,
    required this.tilesY,
    required this.margin,
    required this.exposure,
    required this.setAside,
  });

  /// Width of the saved picture in pixels.
  final int width;

  /// Height of the saved picture in pixels.
  final int height;

  /// How many tiles across the picture was drawn in, a count.
  final int tilesX;

  /// How many tiles down the picture was drawn in, a count.
  final int tilesY;

  /// Pixels of picture drawn round each tile and cropped away.
  final int margin;

  /// The exposure every tile was drawn at.
  final double exposure;

  /// One sentence per setting the capture could not carry over.
  final List<String> setAside;
}

const String _noTemporal =
    'temporal anti-aliasing is off: it resolves over frames a still tile '
    'does not have';
const String _noMotionBlur =
    'motion blur is off: the camera moved since the world stopped, and that '
    'is not motion in the picture';
const String _noAberration =
    'chromatic aberration is left out: it is centred on each tile, and no '
    'whole-frame version is written yet';
const String _noScale =
    'render scale and upscaling are off: the picture is drawn at its own size';
const String _noExtended =
    'the extended-range output is written as standard range';

/// What [photoSettings] works out for a photo: the settings each [tile] is
/// drawn with, the [look] the whole picture is finished with, and a
/// sentence for each thing it [setAside] that a tiled photo cannot do.
final class PhotoPlan {
  /// A plan drawing each tile with [tile] and finishing with [look].
  const PhotoPlan({
    required this.tile,
    required this.look,
    required this.setAside,
  });

  /// What every tile is drawn with.
  final RenderSettings tile;

  /// The finish laid over the whole picture once it is assembled.
  final LookSettings look;

  /// What the photo leaves out, one sentence each, for a report.
  final List<String> setAside;
}

/// The settings every tile of a photo is drawn with, and what had to change.
///
/// [exposure] is the one the game last drew with — `Renderer.exposure` — so
/// the picture is as bright as the screen was. A meter running per tile would
/// expose a tile of sky darker than a tile of shadow and the seams would show.
PhotoPlan photoSettings(
  RenderSettings settings,
  PhotoFilter filter,
  double exposure,
) {
  final look = filter.applyTo(settings.look);
  final held =
      'auto exposure is held at ${exposure.toStringAsFixed(3)}, the value on '
      'screen, so every tile is exposed alike';
  final setAside = <String>[
    if (settings.autoExposure.enabled) held,
    if (settings.antiAlias.temporal.enabled) _noTemporal,
    if (settings.motionBlur.enabled) _noMotionBlur,
    if (look.chromaticAberration > 0.0) _noAberration,
    if (settings.renderScale != 1.0 || settings.spatialUpscale.enabled)
      _noScale,
    if (settings.outputTransform != OutputTransform.sdr) _noExtended,
  ];
  final tile = settings.copyWith(
    // Held at what is on screen only when it moves by itself; a fixed
    // exposure is the settings' own, whether or not a frame was drawn
    // before the photo.
    exposure: settings.autoExposure.enabled ? exposure : settings.exposure,
    // The metered exposure is already the whole of it: the camera, which
    // the meter stood in for, must not be applied on top.
    physicalCamera: !settings.autoExposure.enabled && settings.physicalCamera,
    autoExposure: const AutoExposureSettings(),
    antiAlias: settings.antiAlias.copyWith(temporal: const TemporalSettings()),
    motionBlur: settings.motionBlur.copyWith(enabled: false),
    renderScale: 1.0,
    spatialUpscale: const SpatialUpscaleSettings(),
    outputTransform: OutputTransform.sdr,
    look: look.copyWith(vignette: 0.0, grain: 0.0, chromaticAberration: 0.0),
  );
  return PhotoPlan(tile: tile, look: look, setAside: setAside);
}

/// Draws [scene] through [camera] at [width] × [height] and hands it to
/// [onRows] a row of tiles at a time, top to bottom, finished and opaque —
/// or, with [alpha] [PhotoAlpha.keep], with the frame's alpha kept and the
/// colour premultiplied by it, for a cut-out still; [PhotoAlpha.glow] keeps
/// the light the bloom adds over the transparent background as well.
///
/// Each tile is [tileWidth] × [tileHeight] of the picture drawn with [margin]
/// pixels more on every side, as a [CameraViewSettings.window] of the whole
/// picture; the margin is thrown away. **A window, not a crop**, so a tile is
/// the picture's own pixels: on a device that lists
/// `DeviceFeature.viewportBeyondTarget` every fragment is shaded from the
/// position, depth and shadow lookup the picture drawn whole gives it, and a
/// tiled photo with nothing on that reads neighbours equals the scene drawn
/// once, byte for byte. A device without the feature draws a
/// window through a crop of the projection, which agrees to within the
/// rounding of a different matrix — a shadow edge can land a texel the other
/// way. **What the margin is for:** bloom,
/// ambient occlusion, depth of field and screen-space reflections read
/// neighbours, and at a tile's edge without one they read the clear colour —
/// a seam down the picture wherever a highlight sits near one. With a margin
/// wider than what they read, the neighbours are real. Bloom's widest levels
/// reach further than any margin, so a capture with bloom is close to the
/// screen rather than equal to it; `photo_capture_test.dart` measures how
/// close.
///
/// The camera is left as it was given. The renderer is the game's own: a photo is drawn on the
/// device that is already up, at the size the game asks, so nothing about it
/// needs a second device. **Nothing else may draw on it until this returns.**
/// A hardware readback can resolve a frame or two after the ask, and a game
/// frame drawn in between takes its targets from the same pool as the tile
/// waiting to be read — so a game stops redrawing its surface while a photo
/// is taken, which it is free to do with the world paused.
///
/// [onRows] gets a [PhotoRows] of `width × count × 4` bytes for frame rows
/// `top` to `top + count`, and is awaited before the next row of tiles is
/// drawn, so a sink writing to a disk holds this back rather than letting it
/// run ahead.
Future<PhotoCaptureReport> capturePhoto({
  required Renderer renderer,
  required Scene scene,
  required CameraNode camera,
  required int width,
  required int height,
  required FutureOr<void> Function(PhotoRows rows) onRows,
  RenderSettings settings = const RenderSettings(),
  PhotoFilter filter = PhotoFilter.none,
  LinearColor? clearColor,
  int layerMask = RenderLayers.all,
  int tileWidth = 1024,
  int tileHeight = 1024,
  int margin = 32,
  void Function(double progress)? onProgress,
  PhotoAlpha alpha = PhotoAlpha.opaque,
}) async {
  if (width <= 0 || height <= 0) {
    throw ArgumentError('A photo of ${width}x$height has no pixels to draw.');
  }
  if (tileWidth <= 0 || tileHeight <= 0 || margin < 0) {
    throw ArgumentError(
      'Tiles of ${tileWidth}x$tileHeight with a margin of $margin cannot '
      'cover a picture; tiles need a size and a margin cannot be negative.',
    );
  }
  final tilesX = (width + tileWidth - 1) ~/ tileWidth;
  final tilesY = (height + tileHeight - 1) ~/ tileHeight;
  final chosen = photoSettings(settings, filter, renderer.exposure);
  final finish = PhotoFinish.of(chosen.look, width, height);
  final drawWidth = tileWidth + 2 * margin;
  final drawHeight = tileHeight + 2 * margin;
  final keepAlpha =
      identical(alpha, PhotoAlpha.keep) || identical(alpha, PhotoAlpha.glow);
  // A cut-out with no clear of its own clears to nothing at all.
  final clear = clearColor ?? (keepAlpha ? LinearColor.transparent : null);

  // One depth mapping for the whole photo, the one the screen draws it with.
  // A tile fitting its own near plane to the little it sees would draw the
  // same surface at another depth than its neighbour, and a tie between two
  // coplanar faces would settle one way in one tile and the other way in the
  // next.
  final near = renderer.depthNearFor(
    scene: scene,
    view: CameraView(camera: camera, layerMask: layerMask),
    width: width,
    height: height,
    settings: chosen.tile,
  );
  for (var tileY = 0; tileY < tilesY; tileY++) {
    final top = tileY * tileHeight;
    final rows = math.min(tileHeight, height - top);
    final strip = Uint8List(width * rows * 4);
    for (var tileX = 0; tileX < tilesX; tileX++) {
      final left = tileX * tileWidth;
      final columns = math.min(tileWidth, width - left);
      final result = renderer.render(
        width: drawWidth,
        height: drawHeight,
        scene: scene,
        views: <CameraView>[
          CameraView(
            camera: camera,
            clearColor: clear,
            layerMask: layerMask,
            cut: true,
            settings: CameraViewSettings(
              depthNear: near,
              // The tile, margin and all, as a window of the photo: drawn
              // through the photo's own projection, so each of its pixels is
              // the one the photo drawn whole would have.
              window: FrameWindow(
                width: width,
                height: height,
                left: left - margin,
                top: top - margin,
              ),
            ),
          ),
        ],
        settings: chosen.tile,
      );
      // A tile the device cannot hand back throws its
      // `DeviceResourceException` here, and nothing past row [top] has
      // been written.
      final pixels = await renderer.device.readback(result.frame);
      final tile = pixels.buffer.asUint8List(
        pixels.offsetInBytes,
        pixels.lengthInBytes,
      );
      for (var row = 0; row < rows; row++) {
        final from = ((row + margin) * drawWidth + margin) * 4;
        strip.setRange(
          (row * width + left) * 4,
          (row * width + left + columns) * 4,
          tile,
          from,
        );
      }
      onProgress?.call((tileY * tilesX + tileX + 1) / (tilesX * tilesY));
    }
    if (keepAlpha) {
      // `glow`: light over nothing is coverage too, raised before the finish
      // so the grain cannot make any of its own.
      if (identical(alpha, PhotoAlpha.glow)) {
        for (var i = 0; i < strip.length; i += 4) {
          final light = math.max(
            strip[i],
            math.max(strip[i + 1], strip[i + 2]),
          );
          if (light > strip[i + 3]) strip[i + 3] = light;
        }
      }
      finish.apply(strip, top, rows);
      // Premultiplied stays premultiplied: what the finish lifted, the
      // grain above all, is no brighter than the pixel's coverage.
      for (var i = 0; i < strip.length; i += 4) {
        final a = strip[i + 3];
        if (strip[i] > a) strip[i] = a;
        if (strip[i + 1] > a) strip[i + 1] = a;
        if (strip[i + 2] > a) strip[i + 2] = a;
      }
    } else {
      // Opaque: a saved photo with the sky see-through is a picture of the
      // viewer's background, and a clear colour's alpha was never a choice
      // about the picture.
      for (var i = 3; i < strip.length; i += 4) {
        strip[i] = 255;
      }
      finish.apply(strip, top, rows);
    }
    await onRows(
      PhotoRows(
        bytes: strip,
        top: top,
        count: rows,
        width: width,
        alpha: alpha,
      ),
    );
  }
  return PhotoCaptureReport(
    width: width,
    height: height,
    tilesX: tilesX,
    tilesY: tilesY,
    margin: margin,
    exposure: renderer.exposure,
    setAside: chosen.setAside,
  );
}
