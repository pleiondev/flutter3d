/// What a plugin's importer is told about a file, asked of the project by
/// the server that runs the importer.
library;

/// Answers the settings a plugin's importer is handed for the file
/// [ImportSettingsQuery] names: the plugin's own settings for that file,
/// by name without its id. `flutter3d_build`'s `manifestImportSettings`
/// reads them from a project's `flutter3d_assets.yaml`.
typedef ImportSettingsLookup = Map<String, Object?> Function(
  ImportSettingsQuery query,
);

/// The file and the plugin an [ImportSettingsLookup] is asked about.
///
/// **A value, not positional parameters**, so a minor adds what a lookup
/// may want to match on (the target platform, the texture family, the
/// importer's own id) as fields of this class, and a lookup written
/// against 1.0 reads the same fields it did.
final class ImportSettingsQuery {
  /// The settings of [plugin]'s importer for the file at [path].
  const ImportSettingsQuery({required this.path, required this.plugin});

  /// The file, as the server resolved it: absolute, or relative to the
  /// project's root.
  final String path;

  /// The importer's namespace: the plugin's id, `acme_sample` of
  /// `acme_sample.embers`.
  final String plugin;

  @override
  String toString() => 'ImportSettingsQuery($path, $plugin)';
}
