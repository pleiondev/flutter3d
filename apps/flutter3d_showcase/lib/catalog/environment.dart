/// The pages of the `environment` category.
///
/// **One file a category, and only this category's worker writes it**, so the
/// pages of nine categories can be written at once without meeting in a shared
/// list. `lib/src/catalog/catalog.dart` joins them.
library;

import 'package:flutter3d_showcase/src/catalog/feature.dart';

/// The `environment` category's pages, skies, image-based lighting, fog, probes and the light that bounces, in the order the tree
/// lists them; `kCatalog` joins this list with the other twelve.
const List<Feature> environmentFeatures = <Feature>[
  Feature(
    id: 'procedural-sky',
    title: 'Procedural sky',
    category: Category.environment,
    summary:
        'A sky with a gradient, a glow and a sun disc, drawn from a few '
        'numbers with no image to load.',
    since: '0.2.0',
    evidence: 'a sky and two-colour ambient light',
    keywords: <String>['sun disc', 'sky settings'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/sky_settings.dart',
      'packages/flutter3d_core/lib/src/engine/scene/sky_gradient.dart',
      'packages/flutter3d_core/lib/src/engine/scene/sky.dart',
    ],
  ),
  Feature(
    id: 'physical-sky',
    title: 'Physical sky',
    category: Category.environment,
    summary:
        'Sunlight scattered by the air, so the sky is blue at noon and red '
        'at dusk by itself, with a fog that lies on the ground.',
    since: '1.0.0-rc.1',
    evidence: 'A physical sky, with stars, and fog that lies on the ground.',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['PhysicalSky'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/physical_sky.dart',
      'packages/flutter3d_core/lib/src/engine/render/sky_settings.dart',
      'packages/flutter3d_core/lib/src/engine/render/render_settings.dart',
    ],
  ),
  Feature(
    id: 'distance-fog',
    title: 'Distance fog',
    category: Category.environment,
    summary:
        'Things farther from the eye fade toward one colour, so a long '
        'view has depth and its far end has no hard edge.',
    since: '0.5.1',
    evidence:
        'a custom lit shader declaring `FogInfo` has to declare the new '
        '`forward` member',
    keywords: <String>['foginfo'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/render_settings.dart',
    ],
    changes: <Change>[
      Change(
        version: '1.0.0-rc.1',
        note:
            'The fog thins with height by default, halving every fourteen metres, so the tops of the pillars are a little clearer than their feet.',
        evidence: 'fog lies on the ground unless told otherwise',
      ),
    ],
  ),
  Feature(
    id: 'planar-reflections',
    title: 'Planar reflections',
    category: Category.environment,
    summary:
        'A floor or a pool that shows the world in it, drawn again by a '
        'camera mirrored in its plane.',
    since: '1.0.0-rc.1',
    evidence: 'Planar reflections',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['PlanarReflectorNode'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/scene/planar_reflector_node.dart',
      'packages/flutter3d_core/lib/src/engine/render/render_settings.dart',
    ],
  ),
  Feature(
    id: 'clustered-lights',
    title: 'Clustered lights',
    category: Category.environment,
    summary:
        'The view is cut into small cells that each list the lights reaching '
        'them, so one floor under sixty-four lamps is lit by all of them.',
    since: '0.8.0',
    evidence: 'Clustered lights.',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['clusteredLights', 'clustered lights'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/render_settings.dart',
      'packages/flutter3d_core/lib/src/engine/render/light_clusters.dart',
    ],
  ),
  Feature(
    id: 'volumetric-fog',
    title: 'Volumetric fog',
    category: Category.environment,
    summary:
        'Air that the lights shine through, so each lamp glows in the haze '
        'around it and the air thins out with height.',
    since: '0.8.0',
    evidence: 'Volumetric fog.',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['VolumetricFogSettings', 'volumetric fog'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/render_settings.dart',
      'packages/flutter3d_core/lib/src/engine/render/renderer_fog_pass.dart',
    ],
  ),
  Feature(
    id: 'image-based-lighting',
    title: 'Image-based lighting',
    category: Category.environment,
    summary:
        'Light from the surroundings instead of a lamp: a cube map blurred '
        'once per roughness, so a mirror and a matte wall read the same '
        'picture at different sharpness.',
    since: '0.3.0',
    evidence: 'Image-based lighting: `EnvironmentMap.prefilter` builds',
    keywords: <String>['environmentmap', 'prefilter'],
    needs: <Need>{Need.cubeTextures},
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/environment_map.dart',
    ],
    changes: <Change>[
      Change(
        version: '1.0.0-rc.3',
        note:
            'The environment turns about the vertical and dims on its own, and fromHdr keeps a photograph\'s sun; the page has a turn slider.',
        evidence: 'The environment turns and dims.',
      ),
    ],
  ),
  Feature(
    id: 'reflection-probes',
    title: 'Reflection probes',
    category: Category.environment,
    summary:
        'A mirror finish that shows the room it stands in: the scene '
        'captured into a cube from one point and blurred once per '
        'roughness on the device.',
    since: '0.4.3',
    evidence: 'Reflection probes',
    keywords: <String>['reflectionprobenode'],
    needs: <Need>{Need.cubeTextures, Need.renderToMip},
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/scene/reflection_probe_node.dart',
      'packages/flutter3d_core/lib/src/engine/render/renderer_probe_pass.dart',
    ],
    changes: <Change>[
      Change(
        version: '1.0.0-rc.3',
        note:
            'A probe given its room as a ProbeBox reflects the walls where they stand, and two boxes blend across a doorway; the page boxes the room.',
        evidence: 'A probe in a room reflects its walls in place.',
      ),
    ],
  ),
  Feature(
    id: 'irradiance-field',
    title: 'One bounce of diffuse light',
    category: Category.environment,
    summary:
        'A grid of probes, each filled by casting rays out from it and '
        'recording what colour comes back, so a red wall tints the light '
        'reaching what faces it.',
    since: '0.7.0',
    evidence: '`IrradianceField` for one bounce of diffuse light',
    keywords: <String>['irradiancefield'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/scene/irradiance_field.dart',
      'packages/flutter3d_core/lib/src/engine/scene/irradiance_gather.dart',
    ],
    changes: <Change>[
      Change(
        version: '0.8.0',
        note:
            'Each pixel reads the eight probes around it, weighed by facing and by a visibility test, and the light is no longer scaled by the ambient strength twice.',
        evidence: 'An `IrradianceField` is read at every pixel.',
      ),
    ],
  ),
  Feature(
    id: 'irradiance-updates',
    title: 'The field kept current',
    category: Category.environment,
    summary:
        'The renderer looks at the room again from a few probes each frame, '
        'so the bounced light follows a wall that changes colour.',
    since: '0.8.0',
    evidence: 'The irradiance field can update on the GPU.',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['gpuUpdates'],
    needs: <Need>{Need.cubeTextures},
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/scene/irradiance_field.dart',
      'packages/flutter3d_core/lib/src/engine/render/renderer_irradiance_pass.dart',
    ],
  ),
  Feature(
    id: 'lightmaps',
    title: 'Lightmaps',
    category: Category.environment,
    summary:
        'Indirect light baked into a texture ahead of time and read '
        'through a second coordinate the vertex colour carries.',
    since: '0.4.2',
    // A quote of the 0.4.2 record, which still calls the class `Material`:
    // the rename to `RenderMaterial` does not reach history.
    evidence:
        '`MeshNode.lightmapped` picks a vertex stage that reads the '
        'colour attribute as a place in `Material.lightmap`',
    keywords: <String>['lightmapped'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/scene/mesh_node.dart',
      'packages/flutter3d_core/lib/src/engine/render/material.dart',
      'packages/flutter3d_shaders/shaders/mesh_lightmapped.vert',
    ],
  ),
  Feature(
    id: 'studio-lighting',
    title: 'Studio lighting',
    category: Category.environment,
    summary:
        'A product lit by a studio photograph kept brighter than white, '
        'standing on a floor that shows only its shadow, in front of a '
        'printed backdrop.',
    since: '1.0.0-rc.3',
    evidence: 'A studio photograph keeps its sun.',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['fromHdr', 'shadowCatcher', 'backdropFit'],
    needs: <Need>{Need.cubeTextures, Need.renderToMip},
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/environment_map.dart',
      'packages/flutter3d_core/lib/src/engine/render/sky_settings.dart',
      'packages/flutter3d_app/lib/src/declarative/scene_widgets_environment.dart',
    ],
  ),
  Feature(
    id: 'room-lighting',
    title: 'Room lighting',
    category: Category.environment,
    summary:
        'Disc and tube lights with soft shadows of their own size, a cloud '
        'of fog where it is placed, and a reflection probe boxed to each '
        'room that blends across the doorway.',
    since: '1.0.0-rc.3',
    evidence: 'A round softbox throws a round highlight.',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['AreaLightShape', 'FogVolumeNode', 'ProbeBox'],
    needs: <Need>{Need.cubeTextures, Need.renderToMip},
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/scene/light_node.dart',
      'packages/flutter3d_core/lib/src/engine/scene/fog_volume_node.dart',
      'packages/flutter3d_core/lib/src/engine/scene/reflection_probe_node.dart',
    ],
  ),
  Feature(
    id: 'grass-and-terrain',
    title: 'Terrain and grass',
    category: Category.environment,
    summary:
        'Ground painted grass, rock and snow by its height and slope, and a field of blades grown on the green part, streamed round the eye and bent by the wind.',
    since: '1.0.0-rc.3',
    evidence: 'lays rock on what is steep, snow on what is high',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    packages: <String>['flutter3d', 'flutter3d_game_kit'],
    keywords: <String>['terrainlayersinfo', 'grassinfo'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/formats/lighting_model.dart',
      'packages/flutter3d_game_kit/lib/src/world/grass_field.dart',
    ],
  ),
];
