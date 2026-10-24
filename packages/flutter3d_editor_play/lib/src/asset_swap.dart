/// What a hot reload's asset swap refused, read back from the game.
library;

import 'package:vm_service/vm_service.dart';

/// The extension a game's `HotSwap` answers its swaps on; with `last=true`
/// it answers the report of the swap the hot reload ran, rather than
/// running another.
const String assetSwapExtension = 'ext.flutter3d.assets.swap';

/// The files the game's own swap refused in the hot reload just run, each
/// as its path and why, from the isolate that registered
/// [assetSwapExtension] on [service].
///
/// **Empty when there is nothing to say**: a game that refused nothing, one
/// that runs no `HotSwap` (it never registered the extension), or one gone
/// while it was asked. The code went in either way; this is what the
/// assets made of it.
Future<List<String>> refusedByAssetSwap(VmService service) async {
  try {
    final vm = await service.getVM();
    for (final ref in vm.isolates ?? const <IsolateRef>[]) {
      final isolate = await service.getIsolate(ref.id!);
      final extensions = isolate.extensionRPCs ?? const <String>[];
      if (!extensions.contains(assetSwapExtension)) continue;
      final response = await service.callServiceExtension(
        assetSwapExtension,
        isolateId: ref.id,
        args: const <String, String>{'last': 'true'},
      );
      return switch (response.json?['refused']) {
        final List<Object?> lines => <String>[
          for (final line in lines)
            if (line is String) line,
        ],
        _ => const <String>[],
      };
    }
  } on Object {
    // A game that went away, or one that answers in a shape this build
    // does not read: the reload itself is said already.
  }
  return const <String>[];
}

/// [said], the tool's sentence for a hot reload that went in, with what
/// the assets refused after it, when they refused anything; a tool that
/// said nothing is said as the code having gone in.
String sayRefusedAssets(String said, List<String> refused) => _withRefused(
  said.isEmpty && refused.isNotEmpty ? 'The code went in' : said,
  refused,
);

String _withRefused(String said, List<String> refused) => switch (refused) {
  [] => said,
  [_] => '$said; one changed file kept the last version that loaded',
  _ =>
    '$said; ${refused.length} changed files kept the last version that '
        'loaded',
};
