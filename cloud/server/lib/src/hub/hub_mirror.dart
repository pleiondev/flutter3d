/// The hub's static mirror: the public tree the server answers, written out
/// as files a bucket serves with no code behind it.
///
/// ```text
/// <out>/hello.json                     the mirror's own hello, no mirrors
/// <out>/models/<uuid>/<n>.json         the server's answer, byte for byte
/// <out>/blobs/<sha256>.<format>        the file
/// ```
///
/// **A byte copy, not a second implementation.** Each answer is the same
/// `HubService.answerOf` the server sends, its file named relative to it, so
/// the client resolves the mirror's answer to the mirror's file. A withdrawn
/// version is written as its `withdrawn` refusal, which the client reads from
/// a 200 as readily as from the server's 410, and its file is not copied.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_hub/flutter3d_hub.dart';

import 'hub_service.dart';
import 'hub_store.dart';

/// What [exportHubMirror] did.
final class HubMirrorReport {
  const HubMirrorReport({
    required this.answers,
    required this.withdrawn,
    required this.blobsWritten,
    required this.blobsKept,
    required this.removed,
  });

  /// Answers written for versions that resolve.
  final int answers;

  /// Withdrawn versions, written as refusals.
  final int withdrawn;

  /// Files copied this run.
  final int blobsWritten;

  /// Files already in the tree with the right size, left alone: a file's
  /// name is its hash, so one that is there is the file.
  final int blobsKept;

  /// Files in `blobs/` no version names any more (withdrawn), deleted.
  final int removed;

  @override
  String toString() =>
      '$answers answers, $withdrawn withdrawn, $blobsWritten files copied, '
      '$blobsKept already there, $removed removed';
}

/// Writes [store]'s public tree into [out] for a mirror calling itself
/// [server]. Run again, it copies only the files that are new.
///
/// The mirror's `hello` announces no mirrors of its own, so a client never
/// walks from one mirror to another and back.
Future<HubMirrorReport> exportHubMirror(
  DirectoryHubStore store,
  Directory out, {
  required String server,
}) async {
  final encoder = const JsonEncoder.withIndent('  ');
  Future<void> write(String path, Map<String, Object?> json) async {
    final file = File('${out.path}/$path');
    await file.parent.create(recursive: true);
    await file.writeAsString('${encoder.convert(json)}\n', flush: true);
  }

  await write(
    'hello.json',
    HubHello(protocol: HubProtocol.version, server: server).toJson(),
  );
  var answers = 0;
  var withdrawn = 0;
  var written = 0;
  var kept = 0;
  final served = <String>{};
  for (final record in await store.all()) {
    final path = 'models/${record.uuid}/${record.version}.json';
    if (record.state == HubVersionState.withdrawn) {
      withdrawn++;
      await write(
        path,
        HubService.refusalJson(
          HubRefusal.withdrawn,
          record.note ?? 'it was taken out of circulation.',
        ),
      );
      continue;
    }
    answers++;
    await write(path, HubService.answerOf(record));
    final blobPath = HubService.blobPathOf(record);
    served.add(blobPath.split('/').last);
    final target = File('${out.path}/$blobPath');
    if (await target.exists() && await target.length() == record.bytes) {
      kept++;
      continue;
    }
    final source = await store.blob(record.sha256);
    if (source == null) {
      throw StateError(
        'hub store ${store.root.path} names ${record.sha256} for '
        '${record.reference} and has no such file.',
      );
    }
    await target.parent.create(recursive: true);
    await source.copy(target.path);
    written++;
  }
  var removed = 0;
  final blobs = Directory('${out.path}/blobs');
  if (await blobs.exists()) {
    await for (final entry in blobs.list()) {
      if (entry is File &&
          !served.contains(entry.path.split(Platform.pathSeparator).last)) {
        await entry.delete();
        removed++;
      }
    }
  }
  return HubMirrorReport(
    answers: answers,
    withdrawn: withdrawn,
    blobsWritten: written,
    blobsKept: kept,
    removed: removed,
  );
}
