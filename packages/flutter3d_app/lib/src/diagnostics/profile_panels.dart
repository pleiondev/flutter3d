/// The GPU, memory and network panels of the running game's inspector:
/// what the last few hundred frames cost, what the renderer held over
/// them, and what the game sent and heard — kept as the game runs, and put
/// on the VM service as `ext.flutter3d.render.gpuHistory`,
/// `render.memoryHistory` and `net.history`.
///
/// **A history, where the render extensions answer one frame.**
/// `ext.flutter3d.render.stats` and `render.memory` say what one frame
/// cost and what is held now; a frame that is slow one time in thirty, a
/// pool that creeps up over a minute or a link that stalls every few
/// seconds is seen only over many. [ProfilePanels] keeps a ring of frames
/// the game hands it, and each answer summarises the ring.
///
/// ## What a caller sees
///
/// * `render.gpuHistory` — over the frames kept: each pass's CPU time (mean, max) and,
///   where the device measures it, GPU time (mean, 95th percentile, max),
///   its draws and triangles; the frame's own totals; and `measured`,
///   whether the device reported GPU time at all.
/// * `render.memoryHistory` — the renderer's memory sampled every
///   [ProfilePanels.memoryEvery] frames: each sample's total and bytes by
///   category, the peak, and the last sample's lines.
/// * `net.history` — the [NetworkSample]s the game recorded: bytes and
///   messages each way in total and per second, the round trip (mean,
///   95th percentile, max) where samples carry one, and the last sample's
///   counters.
///
/// **Under the engine's own areas**, `render` and `net`, which no plugin
/// can be named, rather than an area of their own a plugin could already
/// hold.
///
/// Nothing is measured here: the times are the renderer's own
/// (`FramePass.micros`, `gpuMicros`), the memory its `memoryReport`, and the
/// network whatever the game's transport counts.
library;

import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_plugin_api/internal.dart'
    show registerFlutter3dExtension;

import '../view/frame_info.dart' show EngineFrame;

/// What one frame hands [ProfilePanels.record]: its seconds, the renderer's
/// passes, and the renderer's memory when it was sampled.
///
/// An object, so a frame can hand the panels more later without breaking
/// a caller.
final class ProfileFrame {
  /// A frame [seconds] after the one before, with the renderer's [passes]
  /// and, on a frame that sampled it, its [memory].
  const ProfileFrame({
    required this.seconds,
    this.passes = const <FramePass>[],
    this.memory,
  });

  /// Seconds since the frame before.
  final double seconds;

  /// What each pass of the frame cost, `FrameResult.passes`: empty while the
  /// renderer's telemetry does not record nodes.
  final List<FramePass> passes;

  /// What the renderer held after the frame; null on a frame that did not
  /// sample it.
  final MemoryReport? memory;
}

/// What the game's transport did since the sample before, for the network
/// panel ([ProfilePanels.recordNetwork]).
///
/// **The game's numbers, not the engine's guess.** The engine opens no
/// socket of its own; a game's transport (a rollback session, a WebRTC
/// channel, a relay) counts what it sends and hears and hands it here.
/// [counters] carries anything else it counts, by name — a
/// `RollbackStats.toJson()` — and the panel shows the last sample's.
final class NetworkSample {
  /// What happened over [seconds]: [bytesSent] and [bytesReceived] in
  /// [messagesSent] and [messagesReceived], a [roundTrip] when one was
  /// measured, and the transport's own [counters].
  const NetworkSample({
    required this.seconds,
    this.bytesSent = 0,
    this.bytesReceived = 0,
    this.messagesSent = 0,
    this.messagesReceived = 0,
    this.roundTrip,
    this.counters = const <String, Object?>{},
  });

  /// How long the sample covers, in seconds.
  final double seconds;

  /// Bytes sent over [seconds].
  final int bytesSent;

  /// Bytes received over [seconds].
  final int bytesReceived;

  /// Messages sent over [seconds].
  final int messagesSent;

  /// Messages received over [seconds].
  final int messagesReceived;

  /// The round trip measured in the sample, or null when none was.
  final Duration? roundTrip;

  /// Whatever else the transport counts, by name, as JSON values.
  final Map<String, Object?> counters;
}

/// The frames and samples the panels summarise, the last [frames] of each.
///
/// ```dart
/// final panels = ProfilePanels();
/// registerProfileExtensions(panels);
/// Flutter3dView(onFrame: panels.recordFrame, ...);
/// ```
final class ProfilePanels {
  /// Panels over the last [frames] frames and network samples, sampling
  /// the renderer's memory every [memoryEvery] frames.
  ProfilePanels({this.frames = 240, this.memoryEvery = 30})
    : assert(frames > 0, 'frames is at least one'),
      assert(memoryEvery > 0, 'memoryEvery is at least one');

  /// How many frames, memory samples and network samples are kept.
  final int frames;

  /// How many frames [recordFrame] lets pass between two memory samples.
  final int memoryEvery;

  final List<ProfileFrame> _frames = <ProfileFrame>[];
  final List<(int, MemoryReport)> _memory = <(int, MemoryReport)>[];
  final List<NetworkSample> _network = <NetworkSample>[];
  int _recorded = 0;

  /// Records the frame a view's `onFrame` hands over: its seconds, the
  /// renderer's passes, and every [memoryEvery] frames the renderer's
  /// memory with the engine's scene.
  void recordFrame(EngineFrame frame) {
    final engine = frame.engine;
    record(
      ProfileFrame(
        seconds: frame.seconds,
        passes: frame.frame.result?.passes ?? const <FramePass>[],
        memory: _recorded % memoryEvery == 0
            ? engine.renderer.memoryReport(scene: engine.scene)
            : null,
      ),
    );
  }

  /// Records [frame], dropping the oldest past [frames].
  void record(ProfileFrame frame) {
    _keep(_frames, frame);
    if (frame.memory case final memory?) _keep(_memory, (_recorded, memory));
    _recorded++;
  }

  /// Records [sample], dropping the oldest past [frames].
  void recordNetwork(NetworkSample sample) => _keep(_network, sample);

  /// Forgets every frame and sample.
  void clear() {
    _frames.clear();
    _memory.clear();
    _network.clear();
    _recorded = 0;
  }

  void _keep<T>(List<T> into, T value) {
    into.add(value);
    if (into.length > frames) into.removeAt(0);
  }

  /// The `gpu` panel, as JSON.
  Map<String, Object?> gpu() {
    final byPass = <String, List<FramePass>>{};
    for (final frame in _frames) {
      for (final pass in frame.passes) {
        (byPass[pass.name] ??= <FramePass>[]).add(pass);
      }
    }
    final measured = byPass.values.any(
      (passes) => passes.any((p) => p.gpuMicros != null),
    );
    Map<String, Object?>? gpuOf(Iterable<FramePass> passes) {
      final times = <int>[for (final p in passes) ?p.gpuMicros];
      return times.isEmpty ? null : _spread(times);
    }

    final passes = <Map<String, Object?>>[
      for (final MapEntry(key: name, value: seen) in byPass.entries)
        <String, Object?>{
          'name': name,
          'frames': seen.length,
          'cpuMicros': _spread(<int>[for (final p in seen) p.micros]),
          'gpuMicros': gpuOf(seen),
          'drawCalls': _mean(<int>[for (final p in seen) p.drawCalls]),
          'triangles': _mean(<int>[for (final p in seen) p.triangles]),
        },
    ]..sort((a, b) => _costOf(b).compareTo(_costOf(a)));
    final gpuTotals = <int>[
      for (final frame in _frames)
        if (frame.passes.any((p) => p.gpuMicros != null))
          frame.passes.fold(0, (sum, p) => sum + (p.gpuMicros ?? 0)),
    ];
    return <String, Object?>{
      'frames': _frames.length,
      'measured': measured,
      'frameMicros': _spread(<int>[
        for (final frame in _frames) (frame.seconds * 1e6).round(),
      ]),
      'cpuMicros': _spread(<int>[
        for (final frame in _frames)
          frame.passes.fold(0, (sum, p) => sum + p.micros),
      ]),
      'gpuMicros': gpuTotals.isEmpty ? null : _spread(gpuTotals),
      'passes': passes,
    };
  }

  /// The `memory` panel, as JSON.
  Map<String, Object?> memory() {
    final last = _memory.isEmpty ? null : _memory.last.$2;
    return <String, Object?>{
      'samples': <Map<String, Object?>>[
        for (final (frame, report) in _memory)
          <String, Object?>{
            'frame': frame,
            'totalBytes': report.totalBytes,
            'categories': <String, int>{
              for (final category in MemoryCategory.values)
                category.name: report.bytesOf(category),
            },
          },
      ],
      'peakBytes': _memory.fold<int>(
        0,
        (peak, sample) =>
            sample.$2.totalBytes > peak ? sample.$2.totalBytes : peak,
      ),
      'latest': last?.toJson(),
    };
  }

  /// The `network` panel, as JSON.
  Map<String, Object?> network() {
    final seconds = _network.fold(0.0, (sum, s) => sum + s.seconds);
    Map<String, Object?> way(
      int Function(NetworkSample) bytes,
      int Function(NetworkSample) messages,
    ) {
      final totalBytes = _network.fold(0, (sum, s) => sum + bytes(s));
      final totalMessages = _network.fold(0, (sum, s) => sum + messages(s));
      return <String, Object?>{
        'bytes': totalBytes,
        'messages': totalMessages,
        'bytesPerSecond': seconds == 0 ? 0.0 : totalBytes / seconds,
        'messagesPerSecond': seconds == 0 ? 0.0 : totalMessages / seconds,
      };
    }

    final trips = <int>[
      for (final sample in _network) ?sample.roundTrip?.inMicroseconds,
    ];
    return <String, Object?>{
      'samples': _network.length,
      'seconds': seconds,
      'sent': way((s) => s.bytesSent, (s) => s.messagesSent),
      'received': way((s) => s.bytesReceived, (s) => s.messagesReceived),
      'roundTripMicros': trips.isEmpty ? null : _spread(trips),
      'counters': _network.isEmpty
          ? const <String, Object?>{}
          : _network.last.counters,
    };
  }
}

/// Registers `ext.flutter3d.render.gpuHistory`, `render.memoryHistory` and
/// `net.history` against [panels]: [ProfilePanels.gpu],
/// [ProfilePanels.memory] and [ProfilePanels.network]. Calling it again points them at the new panels rather than
/// registering twice, as `registerRenderExtensions` does.
///
/// **Harmless where the VM service is off**: the entries are added and
/// nothing reads the panels until a tool asks; the cost is what the game
/// records.
void registerProfileExtensions(ProfilePanels panels) {
  _panels = panels;
  if (_registered) return;
  _registered = true;

  void answer(
    String name,
    Set<String> answers,
    Map<String, Object?> Function(ProfilePanels panels) ask,
  ) {
    registerFlutter3dExtension(
      'ext.flutter3d.$name',
      (method, parameters) async =>
          developer.ServiceExtensionResponse.result(jsonEncode(ask(_panels!))),
      answers: answers,
    );
  }

  answer('render.gpuHistory', const <String>{
    'frames',
    'measured',
    'frameMicros',
    'cpuMicros',
    'gpuMicros',
    'passes',
  }, (panels) => panels.gpu());
  answer('render.memoryHistory', const <String>{
    'samples',
    'peakBytes',
    'latest',
  }, (panels) => panels.memory());
  answer('net.history', const <String>{
    'samples',
    'seconds',
    'sent',
    'received',
    'roundTripMicros',
    'counters',
  }, (panels) => panels.network());
}

bool _registered = false;
ProfilePanels? _panels;

/// A pass's cost for the panel's order: its mean GPU time where measured,
/// its mean CPU time otherwise.
double _costOf(Map<String, Object?> pass) {
  final spread =
      (pass['gpuMicros'] ?? pass['cpuMicros'])! as Map<String, Object?>;
  return spread['mean']! as double;
}

/// The mean, 95th percentile and worst of [values]; noughts for none.
Map<String, Object?> _spread(List<int> values) {
  if (values.isEmpty) {
    return const <String, Object?>{'mean': 0.0, 'p95': 0, 'max': 0};
  }
  final sorted = values.toList()..sort();
  // The least value that 95 in 100 of them do not exceed.
  final at = ((sorted.length * 95 + 99) ~/ 100) - 1;
  return <String, Object?>{
    'mean': _mean(values),
    'p95': sorted[at.clamp(0, sorted.length - 1)],
    'max': sorted.last,
  };
}

double _mean(List<int> values) => values.isEmpty
    ? 0.0
    : values.fold(0, (int sum, v) => sum + v) / values.length;
