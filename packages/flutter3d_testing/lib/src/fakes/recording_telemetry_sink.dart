import 'package:flutter3d_sim/flutter3d_sim.dart';

/// A [TelemetrySink] that keeps every upload it is handed and answers as a
/// server that took it, or refuses as one told to.
///
/// **What it proves is the consent, not the network.** `TelemetryUploader`
/// is the piece that must never send a run the player did not agree to; a
/// test hands it this sink and reads [delivered] — empty after a refusal,
/// one upload after a grant — without a server.
///
/// It answers as the contract says a sink answers: never by throwing, a
/// refusal as a [TelemetrySent] with `did` false, and a run taken with a
/// receipt that numbers it and the key that erases it.
///
/// ```dart
/// final sink = RecordingTelemetrySink();
/// final uploader = TelemetryUploader(
///   game: 'crypt', policy: 'v1', consent: () => granted, sink: sink,
/// );
/// await uploader.send(demo);
/// expect(sink.delivered.single.game, 'crypt');
/// ```
final class RecordingTelemetrySink extends TelemetrySink {
  /// A sink that takes every run, or refuses each one saying [refusal] when
  /// it is given.
  RecordingTelemetrySink({this.refusal});

  /// What the sink says when it refuses a run; null takes every run.
  ///
  /// Settable, so a test can take the server down halfway through.
  String? refusal;

  final List<TelemetryUpload> _delivered = <TelemetryUpload>[];
  final List<TelemetryUpload> _refused = <TelemetryUpload>[];

  /// Every upload the sink took, oldest first.
  List<TelemetryUpload> get delivered =>
      List<TelemetryUpload>.unmodifiable(_delivered);

  /// Every upload the sink refused, oldest first.
  List<TelemetryUpload> get refused =>
      List<TelemetryUpload>.unmodifiable(_refused);

  @override
  Future<TelemetrySent> deliver(TelemetryUpload upload) async {
    final refusal = this.refusal;
    if (refusal != null) {
      _refused.add(upload);
      return TelemetrySent(did: false, says: refusal, receipt: null);
    }
    _delivered.add(upload);
    final run = _delivered.length;
    return TelemetrySent(
      did: true,
      says: 'run $run of ${upload.game} taken',
      receipt: TelemetryReceipt(run: run, eraseKey: 'erase-$run'),
    );
  }
}
