import 'dart:convert';

import 'package:flutter3d_app/flutter3d_app.dart'
    show Storage, StorageException, defaultStorage;
import 'package:flutter3d_editor_core/flutter3d_editor_core.dart'
    show EditorViewports;
import 'package:flutter3d_editor_widgets/flutter3d_editor_widgets.dart'
    show DockArrangement;

import 'recent_projects.dart';

/// Where the docked panels were, and how the picture was split, kept
/// between launches, per person.
///
/// Beside `recent.json` in the same [Storage], for the same reasons that file
/// gives: the directory is per platform and per user, a read that finds
/// nothing is a first launch, and a write goes through a rename. A layout is
/// a convenience; one that could not be read is the default layout, and one
/// that could not be written costs somebody a drag next time, so neither is
/// ever reported as a failure.
final class LayoutMemory {
  /// A memory kept in [storage], the editor's own directory unless a test
  /// hands in another.
  LayoutMemory({Storage? storage})
    : storage = storage ?? defaultStorage(RecentProjects.appName);

  static const String _name = 'layout.json';

  /// The picture's panes, beside the panels rather than inside their file:
  /// `layout.json` is a [DockArrangement] as an earlier editor wrote it, and
  /// a second key in it would be a key that editor drops on its next write.
  static const String _viewportsName = 'viewports.json';

  /// Where the layout is kept, as `layout.json`.
  final Storage storage;

  /// The layout kept last time, or the default when none was kept or it does
  /// not read.
  Future<DockArrangement> read() async {
    final text = await storage.read(_name);
    if (text == null) return const DockArrangement();
    try {
      return DockArrangement.fromJson(jsonDecode(text));
    } on FormatException {
      return const DockArrangement();
    }
  }

  /// How the picture was split last time — the layout, each pane's angle,
  /// centre, span and cut, and the active pane — or one pane, the fly
  /// camera's, when none was kept or it does not read.
  Future<EditorViewports> readViewports() async {
    final text = await storage.read(_viewportsName);
    if (text == null) return EditorViewports();
    try {
      return EditorViewports.fromJson(jsonDecode(text));
    } on FormatException {
      return EditorViewports();
    }
  }

  /// Writes [viewports] down, dropping a refusal as [write] does.
  Future<void> writeViewports(EditorViewports viewports) async {
    try {
      await storage.write(
        _viewportsName,
        const JsonEncoder.withIndent('  ').convert(viewports.toJson()),
      );
    } on StorageException {
      // The picture opens as one pane next launch.
    }
  }

  /// Writes [arrangement] down. A layout that could not be kept costs the
  /// panels' places next launch and nothing else, so a refusal is dropped.
  Future<void> write(DockArrangement arrangement) async {
    try {
      await storage.write(
        _name,
        const JsonEncoder.withIndent('  ').convert(arrangement.toJson()),
      );
    } on StorageException {
      // The panels open in their default places next launch.
    }
  }
}
