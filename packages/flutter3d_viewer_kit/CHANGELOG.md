## 1.0.0-rc.4

- **Breaking: the Dart floor is 3.14.0**, the Dart that Flutter 3.50 comes
  with; it was 3.12.0. A project on an older Dart moves to 3.14 to take this
  release.

## 1.0.0-rc.3

**First release: what a viewer adds on top of a scene.** Product pages,
BIM and CAD viewers and room planners need the same tools, and before this
each of them wrote its own.

- **Measurements snap to what a person meant.** `Snapper` lands a ray on a
  vertex, an edge's midpoint, the edge or the face, within a reach in pixels,
  over the raycaster or over an edited mesh's `MeshPicker`. It does not offer a
  triangulation's diagonal as an edge, and it looks past surfaces the sections
  cut away. `MeasureTool` turns snapped points into distances, angles and
  areas.
- **Parts can be hidden, isolated and pulled apart.** `ElementTree` shows,
  hides and isolates over `SceneNode.isVisible`, and its paths are built from
  names so they survive a reload; `listen` hears every change and answers
  the `Registration` that ends it. `ExplodedView` moves parts away from the
  centre and returns them exactly.
- **A view can be saved whole.** `ViewBookmark` keeps the orbit, the hidden
  parts, the `ViewSections` and the explode factor, and `BookmarkShelf` writes
  them as `f3d.viewBookmarks`, in the envelope, keeping every key it does
  not know on the shelf, on a bookmark and in its orbit.
- **Sections are drawn by the renderer's cut.** `ViewSections.toClipping()`
  hands the planes and the box to `RenderSettings.clipping`, the box as one
  `ClipBox` so all six plane slots stay free, and a tap through the cut half
  of a part reaches the part behind it.
- **Any node has handles.** `TransformGizmo` moves, turns and scales a
  `SceneNode` in the scene's axes or its own, with snapping steps, and
  hands back one change per drag.
- **A navigation cube.** `NavCube` paints and hit-tests the cube for the
  camera's yaw and pitch, and each of its 26 regions swings an orbit to look
  from it.
- **Both reach an orbit nobody hands out.** A bookmark is captured from an
  `OrbitPose` (`ViewBookmark.capture(pose:)`) and gives one back
  (`ViewBookmark.pose`), and a cube's view turns one the short way round
  (`NavCubeView.poseFrom`), so the same calls drive an `OrbitController`,
  an `OrbitCamera3D` and a `ModelViewer3D` through
  `OrbitCamera3DController.pose` and `flyToPose`, and the kit names no
  Flutter type.