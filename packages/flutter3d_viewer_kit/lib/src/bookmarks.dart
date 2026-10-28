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
/// with [ViewBookmark.fromJson], which keeps the keys it does not know
/// ([unknown], and [orbitUnknown] inside `orbit`) and writes them back, so
/// a viewer of this version re-saving a later one's bookmark loses nothing
/// of it.
final class ViewBookmark {
  /// A bookmark called [name] looking at [target] from [distance] metres at
  /// [yaw] and [pitch] radians, with [hidden] parts, [sections] and an
  /// [explode] factor.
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

  /// What [orbit], [tree], [sections] and [exploded] show now, under [name].
  ///
  /// Whatever is not given is not part of the view: a viewer with no element
  /// tree saves no hidden parts.
  factory ViewBookmark.capture({
    required String name,
    required OrbitController orbit,
    ElementTree? tree,
    ViewSections? sections,
    ExplodedView? exploded,
  }) => ViewBookmark(
    name: name,
    target: orbit.target,
    distance: orbit.distance,
    yaw: orbit.yaw,
    pitch: orbit.pitch,
    hidden: tree?.hiddenPaths ?? const <String>{},
    sections: sections,
    explode: exploded?.factor ?? 0.0,
  );

  /// Read back from [toJson]'s map.
  ///
  /// Throws a [DocumentFormatException] naming the field for a bookmark
  /// that is not one: a missing name or orbit, a number that is not one, a
  /// target that is not three numbers. Keys it does not know are kept.
  factory ViewBookmark.fromJson(Map<String, Object?> json) {
    final name = switch (json['name']) {
      final String name => name,
      final other => throw _refused('"name" is a string, not $other'),
    };
    final orbit = switch (json['orbit']) {
      final Map<Object?, Object?> orbit => orbit.cast<String, Object?>(),
      final other => throw _refused(
        'bookmark "$name": "orbit" is an object, not $other',
      ),
    };
    double number(Map<String, Object?> from, String key, {double? absent}) =>
        switch (from[key]) {
          final num n when n.isFinite => n.toDouble(),
          null when absent != null => absent,
          final other => throw _refused(
            'bookmark "$name": "$key" is a finite number, not $other',
          ),
        };
    final target = switch (orbit['target']) {
      [final num x, final num y, final num z] => Vector3(
        x.toDouble(),
        y.toDouble(),
        z.toDouble(),
      ),
      final other => throw _refused(
        'bookmark "$name": "target" is three numbers, not $other',
      ),
    };
    return ViewBookmark(
      name: name,
      target: target,
      distance: number(orbit, 'distance'),
      yaw: number(orbit, 'yaw'),
      pitch: number(orbit, 'pitch'),
      hidden: switch (json['hidden']) {
        null => const <String>{},
        final List<Object?> paths when paths.every((p) => p is String) =>
          paths.cast<String>().toSet(),
        final other => throw _refused(
          'bookmark "$name": "hidden" is a list of paths, not $other',
        ),
      },
      sections: switch (json['sections']) {
        null => null,
        final Map<Object?, Object?> sections => _sections(name, sections),
        final other => throw _refused(
          'bookmark "$name": "sections" is an object, not $other',
        ),
      },
      explode: number(json, 'explode', absent: 0.0),
      unknown: FormatDocument.nestedUnknownIn(json, known: _known),
      orbitUnknown: FormatDocument.nestedUnknownIn(orbit, known: _orbitKnown),
    );
  }

  /// The keys of a bookmark this version reads.
  static const Set<String> _known = <String>{
    'name',
    'orbit',
    'hidden',
    'sections',
    'explode',
  };

  /// The keys of a bookmark's `orbit` this version reads.
  static const Set<String> _orbitKnown = <String>{
    'target',
    'distance',
    'yaw',
    'pitch',
  };

  static ViewSections _sections(String name, Map<Object?, Object?> json) {
    try {
      return ViewSections.fromJson(json.cast<String, Object?>());
    } on TypeError catch (error, stackTrace) {
      Error.throwWithStackTrace(
        _refused('bookmark "$name": "sections" is not a section: $error'),
        stackTrace,
      );
    }
  }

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

  /// The keys of the bookmark this version does not read, as it read them,
  /// written back after its own: what a later version added. Not part of
  /// `==`, which compares the view.
  final Map<String, Object?> unknown;

  /// The same for the bookmark's `orbit` object.
  final Map<String, Object?> orbitUnknown;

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

  /// This bookmark as a map of plain values, with the keys it did not know
  /// after its own.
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
/// them in: [toJson] is versioned, and [BookmarkShelf.fromJson] refuses a
/// version newer than it reads rather than dropping what it cannot see. A
/// key it does not know — on the shelf, on a bookmark, in a bookmark's
/// orbit — is kept and written back.
final class BookmarkShelf {
  /// A shelf holding [bookmarks]; [unknown] is what a later version wrote
  /// on the shelf, kept to be written back.
  BookmarkShelf({
    Iterable<ViewBookmark> bookmarks = const <ViewBookmark>[],
    Map<String, Object?> unknown = const <String, Object?>{},
  }) : _bookmarks = List<ViewBookmark>.of(bookmarks),
       unknown = Map<String, Object?>.unmodifiable(unknown);

  /// Read back from [toJson]'s map.
  ///
  /// Throws a [DocumentFormatException] for a version newer than
  /// [formatVersion] or one that is not a whole number, and for a shelf or
  /// a bookmark that is not one.
  factory BookmarkShelf.fromJson(Map<String, Object?> json) {
    final said = json['version'];
    final version = said == null ? 1 : FormatSpec.wholeNumber(said);
    if (version == null || version < 1) {
      throw _refused('"version" is a whole number from 1, not $said');
    }
    if (version > formatVersion) {
      throw _refused(
        'written by format $version; this reads up to $formatVersion',
      );
    }
    return BookmarkShelf(
      bookmarks: switch (json['bookmarks']) {
        null => const <ViewBookmark>[],
        final List<Object?> entries => <ViewBookmark>[
          for (final entry in entries)
            switch (entry) {
              final Map<Object?, Object?> bookmark => ViewBookmark.fromJson(
                bookmark.cast<String, Object?>(),
              ),
              final other => throw _refused(
                'a bookmark is an object, not $other',
              ),
            },
        ],
        final other => throw _refused('"bookmarks" is a list, not $other'),
      },
      unknown: FormatDocument.nestedUnknownIn(
        json,
        known: const <String>{'version', 'bookmarks'},
      ),
    );
  }

  /// The keys of the shelf this version does not read, written back after
  /// its own.
  final Map<String, Object?> unknown;

  /// The version [toJson] writes.
  static const int formatVersion = 1;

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

  /// The shelf as a map of plain values.
  Map<String, Object?> toJson() => FormatDocument.writeNested(<String, Object?>{
    'version': formatVersion,
    'bookmarks': <Object?>[for (final b in _bookmarks) b.toJson()],
  }, unknown);
}

DocumentFormatException _refused(String why) =>
    DocumentFormatException('bookmarks: $why');
