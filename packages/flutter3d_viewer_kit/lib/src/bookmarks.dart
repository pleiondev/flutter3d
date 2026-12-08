// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

import 'dart:math' as math;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show DocumentFormatException, FormatDocument, FormatSpec;
import 'package:vector_math/vector_math.dart';

import 'element_tree.dart';
import 'exploded_view.dart';
import 'sections.dart';

/// A saved view: where the camera was, what was hidden, how it was cut and
/// how far it was pulled apart.
///
/// **A view is more than a camera.** "The gearbox from below with the housing
/// off and a cut through the shaft" is the thing a reviewer wants to send to
/// somebody, and a bookmark that kept only the camera would arrive showing
/// the housing. So this keeps the four things a viewer's state is made of,
/// each as plain data: the orbit (target, distance, yaw and pitch, the
/// numbers `OrbitController` and the application's orbit controller both
/// take), the hidden parts as [ElementTree] paths, the [ViewSections], and
/// the [ExplodedView.factor].
///
/// A bookmark is a value: compared with `==`, written with [toJson] and read
/// with [ViewBookmark.fromJson], which keeps the keys it does not know, on
/// the bookmark ([unknown]) and in its orbit ([orbitUnknown]), and writes
/// them back, so a later version can add to it and an earlier one saves
/// what it added.
final class ViewBookmark {
  /// A bookmark called [name] looking at [target] from [distance] metres at
  /// [yaw] and [pitch] radians, with [hidden] parts, [sections] and an
  /// [explode] factor; [unknown] and [orbitUnknown] are what a later version
  /// wrote, kept as it was.
  ViewBookmark({
    required this.name,
    required Vector3 target,
    required this.distance,
    required this.yaw,
    required this.pitch,
    Set<String> hidden = const <String>{},
    ViewSections? sections,
    this.explode = 0.0,
    Map<String, Object?> unknown = const <String, Object?>{},
    Map<String, Object?> orbitUnknown = const <String, Object?>{},
  }) : target = Vector3.copy(target),
       hidden = Set<String>.unmodifiable(hidden),
       sections = sections ?? ViewSections.none,
       unknown = Map<String, Object?>.unmodifiable(unknown),
       orbitUnknown = Map<String, Object?>.unmodifiable(orbitUnknown);

  /// What an orbit standing at [pose], [tree], [sections] and [exploded]
  /// show now, under [name].
  ///
  /// [pose] is whichever orbit's: `OrbitController.pose` for one the
  /// application holds, `OrbitCamera3DController.pose` for an orbit widget
  /// or a product viewer, so the kit reaches every layer without being
  /// handed a controller. Whatever is not given is not part of the view: a
  /// viewer with no element tree saves no hidden parts.
  factory ViewBookmark.capture({
    required String name,
    required OrbitPose pose,
    ElementTree? tree,
    ViewSections? sections,
    ExplodedView? exploded,
  }) => ViewBookmark(
    name: name,
    target: pose.target,
    distance: pose.distance,
    yaw: pose.yaw,
    pitch: pose.pitch,
    hidden: tree?.hiddenPaths ?? const <String>{},
    sections: sections,
    explode: exploded?.factor ?? 0.0,
  );

  /// Read back from [toJson]'s map.
  ///
  /// Throws a [DocumentFormatException] naming the field for a bookmark
  /// that is not one: no name, no orbit, a number that is not one.
  factory ViewBookmark.fromJson(Map<String, Object?> json) {
    final name = switch (json['name']) {
      final String name => name,
      final other => throw DocumentFormatException(
        'a bookmark\'s "name" is a string, not $other',
      ),
    };
    final orbit = switch (json['orbit']) {
      final Map<Object?, Object?> orbit
          when orbit.keys.every((Object? k) => k is String) =>
        orbit.cast<String, Object?>(),
      final other => throw DocumentFormatException(
        'bookmark "$name": "orbit" is an object, not $other',
      ),
    };
    double number(Map<String, Object?> from, String key, {double? absent}) =>
        switch (from[key]) {
          final num n when n.isFinite => n.toDouble(),
          null when absent != null => absent,
          final other => throw DocumentFormatException(
            'bookmark "$name": "$key" is a finite number, not $other',
          ),
        };
    final target = switch (orbit['target']) {
      final List<Object?> xyz
          when xyz.length == 3 &&
              xyz.every((Object? n) => n is num && n.isFinite) =>
        Vector3(
          (xyz[0]! as num).toDouble(),
          (xyz[1]! as num).toDouble(),
          (xyz[2]! as num).toDouble(),
        ),
      final other => throw DocumentFormatException(
        'bookmark "$name": "target" is three finite numbers, not $other',
      ),
    };
    final hidden = switch (json['hidden']) {
      null => const <String>{},
      final List<Object?> paths when paths.every((Object? p) => p is String) =>
        paths.cast<String>().toSet(),
      final other => throw DocumentFormatException(
        'bookmark "$name": "hidden" is a list of paths, not $other',
      ),
    };
    final ViewSections? sections;
    try {
      sections = switch (json['sections']) {
        null => null,
        final Map<Object?, Object?> sections => ViewSections.fromJson(
          sections.cast<String, Object?>(),
        ),
        final other => throw DocumentFormatException(
          'bookmark "$name": "sections" is an object, not $other',
        ),
      };
    } on TypeError catch (error, stackTrace) {
      Error.throwWithStackTrace(
        DocumentFormatException('bookmark "$name": "sections": $error'),
        stackTrace,
      );
    }
    return ViewBookmark(
      name: name,
      target: target,
      distance: number(orbit, 'distance'),
      yaw: number(orbit, 'yaw'),
      pitch: number(orbit, 'pitch'),
      hidden: hidden,
      sections: sections,
      explode: number(json, 'explode', absent: 0.0),
      unknown: FormatDocument.nestedUnknownIn(json, known: keys),
      orbitUnknown: FormatDocument.nestedUnknownIn(orbit, known: orbitKeys),
    );
  }

  /// The keys of a bookmark this build reads; any other is [unknown].
  static const Set<String> keys = <String>{
    'name',
    'orbit',
    'hidden',
    'sections',
    'explode',
  };

  /// The keys of a bookmark's `orbit` this build reads; any other is
  /// [orbitUnknown].
  static const Set<String> orbitKeys = <String>{
    'target',
    'distance',
    'yaw',
    'pitch',
  };

  /// What a person calls this view.
  final String name;

  /// The point the camera orbits, in scene space.
  final Vector3 target;

  /// From [target] to the camera, in metres.
  final double distance;

  /// The turn about the vertical axis, in radians, as `OrbitController.yaw`.
  final double yaw;

  /// The elevation, in radians, as `OrbitController.pitch`.
  final double pitch;

  /// The [ElementTree] paths of the parts switched off.
  final Set<String> hidden;

  /// The cuts.
  final ViewSections sections;

  /// The [ExplodedView.factor].
  final double explode;

  /// The bookmark's keys this build did not read, as they were, written
  /// back by [toJson]. Not part of `==`: they are not what the view shows
  /// here.
  final Map<String, Object?> unknown;

  /// The keys of the bookmark's `orbit` this build did not read, as they
  /// were, written back by [toJson].
  final Map<String, Object?> orbitUnknown;

  /// Where the orbit stands for this view, as a value any orbit flies to:
  /// `OrbitCamera3DController.flyToPose(bookmark.pose)` puts a widget's or a
  /// product viewer's camera here, as [applyTo] puts an `OrbitController`.
  OrbitPose get pose =>
      OrbitPose(target: target, distance: distance, yaw: yaw, pitch: pitch);

  /// Where the camera stands for this view, in scene space: the same offset
  /// `OrbitController.apply` places a camera at.
  Vector3 get eye {
    final cosPitch = math.cos(pitch);
    return target +
        Vector3(
              math.sin(yaw) * cosPitch,
              math.sin(pitch),
              math.cos(yaw) * cosPitch,
            ) *
            distance;
  }

  /// Puts this view back: the orbit swings there over [seconds] (at once when
  /// zero), [tree] hides what the view hid, and [exploded] takes its factor.
  ///
  /// Returns the sections, which the application hands to its renderer, and
  /// the paths the model no longer has, which it may tell the person about.
  BookmarkApplied applyTo({
    OrbitController? orbit,
    ElementTree? tree,
    ExplodedView? exploded,
    double seconds = 0.0,
  }) {
    if (orbit != null) {
      if (seconds > 0) {
        orbit.animateTo(
          target: target,
          distance: distance,
          yaw: yaw,
          pitch: pitch,
          seconds: seconds,
        );
      } else {
        orbit
          ..target.setFrom(target)
          ..distance = distance
          ..yaw = yaw
          ..pitch = pitch
          ..apply();
      }
    }
    final missing = tree?.applyHidden(hidden) ?? const <String>{};
    exploded?.factor = explode;
    return BookmarkApplied(sections: sections, missing: missing);
  }

  /// This bookmark under another name.
  ViewBookmark renamed(String name) => ViewBookmark(
    name: name,
    target: target,
    distance: distance,
    yaw: yaw,
    pitch: pitch,
    hidden: hidden,
    sections: sections,
    explode: explode,
    unknown: unknown,
    orbitUnknown: orbitUnknown,
  );

  /// This bookmark as a map of plain values, with [unknown] and
  /// [orbitUnknown] after what this build writes.
  Map<String, Object?> toJson() => FormatDocument.writeNested(<String, Object?>{
    'name': name,
    'orbit': FormatDocument.writeNested(<String, Object?>{
      'target': <double>[target.x, target.y, target.z],
      'distance': distance,
      'yaw': yaw,
      'pitch': pitch,
    }, orbitUnknown),
    if (hidden.isNotEmpty) 'hidden': (hidden.toList()..sort()),
    if (!sections.isEmpty) 'sections': sections.toJson(),
    if (explode != 0.0) 'explode': explode,
  }, unknown);

  @override
  bool operator ==(Object other) =>
      other is ViewBookmark &&
      other.name == name &&
      other.target == target &&
      other.distance == distance &&
      other.yaw == yaw &&
      other.pitch == pitch &&
      other.hidden.length == hidden.length &&
      other.hidden.containsAll(hidden) &&
      other.sections == sections &&
      other.explode == explode;

  @override
  int get hashCode => Object.hash(
    name,
    target.x,
    target.y,
    target.z,
    distance,
    yaw,
    pitch,
    Object.hashAllUnordered(hidden),
    sections,
    explode,
  );

  @override
  String toString() => 'ViewBookmark($name)';
}

/// What [ViewBookmark.applyTo] leaves for the application to do.
final class BookmarkApplied {
  /// The bookmark's [sections] and the hidden paths that were [missing].
  const BookmarkApplied({required this.sections, required this.missing});

  /// The cuts to hand the renderer.
  final ViewSections sections;

  /// Hidden paths the model has no part at: a bookmark from another revision
  /// of the model.
  final Set<String> missing;
}

/// A viewer's saved views, in the order a person made them.
///
/// The list a bookmarks panel shows, with the one file format a viewer saves
/// them in, `f3d.viewBookmarks` ([format]): [toJson] writes the envelope,
/// and [BookmarkShelf.fromJson] refuses a version newer than it reads
/// rather than dropping what it cannot see, and keeps every key it does not
/// know, on the shelf, on each bookmark and in its orbit. A shelf from
/// before the envelope, `{"version": 1, "bookmarks": [...]}`, reads as
/// version 1.
final class BookmarkShelf extends FormatDocument {
  /// A shelf holding [bookmarks]; [unknown] is what a later version wrote
  /// on the shelf, kept as it was.
  BookmarkShelf({
    Iterable<ViewBookmark> bookmarks = const <ViewBookmark>[],
    super.unknown,
  }) : _bookmarks = List<ViewBookmark>.of(bookmarks);

  /// Read back from [toJson]'s map.
  ///
  /// Throws a [DocumentFormatException] for a document that is not a shelf
  /// of bookmarks, is from a newer version, or has a field of the wrong
  /// type.
  factory BookmarkShelf.fromJson(Map<String, Object?> json) {
    final document = format.read(json, refuse: DocumentFormatException.new);
    return BookmarkShelf(
      bookmarks: <ViewBookmark>[
        for (final entry in switch (document['bookmarks']) {
          null => const <Object?>[],
          final List<Object?> list => list,
          final other => throw DocumentFormatException(
            '"bookmarks" is a list, not $other',
          ),
        })
          switch (entry) {
            final Map<Object?, Object?> map
                when map.keys.every((Object? k) => k is String) =>
              ViewBookmark.fromJson(map.cast<String, Object?>()),
            final other => throw DocumentFormatException(
              'a bookmark is an object, not $other',
            ),
          },
      ],
      unknown: FormatDocument.unknownIn(
        document,
        known: const <String>{'bookmarks'},
        spec: format,
      ),
    );
  }

  /// The version [toJson] writes.
  static const int formatVersion = 1;

  /// The shelf as a format: `f3d.viewBookmarks`.
  static const FormatSpec format = FormatSpec(
    id: 'f3d.viewBookmarks',
    version: formatVersion,
    suffixes: <String>['.bookmarks.json'],
    fixture: 'test/fixtures/v<N>/first.bookmarks.json',
  );

  @override
  FormatSpec get spec => format;

  final List<ViewBookmark> _bookmarks;

  /// The saved views.
  List<ViewBookmark> get bookmarks =>
      List<ViewBookmark>.unmodifiable(_bookmarks);

  /// The view called [name], or null.
  ViewBookmark? named(String name) {
    for (final bookmark in _bookmarks) {
      if (bookmark.name == name) return bookmark;
    }
    return null;
  }

  /// Saves [bookmark], replacing one of the same name where it was.
  void save(ViewBookmark bookmark) {
    final at = _bookmarks.indexWhere((b) => b.name == bookmark.name);
    if (at < 0) {
      _bookmarks.add(bookmark);
    } else {
      _bookmarks[at] = bookmark;
    }
  }

  /// Removes the view called [name]; answers whether there was one.
  bool remove(String name) {
    final before = _bookmarks.length;
    _bookmarks.removeWhere((b) => b.name == name);
    return _bookmarks.length != before;
  }

  /// The shelf as a map of plain values: the envelope, the bookmarks, then
  /// [unknown].
  Map<String, Object?> toJson() => write(<String, Object?>{
    'bookmarks': <Object?>[for (final b in _bookmarks) b.toJson()],
  });
}
