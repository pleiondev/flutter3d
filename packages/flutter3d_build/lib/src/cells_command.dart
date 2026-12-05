/// `flutter3d cells`: cuts each level named on the command line into the
/// files a streamed world loads cell by cell.
///
///     flutter3d cells assets/levels/valley.json
///     flutter3d cells --cell 32 --ground -o assets/cells assets/levels/*.json
///
/// The files are the ones `writeLevelCells` writes: `<level>.json` for the
/// shared part, `<level>@<cell>.json` for each cell and the manifest
/// `<level>.cells.json` last, named by the level's own name. Deterministic,
/// so CI can cut and compare with what is committed.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_sim/flutter3d_sim.dart' show Level, WorldCellGrid;

import 'cli_contract.dart';
import 'level_cells_build.dart';

/// Runs `flutter3d cells [arguments]` and returns its exit code
/// ([CliExit]): 0 when every level was cut, 1 when one could not be read
/// or would be written over its own input, 2 for a command line it cannot
/// read.
int runCells(List<String> arguments, {IOSink? out, IOSink? err}) {
  final say = out ?? stdout;
  final complain = err ?? stderr;
  if (arguments.contains('-h') || arguments.contains('--help')) {
    say.writeln(cellsUsage);
    return CliExit.ok;
  }
  int usage(String why) {
    complain.writeln('$why\n\n$cellsUsage');
    return CliExit.usage;
  }

  if (cliOptions['cells']!.unknownIn(arguments) case final String bad) {
    return usage(unknownOption(bad));
  }
  final sizes = <double>[];
  final outputs = <String>[];
  final paths = <String>[];
  var layered = false;
  var ground = false;
  for (var i = 0; i < arguments.length; i++) {
    final argument = arguments[i];
    String valueOf(String name) => argument == name
        ? (++i < arguments.length ? arguments[i] : '')
        : argument.substring(name.length + 1);
    final option = argument.split('=').first;
    switch (option) {
      case '--layered':
        layered = true;
      case '--ground':
        ground = true;
      case '--cell':
        final size = double.tryParse(valueOf('--cell'));
        if (size == null || !(size > 0) || !size.isFinite) {
          return usage('--cell takes a size in metres above 0');
        }
        sizes.add(size);
      case '-o' || '--output':
        outputs.add(valueOf(option));
      default:
        paths.add(argument);
    }
  }
  if (outputs.any((String o) => o.isEmpty)) {
    return usage('--output takes a directory');
  }
  if (paths.isEmpty) return usage('No level named.');
  final grid = WorldCellGrid(sizes.lastOrNull ?? 16.0, layered: layered);

  var failed = false;
  for (final path in paths) {
    final file = File(path);
    if (!file.existsSync()) {
      complain.writeln('$path: not there');
      failed = true;
      continue;
    }
    final Level level;
    try {
      level = Level.fromJson(
        jsonDecode(file.readAsStringSync()) as Map<String, Object?>,
      );
    } on FormatException catch (error) {
      complain.writeln('$path: not a level: ${error.message}');
      failed = true;
      continue;
    }
    final into = Directory(
      outputs.lastOrNull ?? '${file.parent.path}${Platform.pathSeparator}cells',
    );
    // The shared part is `<level>.json`: cut into the level's own folder
    // under its own name, it would replace the level it was cut from.
    final shared = File(
      '${into.path}${Platform.pathSeparator}${level.name}.json',
    );
    if (shared.absolute.path == file.absolute.path) {
      complain.writeln(
        '$path: its shared part would be written over it; '
        'name another directory with -o',
      );
      failed = true;
      continue;
    }
    final manifest = writeLevelCells(level, grid, into, streamGround: ground);
    say.writeln(
      '${into.path}${Platform.pathSeparator}${manifest.file}: '
      '${manifest.cells.length} cells of ${grid.size}m'
      '${ground ? ', ground streamed' : ''}',
    );
  }
  return failed ? CliExit.failure : CliExit.ok;
}
