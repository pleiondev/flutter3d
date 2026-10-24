/// An orthographic view fitted to its window five ways, at a pixel size,
/// zoomed and moved — `A4`.
///
///     dart test test/engine/orthographic_fit_test.dart
///
/// What each mode promises is what a corner of the box it was given lands
/// on in NDC: `±1` on the axis it fits, inside or outside on the other.
library;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// Where the eye-space point ([x], [y]) in front of the camera lands in NDC
/// for [projection] drawn into [request].
Vector2 _ndc(
  Projection projection,
  ProjectionRequest request,
  double x,
  double y,
) {
  final clip = projection.toMatrix(request).transform(Vector4(x, y, -1.0, 1.0));
  return Vector2(clip.x / clip.w, clip.y / clip.w);
}

void main() {
  const wide = ProjectionRequest(aspect: 2.0);
  const tall = ProjectionRequest(aspect: 0.5);

  test('the default still fits the height, the width following the aspect', () {
    const lens = OrthographicProjection(height: 4.0);
    expect(lens.fit, OrthographicFit.height);
    final corner = _ndc(lens, wide, 4.0, 2.0);
    expect(corner.x, closeTo(1.0, 1e-9));
    expect(corner.y, closeTo(1.0, 1e-9));
  });

  test('fitWidth keeps the width at any aspect', () {
    const lens = OrthographicProjection.fitWidth(width: 6.0);
    for (final request in const [wide, tall]) {
      final edge = _ndc(lens, request, 3.0, 0.0);
      expect(edge.x, closeTo(1.0, 1e-9));
    }
    // The height follows: at aspect 0.5 a width of six is twelve tall.
    expect(_ndc(lens, tall, 0.0, 6.0).y, closeTo(1.0, 1e-9));
  });

  test('contain shows the whole box, cover fills the window with it', () {
    const contain = OrthographicProjection.contain(width: 4.0, height: 4.0);
    const cover = OrthographicProjection.cover(width: 4.0, height: 4.0);
    for (final request in const [wide, tall]) {
      final inside = _ndc(contain, request, 2.0, 2.0);
      expect(inside.x.abs(), lessThanOrEqualTo(1.0 + 1e-9));
      expect(inside.y.abs(), lessThanOrEqualTo(1.0 + 1e-9));
      expect(
        inside.x.abs() > 1.0 - 1e-9 || inside.y.abs() > 1.0 - 1e-9,
        isTrue,
        reason: 'one side of the box touches the window',
      );
      final outside = _ndc(cover, request, 2.0, 2.0);
      expect(outside.x.abs(), greaterThanOrEqualTo(1.0 - 1e-9));
      expect(outside.y.abs(), greaterThanOrEqualTo(1.0 - 1e-9));
      expect(
        outside.x.abs() < 1.0 + 1e-9 || outside.y.abs() < 1.0 + 1e-9,
        isTrue,
        reason: 'one side of the box meets the window',
      );
    }
  });

  test('stretch maps the box onto the window whatever its shape', () {
    const lens = OrthographicProjection.stretch(width: 3.0, height: 5.0);
    for (final request in const [wide, tall]) {
      final corner = _ndc(lens, request, 1.5, 2.5);
      expect(corner.x, closeTo(1.0, 1e-9));
      expect(corner.y, closeTo(1.0, 1e-9));
    }
  });

  test('a pixel size holds across window sizes', () {
    const lens = OrthographicProjection.pixelPerfect(pixelsPerUnit: 32.0);
    for (final size in const [(640, 480), (1280, 720), (333, 999)]) {
      final request = ProjectionRequest.size(size.$1, size.$2);
      // One world unit to the right of the middle is 32 pixels to the right
      // (the matrix is single precision):
      // NDC spans the width in two units.
      final step = _ndc(lens, request, 1.0, 1.0);
      expect(step.x * size.$1 / 2.0, closeTo(32.0, 1e-4));
      expect(step.y * size.$2 / 2.0, closeTo(32.0, 1e-4));
      expect(lens.viewHeightFor(request), closeTo(size.$2 / 32.0, 1e-9));
      expect(lens.viewWidthFor(request), closeTo(size.$1 / 32.0, 1e-9));
    }
  });

  test('a pixel size with no pixels to count falls back to the fit', () {
    const lens = OrthographicProjection(height: 4.0, pixelsPerUnit: 32.0);
    expect(lens.viewHeightFor(wide), 4.0);
    expect(_ndc(lens, wide, 0.0, 2.0).y, closeTo(1.0, 1e-9));
  });

  test('zoom shrinks the view and offset moves its middle', () {
    const lens = OrthographicProjection(
      height: 4.0,
      zoom: 2.0,
      offsetX: 1.0,
      offsetY: -0.5,
    );
    // Zoomed twice, the view is two tall; its middle is at (1, -0.5).
    expect(lens.viewHeightFor(wide), closeTo(2.0, 1e-9));
    final middle = _ndc(lens, wide, 1.0, -0.5);
    expect(middle.x, closeTo(0.0, 1e-9));
    expect(middle.y, closeTo(0.0, 1e-9));
    final top = _ndc(lens, wide, 1.0, 0.5);
    expect(top.y, closeTo(1.0, 1e-9));
  });

  test('copyWith carries the new fields', () {
    const lens = OrthographicProjection.cover(width: 2.0, height: 3.0);
    final moved = lens.copyWith(zoom: 3.0, offsetX: 2.0);
    expect(moved.fit, OrthographicFit.cover);
    expect(moved.width, 2.0);
    expect(moved.height, 3.0);
    expect(moved.zoom, 3.0);
    expect(moved.offsetX, 2.0);
    expect(moved.offsetY, 0.0);
  });

  test('a fit that needs a width says so when there is none', () {
    const lens = OrthographicProjection(fit: OrthographicFit.contain);
    expect(() => lens.toMatrix(wide), throwsArgumentError);
    const zoomless = OrthographicProjection(zoom: 0.0);
    expect(() => zoomless.toMatrix(wide), throwsArgumentError);
  });
}
