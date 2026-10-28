/// The pages of the `shadows` category.
///
/// **One file a category, and only this category's worker writes it**, so the
/// pages of nine categories can be written at once without meeting in a shared
/// list. `lib/src/catalog/catalog.dart` joins them.
library;

import 'package:flutter3d_showcase/src/catalog/feature.dart';

/// The `shadows` category's pages, each kind of shadow map and the settings that tune it, in the order the tree
/// lists them; `kCatalog` joins this list with the other twelve.
const List<Feature> shadowsFeatures = <Feature>[
  Feature(
    id: 'shadow-settings',
    title: 'Shadow quality',
    category: Category.shadows,
    summary:
        'How big the shadow map is, how much slack it leaves and how dark it '
        'paints, on one page.',
    since: '0.1.0',
    evidence: 'directional shadows',
    keywords: <String>['shadow map'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/shadow_settings.dart',
    ],
    changes: <Change>[
      Change(
        version: '0.7.4',
        note: 'A double-sided material casts its shadow from every face.',
        evidence: 'A double-sided material casts its shadow from both sides.',
      ),
      Change(
        version: '1.0.0-rc.3',
        note:
            'A light carries its own shadow through LightShadow; the page gives the sun a 2048 map and a softness of its own.',
        evidence: 'A light can carry its own shadow.',
      ),
    ],
  ),
  Feature(
    id: 'cascaded-shadows',
    title: 'Cascaded shadows',
    category: Category.shadows,
    summary:
        'The sun\'s shadow in slices, so it is sharp near you and still reaches '
        'the horizon.',
    since: '0.2.0',
    evidence: 'Cascaded directional shadows, cube shadows for point and spot',
    keywords: <String>['cascade', 'shadow map', 'sun shadow'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/shadow_settings.dart',
    ],
    changes: <Change>[
      Change(
        version: '0.7.4',
        note:
            'A long shadow no longer ends in a straight line at the far plane, and the normal offset grows with the cascade\'s texel.',
        evidence: 'A long shadow no longer ends in a straight line.',
      ),
      Change(
        version: '0.8.0',
        note:
            'A near cascade reaches back to a tall caster standing outside it, and shadows stop bleeding across the atlas tiles.',
        evidence: 'Shadows reach further and stop bleeding across tiles.',
      ),
      Change(
        version: '0.8.1',
        note:
            'The flat part of the normal offset is held to one texel of its cascade, so shadow edges sit about a pixel closer to the pillars that cast them.',
        evidence: 'A fold no longer lets the sun through its upper layer.',
      ),
      Change(
        version: '0.8.2',
        note:
            'The sun records both faces of its casters, so where a caster stands on the ground its shadow no longer lets a thread of light through.',
        evidence: "A sunlit room's inside corners no longer leak light.",
      ),
    ],
  ),
  Feature(
    id: 'point-light-shadows',
    title: 'Point and spot shadows',
    category: Category.shadows,
    summary:
        'A lamp or a spotlight throws shadows in every direction it lights, '
        'through a cube map.',
    since: '0.2.0',
    evidence: 'cube shadows for point and spot lights into an atlas',
    keywords: <String>['cube shadow', 'point shadow'],
    needs: <Need>{Need.cubeTextures},
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/shadow_settings.dart',
      'packages/flutter3d_core/lib/src/engine/render/renderer_shadow_pass.dart',
    ],
    changes: <Change>[
      Change(
        version: '1.0.0-rc.3',
        note:
            'A lamp\'s own LightShadow sets its atlas row\'s resolution, reach and bulb size; the page gives the lamp a bulb the spot does not share.',
        evidence: 'A lamp\'s is its atlas row\'s',
      ),
    ],
  ),
  Feature(
    id: 'soft-shadows',
    title: 'Soft shadows',
    category: Category.shadows,
    summary:
        'A shadow that is sharp where it starts and blurs the farther it '
        'travels, like one from a light with a size.',
    since: '0.7.0',
    evidence:
        '`ShadowSettings.directionalLightRadius` for a penumbra that widens '
        'with distance',
    keywords: <String>['penumbra', 'directionalLightRadius'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/shadow_settings.dart',
    ],
    changes: <Change>[
      Change(
        version: '0.8.0',
        note:
            'The sun\'s radius is its apparent size in radians, and the penumbra is worked out in metres from the gap between blocker and receiver.',
        evidence: '`ShadowSettings.directionalLightRadius` is in radians.',
      ),
      Change(
        version: '0.8.2',
        note:
            'Each tap of the soft edge allows for the slope of the surface it lands on, so a slope the sun lights no longer darkens itself at the edge of its own penumbra.',
        evidence: "Each PCSS tap now allows for the receiver's own slope",
      ),
    ],
  ),
  Feature(
    id: 'evsm-shadows',
    title: 'EVSM shadows',
    category: Category.shadows,
    summary:
        'The sun\'s shadow map blurred once for the whole frame, so each pixel '
        'reads a soft edge with a single lookup.',
    since: '0.8.0',
    evidence: 'EVSM for the sun.',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['evsm', 'ShadowFilter'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/shadow_settings.dart',
      'packages/flutter3d_core/lib/src/engine/render/renderer_shadow_pass.dart',
    ],
  ),
  Feature(
    id: 'contact-shadows',
    title: 'Contact shadows',
    category: Category.shadows,
    summary:
        'A short march toward the sun that darkens the crease where an object '
        'meets the ground.',
    since: '0.7.0',
    evidence: '`ContactShadowSettings`',
    keywords: <String>['ContactShadowSettings', 'contact shadow'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/render_settings.dart',
    ],
    changes: <Change>[
      Change(
        version: '0.7.4',
        note:
            'The march is jittered, and it follows the sun even when the sun casts no shadow map.',
        evidence: 'Contact shadows march without a shadow map.',
      ),
      Change(
        version: '0.8.1',
        note:
            'Without a temporal resolve the edge no longer carries a comb: a resolve pass averages the march\'s fixed pattern.',
        evidence:
            'Contact shadows lose their comb when no temporal resolve runs.',
      ),
    ],
  ),
  Feature(
    id: 'static-shadow-cache',
    title: 'The cached shadow map',
    category: Category.shadows,
    summary:
        'Walls that never move are drawn into the lamp\'s shadow map once, so '
        'each frame only redraws what moved.',
    since: '0.3.0',
    evidence:
        'The static cube-shadow bake now redraws when the settings that '
        'decide it change',
    keywords: <String>['static cube-shadow bake'],
    needs: <Need>{Need.cubeTextures},
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/static_bake_key.dart',
    ],
    changes: <Change>[
      Change(
        version: '0.7.4',
        note:
            'Hiding a static caster drops it from the bake, and a swapped mesh or a morph redraws its shadow.',
        evidence: 'Shadow caches notice what they missed.',
      ),
    ],
  ),
  Feature(
    id: 'static-cascades',
    title: 'Cascades that keep what stands still',
    category: Category.shadows,
    summary:
        'Blocks that never move go into a sun atlas of their own, so a '
        'walking camera draws only the strips that came into view.',
    since: '0.8.0',
    evidence: 'Cascades are redrawn only where something changed.',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['cascades are redrawn', 'shadowIsStatic'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/renderer_shadow_pass.dart',
    ],
  ),
  Feature(
    id: 'masked-shadow-casters',
    title: 'Shadows of cut-out leaves',
    category: Category.shadows,
    summary:
        'A leaf or a fence with holes in its texture throws a shadow with the '
        'same holes.',
    since: '0.7.0',
    evidence: 'masked shadow casters',
    keywords: <String>['masked shadow'],
    engineFiles: <String>[
      'packages/flutter3d_shaders/shaders/lighting/shadow_depth_masked.frag',
    ],
  ),
];
