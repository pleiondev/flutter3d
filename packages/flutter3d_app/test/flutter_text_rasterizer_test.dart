/// A label is set by the platform's text engine.
///
/// `FlutterTextRasterizer` is the `TextRasterizer` an app hands a
/// `TextAtlas`: a paragraph laid out and drawn by `dart:ui`, read back as
/// coverage. The test font draws every glyph as an em square, which is what
/// makes the widths and the alignment below countable.
library;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter_test/flutter_test.dart';

const TextNodeStyle _style = TextNodeStyle(fontSize: 32.0);

/// The mean column of the ink in rows [top] to [bottom] of [run].
double _inkColumn(RasterizedText run, int top, int bottom) {
  var sum = 0.0;
  var weight = 0.0;
  for (var y = top; y < bottom; y++) {
    for (var x = 0; x < run.width; x++) {
      final c = run.coverage[y * run.width + x];
      sum += c * x;
      weight += c;
    }
  }
  return weight == 0.0 ? -1.0 : sum / weight;
}

/// How many pixels of [run] are fully inside the ink.
int _solid(RasterizedText run) => run.coverage.where((c) => c == 255).length;

void main() {
  const rasterizer = FlutterTextRasterizer();

  test('a run comes back as ink, an em a glyph, with its baseline', () async {
    // Mutation: read the red channel instead of alpha, or skip the paint;
    // the coverage is then empty.
    final run = await rasterizer.rasterize('Hi', _style, TextDirection3D.ltr);
    const margin = 4; // an eighth of 32
    expect(run.width, 2 * 32 + 2 * margin);
    expect(_solid(run), greaterThan(2 * 32 * 20));
    expect(run.baseline, greaterThan(margin));
    expect(run.baseline, lessThan(run.height - margin));
  });

  test('a line breaks at a newline and nowhere else', () async {
    final one = await rasterizer.rasterize('ab', _style, TextDirection3D.ltr);
    final two = await rasterizer.rasterize(
      'ab\nab',
      _style,
      TextDirection3D.ltr,
    );
    expect(two.width, one.width);
    // Lines are `lineHeight` ems apart: 1.2 × 32.
    expect(two.height - one.height, closeTo(1.2 * 32, 1.0));
  });

  test('right to left sets a short line against the right edge', () async {
    // Mutation: always lay the paragraph out left to right; the short line
    // then sits at the left in both.
    final ltr = await rasterizer.rasterize(
      'a\naaa',
      _style,
      TextDirection3D.ltr,
    );
    final rtl = await rasterizer.rasterize(
      'a\naaa',
      _style,
      TextDirection3D.rtl,
    );
    expect(rtl.width, ltr.width);
    final firstLine = ltr.baseline.floor();
    expect(_inkColumn(ltr, 0, firstLine), lessThan(ltr.width / 2));
    expect(_inkColumn(rtl, 0, firstLine), greaterThan(rtl.width / 2));
  });

  test('a label fills its atlas through load', () async {
    final device = CpuDevice(
      width: 8,
      height: 8,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    final atlas = TextAtlas(device: device, rasterizer: rasterizer);
    final label = await TextNode.load(
      atlas: atlas,
      text: 'Gearbox',
      style: _style,
    );
    expect(label.text, 'Gearbox');
    expect(atlas.entryCount, 1);
    expect(atlas.pageCount, 1);
    // The engine's synchronous path names the asynchronous one.
    expect(
      () => atlas.acquire('Shaft', _style),
      throwsA(
        isA<StateError>().having((e) => e.message, 'message', contains('load')),
      ),
    );
  });
}
