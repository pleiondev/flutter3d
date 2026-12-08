// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_reads_no_clock

/// `flutter3d render`: a model's thumbnail and turntable, drawn on the
/// software rasteriser with no GPU — what a product catalogue's CI asks for.
///
///     flutter3d render chair.glb -o thumbnails
///     flutter3d render --size 800x600 --turntable=48 assets/products/
///
/// **On the software rasteriser on purpose.** A CI runner has no GPU, and
/// the pictures are the same bytes on every machine, so a catalogue rebuilt
/// from the same models is the same catalogue and a changed thumbnail means
/// a changed model. The drawing is `ModelStudio`'s; this is its command
/// line: what to read, where to write, and what each run reports.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show LinearColor;
import 'package:flutter3d_model_core/flutter3d_model_core.dart'
    show ModelStudio, encodeTurntable;

import 'cli_contract.dart';
import 'convert.dart' show decodeModelFile;

/// The suffixes a directory named on the command line is searched for.
const Set<String> _modelSuffixes = <String>{
  '.glb',
  '.gltf',
  '.obj',
  '.stl',
  '.ply',
};

/// The largest side `render` draws: past it a software frame takes minutes,
/// and a catalogue that wants larger wants a GPU.
const int _maxSide = 4096;

/// Runs `flutter3d render [arguments]` and returns its exit code
/// ([CliExit]): 0 when every model was drawn, 1 when one could not be read
/// or drawn, 2 for a command line it cannot read.
Future<int> runRender(List<String> arguments) async {
  if (arguments.contains('-h') || arguments.contains('--help')) {
    stdout.writeln(renderUsage);
    return CliExit.ok;
  }
  int usage(String why) {
    stderr.writeln('$why\n\n$renderUsage');
    return CliExit.usage;
  }

  if (cliOptions['render']!.unknownIn(arguments) case final String bad) {
    return usage(unknownOption(bad));
  }
  final settings = _RenderSettings.parse(arguments);
  if (settings.refused case final String why) return usage(why);
  if (settings.inputs.isEmpty) return usage('No model named.');

  final models = <String>[];
  final reports = <Map<String, Object?>>[];
  for (final input in settings.inputs) {
    if (Directory(input).existsSync()) {
      final found = <String>[
        for (final entity in Directory(input).listSync(recursive: true))
          if (entity is File &&
              _modelSuffixes.contains(_suffix(entity.path).toLowerCase()))
            entity.path,
      ]..sort();
      models.addAll(found);
      if (found.isEmpty) {
        reports.add(_failed(input, 'the directory holds no model'));
      }
    } else {
      models.add(input);
    }
  }

  Directory(settings.output).createSync(recursive: true);
  for (final model in models) {
    reports.add(await _renderOne(model, settings));
  }

  final failed = reports.any((r) => r['outcome'] != 'drawn');
  if (settings.json) {
    stdout.writeln(
      const JsonEncoder.withIndent('  ').convert(
        cliJson('render', <String, Object?>{
          'output': settings.output,
          'models': reports,
        }),
      ),
    );
  } else {
    for (final report in reports) {
      final input = report['input'];
      if (report['outcome'] != 'drawn') {
        stderr.writeln('$input: ${report['error']}');
        continue;
      }
      stdout.writeln(
        '$input: ${(report['written']! as List<Object?>).join(', ')} '
        '(${report['milliseconds']} ms)',
      );
      for (final warning in report['warnings']! as List<Object?>) {
        stdout.writeln('  $warning');
      }
    }
  }
  return failed ? CliExit.failure : CliExit.ok;
}

Map<String, Object?> _failed(String input, String error) => <String, Object?>{
  'input': input,
  'outcome': 'failed',
  'error': error,
  'written': const <String>[],
  'warnings': const <String>[],
};

Future<Map<String, Object?>> _renderOne(
  String path,
  _RenderSettings settings,
) async {
  if (!File(path).existsSync()) return _failed(path, 'no such file');
  final ModelDocument document;
  try {
    document = await decodeModelFile(path, root: File(path).parent.path);
  } on Object catch (error) {
    return _failed(path, 'could not read it: $error');
  }
  final clock = Stopwatch()..start();
  final device = CpuDevice(
    width: settings.width,
    height: settings.height,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  );
  final written = <String>[];
  final name = _stem(path);
  String target(String file) => '${settings.output}/$file';
  try {
    final studio = await ModelStudio.open(
      document,
      device: device,
      width: settings.width,
      height: settings.height,
      background: settings.background,
      shadows: settings.shadows,
    );
    try {
      final still = target('$name.png');
      File(still).writeAsBytesSync(
        await studio.shootPng(yaw: settings.yaw, pitch: settings.pitch),
      );
      written.add(still);
      if (settings.turntable case final int frames) {
        final turn = await studio.turntable(
          frames: frames,
          pitch: settings.pitch,
          startYaw: settings.yaw,
        );
        final animated = target('$name.turntable.png');
        File(animated).writeAsBytesSync(
          encodeTurntable(
            turn,
            width: settings.width,
            height: settings.height,
            frameTime: Duration(milliseconds: settings.frameMilliseconds),
          ),
        );
        written.add(animated);
        if (settings.frames) {
          final digits = '${frames - 1}'.length.clamp(3, 6);
          for (final (i, rgba) in turn.indexed) {
            final frame = target('${name}_${'$i'.padLeft(digits, '0')}.png');
            File(frame).writeAsBytesSync(
              encodeCompressedPng(settings.width, settings.height, rgba),
            );
            written.add(frame);
          }
        }
      }
      return <String, Object?>{
        'input': path,
        'outcome': 'drawn',
        'written': written,
        'warnings': studio.warnings,
        'milliseconds': clock.elapsedMilliseconds,
      };
    } finally {
      studio.dispose();
    }
  } on Object catch (error) {
    return <String, Object?>{
      ..._failed(path, 'could not draw it: $error'),
      'written': written,
    };
  } finally {
    device.dispose();
  }
}

String _suffix(String path) {
  final file = path.split(Platform.pathSeparator).last.split('/').last;
  final dot = file.lastIndexOf('.');
  return dot <= 0 ? '' : file.substring(dot);
}

String _stem(String path) {
  final file = path.split(Platform.pathSeparator).last.split('/').last;
  final dot = file.lastIndexOf('.');
  return dot <= 0 ? file : file.substring(0, dot);
}

/// What one `flutter3d render` command line asks for.
final class _RenderSettings {
  _RenderSettings({
    this.inputs = const <String>[],
    this.output = '.',
    this.width = 512,
    this.height = 512,
    this.yaw = math.pi / 4,
    this.pitch = math.pi / 6,
    this.turntable,
    this.frames = false,
    this.frameMilliseconds = 83,
    this.background = LinearColor.transparent,
    this.shadows = false,
    this.json = false,
    this.refused,
  });

  final List<String> inputs;
  final String output;
  final int width;
  final int height;

  /// Round from the front, in degrees.
  final double yaw;

  /// Up from level, in degrees.
  final double pitch;
  final int? turntable;
  final bool frames;
  final int frameMilliseconds;
  final LinearColor background;
  final bool shadows;
  final bool json;

  /// Why the command line cannot be run, or null when it can.
  final String? refused;

  static _RenderSettings parse(List<String> arguments) {
    final inputs = <String>[];
    var output = '.';
    var width = 512;
    var height = 512;
    var yaw = math.pi / 4;
    var pitch = math.pi / 6;
    int? turntable;
    var frames = false;
    var frameMilliseconds = 83;
    var background = LinearColor.transparent;
    var shadows = false;
    var json = false;
    _RenderSettings refuse(String why) => _RenderSettings(refused: why);

    for (var i = 0; i < arguments.length; i++) {
      final argument = arguments[i];
      final equals = argument.indexOf('=');
      final name = argument.startsWith('-') && equals > 0
          ? argument.substring(0, equals)
          : argument;
      String? value() => equals > 0 && argument.startsWith('-')
          ? argument.substring(equals + 1)
          : (++i < arguments.length ? arguments[i] : null);
      switch (name) {
        case '-o' || '--output':
          final dir = value();
          if (dir == null || dir.isEmpty) return refuse('-o names a directory');
          output = dir;
        case '--size':
          final text = value() ?? '';
          final match = RegExp(r'^(\d+)(?:x(\d+))?$').firstMatch(text);
          final w = int.tryParse(match?[1] ?? '');
          final h = int.tryParse(match?[2] ?? match?[1] ?? '');
          if (w == null || h == null || w < 1 || h < 1) {
            return refuse('--size takes <side> or <width>x<height> in pixels');
          }
          if (w > _maxSide || h > _maxSide) {
            return refuse('--size draws up to $_maxSide on a side');
          }
          (width, height) = (w, h);
        case '--yaw' || '--pitch':
          final degrees = double.tryParse(value() ?? '');
          if (degrees == null) return refuse('$name takes degrees');
          if (name == '--yaw') {
            yaw = degrees * math.pi / 180;
          } else {
            pitch = degrees * math.pi / 180;
          }
        case '--turntable':
          if (equals > 0) {
            final count = int.tryParse(argument.substring(equals + 1));
            if (count == null || count < 1) {
              return refuse('--turntable=<frames> takes a count above 0');
            }
            turntable = count;
          } else {
            turntable = 36;
          }
        case '--frames':
          frames = true;
        case '--frame-ms':
          final ms = int.tryParse(value() ?? '');
          if (ms == null || ms < 1) {
            return refuse('--frame-ms takes milliseconds above 0');
          }
          frameMilliseconds = ms;
        case '--background':
          final text = (value() ?? '').toLowerCase();
          if (text == 'transparent') {
            background = LinearColor.transparent;
            break;
          }
          final hex = RegExp(r'^#?([0-9a-f]{6})$').firstMatch(text)?[1];
          if (hex == null) {
            return refuse('--background takes #rrggbb or transparent');
          }
          int channel(int at) =>
              int.parse(hex.substring(at, at + 2), radix: 16);
          background = LinearColor.fromSrgb(
            channel(0) / 255,
            channel(2) / 255,
            channel(4) / 255,
            1,
          );
        case '--shadows':
          shadows = true;
        case '--json':
          json = true;
        default:
          inputs.add(argument);
      }
    }
    if (frames && turntable == null) {
      return refuse('--frames writes the frames of a --turntable');
    }
    return _RenderSettings(
      inputs: inputs,
      output: output,
      width: width,
      height: height,
      yaw: yaw,
      pitch: pitch,
      turntable: turntable,
      frames: frames,
      frameMilliseconds: frameMilliseconds,
      background: background,
      shadows: shadows,
      json: json,
    );
  }
}
