/// The values a frame-graph resource may hold — `B3`.
///
/// Its own file, free of any device type like the graph that declares it:
/// `FrameGraphBuilder.declareRange` takes one, and the tracer that checks
/// the resource after the pass that wrote it reads it back.
library;

/// The closed interval the finite values of a resource's channels stay in.
///
/// **NaN and infinity are always out**, whatever the bounds: a range says
/// which finite numbers are right, and no resource is right holding either.
/// The default range is every finite number, so a resource declared with
/// `ValueRange()` is checked for those two and nothing else.
final class ValueRange {
  /// The values from [min] to [max], both included, in the first [channels]
  /// channels of each texel — all of them when null.
  const ValueRange({
    this.min = double.negativeInfinity,
    this.max = double.infinity,
    this.channels,
  }) : assert(min <= max, 'a range runs from its min up to its max');

  /// Nought to one: a coverage, an occlusion, a colour in display values.
  static const ValueRange unit = ValueRange(min: 0.0, max: 1.0);

  /// Nought and up: light, which a pass may make as bright as it likes and
  /// never negative. For a caller declaring a pass of its own.
  static const ValueRange nonNegative = ValueRange(min: 0.0);

  /// Light that a half-float target can still hold: nought to 65504, the
  /// largest half float. A value above it becomes an infinity in the next
  /// half-float target it is written to. For a caller declaring a pass that
  /// writes a half-float target of its own.
  static const ValueRange halfFloatLight = ValueRange(min: 0.0, max: 65504.0);

  /// The smallest value allowed, in the unit the resource's texels hold.
  final double min;

  /// The largest value allowed, in the unit the resource's texels hold.
  final double max;

  /// How many channels of each texel the range covers, counted from the
  /// first; null for all. Three leaves an alpha that means something else
  /// unchecked.
  final int? channels;

  /// Whether [value] is finite and inside the range.
  bool contains(double value) => value.isFinite && value >= min && value <= max;

  /// What a tool shows; an open end is left out.
  Map<String, Object?> toJson() => <String, Object?>{
    if (min.isFinite) 'min': min,
    if (max.isFinite) 'max': max,
    'channels': ?channels,
  };

  @override
  bool operator ==(Object other) =>
      other is ValueRange &&
      other.min == min &&
      other.max == max &&
      other.channels == channels;

  @override
  int get hashCode => Object.hash(min, max, channels);

  @override
  String toString() =>
      'ValueRange($min..$max${channels == null ? '' : ', $channels channels'})';
}
