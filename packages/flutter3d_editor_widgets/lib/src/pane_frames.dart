/// The frames over a picture cut into panes: the line between two panes, an
/// edge round the one being worked in, and each pane's name in its corner.
///
/// **Over the picture, not around it.** The panes are rectangles of one
/// frame the renderer draws (a view each, into its part of one target), so
/// the picture underneath is a single widget and this only marks where its
/// parts meet. Laid out as boxes of the picture's own size, the panes would
/// be a second set of numbers for where each view is, and the first resize
/// that rounded one of them differently would put a line through a pane.
///
/// **Plain rectangles, no layout type.** What a layout is lives in
/// `flutter3d_editor_core`, which this package does not depend on; a caller
/// hands over each pane's rectangle as fractions of the picture, top-left
/// first, and its name.
library;

import 'package:flutter/material.dart';

/// [child], with the panes [panes] marks drawn over it.
final class PaneFrames extends StatelessWidget {
  /// Frames for [panes] (fractions of [child], from its top left) named by
  /// [labels], with pane [active] edged.
  const PaneFrames({
    super.key,
    required this.panes,
    required this.labels,
    required this.active,
    required this.child,
    this.onLabelTap,
  });

  /// Each pane's rectangle, as fractions of [child] from its top left.
  final List<Rect> panes;

  /// What each pane of [panes] is called: drawn in its top-left corner. A
  /// pane past the end of this list goes unnamed.
  final List<String> labels;

  /// Which pane is edged, as the one the pointer last went down in.
  final int active;

  /// Called with a pane's index when its name is tapped, as a way to step
  /// what that pane looks at. Null leaves the names as text.
  final ValueChanged<int>? onLabelTap;

  /// The picture.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // One pane is the picture as it always was: nothing to divide or edge.
    if (panes.length < 2) return child;
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final size = constraints.biggest;
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            child,
            IgnorePointer(
              child: CustomPaint(
                painter: _Frames(
                  panes: panes,
                  active: active,
                  divider: scheme.outlineVariant,
                  edge: scheme.primary,
                ),
              ),
            ),
            for (var i = 0; i < panes.length && i < labels.length; i++)
              Positioned(
                left: panes[i].left * size.width + 6.0,
                top: panes[i].top * size.height + 4.0,
                child: _Label(
                  said: labels[i],
                  active: i == active,
                  onTap: onLabelTap == null ? null : () => onLabelTap!(i),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// A pane's name, in its corner.
final class _Label extends StatelessWidget {
  const _Label({required this.said, required this.active, this.onTap});

  final String said;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Text(
      said,
      style: TextStyle(
        fontSize: 11,
        color: active ? scheme.primary : scheme.onSurfaceVariant,
      ),
    );
    final onTap = this.onTap;
    return Material(
      color: scheme.surface.withValues(alpha: 0.6),
      borderRadius: BorderRadius.circular(3.0),
      child: onTap == null
          ? Padding(padding: _padding, child: text)
          : InkWell(
              onTap: onTap,
              child: Padding(padding: _padding, child: text),
            ),
    );
  }

  static const EdgeInsets _padding = EdgeInsets.symmetric(
    horizontal: 5.0,
    vertical: 2.0,
  );
}

/// The lines between panes and the edge round the active one.
final class _Frames extends CustomPainter {
  _Frames({
    required this.panes,
    required this.active,
    required this.divider,
    required this.edge,
  });

  final List<Rect> panes;
  final int active;
  final Color divider;
  final Color edge;

  @override
  void paint(Canvas canvas, Size size) {
    Rect inPixels(Rect r) => Rect.fromLTWH(
      r.left * size.width,
      r.top * size.height,
      r.width * size.width,
      r.height * size.height,
    );
    final line = Paint()
      ..color = divider
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;
    for (final pane in panes) {
      canvas.drawRect(inPixels(pane), line);
    }
    if (active >= 0 && active < panes.length) {
      canvas.drawRect(
        inPixels(panes[active]).deflate(1.0),
        Paint()
          ..color = edge
          ..strokeWidth = 2.0
          ..style = PaintingStyle.stroke,
      );
    }
  }

  @override
  bool shouldRepaint(_Frames old) =>
      old.active != active ||
      old.divider != divider ||
      old.edge != edge ||
      !_same(old.panes, panes);

  static bool _same(List<Rect> a, List<Rect> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
