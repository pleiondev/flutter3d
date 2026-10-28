/// Publishes a file to the hub's store as the operator, on the machine that
/// holds it: how the cookbook's models get their first references.
///
///     dart run tool/hub_publish.dart <store> <file> --license <id>
///         [--name <name>] [--author <author>] [--uuid <uuid>]
///
/// Prints the pinned reference (`<uuid>@<n>#sha256=…`) to write into code.
/// With `--uuid`, the file is the next version of that model. The same
/// checks as `POST /api/v1/hub/models`: a licence, a .glb or an .f3d, the
/// size limit.
library;

import 'dart:io';

import 'package:flutter3d_models/src/hub/hub_service.dart';
import 'package:flutter3d_models/src/hub/hub_store.dart';

Future<void> main(List<String> arguments) async {
  final options = <String, String>{};
  final positional = <String>[];
  for (var i = 0; i < arguments.length; i++) {
    final argument = arguments[i];
    if (argument.startsWith('--') && i + 1 < arguments.length) {
      options[argument.substring(2)] = arguments[++i];
    } else {
      positional.add(argument);
    }
  }
  if (positional.length != 2 || options['license'] == null) {
    stderr.writeln(
      'usage: dart run tool/hub_publish.dart <store> <file> --license <id> '
      '[--name <name>] [--author <author>] [--uuid <uuid>]',
    );
    exitCode = 64; // EX_USAGE
    return;
  }
  final service = HubService(
    store: DirectoryHubStore(positional[0]),
    // The operator's own models are not held to an account's quota.
    settings: const HubSettings(
      server: 'models.pleion.dev',
      quotaBytes: 1 << 40,
    ),
  );
  final answer = await service.publish(
    HubPublish(
      caller: const HubCaller('pleion', moderator: true),
      bytes: File(positional[1]).readAsBytesSync(),
      license: options['license'],
      uuid: options['uuid'],
      name: options['name'],
      author: options['author'],
    ),
  );
  final body = answer.body ?? const <String, Object?>{};
  if (answer.status != 201) {
    stderr.writeln('refused: ${body['error']}');
    exitCode = 65; // EX_DATAERR
    return;
  }
  stdout.writeln(body['reference']);
}
