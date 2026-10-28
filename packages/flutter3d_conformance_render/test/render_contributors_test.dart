/// `render.contributors`: a plugin whose contributor throws fails it, though
/// the engine draws on; one whose contributor draws passes.
///
///     dart test test/render_contributors_test.dart
///
/// Mutation: drop `render.contributors` from `checkPluginRender`, and the
/// broken plugin earns every check it is asked, since the quarantine keeps
/// the frame whole.
library;

import 'package:flutter3d_conformance_render/flutter3d_conformance_render.dart';
import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:test/test.dart';

final class _Grid extends PassContributor {
  _Grid({required this.throws});

  final bool throws;

  @override
  String get contributorName => 'acme.grid';

  @override
  void encode(ContributorFrame frame) {
    if (throws) throw StateError('the grid broke');
  }
}

final class _GridPlugin extends Flutter3dPlugin {
  _GridPlugin({required this.throws});

  final bool throws;

  @override
  PluginManifest get manifest => const PluginManifest(
    id: 'acme',
    apiVersion: PluginApiVersion(1, 0),
    touches: PluginTouches.view,
  );

  @override
  void install(PluginHost host) =>
      host.registry<RendererSteps>().addContributor(_Grid(throws: throws));
}

void main() {
  for (final throws in <bool>[true, false]) {
    test('a plugin whose contributor ${throws ? 'throws' : 'draws'} '
        '${throws ? 'fails' : 'passes'} render.contributors', () async {
      final outcomes = await checkPluginRender(
        () => _GridPlugin(throws: throws),
        device: FakeBackend.new,
        points: const PluginRenderPoints(),
        backend: 'fake',
      );
      final outcome = outcomes.singleWhere(
        (o) => o.check == 'render.contributors',
      );
      expect(outcome.passed, !throws, reason: outcome.says);
      expect(
        outcome.says,
        throws
            ? allOf(
                contains('"acme.grid" threw in encode'),
                contains('quarantined'),
              )
            : contains('went with the plugin'),
      );
    });
  }
}
