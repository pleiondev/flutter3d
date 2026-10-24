/// What a viewer adds on top of a scene: measurements with snapping, an
/// exploded view, an element tree with show, hide and isolate, sections,
/// camera bookmarks, a transform gizmo and a navigation cube.
///
/// **Tools, not a widget.** A product page, a BIM viewer and a room planner
/// each lay their tools out differently, and all of them need the same
/// arithmetic underneath: which part a ray meant, what a measurement reads,
/// where a dragged handle puts the node. That arithmetic is here, over a
/// `Scene`, a `Raycaster` and a `MeshOverlay`, with no Flutter in it — so
/// every tool is tested without a window, and the buttons and panels are the
/// application's own.
library;

export 'src/bookmarks.dart';
export 'src/element_tree.dart';
export 'src/exploded_view.dart';
export 'src/measure.dart';
export 'src/nav_cube.dart';
export 'src/sections.dart';
export 'src/snapper.dart';
export 'src/transform_gizmo.dart';
export 'src/view_scale.dart';
