/// Each engine frame resource's encoding revision: what a node reading an
/// unfrozen resource checks before it trusts the texels.
///
/// Each test was written by breaking what it covers; the mutation is named.
library;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:test/test.dart';

void main() {
  test('every engine resource has an encoding revision of 1 in 1.0', () {
    // Mutation: drop `f3d.object_ids` from the table — it answers null,
    // and a node cannot tell the engine's resource from a plugin's.
    for (final id in <ResourceId>[
      FrameResourceIds.hdrColor,
      FrameResourceIds.surfaceBuffer,
      FrameResourceIds.albedoBuffer,
      FrameResourceIds.shadowMap,
      FrameResourceIds.shadowMoments,
      FrameResourceIds.cubeShadow,
      FrameResourceIds.cubeShadowStatic,
      FrameResourceIds.bloom,
      FrameResourceIds.ao,
      FrameResourceIds.contactShadow,
      FrameResourceIds.localExposure,
      FrameResourceIds.velocity,
      FrameResourceIds.temporalHistory,
      FrameResourceIds.irradianceAtlas,
      FrameResourceIds.luminance,
      FrameResourceIds.depthPyramid,
      FrameResourceIds.sceneColor,
      FrameResourceIds.objectIds,
      FrameResourceIds.outlineMask,
      FrameResourceIds.nodeMask,
      FrameResourceIds.frame,
      FrameResourceIds.skinnedVertices,
      FrameResourceIds.computedVertices,
      FrameResourceIds.renderTextures,
      FrameResourceIds.planarReflections,
      FrameResourceIds.reflectionProbe(0),
      FrameResourceIds.reflectionProbe(7),
    ]) {
      expect(FrameResourceIds.encodingOf(id), 1, reason: id.name);
    }
  });

  test('a name the engine does not produce has none', () {
    // Mutation: answer 1 for every name — a plugin's resource would claim
    // an engine encoding.
    expect(FrameResourceIds.encodingOf(const ResourceId('acme.heat')), isNull);
    expect(
      FrameResourceIds.encodingOf(const ResourceId('f3d.reflection_probe_x')),
      isNull,
    );
  });
}
