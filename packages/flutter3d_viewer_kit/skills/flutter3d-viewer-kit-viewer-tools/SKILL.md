---
name: flutter3d-viewer-kit-viewer-tools
description: Use when building a product, BIM or CAD viewer on flutter3d. Covers measurements with snapping, the element tree (show, hide, isolate), exploded views, sections, camera bookmarks, the transform gizmo and the navigation cube from flutter3d_viewer_kit.
---

# Viewer tools over a scene

```dart
final view = ViewScale.ofCamera(camera, viewportHeight);
final caster = Raycaster()..setFromScreen(camera, x, y, width: w, height: h);
final point = Snapper().pick(scene, caster, view);   // vertex, edge, face
final done = measure.add(point!);                     // on the second tap
```

The package is plain Dart with no widgets. Each tool works on a `Scene`, a
ray and a `ViewScale`, and draws into a `MeshOverlay`. The panels around the
tools belong to the application.

## Sizes are pixels

Snap reach, gizmo arms and grab slack are all given in logical pixels and
converted at the depth of the work through `ViewScale`. Build one per frame
from the camera with `ViewScale.ofCamera`, or from the same numbers you give
`MeshOverlay.lookFrom`. If the two disagree, a handle lights in one place and
grabs in another.

## Visibility is the scene's

`ElementTree.hide`, `show` and `isolate` set `SceneNode.isVisible`, which is
what the renderer and the raycaster already read. `show` also shows every
ancestor. A bookmark keeps `hiddenPaths`, not nodes. Paths are names
(`engine/bolt[1]`), and `applyHidden` returns the paths a newer model lacks.

## Sections are data

`ViewSections` holds planes (the normal points into the half that stays) and
one box. Give `allPlanes` to the renderer's clip planes. `Snapper.sections`
makes picks look past what the cuts removed.

## One drag, one change

`TransformGizmo.begin`, `drag` and `end` move the node live and return one
`TransformGizmoChange` (`undo`, `redo`), or null when the node did not move.
`cancel` puts it back. Scale always runs along the node's own axes.

## The cube is arithmetic

`NavCube.faces(yaw:, pitch:)` gives the six faces farthest first, for
painting. `NavCube.hit` maps a tap to one of 26 `NavCubeRegion`s.
`region.view(currentYaw:).applyTo(orbit)` swings the camera there.
