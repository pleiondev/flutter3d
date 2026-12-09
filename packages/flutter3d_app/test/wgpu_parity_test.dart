/// How far wgpu on another adapter lands from the two committed sets, per
/// scene: lavapipe's Vulkan in a Linux container, WARP's Direct3D 12 on a
/// Windows runner, a real GPU on either.
///
///     packages/flutter3d/tool/golden.sh --wgpu --out=DIR
///     F3D_WGPU_FRAMES=DIR flutter test test/wgpu_parity_test.dart
///
/// Skipped without `F3D_WGPU_FRAMES`, so the ordinary suite never runs it:
/// the frames come from a golden run on the machine in question, which
/// `tool/wgpu_vulkan_docker.sh` and the Windows jobs make. Each frame is
/// compared at the channel tolerance every set uses with the wgpu set a
/// Mac recorded on Metal (`flutter3d_wgpu/test/goldens`) and with
/// Impeller's (`flutter3d/test/goldens`), and both numbers are printed.
///
/// **The line is Impeller's, at 0.42% of the frame**, or where the Metal
/// set is already further from Impeller than that (the coverage edges of
/// `alpha-to-coverage` and `billboard-labels`), the Metal set's own
/// distance, measured here from the two committed sets: another adapter is
/// held to what wgpu on Metal does, never to more. Not a reference set of
/// its own, because lavapipe's pictures move with Mesa's version and its
/// host's vector width, and WARP's with Windows'; SUPPORT.md keeps the
/// measurements and says what the scenes past the line are.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter3d_core/formats.dart' show decodePng;
import 'package:flutter3d_cpu/flutter3d_cpu.dart' show compareFrames;
import 'package:flutter_test/flutter_test.dart';

/// Per channel, on 0..255: the number every other set is compared at.
const int _channel = 8;

/// The parity line with Impeller, in percent of the frame's pixels.
const double _parity = 0.42;

void main() {
  final frames = Platform.environment['F3D_WGPU_FRAMES'] ?? '';
  if (frames.isEmpty) {
    test(
      'wgpu frames from another adapter hold parity with Impeller',
      () {},
      skip: 'F3D_WGPU_FRAMES names no directory of frames',
    );
    return;
  }
  final metal = Directory('../flutter3d_wgpu/test/goldens');
  final impeller = Directory('../flutter3d/test/goldens');
  final names =
      Directory(frames)
          .listSync()
          .whereType<File>()
          .map((File f) => f.uri.pathSegments.last)
          .where((String n) => n.endsWith('.png') && !n.endsWith('.actual.png'))
          .map((String n) => n.substring(0, n.length - 4))
          .toList()
        ..sort();

  test('the directory holds frames', () {
    expect(names, isNotEmpty, reason: 'no PNG in $frames');
  });

  for (final name in names) {
    final ours = File('${metal.path}/$name.png');
    final theirs = File('${impeller.path}/$name.png');
    test(
      'wgpu here draws $name as Impeller does',
      () {
        final frame = decodePng(File('$frames/$name.png').readAsBytesSync());
        final onMetal = decodePng(ours.readAsBytesSync());
        final onImpeller = decodePng(theirs.readAsBytesSync());
        final toMetal = compareFrames(frame.rgba, onMetal.rgba);
        final toImpeller = compareFrames(frame.rgba, onImpeller.rgba);
        final metalToImpeller = compareFrames(onMetal.rgba, onImpeller.rgba);
        final line = metalToImpeller.percent > _parity
            ? metalToImpeller.percent
            : _parity;
        // Printed whether it passes or not: the table is the run's report.
        // ignore: avoid_print
        print(
          'PARITY $name: Metal ${toMetal.percent.toStringAsFixed(3)}% '
          '(worst ${toMetal.worstChannel}), Impeller '
          '${toImpeller.percent.toStringAsFixed(3)}% '
          '(worst ${toImpeller.worstChannel}), line '
          '${line.toStringAsFixed(3)}%',
        );
        expect(
          toImpeller.percent,
          lessThanOrEqualTo(line),
          reason: 'past the parity line by more than $_channel per channel',
        );
      },
      skip: ours.existsSync() && theirs.existsSync()
          ? false
          : 'no reference for $name in both committed sets',
    );
  }
}
