# flutter3d_viewer_kit

What a product, BIM or CAD viewer built on [flutter3d](https://flutter3d.pleion.dev)
adds on top of a scene: measurements that snap to corners and edges, an
exploded view, an element tree with show, hide and isolate, section planes and
a section box, camera bookmarks, a transform gizmo and a navigation cube.

It is plain Dart over `flutter3d_core`. The tools are arithmetic over a
`Scene`, a `Raycaster` and a `MeshOverlay`, so each of them is tested without
a window, and the buttons and panels around them are your application's.

```dart
import 'package:flutter3d_viewer_kit/flutter3d_viewer_kit.dart';

final tree = ElementTree(model)..isolate([engine]);
final exploded = ExplodedView(model)..factor = 0.6;

final snapper = Snapper(radiusPixels: 10);
final view = ViewScale.ofCamera(camera, viewportHeight);
final tool = MeasureTool();
final caster = Raycaster()
  ..setFromScreen(camera, x, y, width: width, height: height);
final point = snapper.pick(scene, caster, view);
if (point != null) tool.add(point); // a DistanceMeasurement on the second tap

final shelf = BookmarkShelf()
  ..save(ViewBookmark.capture(
    name: 'engine, exploded',
    pose: orbit.pose,
    tree: tree,
    exploded: exploded,
  ));
```

## What is here

- **`ElementTree`**: the parts as rows, with `hide`, `show` (which shows the
  way up), `isolate` and `showAll`. Visibility is `SceneNode.isVisible`, so
  the renderer, the raycaster and the shadows agree with the tree. A part's
  path is made of names (`engine/bolt[1]`), so a bookmark taken on one export
  of a model still applies to the next.
- **`Snapper`**: from a ray to a vertex, an edge's midpoint, the edge, the
  face or a grid point, within a reach given in pixels. It snaps a drawn model
  through the raycaster and an edited `EditMesh` through `MeshPicker`. A
  triangulation's diagonal is not an edge, and a surface cut away by the
  sections is looked past.
- **`MeasureTool`**: distances (with the run along each axis), angles and
  areas from snapped points, read out in metric or imperial units and drawn
  through the model into a `MeshOverlay`.
- **`ExplodedView`**: parts pulled away from the assembly's centre, in
  proportion to how far out they are. A factor of zero puts them back exactly.
- **`ViewSections`**: any number of `SectionPlane`s and one `SectionBox`, as
  data. Hand `allPlanes` to the renderer's clip planes. This package honours
  them wherever it works on the CPU.
- **`ViewBookmark` and `BookmarkShelf`**: the orbit, the hidden parts, the
  sections and the explode factor of a view, kept as an `f3d.viewBookmarks`
  document that keeps what a later version adds.
- **`TransformGizmo`**: arrows, rings and scale arms on any `SceneNode`, in
  the scene's axes or its own, with snapping steps. One drag hands back one
  change for your undo stack.
- **`NavCube`**: where the cube's faces are on screen for the camera's yaw
  and pitch, and which of its 26 regions a tap meant, with the orbit angles
  that look from it.

## What is not here

There are no widgets. A viewer's tree panel, its measurement labels and its
cube are drawn in the application's own style. The showcase's viewer pages
show one way to do it.

Section caps (the filled face where a cut goes through a solid) are the
renderer's job, along with the clip planes themselves.
