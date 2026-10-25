/// Text as a signed distance field in a shared atlas: what a `TextNode`
/// draws from.
///
/// **A label is rasterised whole, by the platform's own text engine, then
/// turned into distances.** Shaping — Arabic joining, Devanagari conjuncts,
/// kerning, a fallback font for an emoji — is the platform's and nothing this
/// package should learn, and a Flutter app already has an engine that does it
/// right in every script it ships. So the atlas asks a [TextRasterizer] for
/// the coverage of a laid-out run and keeps the field of it, not a glyph per
/// cell: a word in Hebrew or Thai arrives shaped and in visual order, and the
/// atlas never sees a glyph id. `flutter3d_app` hands in a rasteriser over
/// `dart:ui`'s paragraph; a test hands in its own.
///
/// **A distance field rather than the coverage**, so one raster serves every
/// size: the card samples it bilinearly and keeps what is nearer than half,
/// which stays a sharp edge however far the card is magnified, where a
/// coverage bitmap goes soft. It needs no shader of its own — the alpha cut
/// every lit and unlit stage already makes is the whole of the
/// reconstruction, with multisample coverage smoothing the edge where the
/// device has it.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:vector_math/vector_math.dart';

/// Which way a run of text reads.
final class TextDirection3D {
  const TextDirection3D._(this.name);

  /// The stable name.
  final String name;

  /// Left to right: Latin, Cyrillic, Greek, CJK, Devanagari.
  static const TextDirection3D ltr = TextDirection3D._('ltr');

  /// Right to left: Hebrew, Arabic, Syriac, Thaana, N'Ko.
  static const TextDirection3D rtl = TextDirection3D._('rtl');

  /// Whichever the first strong letter of the text says, left to right when
  /// it has none — the paragraph rule of the bidirectional algorithm, so a
  /// label in Arabic with a number in it reads from the right.
  static const TextDirection3D auto = TextDirection3D._('auto');

  /// Every direction, in declaration order.
  static const List<TextDirection3D> values = <TextDirection3D>[ltr, rtl, auto];

  /// The value called [name], or null for a name this version does not
  /// know.
  static TextDirection3D? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// [ltr] or [rtl] for [text]: this direction itself unless it is [auto].
  TextDirection3D resolve(String text) =>
      this == auto ? paragraphDirection(text) : this;

  @override
  String toString() => 'TextDirection3D.$name';
}

/// The direction of [text]'s first strong character — [TextDirection3D.rtl]
/// for a letter of a right-to-left script, [TextDirection3D.ltr] for any
/// other letter, and [TextDirection3D.ltr] when there is none (digits,
/// punctuation, an empty label).
TextDirection3D paragraphDirection(String text) {
  for (final rune in text.runes) {
    if (_isRtl(rune)) return TextDirection3D.rtl;
    if (_isStrongLtr(rune)) return TextDirection3D.ltr;
  }
  return TextDirection3D.ltr;
}

bool _isRtl(int c) =>
    (c >= 0x0590 && c <= 0x08FF) || // Hebrew, Arabic, Syriac, Thaana, N'Ko…
    (c >= 0xFB1D && c <= 0xFDFF) || // Hebrew and Arabic presentation forms
    (c >= 0xFE70 && c <= 0xFEFF) ||
    (c >= 0x10800 && c <= 0x10FFF) ||
    (c >= 0x1E800 && c <= 0x1EFFF);

bool _isStrongLtr(int c) {
  if ((c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A)) return true;
  if (c < 0xC0) return false;
  // General punctuation, symbols, arrows, box drawing and the like are
  // neutral; everything else above Latin-1's letters is taken as a letter.
  if (c >= 0x2000 && c <= 0x2BFF) return false;
  if (c >= 0x3000 && c <= 0x303F) return false;
  if (c >= 0xFE00 && c <= 0xFE0F) return false;
  if (c >= 0x1F000) return false;
  return c != 0xD7 && c != 0xF7;
}

/// How a run of text is set: the face, its size in raster pixels per em and
/// its weight. What a [TextRasterizer] is asked to draw, and part of what an
/// atlas entry is keyed by.
final class TextNodeStyle {
  /// Text in [fontFamily] (the platform's default when null), [fontSize]
  /// raster pixels to the em, [fontWeight] from 100 to 900, upright unless
  /// [italic]; lines [lineHeight] ems apart.
  const TextNodeStyle({
    this.fontFamily,
    this.fontSize = 48.0,
    this.fontWeight = 400,
    this.italic = false,
    this.lineHeight = 1.2,
  });

  /// The face, as the platform names it.
  final String? fontFamily;

  /// Pixels to the em of the raster the field is made from. The card's size
  /// in the scene is the node's; this is resolution, and 48 holds an edge
  /// sharp to several hundred pixels on screen.
  final double fontSize;

  /// The weight, 400 regular and 700 bold.
  final int fontWeight;

  /// Whether the italic face is used.
  final bool italic;

  /// Baseline to baseline, in ems: a factor of the font size.
  final double lineHeight;

  @override
  bool operator ==(Object other) =>
      other is TextNodeStyle &&
      other.fontFamily == fontFamily &&
      other.fontSize == fontSize &&
      other.fontWeight == fontWeight &&
      other.italic == italic &&
      other.lineHeight == lineHeight;

  @override
  int get hashCode =>
      Object.hash(fontFamily, fontSize, fontWeight, italic, lineHeight);
}

/// A laid-out run as coverage: [width] × [height] bytes, row-major from the
/// top, 255 inside the ink and nought outside, and the first line's
/// [baseline] in pixels from the top.
final class RasterizedText {
  /// The coverage of a run; refuses a buffer that is not [width] ×
  /// [height] bytes.
  RasterizedText({
    required this.width,
    required this.height,
    required this.coverage,
    required this.baseline,
  }) {
    if (coverage.length != width * height) {
      throw ArgumentError(
        'coverage holds ${coverage.length} bytes for $width by $height',
      );
    }
  }

  /// Pixels across.
  final int width;

  /// Pixels down.
  final int height;

  /// One byte a pixel.
  final Uint8List coverage;

  /// Pixels from the top to the first line's baseline.
  final double baseline;
}

/// What a [TextRasterizer] is asked to set: a run of [text] in [style],
/// reading [direction].
///
/// The one argument of [TextRasterizer.rasterize], so the next inputs to
/// layout (a locale, a width to wrap at, a text scale) arrive as members a
/// minor adds with defaults, and no rasteriser written today stops
/// compiling.
final class TextRasterRequest {
  /// [text] set in [style], read [direction].
  const TextRasterRequest({
    required this.text,
    required this.style,
    required this.direction,
  });

  /// The run, in logical order.
  final String text;

  /// The face, size and weight it is set in.
  final TextNodeStyle style;

  /// The direction it reads, already resolved: [TextDirection3D.ltr] or
  /// [TextDirection3D.rtl], never [TextDirection3D.auto] from an atlas.
  final TextDirection3D direction;
}

/// Lays out and draws a run of text — the platform's text engine, injected.
///
/// [rasterize] is handed a [TextRasterRequest] whose text is in logical
/// order with its direction already resolved, and answers the run shaped
/// and in visual order, as the platform would paint it: right to left for
/// [TextDirection3D.rtl], with the joining and mirroring that implies.
/// Lines break only at `\n`.
///
/// **May answer later.** A platform whose pixels come back asynchronously —
/// Flutter's `Image.toByteData` is one — answers with a future, and the
/// atlas is then filled through [TextAtlas.load] (and a label through
/// `TextNode.load`); one that answers at once serves [TextAtlas.acquire]
/// too.
abstract base class TextRasterizer {
  /// A rasteriser; a subclass says how it sets text.
  const TextRasterizer();

  /// The coverage of the request's text set in its style, reading its
  /// direction.
  FutureOr<RasterizedText> rasterize(TextRasterRequest request);
}

/// The signed distance field of [coverage] ([width] × [height]), padded by
/// [spread] pixels on every side: one byte a pixel, 128 on the edge, rising
/// to 255 [spread] pixels inside and falling to nought as far outside.
///
/// Exact Euclidean distances (two passes of the lower envelope of parabolas)
/// to the nearest pixel of the other side, corrected by how far the edge
/// pixel's own coverage puts the edge across it, so an antialiased raster
/// keeps its sub-pixel edge rather than snapping to whole pixels.
Uint8List signedDistanceField(
  Uint8List coverage,
  int width,
  int height, {
  int spread = 8,
}) {
  final w = width + spread * 2, h = height + spread * 2;
  double inkAt(int x, int y) {
    final sx = x - spread, sy = y - spread;
    if (sx < 0 || sy < 0 || sx >= width || sy >= height) return 0.0;
    return coverage[sy * width + sx] / 255.0;
  }

  const far = 1e20;
  // Squared distance from each pixel to the nearest inked one, and to the
  // nearest clear one.
  final toInk = Float64List(w * h);
  final toClear = Float64List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final a = inkAt(x, y);
      toInk[y * w + x] = a >= 0.5 ? 0.0 : far;
      toClear[y * w + x] = a < 0.5 ? 0.0 : far;
    }
  }
  _distanceTransform2d(toInk, w, h);
  _distanceTransform2d(toClear, w, h);

  final out = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = y * w + x;
      // Outside: how far to ink, less the half pixel the edge sits short of
      // the ink's centre; inside the same the other way. The pixel's own
      // coverage moves the edge across it.
      final a = inkAt(x, y);
      final double d = a >= 0.5
          ? math.sqrt(toClear[i]) - 0.5 + (a - 0.5)
          : -(math.sqrt(toInk[i]) - 0.5) + (a - 0.5);
      final v = 0.5 + d / (2.0 * spread);
      out[i] = (v.clamp(0.0, 1.0) * 255.0).round();
    }
  }
  return out;
}

/// Felzenszwalb and Huttenlocher's transform in place over [grid]: each cell
/// becomes the squared distance to the nearest cell that was nought.
void _distanceTransform2d(Float64List grid, int w, int h) {
  final n = math.max(w, h);
  final f = Float64List(n);
  final d = Float64List(n);
  final v = Int32List(n);
  final z = Float64List(n + 1);
  for (var x = 0; x < w; x++) {
    for (var y = 0; y < h; y++) {
      f[y] = grid[y * w + x];
    }
    _transform1d(f, h, d, v, z);
    for (var y = 0; y < h; y++) {
      grid[y * w + x] = d[y];
    }
  }
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      f[x] = grid[y * w + x];
    }
    _transform1d(f, w, d, v, z);
    for (var x = 0; x < w; x++) {
      grid[y * w + x] = d[x];
    }
  }
}

void _transform1d(
  Float64List f,
  int n,
  Float64List d,
  Int32List v,
  Float64List z,
) {
  var k = 0;
  v[0] = 0;
  z[0] = -double.infinity;
  z[1] = double.infinity;
  for (var q = 1; q < n; q++) {
    var s = ((f[q] + q * q) - (f[v[k]] + v[k] * v[k])) / (2.0 * q - 2.0 * v[k]);
    while (s <= z[k]) {
      k--;
      s = ((f[q] + q * q) - (f[v[k]] + v[k] * v[k])) / (2.0 * q - 2.0 * v[k]);
    }
    k++;
    v[k] = q;
    z[k] = s;
    z[k + 1] = double.infinity;
  }
  k = 0;
  for (var q = 0; q < n; q++) {
    while (z[k + 1] < q) {
      k++;
    }
    final dq = q - v[k];
    d[q] = dq * dq + f[v[k]];
  }
}

/// One run placed in a [TextAtlas]: its page, where on it, and its size.
///
/// Handed back to [TextAtlas.release] when its label changes or goes; a page
/// none of whose entries are held is reused from empty.
final class TextAtlasEntry {
  TextAtlasEntry._(
    this._page,
    this._key,
    this.x,
    this.y,
    this.width,
    this.height,
    this.baseline,
    this.direction,
  );

  final _AtlasPage _page;

  /// The text and style it was made from: the atlas's key for it.
  final (String, TextNodeStyle, TextDirection3D) _key;

  /// The text it was made from.
  String get text => _key.$1;

  /// The style it was set in.
  TextNodeStyle get style => _key.$2;

  /// Its texels' top-left on the page.
  final int x, y;

  /// Its size in texels, the field's padding included.
  final int width, height;

  /// Texels from its top to the first line's baseline, padding included.
  final double baseline;

  /// The direction it was laid out in, resolved.
  final TextDirection3D direction;

  int _holds = 0;

  /// The page's texture.
  TextureHandle get texture => _page.texture;

  /// Its rectangle on the page as texture coordinates: left, top, right,
  /// bottom.
  Vector4 get uv {
    final s = _page.size.toDouble();
    return Vector4(x / s, y / s, (x + width) / s, (y + height) / s);
  }
}

/// Distance fields of text, packed onto square pages shared by every label
/// drawn from them, made by an injected [rasterizer].
///
/// An entry is kept while a label holds it and shared by labels of the same
/// text and style. Pages are packed in shelves; a page whose entries are all
/// let go starts again from empty, so a readout that changes every frame
/// cycles through its page rather than growing without end.
final class TextAtlas {
  /// An atlas on [device], drawing through [rasterizer] onto pages [pageSize]
  /// texels square, each field padded by [spread] texels.
  TextAtlas({
    required this.device,
    required this.rasterizer,
    this.pageSize = 1024,
    this.spread = 8,
  });

  /// Where the pages live.
  final GraphicsDevice device;

  /// Draws the runs.
  final TextRasterizer rasterizer;

  /// Texels to a side of every page.
  final int pageSize;

  /// How far the field reaches past the ink, in texels; the edge is
  /// reconstructed to within a texel up to this many magnified.
  final int spread;

  final List<_AtlasPage> _pages = <_AtlasPage>[];
  final Map<(String, TextNodeStyle, TextDirection3D), TextAtlasEntry> _entries =
      <(String, TextNodeStyle, TextDirection3D), TextAtlasEntry>{};

  /// How many pages there are.
  int get pageCount => _pages.length;

  /// How many entries are held.
  int get entryCount => _entries.length;

  /// The entry for [text] in [style], read [direction]: the one already
  /// made, or a new one drawn and packed. Held once more either way; give
  /// it back with [release].
  TextAtlasEntry acquire(
    String text,
    TextNodeStyle style, {
    TextDirection3D direction = TextDirection3D.auto,
  }) {
    final resolved = direction.resolve(text);
    final key = (text, style, resolved);
    final known = _entries[key];
    if (known != null) {
      known._holds++;
      return known;
    }
    final raster = rasterizer.rasterize(
      TextRasterRequest(text: text, style: style, direction: resolved),
    );
    if (raster is! RasterizedText) {
      throw StateError(
        'This atlas\'s rasteriser answers later; fill it with load (and a '
        'label with TextNode.load) instead of acquire.',
      );
    }
    return _pack(key, raster);
  }

  /// [acquire] for a rasteriser that may answer later: the entry once the
  /// run is drawn and packed, or at once when it is already there.
  Future<TextAtlasEntry> load(
    String text,
    TextNodeStyle style, {
    TextDirection3D direction = TextDirection3D.auto,
  }) async {
    final resolved = direction.resolve(text);
    final key = (text, style, resolved);
    final known = _entries[key];
    if (known != null) {
      known._holds++;
      return known;
    }
    final raster = await rasterizer.rasterize(
      TextRasterRequest(text: text, style: style, direction: resolved),
    );
    // Another load of the same run may have finished while this one waited.
    final raced = _entries[key];
    if (raced != null) {
      raced._holds++;
      return raced;
    }
    return _pack(key, raster);
  }

  TextAtlasEntry _pack(
    (String, TextNodeStyle, TextDirection3D) key,
    RasterizedText raster,
  ) {
    final resolved = key.$3;
    final field = signedDistanceField(
      raster.coverage,
      raster.width,
      raster.height,
      spread: spread,
    );
    final w = raster.width + spread * 2, h = raster.height + spread * 2;
    if (w > pageSize || h > pageSize) {
      throw ArgumentError(
        'A label of $w by $h texels does not fit a $pageSize page; set it '
        'smaller (TextNodeStyle.fontSize) or on more lines.',
      );
    }
    final page = _pageWithRoom(w, h);
    final spot = page.place(w, h)!;
    page.blit(field, spot.$1, spot.$2, w, h);
    page.upload(device);
    final entry = TextAtlasEntry._(
      page,
      key,
      spot.$1,
      spot.$2,
      w,
      h,
      raster.baseline + spread,
      resolved,
    ).._holds = 1;
    page.live++;
    _entries[key] = entry;
    return entry;
  }

  /// Lets go of one hold on [entry]; the last one frees its room.
  void release(TextAtlasEntry entry) {
    if (entry._holds <= 0) return;
    entry._holds--;
    if (entry._holds > 0) return;
    _entries.remove(entry._key);
    final page = entry._page;
    page.live--;
    if (page.live == 0) page.reset();
  }

  _AtlasPage _pageWithRoom(int w, int h) {
    for (final page in _pages) {
      if (page.fits(w, h)) return page;
    }
    final page = _AtlasPage(device, pageSize);
    _pages.add(page);
    return page;
  }
}

/// A page: its texture, a copy of its texels, and the shelves packed so far.
final class _AtlasPage {
  _AtlasPage(GraphicsDevice device, this.size)
    : texels = Uint8List(size * size * 4) {
    _clear();
    texture = device.createTextureFromPixels(
      width: size,
      height: size,
      format: TextureFormat.r8g8b8a8UNormInt,
      pixels: ByteData.sublistView(texels),
    );
  }

  final int size;

  /// White everywhere, the field in alpha: the card's colour is its
  /// material's, and white leaves it as it is.
  final Uint8List texels;
  late final TextureHandle texture;
  int live = 0;

  /// Shelves: each a top, a height and how far along it is filled.
  final List<(int top, int height, int filled)> _shelves = <(int, int, int)>[];
  int _nextTop = 0;
  bool _dirty = false;

  void _clear() {
    for (var i = 0; i < texels.length; i += 4) {
      texels[i] = 255;
      texels[i + 1] = 255;
      texels[i + 2] = 255;
      texels[i + 3] = 0;
    }
  }

  bool fits(int w, int h) {
    for (final (_, height, filled) in _shelves) {
      if (h <= height && filled + w <= size) return true;
    }
    return _nextTop + h <= size && w <= size;
  }

  (int, int)? place(int w, int h) {
    for (var i = 0; i < _shelves.length; i++) {
      final (top, height, filled) = _shelves[i];
      if (h <= height && filled + w <= size) {
        _shelves[i] = (top, height, filled + w);
        return (filled, top);
      }
    }
    if (_nextTop + h > size) return null;
    final top = _nextTop;
    _shelves.add((top, h, w));
    _nextTop += h;
    return (0, top);
  }

  void blit(Uint8List field, int x, int y, int w, int h) {
    for (var row = 0; row < h; row++) {
      final dst = ((y + row) * size + x) * 4;
      final src = row * w;
      for (var col = 0; col < w; col++) {
        texels[dst + col * 4 + 3] = field[src + col];
      }
    }
    _dirty = true;
  }

  void upload(GraphicsDevice device) {
    if (!_dirty) return;
    _dirty = false;
    // The whole page, which every backend writes the same way; a label is
    // drawn once, so a page written once per new label is cheap.
    unawaited(device.overwriteTexture(texture, ByteData.sublistView(texels)));
  }

  void reset() {
    _shelves.clear();
    _nextTop = 0;
    _clear();
    _dirty = false;
  }
}
