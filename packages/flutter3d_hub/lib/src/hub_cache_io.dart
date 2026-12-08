// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_reads_no_clock

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'hub_cache.dart';
import 'hub_protocol.dart';
import 'hub_reference.dart';
import 'hub_refused.dart';

/// A cache in a directory: `files/<sha256>` for the files and
/// `models/<uuid>@<n>.json` for the `resolve` answers.
///
/// Each file is written beside its place and renamed into it, so a program
/// killed mid-write leaves a stray temporary file, never a short copy under
/// a hash; a copy that is short anyway (a disk gone bad) fails the hash the
/// client checks on every read and is fetched again.
final class DirectoryHubCache extends HubCache {
  /// A cache in [path], made when it is first written.
  DirectoryHubCache(this.path);

  /// The directory.
  final String path;

  File _file(String sha256) => File('$path/files/$sha256');

  File _model(HubReference reference) =>
      File('$path/models/${reference.withoutChecksum}.json');

  @override
  Future<Uint8List?> read(String sha256) async {
    final file = _file(sha256);
    try {
      return await file.readAsBytes();
    } on FileSystemException {
      return null;
    }
  }

  @override
  Future<void> write(String sha256, Uint8List bytes) =>
      _writeAtomically(_file(sha256), bytes);

  @override
  Future<void> remove(String sha256) async {
    try {
      await _file(sha256).delete();
    } on FileSystemException {
      // Already gone.
    }
  }

  @override
  Future<HubModel?> model(HubReference reference) async {
    try {
      final text = await _model(reference).readAsString();
      final json = jsonDecode(text);
      if (json is! Map<String, Object?>) return null;
      return HubModel.fromJson(json);
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    } on HubRefusedException {
      // An answer kept by a client that read it differently: asked again.
      return null;
    }
  }

  @override
  Future<void> keepModel(HubModel model) => _writeAtomically(
    _model(model.reference),
    utf8.encode(jsonEncode(model.toJson())),
  );

  static Future<void> _writeAtomically(File file, List<int> bytes) async {
    await file.parent.create(recursive: true);
    final temporary = File(
      '${file.path}.${pid}_${DateTime.now().microsecondsSinceEpoch}.part',
    );
    await temporary.writeAsBytes(bytes, flush: true);
    await temporary.rename(file.path);
  }
}
