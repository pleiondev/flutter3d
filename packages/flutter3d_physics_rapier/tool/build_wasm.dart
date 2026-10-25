/// Builds the Rapier library for the browser, `web/f3d_rapier.wasm`, the
/// module `RapierPhysics.load` fetches.
///
/// ```sh
/// dart run tool/build_wasm.dart [target dir]
/// ```
///
/// cargo builds `native/` for `wasm32-unknown-unknown` in release (rustup
/// adds the target: `rustup target add wasm32-unknown-unknown`), into the
/// target dir when given, else `native/target`, and the module is copied
/// over the one the package carries. Run it after any change to
/// `native/src/lib.rs`: the browser has no build hook, so the module in the
/// package is the one every web app ships. The module imports nothing.
library;

import 'dart:io';

Future<void> main(List<String> args) async {
  final package = File.fromUri(Platform.script).parent.parent;
  final native = Directory('${package.path}/native');
  final target = args.isNotEmpty ? args.first : '${native.path}/target';
  final cargo = await Process.start(
    'cargo',
    <String>[
      'build',
      '--release',
      '--lib',
      '--target',
      'wasm32-unknown-unknown',
      '--target-dir',
      target,
    ],
    workingDirectory: native.path,
    mode: ProcessStartMode.inheritStdio,
  );
  final code = await cargo.exitCode;
  if (code != 0) {
    stderr.writeln('cargo failed ($code)');
    exitCode = code;
    return;
  }
  final built = File('$target/wasm32-unknown-unknown/release/f3d_rapier.wasm');
  final out = File('${package.path}/web/f3d_rapier.wasm');
  out.parent.createSync(recursive: true);
  built.copySync(out.path);
  stdout.writeln('${out.path}: ${out.lengthSync()} bytes');
}
