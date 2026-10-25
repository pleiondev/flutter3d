/// Which pass first wrote a NaN, an infinity or a value out of range — `B3`.
///
/// **A frame goes black three passes after the one that broke it.** A NaN
/// one pass writes is read by the next as a NaN, blurred into its
/// neighbours by the one after, and reaches the screen as a black square in
/// the bloom or a frame that is nothing at all. Looking at the last image
/// says that it happened; the question is where. A [ValueTracer] answers it
/// the way the graph is built: after each pass, every resource that pass
/// wrote is read back and checked, and the first pass that left a NaN, an
/// infinity or a value outside the resource's declared range is named, with
/// the texel and the value.
///
/// **Only where floats can be read.** A NaN clamps to an ordinary byte in an
/// eight-bit readback, so a tracer is given [ValueTracer.readFloats], the
/// backend's float readback — the software rasteriser's `readHdrPixels` —
/// and a resource it cannot read is listed as unchecked with the reason, not
/// passed as clean. Run the frame on the software backend to trace it.
///
/// **A debug tool.** Every pass's outputs are read back every frame the
/// tracer is installed, which is far too slow to leave on, and in a build
/// without assertions it checks nothing unless asked to.
library;

import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';

import '../render/frame_capture.dart';
import '../render/value_range.dart';

/// What was wrong with a value.
///
/// **A final class with const instances rather than an enum**, so a fault
/// added later breaks no switch anybody has written over these.
final class ValueFault {
  const ValueFault._(this.name);

  /// The name it is written down as.
  final String name;

  /// Not a number.
  static const ValueFault nan = ValueFault._('nan');

  /// Positive or negative infinity.
  static const ValueFault infinite = ValueFault._('infinite');

  /// Finite, and below the range's minimum.
  static const ValueFault belowRange = ValueFault._('belowRange');

  /// Finite, and above the range's maximum.
  static const ValueFault aboveRange = ValueFault._('aboveRange');

  /// All of them, in the order a reader should worry about them.
  static const List<ValueFault> values = <ValueFault>[
    nan,
    infinite,
    belowRange,
    aboveRange,
  ];

  /// The fault called [name], or null for one this version does not know.
  static ValueFault? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  @override
  String toString() => 'ValueFault.$name';
}

/// One resource one pass left with bad values in it.
final class ValueFinding {
  /// [count] bad values in [resource] after [pass], the first of them
  /// [value] at [x], [y] in [channel], wrong as [fault].
  const ValueFinding({
    required this.passIndex,
    required this.pass,
    required this.resource,
    required this.fault,
    required this.x,
    required this.y,
    required this.channel,
    required this.value,
    required this.count,
    this.range,
  });

  /// The pass's place in the frame's order.
  final int passIndex;

  /// The frame-graph node's name.
  final String pass;

  /// The resource's frame-graph name.
  final String resource;

  /// What was wrong with the first bad value, in row order from the top.
  final ValueFault fault;

  /// The texel's column.
  final int x;

  /// The texel's row, from the top.
  final int y;

  /// The channel, nought for red through three for alpha.
  final int channel;

  /// The value itself, in the unit the resource's texels hold.
  final double value;

  /// How many values in the resource were bad, of every fault.
  final int count;

  /// The range the resource was held to, or null when only NaN and
  /// infinity were checked.
  final ValueRange? range;

  /// What a tool shows; a NaN or an infinity as its name, which JSON has
  /// not got.
  Map<String, Object?> toJson() => <String, Object?>{
    'passIndex': passIndex,
    'pass': pass,
    'resource': resource,
    'fault': fault.name,
    'x': x,
    'y': y,
    'channel': channel,
    'value': _number(value),
    'count': count,
    if (range case final known?) 'range': known.toJson(),
  };

  @override
  String toString() =>
      '"$pass" wrote ${_described(fault, value, range)} into $resource at '
      '($x, $y) channel $channel'
      '${count > 1 ? ', $count bad values in all' : ''}';
}

/// A resource a pass wrote that the tracer could not read, and why.
final class UncheckedResource {
  /// [resource] after [pass], unread for [why].
  const UncheckedResource({
    required this.passIndex,
    required this.pass,
    required this.resource,
    required this.why,
  });

  /// The pass's place in the frame's order.
  final int passIndex;

  /// The frame-graph node's name.
  final String pass;

  /// The resource's frame-graph name.
  final String resource;

  /// Why it was not read, in a sentence a reader can act on.
  final String why;

  /// What a tool shows.
  Map<String, Object?> toJson() => <String, Object?>{
    'passIndex': passIndex,
    'pass': pass,
    'resource': resource,
    'why': why,
  };

  @override
  String toString() => '$resource after "$pass" unchecked: $why';
}

/// What a [ValueTracer] found in one frame.
final class ValueTrace {
  /// The trace of frame [frame].
  const ValueTrace({
    required this.frame,
    required this.findings,
    required this.unchecked,
    required this.checked,
  });

  /// `Renderer.frameIndex` of the traced frame, or minus one for a trace of
  /// a capture.
  final int frame;

  /// Every resource that held bad values, in the order the passes ran.
  final List<ValueFinding> findings;

  /// Every resource a pass wrote that could not be read.
  final List<UncheckedResource> unchecked;

  /// How many resources were read and checked.
  final int checked;

  /// The first pass that wrote a bad value — the one to look at, since
  /// every later finding may only be carrying its NaN along — or null.
  ValueFinding? get first => findings.isEmpty ? null : findings.first;

  /// Whether every resource that was checked held good values. Says nothing
  /// of [unchecked].
  bool get isClean => findings.isEmpty;

  /// What a tool shows.
  Map<String, Object?> toJson() => <String, Object?>{
    'frame': frame,
    'clean': isClean,
    'checked': checked,
    if (first case final found?) 'first': found.toJson(),
    'findings': <Map<String, Object?>>[
      for (final finding in findings) finding.toJson(),
    ],
    'unchecked': <Map<String, Object?>>[
      for (final entry in unchecked) entry.toJson(),
    ],
  };

  @override
  String toString() => isClean
      ? 'ValueTrace(frame $frame clean, $checked checked, '
            '${unchecked.length} unchecked)'
      : 'ValueTrace(frame $frame: ${first!})';
}

/// Checks each frame-graph resource after the pass that wrote it — `B3`.
///
/// Installed on a renderer as `Renderer.valueTracer`; every frame drawn with
/// it installed is traced, and [last] and [onTrace] receive the answer when
/// the frame ends — the frame that throws included, since that is the frame
/// somebody wanted traced. [traceCapture] asks the same of a
/// `FrameCapture` taken with floats.
///
/// **Which range a resource is held to**, first found wins: [ranges], by
/// resource name; the range the node that wrote it declared through
/// `FrameGraphBuilder.declareRange`; [engineRanges] for the engine's own.
/// A resource none of them names is checked for NaN and infinity alone.
final class ValueTracer {
  /// A tracer reading floats with [readFloats], holding the resources named
  /// in [ranges] to them over every other range.
  ///
  /// [releaseBuilds] lets it check in a build without assertions, where it
  /// otherwise does nothing.
  ValueTracer({
    required this.readFloats,
    Map<String, ValueRange> ranges = const <String, ValueRange>{},
    this.onTrace,
    this.releaseBuilds = false,
  }) : ranges = Map<String, ValueRange>.unmodifiable(ranges);

  /// Reads a texture's RGBA floats as they stand, rows from the top, or
  /// null where it cannot.
  final Float32List? Function(TextureHandle texture) readFloats;

  /// The ranges the caller holds resources to, by resource name.
  final Map<String, ValueRange> ranges;

  /// Called with each frame's trace when the frame ends.
  final void Function(ValueTrace trace)? onTrace;

  /// Whether the tracer checks in a build without assertions.
  final bool releaseBuilds;

  /// The ranges the engine's own resources keep, by their `FrameResourceIds`
  /// names: light that a half float
  /// can hold in the scene's colour and the bloom, a share of one in the
  /// occlusion and the contact shadow. Their alpha, which means something
  /// else in each, is left to the NaN check.
  static const Map<String, ValueRange> engineRanges = <String, ValueRange>{
    'f3d.hdr_color': ValueRange(min: 0.0, max: 65504.0, channels: 3),
    'f3d.bloom': ValueRange(min: 0.0, max: 65504.0, channels: 3),
    'f3d.ao': ValueRange(min: 0.0, max: 1.0, channels: 1),
    'f3d.contact_shadow': ValueRange(min: 0.0, max: 1.0, channels: 1),
  };

  ValueTrace? _last;
  int _frame = -1;
  List<ValueFinding>? _findings;
  List<UncheckedResource>? _unchecked;
  int _checked = 0;

  /// The trace of the last frame that ended with this tracer installed, or
  /// null before one has.
  ValueTrace? get last => _last;

  /// Whether this build checks anything: one with assertions on, or any
  /// with [releaseBuilds].
  bool get isActive {
    var debug = false;
    assert(debug = true, 'only read in a build with assertions');
    return debug || releaseBuilds;
  }

  /// The range [resource] is held to, given the one its writer [declared].
  ValueRange? rangeFor(String resource, {ValueRange? declared}) =>
      ranges[resource] ?? declared ?? engineRanges[resource];

  /// The first bad value of [floats], an image [width] by [height] with as
  /// many channels a texel as divide evenly, held to [range] — or null when
  /// every value is good.
  static ValueFinding? scan(
    Float32List floats, {
    required int width,
    required int height,
    ValueRange? range,
    int passIndex = -1,
    String pass = '',
    String resource = '',
  }) {
    final texels = width * height;
    if (texels == 0) return null;
    final channels = floats.length ~/ texels;
    if (channels == 0) return null;
    final ranged = range == null
        ? 0
        : (range.channels ?? channels).clamp(0, channels);
    var count = 0;
    var at = -1;
    ValueFault? fault;
    for (var i = 0; i < texels * channels; i++) {
      final v = floats[i];
      final ValueFault? wrong;
      if (v.isNaN) {
        wrong = ValueFault.nan;
      } else if (v.isInfinite) {
        wrong = ValueFault.infinite;
      } else if (range != null && i % channels < ranged) {
        wrong = v < range.min
            ? ValueFault.belowRange
            : v > range.max
            ? ValueFault.aboveRange
            : null;
      } else {
        wrong = null;
      }
      if (wrong == null) continue;
      count++;
      if (at < 0) {
        at = i;
        fault = wrong;
      }
    }
    if (at < 0) return null;
    return ValueFinding(
      passIndex: passIndex,
      pass: pass,
      resource: resource,
      fault: fault!,
      x: (at ~/ channels) % width,
      y: (at ~/ channels) ~/ width,
      channel: at % channels,
      value: floats[at],
      count: count,
      range: range,
    );
  }

  /// [capture] checked pass by pass, from the floats it kept — what
  /// `FrameCapture.toJson(floats: true)` or a capture taken with
  /// `readFloats` holds. An image with no floats is unchecked, with why.
  ValueTrace traceCapture(FrameCapture capture) {
    final findings = <ValueFinding>[];
    final unchecked = <UncheckedResource>[];
    var checked = 0;
    for (final (index, pass) in capture.passes.indexed) {
      for (final image in pass.images) {
        final floats = image.floats;
        if (floats == null) {
          unchecked.add(
            UncheckedResource(
              passIndex: index,
              pass: pass.name,
              resource: image.resource,
              why: image.refused ?? _noFloats,
            ),
          );
          continue;
        }
        checked++;
        final found = scan(
          floats,
          width: image.width,
          height: image.height,
          range: rangeFor(image.resource),
          passIndex: index,
          pass: pass.name,
          resource: image.resource,
        );
        if (found != null) findings.add(found);
      }
    }
    return ValueTrace(
      frame: -1,
      findings: List<ValueFinding>.unmodifiable(findings),
      unchecked: List<UncheckedResource>.unmodifiable(unchecked),
      checked: checked,
    );
  }
}

/// What the renderer calls on a [ValueTracer] while it draws a frame.
/// Hidden from the package's public surface.
extension ValueTracerInternals on ValueTracer {
  /// A frame [frame] starts.
  void beginFrame(int frame) {
    _frame = frame;
    _findings = <ValueFinding>[];
    _unchecked = <UncheckedResource>[];
    _checked = 0;
  }

  /// [pass], at [passIndex] in the frame's order, has written [resource],
  /// which stands on [texture] — null when the pass provided nothing — and
  /// whose writer declared [declared].
  void checkWrite({
    required int passIndex,
    required String pass,
    required String resource,
    required TextureHandle? texture,
    ValueRange? declared,
  }) {
    final findings = _findings;
    final unchecked = _unchecked;
    if (findings == null || unchecked == null) return;
    void skip(String why) => unchecked.add(
      UncheckedResource(
        passIndex: passIndex,
        pass: pass,
        resource: resource,
        why: why,
      ),
    );
    if (texture == null) {
      return skip('the pass provided nothing under this name this frame');
    }
    if (texture.storageMode == StorageMode.deviceTransient) {
      return skip('tile memory: nothing to read once the pass has ended');
    }
    if (texture.sampleCount > 1) {
      return skip('multisampled: no single value a texel to read');
    }
    if (texture.type != TextureType.texture2D) {
      return skip('a cube: six faces, and the tracer reads one image');
    }
    final Float32List? floats;
    try {
      floats = readFloats(texture);
    } on Object catch (error) {
      return skip('the float readback threw: $error');
    }
    if (floats == null) return skip(_noFloats);
    _checked++;
    final found = ValueTracer.scan(
      floats,
      width: texture.width,
      height: texture.height,
      range: rangeFor(resource, declared: declared),
      passIndex: passIndex,
      pass: pass,
      resource: resource,
    );
    if (found != null) findings.add(found);
  }

  /// The frame is over, whichever way: its trace, also kept as [last] and
  /// handed to [onTrace]. Null when no frame was begun.
  ValueTrace? endFrame() {
    final findings = _findings;
    final unchecked = _unchecked;
    if (findings == null || unchecked == null) return null;
    _findings = null;
    _unchecked = null;
    final trace = ValueTrace(
      frame: _frame,
      findings: List<ValueFinding>.unmodifiable(findings),
      unchecked: List<UncheckedResource>.unmodifiable(unchecked),
      checked: _checked,
    );
    _last = trace;
    onTrace?.call(trace);
    return trace;
  }
}

const String _noFloats =
    'this backend hands back no floats, and a NaN clamps to an ordinary byte '
    'in an eight-bit readback; trace the frame on the software backend';

String _described(ValueFault fault, double value, ValueRange? range) =>
    switch (fault) {
      ValueFault.nan => 'NaN',
      ValueFault.infinite => value > 0 ? 'Infinity' : '-Infinity',
      ValueFault.belowRange => '$value, below ${range?.min}',
      ValueFault.aboveRange => '$value, above ${range?.max}',
      _ => '$value',
    };

Object _number(double v) => v.isNaN
    ? 'NaN'
    : v == double.infinity
    ? 'Infinity'
    : v == double.negativeInfinity
    ? '-Infinity'
    : v;
