/// How far wgpu on another adapter lands from the two committed sets, per
/// scene: lavapipe's Vulkan in a Linux container, WARP's Direct3D 12 on a
/// Windows runner, a real GPU on either.
///
///     packages/flutter3d/tool/golden.sh --wgpu --out=DIR
///     F3D_WGPU_FRAMES=DIR flutter test test/wgpu_parity_test.dart
///     F3D_WGPU_FRAMES=DIR F3D_WGPU_ADAPTER=lavapipe flutter test …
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
///
/// **Some scenes have a budget of their own on lavapipe**, read only when
/// `F3D_WGPU_ADAPTER=lavapipe` says whose frames these are (the forge's
/// `goldens-wgpu` job and `tool/wgpu_vulkan_docker.sh` set it): see
/// [_lavapipe]. Every other scene, and every other adapter, stays at the line.
@TestOn('vm')
library;

import 'dart:io';
import 'dart:math' show max;

import 'package:flutter3d_core/formats.dart' show decodePng;
import 'package:flutter3d_cpu/flutter3d_cpu.dart' show compareFrames;
import 'package:flutter_test/flutter_test.dart';

/// Per channel, on 0..255: the number every other set is compared at.
const int _channel = 8;

/// The parity line with Impeller, in percent of the frame's pixels.
const double _parity = 0.42;

/// The scenes lavapipe draws past the line, and how far it may: a little
/// above the largest distance to Impeller measured in a container on
/// 2026-12-09 (Mesa 26.2.8 and 25.0.7, arm64), the margin for the runner's
/// x86-64, whose vector width moves llvmpipe's arithmetic. Each is the
/// rasteriser's own, not the device's, and none of it holds on any other
/// adapter:
///
/// - `taa-railing-kdop16`, 1.98%: the railing's bar edges; the same scene
///   is wgpu's one gap to Impeller on Metal too, at 0.11%.
/// - `motion-blur-spin`, 0.86%: speckle inside the blur, where fifteen
///   filtered reads a pixel meet llvmpipe's filtering arithmetic.
/// - `anisotropic-floor`, 1.07% on Mesa 26.2.8 and 0.50% on 25.0.7: the
///   distant floor, where the anisotropic footprint is the implementation's
///   choice.
const Map<String, double> _lavapipe = <String, double>{
  'taa-railing-kdop16': 2.1,
  'motion-blur-spin': 0.95,
  'anisotropic-floor': 1.15,
};

/// The adapters whose frames have budgets here; any other name is a typo
/// that would quietly hold a lavapipe run to the plain line.
const Set<String> _adapters = <String>{'', 'lavapipe'};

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
  final adapter = Platform.environment['F3D_WGPU_ADAPTER'] ?? '';
  if (!_adapters.contains(adapter)) {
    throw ArgumentError.value(
      adapter,
      'F3D_WGPU_ADAPTER',
      'names no adapter with budgets here (${_adapters.join(', ')})',
    );
  }
  final budgets = adapter == 'lavapipe' ? _lavapipe : const <String, double>{};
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
        final line = max(
          max(_parity, metalToImpeller.percent),
          budgets[name] ?? 0,
        );
        // Printed whether it passes or not: the table is the run's report.
        // ignore: avoid_print
        print(
          'PARITY $name: Metal ${toMetal.percent.toStringAsFixed(3)}% '
          '(worst ${toMetal.worstChannel}), Impeller '
          '${toImpeller.percent.toStringAsFixed(3)}% '
          '(worst ${toImpeller.worstChannel}), '
          '${budgets.containsKey(name) ? '$adapter budget' : 'line'} '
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
