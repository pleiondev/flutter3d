import 'dart:math' as math;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show DocumentFormatException;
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
/// with [ViewBookmark.fromJson], which ignores keys it does not know so a
/// later version can add to it.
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
  }) : target = Vector3.copy(target),
       hidden = Set<String>.unmodifiable(hidden),
       sections = sections ?? ViewSections.none;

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
  factory ViewBookmark.fromJson(Map<String, Object?> json) {
    final orbit = (json['orbit']! as Map).cast<String, Object?>();
    final target = (orbit['target']! as List<Object?>).cast<num>();
    return ViewBookmark(
      name: json['name']! as String,
      target: Vector3(
        target[0].toDouble(),
        target[1].toDouble(),
        target[2].toDouble(),
      ),
      distance: (orbit['distance']! as num).toDouble(),
      yaw: (orbit['yaw']! as num).toDouble(),
      pitch: (orbit['pitch']! as num).toDouble(),
      hidden: <String>{
        for (final path in (json['hidden'] as List<Object?>?) ?? const [])
          path! as String,
      },
      sections: switch (json['sections']) {
        final Map<Object?, Object?> sections => ViewSections.fromJson(
          sections.cast<String, Object?>(),
        ),
        _ => null,
      },
      explode: (json['explode'] as num?)?.toDouble() ?? 0.0,
    );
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
  );

  /// This bookmark as a map of plain values.
  Map<String, Object?> toJson() => <String, Object?>{
    'name': name,
    'orbit': <String, Object?>{
      'target': <double>[target.x, target.y, target.z],
      'distance': distance,
      'yaw': yaw,
      'pitch': pitch,
    },
    if (hidden.isNotEmpty) 'hidden': (hidden.toList()..sort()),
    if (!sections.isEmpty) 'sections': sections.toJson(),
    if (explode != 0.0) 'explode': explode,
  };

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
/// version newer than it reads rather than dropping what it cannot see.
final class BookmarkShelf {
  /// A shelf holding [bookmarks].
  BookmarkShelf({Iterable<ViewBookmark> bookmarks = const <ViewBookmark>[]})
    : _bookmarks = List<ViewBookmark>.of(bookmarks);

  /// Read back from [toJson]'s map.
  factory BookmarkShelf.fromJson(Map<String, Object?> json) {
    final version = (json['version'] as num?)?.toInt() ?? 1;
    if (version > formatVersion) {
      throw DocumentFormatException(
        'bookmarks written by format $version; this reads up to $formatVersion',
      );
    }
    return BookmarkShelf(
      bookmarks: <ViewBookmark>[
        for (final entry in (json['bookmarks'] as List<Object?>?) ?? const [])
          ViewBookmark.fromJson((entry! as Map).cast<String, Object?>()),
      ],
    );
  }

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
  Map<String, Object?> toJson() => <String, Object?>{
    'version': formatVersion,
    'bookmarks': <Object?>[for (final b in _bookmarks) b.toJson()],
  };
}
