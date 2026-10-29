// What a versioned tape's harness reads natively: a file the script staged
// beside it, in the application's `test/tape_parity/`, from the
// application's root the test runs in.
import 'dart:io';

/// Where the core's WebAssembly module is staged; unused natively, where
/// the package's hook built the library.
const String stagedCoreUrl = '/tape_parity/f3d_physics.wasm';

/// Where Rapier's WebAssembly module is staged; unused natively.
const String stagedRapierUrl = '/tape_parity/f3d_rapier.wasm';

/// The text of the staged file [name].
Future<String> readStaged(String name) async {
  final file = File('test/tape_parity/$name');
  if (!file.existsSync()) {
    throw StateError(
      '${file.path} is not staged: run tool/digest_platforms.sh versioned',
    );
  }
  return file.readAsString();
}
