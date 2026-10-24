import 'dart:math' as math;

/// How a contact combines its two sides' friction, or their restitution,
/// into the one number the pair is solved with.
///
/// **Named by a body, and none by default.** A `RigidBody` names one for
/// its friction and one for its restitution (`frictionCombine`,
/// `restitutionCombine`); one that names none leaves the pair to the other
/// side's rule, and a pair where neither names one is combined as it always
/// was — friction by the [geometricMean], restitution by the [max] — so a
/// world that names no rule steps to the bits it did before there were any.
/// Two sides that name different rules combine by the one later in
/// [values]: [max] over [multiply] over [min] over [average] over
/// [geometricMean]. A measured pair in the world's catalogue
/// (`MaterialCatalog.pairOf`) still wins over every rule.
///
/// **An open class with constants, not an enum** (§A.2 of
/// `tasks/1.0-api-review.md`): a later minor may add a rule, and a `switch`
/// written against these five would stop compiling. A `switch` over this
/// needs a default; [name] is its word in a file.
final class CombineRule {
  const CombineRule._(this.name);

  /// √(a·b): either side can make it slippery. Friction's rule when
  /// neither side names one.
  static const CombineRule geometricMean = CombineRule._('geometricMean');

  /// (a + b) / 2.
  static const CombineRule average = CombineRule._('average');

  /// The smaller: a side that does not grip, or does not bounce, decides.
  static const CombineRule min = CombineRule._('min');

  /// a · b.
  static const CombineRule multiply = CombineRule._('multiply');

  /// The larger: either side can make it bounce. Restitution's rule when
  /// neither side names one.
  static const CombineRule max = CombineRule._('max');

  /// Every rule this version names, in the order two that differ are
  /// decided by: the later wins. A later version appends.
  static const List<CombineRule> values = <CombineRule>[
    geometricMean,
    average,
    min,
    multiply,
    max,
  ];

  /// The rule called [name], or null for a name this version does not
  /// know, which is what a file written by a later version can carry.
  static CombineRule? byName(String name) {
    for (final rule in values) {
      if (rule.name == name) return rule;
    }
    return null;
  }

  /// The rule a pair whose sides name [a] and [b] combines by: the one
  /// named over none, the later in [values] of two that differ, null when
  /// neither names one.
  static CombineRule? between(CombineRule? a, CombineRule? b) {
    if (a == null) return b;
    if (b == null || identical(a, b)) return a;
    return values.indexOf(a) >= values.indexOf(b) ? a : b;
  }

  /// Its word in a file and a message.
  final String name;

  /// [a] and [b] combined by this rule.
  double combine(double a, double b) => switch (this) {
    average => (a + b) * 0.5,
    min => math.min(a, b),
    multiply => a * b,
    max => math.max(a, b),
    _ => math.sqrt(a * b),
  };

  @override
  String toString() => 'CombineRule.$name';
}
