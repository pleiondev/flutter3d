/// Why a device is the one it is: which backends a registry tried and
/// passed over before it, which compute devices would not start beside it,
/// and which adapters its backend skipped — since 1.0.0-rc.3. And where its
/// frames' compute goes, and every candidate with why it was rejected
/// ([BackendChoice.report]), since 1.0.0-rc.4.
///
/// **Why.** A registry opens the first backend that starts and prints a line
/// for each that would not. The lines go to a log nobody reads on a
/// tester's phone, and what reaches a bug report is "it drew in software":
/// not that Impeller refused, nor why, nor that the wgpu sidecar found no
/// Vulkan adapter. [BackendChoice.of] answers it from the device itself, at
/// any time after it was opened, for a diagnostics panel, a bug report or a
/// test that asserts a fallback happened for the reason it should.
library;

import 'package:meta/meta.dart';

import 'backend_id.dart';
import 'compute_placement.dart';
import 'device_extension.dart';
import 'device_report.dart';
import 'graphics_device.dart';

/// One backend, compute device or adapter that was tried and not used, and
/// why.
@immutable
final class BackendPassedOver {
  /// [name] was passed over for [reason]. [id] is the backend's id where it
  /// is a backend, [placement] the compute placement where it is a compute
  /// device.
  const BackendPassedOver(this.name, this.reason, {this.id, this.placement});

  /// What it is called: a backend's id, a compute device's name, an
  /// adapter's backend and name.
  final String name;

  /// Why it was not used: its refusal, as it gave it.
  final String reason;

  /// The backend's id, for a drawing backend; null otherwise.
  final BackendId? id;

  /// The placement it would have served, for a compute device; null
  /// otherwise.
  final ComputePlacement? placement;

  @override
  String toString() => '$name: $reason';
}

/// What a backend publishes about the adapters it tried before the one it
/// opened on — a [DeviceExtension] that [BackendChoice.adaptersPassedOver]
/// reads. The wgpu sidecar lists the graphics APIs it found no adapter on.
final class AdaptersPassedOver extends DeviceExtension {
  /// [adapters], in the order they were tried.
  const AdaptersPassedOver(this.adapters);

  /// What was tried and not used, in order.
  final List<BackendPassedOver> adapters;

  @override
  String get name => 'hardware.adaptersPassedOver';
}

/// Why a device is the one it is; see the library comment.
final class BackendChoice {
  BackendChoice._(this.device, this.passedOver, this.report);

  /// The choice a registry recorded for [device] when it opened it, or null
  /// for a device no registry opened (a test's, one made directly).
  static BackendChoice? of(GraphicsDevice device) => _choices[device];

  /// The device chosen.
  final GraphicsDevice device;

  /// The backends tried before [device]'s and passed over, in the order
  /// they were tried; empty when the first one started.
  final List<BackendPassedOver> passedOver;

  /// Every backend the registry tried for [device], in order, each
  /// rejected with its reasons as values — no feature, a limit short, would
  /// not start — and the chosen one last — since 1.0.0-rc.4. What a
  /// support report attaches ([DeviceReport.toJson]) in place of parsing
  /// [passedOver]'s reasons.
  final DeviceReport report;

  /// The compute devices that would not start beside [device], each with
  /// its placement, as frames asked for them: filled in when the registry
  /// first opens them, so it may grow after [of] answered.
  List<BackendPassedOver> get computePassedOver =>
      List<BackendPassedOver>.unmodifiable(_compute);
  final List<BackendPassedOver> _compute = <BackendPassedOver>[];

  /// The devices frames drawn on [device] compute on, in the order the
  /// placement rule tries them (the drawing device itself when it has
  /// compute, then the sidecar, then the CPU executor), each with its
  /// placement — since 1.0.0-rc.4. Filled in when the registry first opens
  /// them, as [computePassedOver] is, so empty until a frame asked for
  /// compute. A step lands on the first of these that takes its kernels;
  /// one that refused them is a `ComputeFallback` on `FrameCompute`.
  ///
  /// **What a diagnostics panel or a bug report reads**, never what a step
  /// chooses by: where compute runs stays the hardware layer's to decide.
  List<ComputeExecutor> get computeExecutors => _computeExecutors;
  List<ComputeExecutor> _computeExecutors = const <ComputeExecutor>[];

  /// The adapters [device]'s own backend tried and skipped, where it
  /// publishes them ([AdaptersPassedOver]); empty where it does not.
  List<BackendPassedOver> get adaptersPassedOver =>
      device.extension<AdaptersPassedOver>()?.adapters ??
      const <BackendPassedOver>[];

  /// The backend chosen.
  BackendId get chosen => device.backendId;

  /// Whether anything was passed over at all.
  bool get isFallback =>
      passedOver.isNotEmpty ||
      _compute.isNotEmpty ||
      adaptersPassedOver.isNotEmpty;

  /// One paragraph a person can read: what was chosen, and each thing
  /// passed over with its reason.
  String describe() {
    final out = StringBuffer('drew on $chosen (${device.backendName})');
    void list(String what, List<BackendPassedOver> items) {
      if (items.isEmpty) return;
      out.write('; $what passed over: ${items.join('; ')}');
    }

    list('backends', passedOver);
    list('adapters', adaptersPassedOver);
    list('compute devices', computePassedOver);
    if (_computeExecutors.isNotEmpty) {
      final where = _computeExecutors.map(
        (ComputeExecutor e) => '${e.placement.name} (${e.device.backendName})',
      );
      out.write('; computes on ${where.join(', then ')}');
    }
    return out.toString();
  }

  @override
  String toString() => 'BackendChoice(${describe()})';
}

final Expando<BackendChoice> _choices = Expando<BackendChoice>(
  'how a device was chosen',
);

/// Records that a registry opened [device] after passing over [passedOver],
/// with the [report] of every candidate it tried — for `DeviceRegistry`, not exported.
void recordBackendChoice(
  GraphicsDevice device,
  List<BackendPassedOver> passedOver, [
  DeviceReport report = const DeviceReport(<DeviceCandidate>[]),
]) {
  _choices[device] = BackendChoice._(
    device,
    List<BackendPassedOver>.unmodifiable(passedOver),
    report,
  );
}

/// Records [executors] as where frames drawn on [device] compute, in
/// placement order, when a registry recorded its choice — for
/// `DeviceRegistry`, not exported.
void recordComputeExecutors(
  GraphicsDevice device,
  List<ComputeExecutor> executors,
) {
  _choices[device]?._computeExecutors = List<ComputeExecutor>.unmodifiable(
    executors,
  );
}

/// Adds [passedOver] to the compute devices passed over beside [device],
/// when a registry recorded its choice — for `DeviceRegistry`, not
/// exported.
void recordComputePassedOver(
  GraphicsDevice device,
  BackendPassedOver passedOver,
) {
  _choices[device]?._compute.add(passedOver);
}
