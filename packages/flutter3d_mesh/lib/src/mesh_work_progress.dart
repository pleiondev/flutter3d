/// How far a long mesh operation has got: a simplification's collapses, an
/// unwrap's islands.
library;

/// How far a long mesh operation has got, handed to its `onProgress`:
/// [done] of [total] steps, each operation counting its own (a
/// simplification counts collapses, an unwrap islands).
///
/// **One object, so a minor can add to it.** The callbacks took two
/// positional integers named differently by each operation, a shape that
/// could carry nothing else later (an estimate, a phase) without breaking
/// every closure written against it.
final class MeshWorkProgress {
  /// [done] of [total] steps.
  const MeshWorkProgress({required this.done, required this.total});

  /// Steps finished so far.
  final int done;

  /// Steps there are in all, or an upper bound where the operation cannot
  /// know the count before it finishes (a simplification's, which
  /// overstates it about twofold): enough for a progress bar.
  final int total;

  /// [done] over [total], nought to one; one when there is nothing to do.
  double get fraction => total <= 0 ? 1.0 : (done / total).clamp(0.0, 1.0);

  @override
  bool operator ==(Object other) =>
      other is MeshWorkProgress && other.done == done && other.total == total;

  @override
  int get hashCode => Object.hash(done, total);

  @override
  String toString() => 'MeshWorkProgress($done of $total)';
}
