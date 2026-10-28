/// The pages of the `view_input` category.
///
/// **One file a category, and only this category's worker writes it**, so the
/// pages of nine categories can be written at once without meeting in a shared
/// list. `lib/src/catalog/catalog.dart` joins them.
library;

import 'package:flutter3d_showcase/src/catalog/feature.dart';

/// The `view_input` category's pages, cameras, projections, picking and input, in the order the tree
/// lists them; `kCatalog` joins this list with the other twelve.
const List<Feature> viewInputFeatures = <Feature>[
  Feature(
    id: 'projections',
    title: 'Perspective and orthographic',
    category: Category.viewInput,
    summary:
        'The two ways a camera turns the world into a flat picture, and the '
        'one number in the matrix that tells them apart.',
    since: '0.5.1',
    evidence:
        "orthographic camera's rays are parallel and meet nowhere, so the "
        'shorter version was right on a perspective camera',
    keywords: <String>['orthographic', 'perspective'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/scene/projection.dart',
    ],
    changes: <Change>[
      Change(
        version: '1.0.0-rc.1',
        note:
            'Through the orthographic lens the box\'s highlight stays put as the camera pans: light is measured against the view axis rather than from the eye\'s position.',
        evidence:
            'An orthographic camera no longer reads its eye as a point the light travels to.',
      ),
    ],
  ),
  Feature(
    id: 'off-axis-projection',
    title: 'Off-axis frustum',
    category: Category.viewInput,
    summary:
        'A frustum whose axis is not down the middle, for a headset lens or '
        'a portal window.',
    since: '0.7.0',
    evidence: 'OffAxisProjection',
    keywords: <String>['offaxisprojection'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/scene/projection.dart',
    ],
  ),
  Feature(
    id: 'tiled-render',
    title: 'Rendering in tiles',
    category: Category.viewInput,
    summary:
        'Drawing a picture larger than any single render target, one square '
        'of it at a time.',
    since: '0.7.0',
    evidence: 'TiledProjection',
    keywords: <String>['tiledprojection'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/scene/projection.dart',
    ],
  ),
  Feature(
    id: 'orbit-controller',
    title: 'Orbit',
    category: Category.viewInput,
    summary:
        'Framing a model automatically and swinging the view to a new angle '
        'instead of jumping to it.',
    since: '0.7.0',
    evidence: 'OrbitController` with an orthographic height and `animateTo',
    keywords: <String>['animateto'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/scene/orbit_controller.dart',
    ],
  ),
  Feature(
    id: 'free-look',
    title: 'Free-look and walking',
    category: Category.viewInput,
    summary:
        'Turning the head from where the camera stands and walking it '
        'there, instead of orbiting a point somebody else chose.',
    since: '0.7.0',
    evidence: 'FreeLook',
    keywords: <String>['freelook'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/scene/free_look.dart',
    ],
  ),
  Feature(
    id: 'raycast',
    title: 'CPU raycasting',
    category: Category.viewInput,
    summary:
        'Finding which mesh a ray hits, entirely on the CPU, with an answer '
        'the moment it is asked and no frame drawn.',
    since: '0.1.0',
    evidence: 'CPU picking',
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/scene/raycaster.dart',
    ],
    changes: <Change>[
      Change(
        version: '1.0.0-rc.3',
        note:
            'A ray tests an instanced batch a copy at a time and names the copy it hit, so a ray between two copies misses; the page drops rays on a row of crates.',
        evidence: 'A ray finds the copy it hit.',
      ),
    ],
  ),
  Feature(
    id: 'pixel-picking',
    title: 'Picking by pixel',
    category: Category.viewInput,
    summary:
        'Asking the renderer which mesh is drawn at a point, exact by '
        'construction because the rasteriser already decided.',
    since: '0.4.3',
    evidence: 'Picking by pixel',
    keywords: <String>['pickpixel'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/renderer_pick_pass.dart',
    ],
    changes: <Change>[
      Change(
        version: '1.0.0-rc.3',
        note:
            'A pick answers how far away the drawn pixel is and where it lands in the scene, and which copy of a batch it hit; the page asks for the whole PickResult.',
        evidence: 'A pick says how far away it landed',
      ),
    ],
  ),
  Feature(
    id: 'screen-bounds',
    title: 'Screen-space bounds',
    category: Category.viewInput,
    summary:
        'The rectangle a box in the world covers on the glass, for a focus '
        'ring, a tooltip or a label to use.',
    since: '0.7.0',
    evidence: 'screenBoundsOfBox',
    keywords: <String>['screenboundsofbox'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/scene/screen_bounds.dart',
    ],
  ),
  Feature(
    id: 'photo-mode',
    title: 'Photo mode',
    category: Category.viewInput,
    summary:
        'The world paused, a free camera that cannot leave the level, filters over the game\'s look, and a picture of any size drawn in tiles.',
    since: '1.0.0-rc.1',
    evidence: 'A photo of any size.',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    packages: <String>['flutter3d', 'flutter3d_sim'],
    changes: <Change>[
      Change(
        version: '1.0.0-rc.3',
        note:
            'A photo can keep the frame\'s coverage, a cut-out with its background transparent, or keep its glow over it; the page takes a small cut-out.',
        evidence: 'An open `PhotoAlpha`, `opaque` by default;',
      ),
    ],
  ),
  Feature(
    id: 'viewer-kit',
    title: 'Measure, explode, isolate, bookmark',
    category: Category.viewInput,
    summary:
        'A product viewer\'s tools over a scene: a measurement snapped to '
        'corners, parts pulled apart, one part isolated, and saved views.',
    since: '1.0.0-rc.3',
    evidence: 'Measurements snap to what a person meant.',
    evidenceFile: 'packages/flutter3d_viewer_kit/CHANGELOG.md',
    packages: <String>['flutter3d_viewer_kit'],
    engineFiles: <String>[
      'packages/flutter3d_viewer_kit/lib/src/snapper.dart',
      'packages/flutter3d_viewer_kit/lib/src/measure.dart',
      'packages/flutter3d_viewer_kit/lib/src/exploded_view.dart',
      'packages/flutter3d_viewer_kit/lib/src/element_tree.dart',
      'packages/flutter3d_viewer_kit/lib/src/bookmarks.dart',
    ],
  ),
  Feature(
    id: 'transform-gizmo',
    title: 'Transform gizmo and navigation cube',
    category: Category.viewInput,
    summary:
        'Arrows, rings and scale arms on any node, with snapping steps and '
        'one undo step per drag, and a cube that turns the camera.',
    since: '1.0.0-rc.3',
    evidence: 'Any node has handles.',
    evidenceFile: 'packages/flutter3d_viewer_kit/CHANGELOG.md',
    packages: <String>['flutter3d_viewer_kit'],
    engineFiles: <String>[
      'packages/flutter3d_viewer_kit/lib/src/transform_gizmo.dart',
      'packages/flutter3d_viewer_kit/lib/src/nav_cube.dart',
    ],
  ),
  Feature(
    id: 'hotspots',
    title: 'Labels on parts, and flying to them',
    category: Category.viewInput,
    summary:
        'Flutter widgets pinned to points of a model, hidden behind it, with '
        'a leader line; a tap on one flies the camera to that part.',
    since: '1.0.0-rc.3',
    evidence: 'A label follows a node.',
    evidenceFile: 'packages/flutter3d_app/CHANGELOG.md',
    packages: <String>['flutter3d_app'],
    keywords: <String>['anchored3d', 'orbitcamera3dcontroller'],
    engineFiles: <String>[
      'packages/flutter3d_app/lib/src/declarative/anchored.dart',
      'packages/flutter3d_app/lib/src/declarative/orbit_controller.dart',
    ],
  ),
  Feature(
    id: 'transparent-stills',
    title: 'Cut-out stills and turntables',
    category: Category.viewInput,
    summary:
        'A product photographed with its background left transparent, and '
        'the turn of it a catalogue plays, the same frames '
        '`flutter3d render --turntable` writes.',
    since: '1.0.0-rc.3',
    evidence: 'A still can be a cut-out.',
    evidenceFile: 'packages/flutter3d_app/CHANGELOG.md',
    packages: <String>['flutter3d_app', 'flutter3d_build'],
    keywords: <String>['photoalpha'],
    engineFiles: <String>[
      'packages/flutter3d_app/lib/src/photo/photo_image.dart',
      'packages/flutter3d_core/lib/src/engine/render/photo_capture.dart',
      'packages/flutter3d_build/lib/src/render_command.dart',
    ],
  ),
  Feature(
    id: 'instance-picking',
    title: 'Picking one copy of a batch',
    category: Category.viewInput,
    summary:
        'A tap on four hundred blocks drawn as one batch names the block under it, outlines that block alone and says how far away it landed.',
    since: '1.0.0-rc.3',
    evidence: 'A tap names the copy it hit.',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['highlightedinstances', 'instanceref'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/pick.dart',
      'packages/flutter3d_core/lib/src/engine/scene/raycaster.dart',
      'packages/flutter3d_core/lib/src/engine/scene/instanced_mesh_node.dart',
    ],
  ),
];
