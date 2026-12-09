/// One rule for the version numbers of the engine's two wire surfaces, the
/// MCP servers' tools and the `ext.flutter3d.*` VM service extensions,
/// derived from their snapshots against the last release.
///
/// **The minor moves on any addition**, the same on both surfaces: a tool,
/// an extension, a parameter or a result key added since the release moves
/// the number a minor past the one the release announced, and a break moves
/// the major. A client that cached what it may send and expect under one
/// number can then tell from the number alone whether that still holds.
///
/// Each MCP server announces its own number (the `schema` line of its
/// `api/<package>.mcp`); the VM surface has one, `vmSchemaVersion` in
/// `flutter3d_plugin_api`, over every package's `api/<package>.vm`, because
/// a tool attached to a game sees one `ext.flutter3d.version` whichever
/// package registered the extension.
library;

import '../../structure/api.dart';
import '../../structure/schema.dart';

/// The snapshots and the VM number at a release, or now.
typedef WireSurface = ({
  /// Each `api/<package>.mcp` and `api/<package>.vm`, by its path.
  Map<String, String> snapshots,

  /// `vmSchemaVersion` as announced.
  String vmSchemaVersion,
});

/// Each place where [now] grew or broke since [released] and the number
/// that announces it did not move as far, as one sentence each; empty when
/// every number moved with its surface.
///
/// A server or snapshot new since the release promised nothing yet, and is
/// left alone.
List<String> wireVersionProblems({
  required WireSurface released,
  required WireSurface now,
  String release = 'the release',
}) {
  final problems = <String>[];
  final vmChanges = <ApiChange>[];
  for (final MapEntry(key: path, value: before) in released.snapshots.entries) {
    final after = now.snapshots[path];
    if (after == null) continue;
    final changes = classifySchema(before, after);
    if (path.endsWith('.vm')) {
      vmChanges.addAll(changes);
      continue;
    }
    final promised = schemaVersions(before);
    final announced = schemaVersions(after);
    for (final server in promised.keys.where(announced.containsKey)) {
      final own = changes.where((ApiChange c) => c.library == server).toList();
      if (_problem(own, promised[server]!, announced[server]!)
          case final String problem) {
        problems.add(
          'the MCP server `$server` ($path) $problem since $release; move '
          'the schema version it announces',
        );
      }
    }
  }
  if (_problem(vmChanges, released.vmSchemaVersion, now.vmSchemaVersion)
      case final String problem) {
    problems.add(
      'the VM service extensions (${now.snapshots.keys.where((String p) => p.endsWith('.vm')).join(', ')}) '
      '$problem since $release; move `vmSchemaVersion` in '
      'flutter3d_plugin_api',
    );
  }
  return problems;
}

/// What is wrong with going from [before] to [after] for [changes], or null.
String? _problem(List<ApiChange> changes, String before, String after) {
  final needed = requiredBump(changes);
  final v0 = parseVersion(before);
  final v1 = parseVersion(after);
  if (needed == Bump.none || v0 == null || v1 == null) return null;
  if (bumpIsEnough(needed, v0, v1)) return null;
  final grew = needed == Bump.major ? 'broke' : 'grew';
  final digit = needed == Bump.major ? 'major' : 'minor';
  final subjects = <String>{for (final c in changes) c.subject}.take(4);
  return '$grew (${changes.length} changes: ${subjects.join(', ')}'
      '${changes.length > subjects.length ? ', …' : ''}), and its version '
      '$after is not a $digit past $before';
}

/// `vmSchemaVersion`'s value in [source], Dart that declares it (the
/// library or an `.api` snapshot), or null when it declares none.
String? vmSchemaVersionIn(String source) =>
    RegExp(r"""const String vmSchemaVersion = '([^']+)'""")
        .firstMatch(source)
        ?.group(1);
