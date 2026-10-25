// The editor's picture split into panes: which pane a pointer is in, and the
// ray a flat pane's click is traced along.
import 'package:flutter3d_editor_core/flutter3d_editor_core.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  group('layouts', () {
    test('every layout tiles the picture exactly once', () {
      for (final layout in ViewportLayout.values) {
        final area = layout.rects.fold<double>(
          0.0,
          (double sum, PaneRect r) => sum + r.width * r.height,
        );
        expect(area, closeTo(1.0, 1e-12), reason: '$layout');
        expect(layout.angles, hasLength(layout.paneCount), reason: '$layout');
        for (final r in layout.rects) {
          expect(r.x + r.width, lessThanOrEqualTo(1.0), reason: '$layout');
          expect(r.y + r.height, lessThanOrEqualTo(1.0), reason: '$layout');
        }
      }
    });

    test('the four-pane layout has a plan, two elevations and the picture', () {
      expect(ViewportLayout.quad.angles.toSet(), ViewAngle.values.toSet());
    });

    test('stepping wraps back to one pane', () {
      final viewports = EditorViewports();
      final seen = <ViewportLayout>[
        for (var i = 0; i < ViewportLayout.values.length; i++)
          viewports.stepLayout(),
      ];
      expect(seen.last, ViewportLayout.single);
      expect(seen.toSet(), ViewportLayout.values.toSet());
    });

    test(
      'a flat pane keeps where it was looking across a change of layout',
      () {
        final viewports = EditorViewports(layout: ViewportLayout.quad);
        viewports.panes[0].frame(Vector3(10.0, 0.0, -4.0), span: 8.0);
        viewports
          ..layout = ViewportLayout.single
          ..layout = ViewportLayout.quad;
        expect(viewports.panes[0].angle, ViewAngle.top);
        expect(viewports.panes[0].center, Vector3(10.0, 0.0, -4.0));
        expect(viewports.panes[0].span, 8.0);
      },
    );

    test('the open sets keep their wire names', () {
      expect(ViewAngle.values.map((ViewAngle a) => a.name), <String>[
        'perspective',
        'top',
        'front',
        'side',
      ]);
      expect(ViewportLayout.values.map((ViewportLayout l) => l.name), <String>[
        'single',
        'sideBySide',
        'stacked',
        'quad',
      ]);
      for (final angle in ViewAngle.values) {
        expect(ViewAngle.byName(angle.name), same(angle));
        expect(angle.toString(), 'ViewAngle.${angle.name}');
      }
      for (final layout in ViewportLayout.values) {
        expect(ViewportLayout.byName(layout.name), same(layout));
      }
      expect(ViewAngle.byName('below'), isNull);
    });
  });

  group('panes under a pointer', () {
    test('one pane is the whole picture', () {
      final hit = EditorViewports().local(
        Vector2(30.0, 70.0),
        Vector2(100.0, 100.0),
      )!;
      expect(hit.pane, 0);
      expect(hit.at, Vector2(30.0, 70.0));
      expect(hit.size, Vector2(100.0, 100.0));
    });

    test('four panes answer the quarter and the place in it', () {
      final viewports = EditorViewports(layout: ViewportLayout.quad);
      final hit = viewports.local(
        Vector2(600.0, 150.0),
        Vector2(800.0, 400.0),
      )!;
      expect(hit.pane, 1);
      expect(hit.size, Vector2(400.0, 200.0));
      expect(hit.at.x, closeTo(200.0, 1e-9));
      expect(hit.at.y, closeTo(150.0, 1e-9));
      expect(viewports.paneAt(0.25, 0.75), 2);
      expect(viewports.paneAt(0.75, 0.75), 3);
    });

    test(
      'a point on a divide is in exactly one pane, the far edge included',
      () {
        final viewports = EditorViewports(layout: ViewportLayout.sideBySide);
        expect(viewports.paneAt(0.5, 0.5), 1);
        expect(viewports.paneAt(1.0, 1.0), 1);
        expect(viewports.paneAt(0.0, 0.0), 0);
        expect(viewports.paneAt(1.01, 0.5), isNull);
      },
    );

    test('a press makes its pane the active one; a move does not', () {
      final viewports = EditorViewports(layout: ViewportLayout.quad);
      final size = Vector2(100.0, 100.0);
      viewports.local(Vector2(90.0, 90.0), size);
      expect(viewports.active, 0);
      viewports.press(Vector2(90.0, 90.0), size);
      expect(viewports.active, 3);
      viewports.layout = ViewportLayout.stacked;
      expect(viewports.active, 0, reason: 'pane 3 is not shown any more');
    });
  });

  group('flat panes', () {
    test('a plan traces every click straight down from above the pixel', () {
      final pane = ViewportPane(angle: ViewAngle.top, span: 20.0);
      final size = Vector2(200.0, 100.0);
      final middle = pane.flatRay(Vector2(100.0, 50.0), size);
      expect(middle.along, Vector3(0.0, -1.0, 0.0));
      expect(middle.from.x, closeTo(0.0, 1e-9));
      expect(middle.from.z, closeTo(0.0, 1e-9));
      expect(middle.from.y, greaterThan(100.0));

      // 20 m over 100 px is 0.2 m a pixel: the right edge is 20 m east, the
      // top edge 10 m north (−Z, the top of a plan).
      final corner = pane.flatRay(Vector2(200.0, 0.0), size);
      expect(corner.along, Vector3(0.0, -1.0, 0.0));
      expect(corner.from.x, closeTo(20.0, 1e-9));
      expect(corner.from.z, closeTo(-10.0, 1e-9));
    });

    test('the elevations look along −Z and −X with the world up the pane', () {
      final front = ViewportPane(angle: ViewAngle.front, span: 10.0);
      final up = front.flatRay(Vector2(50.0, 0.0), Vector2(100.0, 100.0));
      expect(up.along, Vector3(0.0, 0.0, -1.0));
      expect(up.from.y, closeTo(5.0, 1e-9));

      final side = ViewportPane(angle: ViewAngle.side, span: 10.0);
      final right = side.flatRay(Vector2(100.0, 50.0), Vector2(100.0, 100.0));
      expect(right.along, Vector3(-1.0, 0.0, 0.0));
      // Looking along −X, the pane's right is −Z.
      expect(right.from.z, closeTo(-5.0, 1e-9));
    });

    test('a ray from a flat pane hits what is drawn under the pixel', () {
      final pane = ViewportPane(angle: ViewAngle.top, span: 20.0);
      final size = Vector2(100.0, 100.0);
      // A crate 3 m east of the middle: 15 px right of centre at 0.2 m/px.
      final ray = pane.flatRay(Vector2(65.0, 50.0), size);
      final hit = Picking.hit(
        Vector3(2.5, 0.0, -0.5),
        Vector3(3.5, 1.0, 0.5),
        ray.from,
        ray.along,
      );
      expect(hit, isNotNull);
      final missed = pane.flatRay(Vector2(50.0, 50.0), size);
      expect(
        Picking.hit(
          Vector3(2.5, 0.0, -0.5),
          Vector3(3.5, 1.0, 0.5),
          missed.from,
          missed.along,
        ),
        isNull,
      );
    });

    test('a pan keeps what was under the pointer under it', () {
      final pane = ViewportPane(angle: ViewAngle.top, span: 10.0);
      final size = Vector2(100.0, 100.0);
      final before = pane.flatRay(Vector2(30.0, 40.0), size).from;
      pane.pan(Vector2(20.0, -10.0), size.y);
      final after = pane.flatRay(Vector2(50.0, 30.0), size).from;
      expect((after - before).length, closeTo(0.0, 1e-9));
    });

    test('a zoom about the pointer holds that point and clamps', () {
      final pane = ViewportPane(angle: ViewAngle.front, span: 10.0);
      final size = Vector2(100.0, 100.0);
      final at = Vector2(80.0, 20.0);
      final before = pane.flatRay(at, size).from;
      pane.zoom(0.5, at: at, size: size);
      expect(pane.span, 5.0);
      expect((pane.flatRay(at, size).from - before).length, closeTo(0, 1e-9));
      pane.zoom(1e-9, size: size);
      expect(pane.span, ViewportPane.minSpan);
    });

    test('framing moves the flat panes and leaves the picture alone', () {
      final viewports = EditorViewports(layout: ViewportLayout.quad)
        ..frameAll(Vector3(1.0, 2.0, 3.0), span: 6.0);
      for (final pane in viewports.shown) {
        if (pane.angle.isFlat) {
          expect(pane.center, Vector3(1.0, 2.0, 3.0));
          expect(pane.span, 6.0);
        } else {
          expect(pane.center, Vector3.zero());
        }
      }
      expect(viewports.showsPerspective, isTrue);
      expect(ViewportPane.far, greaterThan(ViewportPane.standOff));
    });
  });
}
