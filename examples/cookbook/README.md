# The cookbook

Thirty tasks an application on flutter3d writes, one file each, forty lines
of code or fewer. Each file is a whole program: its `main` runs it, and the
widget it runs is what you copy.

```bash
cd examples/cookbook
flutter run -d macos -t lib/load_and_orbit.dart
```

| Task | File |
|---|---|
| Load a glTF and orbit it | [`load_and_orbit.dart`](lib/load_and_orbit.dart) |
| A GLB on a product page, with a buy button | [`buy_button.dart`](lib/buy_button.dart) |
| Play a model's clip, and switch to another | [`play_a_clip.dart`](lib/play_a_clip.dart) |
| Something in its place while a model loads | [`placeholder_while_loading.dart`](lib/placeholder_while_loading.dart) |
| A turning box built by hand, without widgets | [`scene_without_widgets.dart`](lib/scene_without_widgets.dart) |
| Tap a shape to pick it | [`tap_to_pick.dart`](lib/tap_to_pick.dart) |
| What roughness and metal do | [`material_ladder.dart`](lib/material_ladder.dart) |
| The sun and the shadows it casts | [`sun_and_shadow.dart`](lib/sun_and_shadow.dart) |
| A day and a night under the physical sky | [`day_and_night.dart`](lib/day_and_night.dart) |
| A decal on a wall, where you tap | [`decal_on_a_wall.dart`](lib/decal_on_a_wall.dart) |
| A campfire of particles | [`campfire.dart`](lib/campfire.dart) |
| An orbit camera that follows a ball | [`follow_a_ball.dart`](lib/follow_a_ball.dart) |
| A runner at 60 fps on a phone | [`runner_at_60.dart`](lib/runner_at_60.dart) |
| Scenes in a scrolling list | [`scenes_in_a_list.dart`](lib/scenes_in_a_list.dart) |
| A level loaded from a file | [`level_from_a_file.dart`](lib/level_from_a_file.dart) |
| A level with physics | [`falling_crates.dart`](lib/falling_crates.dart) |
| A pendulum with a length slider | [`pendulum_slider.dart`](lib/pendulum_slider.dart) |
| Read a probe | [`read_a_probe.dart`](lib/read_a_probe.dart) |
| A twin fed by REST | [`twin_over_rest.dart`](lib/twin_over_rest.dart) |
| Run the whole scene ten times faster | [`ten_times_faster.dart`](lib/ten_times_faster.dart) |
| Colour a surface by data, through a colour table | [`colour_by_data.dart`](lib/colour_by_data.dart) |
| Sixty lamps with eight lights | [`many_lamps.dart`](lib/many_lamps.dart) |
| A thousand particles without compute | [`instanced_particles.dart`](lib/instanced_particles.dart) |
| Render a PNG in an isolate, with no view | [`render_in_an_isolate.dart`](lib/render_in_an_isolate.dart) |
| A model over a camera preview, the view transparent | [`see_through_view.dart`](lib/see_through_view.dart) |
| Clothing that moves with the body it is worn on | [`clothing_on_a_body.dart`](lib/clothing_on_a_body.dart) |
| Arrows along a vector field, coloured by its strength | [`arrows_from_a_field.dart`](lib/arrows_from_a_field.dart) |
| Measure between two taps, in millimetres | [`measure_between_taps.dart`](lib/measure_between_taps.dart) |
| A model's skeleton drawn as lines while it walks | [`skeleton_as_lines.dart`](lib/skeleton_as_lines.dart) |
| Show one storey of a model's parts, or all of them | [`show_one_floor.dart`](lib/show_one_floor.dart) |

## How it is held

`test/cookbook_test.dart` builds every recipe in a widget test and checks
that a frame of it reached the screen. A test has no Impeller, so the view
opens the software rasteriser, which is the same fallback an application
takes when Impeller will not start. The same test counts each file's lines
of code (blank lines and comments left out) and fails at 41, fails when a
file opens with anything but the paragraph that says what it does, and fails
when a file is added to `lib/` without a line in its table and in the one
above. `tool/ci.sh` runs it with the other examples, and the root `analyze`
step reads every recipe.

Ten recipes have checks of their own beside it: the product page shows the
robot in a viewer with its label on the head, the data colours read
back as the table's two ends, the lamps never have a light past the eight a
draw is lit by, the sparks sit where their formula puts them, the isolate's
PNG is the size asked for with something drawn in it, the see-through view
shows exactly what is behind it where the scene draws nothing and the scene
where it does, the gloves hang from the body's own joints, node for
node, with the body's hands hidden under them, each arrow points along the
field where it stands, each bone's line ends at its two joints, and one
storey shows alone and then every part again. The isolate recipe shows a
picture it made rather than a view, so the frame check skips the view for
it.

A test answers every HTTP request with status 400, so the twin's test sees
its source fail and keep the colour it started with, which is the case the
recipe is written for.

## The models

The recipes load the robot from the model hub, models.pleion.dev, by its
reference: `Model3D(source: 'hub:78dc9583-8811-4f31-b9de-33c49f928f92@1')`.
There is nothing to download or declare. The first load fetches the file and
checks its hash, and later loads read it from the device's cache, with the
network off as well. When the hub does not answer, its mirror does.

Hub references are for examples and prototypes. A project of yours vendors
its models before release: `flutter3d doctor vendor <reference>` copies the
file under `assets_src/` with its licence and rewrites the code that named
it. The build hook (`dart run flutter3d_build:init`) then converts it into
`flutter3d_generated/` on every build.

The file the hub serves is kept here too, as
`assets_src/models/RobotExpressive.glb` (CC0, see
[`ATTRIBUTION.md`](assets_src/models/ATTRIBUTION.md)). The test serves the
hub from it, through the same client and the same hash check, and checks
that a second run with the network off draws the robot from the cache. The
isolate recipe reads it from disk, since it runs where nothing from the UI
isolate reaches.

The level is `assets/levels/courtyard.json`, a document the application
reads itself from the bundle, so it is declared under `assets:` in
`pubspec.yaml` rather than converted.

## Arriving with 1.0.0-rc.3

These need API that rc.3 adds, so they are not here yet. Each lands with
the release that brings what it uses, held by the same test:

- A model viewer in one widget, with its own camera, lights and loading
  state (the viewer widget).
- A label that faces the camera over a model (text and billboards).
- A video on a screen in the scene (external textures).
- A label or hotspot that follows a part of a model and hides behind it
  (`Anchored3D`). Until then `camera.viewProjection` places a Flutter widget
  over a point by hand.
- A part that lights up under the mouse (`onHover`), and a tap on a bare
  `Flutter3dView` answered with what it hit (`Flutter3dView(onTap:)`). Today
  a tap reaches `Mesh3D` and `Model3D` (`tap_to_pick.dart`), and
  `Renderer.pick` answers one asked imperatively.
- A still with a transparent background, ready to lay over a page
  (`PhotoAlpha.keep`). Today's stills are opaque.
