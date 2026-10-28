/// Writes the hub's static mirror from the server's store: the tree a public
/// bucket serves at mirror.models.pleion.dev.
///
///     dart run tool/hub_mirror.dart <store> <out> [--server <name>]
///
/// `<store>` is the server's `MODELS_HUB_DIR`; `<out>` is a directory synced
/// to the bucket afterwards (`rclone sync <out> r2:<bucket>`). Run again, it
/// copies only new files and deletes the files of withdrawn versions, so the
/// sync that follows deletes them from the bucket too. `--server` is the name
/// the mirror's `hello.json` gives, `mirror.models.pleion.dev` by default.
library;

import 'dart:io';

import 'package:flutter3d_models/src/hub/hub_mirror.dart';
import 'package:flutter3d_models/src/hub/hub_store.dart';

Future<void> main(List<String> arguments) async {
  final rest = <String>[...arguments];
  final named = rest.indexOf('--server');
  final server = named < 0 || named + 1 >= rest.length
      ? 'mirror.models.pleion.dev'
      : rest[named + 1];
  if (named >= 0) rest.removeRange(named, (named + 2).clamp(0, rest.length));
  if (rest.length != 2) {
    stderr.writeln(
      'usage: dart run tool/hub_mirror.dart <store> <out> [--server <name>]',
    );
    exitCode = 64; // EX_USAGE
    return;
  }
  final store = DirectoryHubStore(rest[0]);
  if (!store.root.existsSync()) {
    stderr.writeln('no hub store at ${rest[0]}');
    exitCode = 66; // EX_NOINPUT
    return;
  }
  final report = await exportHubMirror(
    store,
    Directory(rest[1]),
    server: server,
  );
  stdout.writeln('mirror ${rest[1]}: $report');
}
