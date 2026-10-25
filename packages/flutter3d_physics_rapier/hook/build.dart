// Gives `lib/src/rapier_bindings.dart` the Rapier library for the target:
// the pinned release's prebuilt binary, or `native/` built by cargo, or
// nothing — see `tool/hook/rapier_build.dart`. Nothing is not a failure:
// `RapierPhysics.isAvailable` is then false and a game stays on another
// backend.
import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';

import '../tool/hook/rapier_build.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    output.dependencies.addAll(rapierSources(input.packageRoot));
    final library = await rapierLibrary(
      input.config.code,
      packageRoot: input.packageRoot,
      shared: input.outputDirectoryShared,
      // ignore: avoid_print
      say: print,
    );
    if (library == null) return;
    output.assets.code.add(
      CodeAsset(
        package: input.packageName,
        name: 'src/rapier_bindings.dart',
        linkMode: DynamicLoadingBundled(),
        file: library,
      ),
    );
  });
}
