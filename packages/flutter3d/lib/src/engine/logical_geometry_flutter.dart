/// The crossings between Flutter's `Offset`, `Size` and `Rect` and the
/// engine's [LogicalPoint], [LogicalSize] and [LogicalRect].
///
/// Decision F4 of `tasks/1.0-audits/55-without-flutter-inventory.md`: a
/// package that is not a widget speaks logical pixels in the foundation's
/// types, and a widget that has a Flutter value hands it over here, as
/// `linear_color_flutter.dart` does for a colour. Every crossing is exact:
/// the same doubles go across.
library;

import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show LogicalPoint, LogicalRect, LogicalSize;

/// A Flutter [Offset] as the engine's point.
extension OffsetToLogical on Offset {
  /// This offset as a [LogicalPoint], for a widget passing a tap's position
  /// or a drag's delta into a package that is not a widget.
  LogicalPoint toLogicalPoint() => LogicalPoint(dx, dy);
}

/// The engine's point as a Flutter [Offset].
extension LogicalPointToFlutter on LogicalPoint {
  /// This point as an [Offset], for a widget placing something where the
  /// engine said.
  Offset toOffset() => Offset(x, y);
}

/// A Flutter [Size] as the engine's size.
extension SizeToLogical on Size {
  /// This size as a [LogicalSize].
  LogicalSize toLogicalSize() => LogicalSize(width, height);
}

/// The engine's size as a Flutter [Size].
extension LogicalSizeToFlutter on LogicalSize {
  /// This size as a [Size].
  Size toSize() => Size(width, height);
}

/// A Flutter [Rect] as the engine's rectangle.
extension RectToLogical on Rect {
  /// This rectangle as a [LogicalRect].
  LogicalRect toLogicalRect() => LogicalRect.fromLTRB(left, top, right, bottom);
}

/// The engine's rectangle as a Flutter [Rect].
extension LogicalRectToFlutter on LogicalRect {
  /// This rectangle as a [Rect], for a widget drawing a box round what the
  /// engine bounded.
  Rect toRect() => Rect.fromLTRB(left, top, right, bottom);
}
