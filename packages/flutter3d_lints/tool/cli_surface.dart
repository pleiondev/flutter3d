// Prints `flutter3d_lints:migrate`'s whole surface — the usage, the exit
// codes and the `--json` keys — as `api/flutter3d_lints.cli` commits it.
//
//   dart tool/cli_surface.dart > api/flutter3d_lints.cli
//
// From a file that imports nothing but the contract, so the repository's
// structure check can run it without compiling the analyzer.
import 'dart:io';

import 'package:flutter3d_lints/src/migration/migrate_cli.dart';

void main() => stdout.write(migrateSurface());
