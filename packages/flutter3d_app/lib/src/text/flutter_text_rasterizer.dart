import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter3d/flutter3d.dart';

/// The platform's text engine as a [TextRasterizer]: a `TextNode`'s label
/// shaped, bidi-ordered and drawn by `dart:ui`, with the fonts the app has.
///
/// **Answers later**, as `Image.toByteData` does, so the atlas is filled
/// through `TextAtlas.load` and a label through `TextNode.load` or
/// `TextNode.setText`; `TextAtlas.acquire` and the `text` setter refuse it by
/// name.
///
/// **One paragraph a run, broken only at `\n`.** It is laid out unbounded,
/// so a line is as wide as its text, and right-to-left text is aligned to
/// the right of the widest line, as the platform sets a paragraph that reads
/// that way. The ink is drawn white and the coverage is its alpha.
///
/// **A margin of an eighth of an em** round the paragraph's box, because
/// ink can leave it: an italic's overhang, a stacked accent above the
/// ascent. The baseline it reports counts the margin.
///
/// ```dart
/// final atlas = TextAtlas(
///   device: device,
///   rasterizer: const FlutterTextRasterizer(),
/// );
/// final label = await TextNode.load(atlas: atlas, text: 'Gearbox');
/// ```
final class FlutterTextRasterizer extends TextRasterizer {
  /// A rasteriser over `dart:ui`; it keeps nothing between runs.
  const FlutterTextRasterizer();

  /// The largest raster a run is drawn at, a side; a longer run is cut off
  /// at it rather than asking for a texture no device has.
  static const int maxSide = 4096;

  @override
  Future<RasterizedText> rasterize(TextRasterRequest request) async {
    final TextRasterRequest(:text, :style, :direction) = request;
    final rtl = direction == TextDirection3D.rtl;
    final weight =
        ui.FontWeight.values[(style.fontWeight / 100).round().clamp(1, 9) - 1];
    final builder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              textDirection: rtl ? ui.TextDirection.rtl : ui.TextDirection.ltr,
            ),
          )
          ..pushStyle(
            ui.TextStyle(
              color: const ui.Color(0xFFFFFFFF),
              fontFamily: style.fontFamily,
              fontSize: style.fontSize,
              height: style.lineHeight,
              fontWeight: weight,
              fontStyle: style.italic
                  ? ui.FontStyle.italic
                  : ui.FontStyle.normal,
            ),
          )
          ..addText(text);
    final paragraph = builder.build()
      ..layout(const ui.ParagraphConstraints(width: double.infinity));
    // Laid out again at the widest line, so a right-to-left run is aligned
    // to its own right edge and not to infinity's.
    final lineWidth = paragraph.maxIntrinsicWidth.ceilToDouble();
    paragraph.layout(ui.ParagraphConstraints(width: lineWidth));

    final margin = (style.fontSize / 8).ceil();
    final width = (lineWidth.toInt() + 2 * margin).clamp(1, maxSide);
    final height = (paragraph.height.ceil() + 2 * margin).clamp(1, maxSide);
    final recorder = ui.PictureRecorder();
    ui.Canvas(
      recorder,
    ).drawParagraph(paragraph, ui.Offset(margin.toDouble(), margin.toDouble()));
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    picture.dispose();
    final ByteData? bytes;
    try {
      bytes = await image.toByteData();
    } finally {
      image.dispose();
    }
    if (bytes == null) {
      throw StateError(
        'The platform drew the run "$text" and gave none of its pixels back.',
      );
    }
    final rgba = bytes.buffer.asUint8List(
      bytes.offsetInBytes,
      bytes.lengthInBytes,
    );
    final coverage = Uint8List(width * height);
    for (var i = 0; i < coverage.length; i++) {
      coverage[i] = rgba[i * 4 + 3];
    }
    final baseline = paragraph.alphabeticBaseline + margin;
    paragraph.dispose();
    return RasterizedText(
      width: width,
      height: height,
      coverage: coverage,
      baseline: baseline,
    );
  }
}
