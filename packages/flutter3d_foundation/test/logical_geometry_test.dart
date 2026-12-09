import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';

void main() {
  group('LogicalPoint', () {
    test('adds, subtracts, negates and scales', () {
      const a = LogicalPoint(3, 4);
      const b = LogicalPoint(1, -2);
      expect(a + b, const LogicalPoint(4, 2));
      expect(a - b, const LogicalPoint(2, 6));
      expect(-a, const LogicalPoint(-3, -4));
      expect(a * 2, const LogicalPoint(6, 8));
      expect(a.distance, 5);
      expect(
        LogicalPoint.lerp(LogicalPoint.zero, a, 0.5),
        const LogicalPoint(1.5, 2),
      );
    });

    test('is a value', () {
      expect(const LogicalPoint(1, 2), const LogicalPoint(1.0, 2.0));
      expect(
        const LogicalPoint(1, 2).hashCode,
        const LogicalPoint(1, 2).hashCode,
      );
      expect(const LogicalPoint(1, 2), isNot(const LogicalPoint(2, 1)));
    });
  });

  group('LogicalSize', () {
    test('answers its area, aspect and middle', () {
      const size = LogicalSize(400, 200);
      expect(size.isEmpty, isFalse);
      expect(const LogicalSize(0, 10).isEmpty, isTrue);
      expect(size.aspectRatio, 2);
      expect(const LogicalSize(5, 0).aspectRatio, 0);
      expect(size.center, const LogicalPoint(200, 100));
      expect(size.contains(const LogicalPoint(399, 0)), isTrue);
      expect(size.contains(const LogicalPoint(400, 0)), isFalse);
      expect(size, const LogicalSize(400, 200));
    });
  });

  group('LogicalRect', () {
    test('is made from sides, from an origin and from a size alike', () {
      const a = LogicalRect.fromLTRB(10, 20, 110, 70);
      expect(const LogicalRect.fromLTWH(10, 20, 100, 50), a);
      expect(
        LogicalRect.fromOriginSize(
          const LogicalPoint(10, 20),
          const LogicalSize(100, 50),
        ),
        a,
      );
      expect(a.width, 100);
      expect(a.height, 50);
      expect(a.size, const LogicalSize(100, 50));
      expect(a.topLeft, const LogicalPoint(10, 20));
      expect(a.bottomRight, const LogicalPoint(110, 70));
      expect(a.center, const LogicalPoint(60, 45));
    });

    test('holds its left and top sides and not its right and bottom', () {
      const a = LogicalRect.fromLTWH(0, 0, 10, 10);
      expect(a.contains(LogicalPoint.zero), isTrue);
      expect(a.contains(const LogicalPoint(10, 5)), isFalse);
      expect(a.contains(const LogicalPoint(5, 10)), isFalse);
    });

    test('overlaps, intersects, grows and moves', () {
      const a = LogicalRect.fromLTWH(0, 0, 10, 10);
      const b = LogicalRect.fromLTWH(5, 5, 10, 10);
      const c = LogicalRect.fromLTWH(10, 0, 5, 5);
      expect(a.overlaps(b), isTrue);
      expect(a.overlaps(c), isFalse, reason: 'a shared side is no area');
      expect(a.intersect(b), const LogicalRect.fromLTRB(5, 5, 10, 10));
      expect(a.intersect(c).isEmpty, isTrue);
      expect(a.expandToInclude(b), const LogicalRect.fromLTRB(0, 0, 15, 15));
      expect(
        a.shift(const LogicalPoint(1, 2)),
        const LogicalRect.fromLTRB(1, 2, 11, 12),
      );
      expect(LogicalRect.zero.isEmpty, isTrue);
    });
  });
}
