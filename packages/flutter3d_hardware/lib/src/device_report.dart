/// Every backend a registry tried for one request, and why each it did not
/// use was rejected — since 1.0.0-rc.4.
///
/// **Why.** A registry that opened nothing threw one sentence that listed
/// the refusals as text, and one that opened a fallback kept the refusals as
/// text too, so a support screen could not tell "Impeller has no Metal
/// device" from "Impeller has no `render-bundles`" without reading the
/// words. A [DeviceReport] keeps each candidate with its [Rejected] reasons
/// as values: the kind of shortfall, and the feature or limit it fell short
/// on. A registry puts it on the [DeviceUnavailableException] it throws
/// when nothing opens, and on the `BackendChoice` of the device it opened
/// when something did.
library;

import 'package:meta/meta.dart';

import 'backend_id.dart';
import 'capabilities.dart';

/// What kind of reason a candidate was rejected for — the kinds
/// `DeviceRequest.checkSatisfiedBy` and `DeviceRegistry` give.
///
/// A class with constants rather than an enum, so a kind added in a minor
/// release does not break a `switch` written against it: [name] is what a
/// report writes, and [byName] reads it back.
@immutable
final class RejectionKind {
  const RejectionKind._(this.name);

  /// The backend would not start: its opener threw (no driver, no adapter,
  /// a blocklisted GPU, a browser without the API).
  static const RejectionKind refused = RejectionKind._('refused');

  /// The device opened without a feature the request requires
  /// ([Rejected.feature]).
  static const RejectionKind missingFeature = RejectionKind._('missingFeature');

  /// The device opened short of a limit the request requires
  /// ([Rejected.limit]): below it for a `max…` limit, above it for a
  /// `min…` alignment.
  static const RejectionKind limitShortfall = RejectionKind._('limitShortfall');

  /// The request named a limit `DeviceLimits` does not know
  /// ([Rejected.limit]), as WebGPU refuses one.
  static const RejectionKind unknownLimit = RejectionKind._('unknownLimit');

  /// The backend was added under one id and opened a device that answers
  /// another, when the registry was asked for that id alone.
  static const RejectionKind wrongBackend = RejectionKind._('wrongBackend');

  /// Every kind this version names, in declaration order. A later version
  /// appends.
  static const List<RejectionKind> values = <RejectionKind>[
    refused,
    missingFeature,
    limitShortfall,
    unknownLimit,
    wrongBackend,
  ];

  /// The kind called [name], or null for a name this version does not know.
  static RejectionKind? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The stable name, and the name a report writes. Never renamed within a
  /// major.
  final String name;

  @override
  String toString() => 'RejectionKind.$name';
}

/// One reason a candidate was not used: its [kind], the sentence a person
/// reads, and the feature or limit it names where it names one.
@immutable
final class Rejected {
  /// Rejected for [reason], of [kind]; [feature] for a missing feature,
  /// [limit] for a limit the device fell short of or does not know.
  const Rejected(this.kind, this.reason, {this.feature, this.limit});

  /// What kind of reason it is.
  final RejectionKind kind;

  /// Why, in a sentence: the refusal as the backend gave it, or the
  /// shortfall as `DeviceRequest.shortfallsOf` words it.
  final String reason;

  /// The feature the device lacked, for [RejectionKind.missingFeature];
  /// null otherwise.
  final DeviceFeature? feature;

  /// The `DeviceLimits.toMap` name of the limit, for
  /// [RejectionKind.limitShortfall] and [RejectionKind.unknownLimit]; null
  /// otherwise.
  final String? limit;

  /// What a support report carries: the kind's name, the reason, and the
  /// feature's name or the limit where there is one.
  Map<String, Object?> toJson() => <String, Object?>{
    'kind': kind.name,
    'reason': reason,
    if (feature case final DeviceFeature feature) 'feature': feature.name,
    if (limit case final String limit) 'limit': limit,
  };

  @override
  String toString() => reason;
}

/// One backend a registry tried: its [id], whether it was the fallback, and
/// why it was [rejected] — empty for the one it chose.
@immutable
final class DeviceCandidate {
  /// The backend added under [id], tried and [rejected] for those reasons,
  /// or chosen when [rejected] is empty.
  const DeviceCandidate(
    this.id, {
    this.isFallback = false,
    this.rejected = const <Rejected>[],
  });

  /// The id the backend was added under.
  final BackendId id;

  /// Whether it was the registry's fallback, tried after every preferred
  /// backend.
  final bool isFallback;

  /// Why it was not used, one entry per reason; empty when it was chosen.
  final List<Rejected> rejected;

  /// Whether the registry opened this one.
  bool get isChosen => rejected.isEmpty;

  /// What a support report carries about this candidate.
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id.name,
    'fallback': isFallback,
    'chosen': isChosen,
    'rejected': <Map<String, Object?>>[
      for (final reason in rejected) reason.toJson(),
    ],
  };

  @override
  String toString() =>
      '$id${isFallback ? ' (fallback)' : ''} '
      '${isChosen ? 'chosen' : 'rejected: ${rejected.join('; ')}'}';
}

/// Every backend a registry tried for one request, in the order it tried
/// them, each chosen or rejected with its reasons; see the library comment.
@immutable
final class DeviceReport {
  /// A report of [candidates], in the order they were tried.
  const DeviceReport(this.candidates);

  /// The backends tried, in order. Empty when the registry had none to
  /// try; the last is the chosen one when a device opened.
  final List<DeviceCandidate> candidates;

  /// The candidate the registry opened, or null when every one was
  /// rejected.
  DeviceCandidate? get chosen {
    for (final candidate in candidates) {
      if (candidate.isChosen) return candidate;
    }
    return null;
  }

  /// The candidates rejected, in the order they were tried.
  List<DeviceCandidate> get rejected => <DeviceCandidate>[
    for (final candidate in candidates)
      if (!candidate.isChosen) candidate,
  ];

  /// One line a person can read and a tester can paste: each candidate,
  /// chosen or rejected with its reasons.
  String describe() => candidates.isEmpty
      ? 'no backend was tried'
      : 'tried ${candidates.join(', then ')}';

  /// What a support report carries: every candidate, in order.
  Map<String, Object?> toJson() => <String, Object?>{
    'candidates': <Map<String, Object?>>[
      for (final candidate in candidates) candidate.toJson(),
    ],
  };

  @override
  String toString() => 'DeviceReport(${describe()})';
}
