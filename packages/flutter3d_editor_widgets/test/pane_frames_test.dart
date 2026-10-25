/// `PaneFrames`: one pane is the picture alone; more name each pane in its
/// corner, and a tap on a name says which pane.
///
///     flutter test test/pane_frames_test.dart
library;

import 'package:flutter/material.dart';
import 'package:flutter3d_editor_widgets/flutter3d_editor_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const List<Rect> _quad = <Rect>[
  Rect.fromLTWH(0.0, 0.0, 0.5, 0.5),
  Rect.fromLTWH(0.5, 0.0, 0.5, 0.5),
  Rect.fromLTWH(0.0, 0.5, 0.5, 0.5),
  Rect.fromLTWH(0.5, 0.5, 0.5, 0.5),
];

Widget _host(Widget frames) => MaterialApp(
  home: Scaffold(
    body: Center(child: SizedBox(width: 400, height: 300, child: frames)),
  ),
);

void main() {
  testWidgets('one pane is the picture and nothing over it', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const PaneFrames(
          panes: <Rect>[Rect.fromLTWH(0.0, 0.0, 1.0, 1.0)],
          labels: <String>['perspective'],
          active: 0,
          child: ColoredBox(key: Key('picture'), color: Colors.black),
        ),
      ),
    );
    expect(find.byKey(const Key('picture')), findsOneWidget);
    // Mutation: drop the early return. A single pane would wear a label and
    // an edge the editor never had.
    expect(find.text('perspective'), findsNothing);
  });

  testWidgets('four panes each wear their name in their own corner', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const PaneFrames(
          panes: _quad,
          labels: <String>['top', 'perspective', 'front', 'side'],
          active: 1,
          child: ColoredBox(color: Colors.black),
        ),
      ),
    );
    final picture = tester.getTopLeft(find.byType(PaneFrames));
    final side = tester.getTopLeft(find.text('side'));
    // The fourth pane starts at (200, 150) of a 400 by 300 picture.
    expect(side.dx - picture.dx, greaterThanOrEqualTo(200.0));
    expect(side.dy - picture.dy, greaterThanOrEqualTo(150.0));
    final top = tester.getTopLeft(find.text('top'));
    expect(top.dx - picture.dx, lessThan(200.0));
    expect(top.dy - picture.dy, lessThan(150.0));
  });

  testWidgets('a tap on a name says which pane, and the picture still hears '
      'the rest', (WidgetTester tester) async {
    final tapped = <int>[];
    var pictureTaps = 0;
    await tester.pumpWidget(
      _host(
        PaneFrames(
          panes: _quad,
          labels: const <String>['top', 'perspective', 'front', 'side'],
          active: 0,
          onLabelTap: tapped.add,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => pictureTaps++,
            child: const ColoredBox(color: Colors.black),
          ),
        ),
      ),
    );
    await tester.tap(find.text('front'));
    expect(tapped, <int>[2]);

    // The middle of the fourth pane, away from its label: the frames are
    // drawn over the picture and must not take its pointer.
    final picture = tester.getTopLeft(find.byType(PaneFrames));
    await tester.tapAt(picture + const Offset(300.0, 225.0));
    expect(pictureTaps, 1);
    expect(tapped, <int>[2]);
  });
}
