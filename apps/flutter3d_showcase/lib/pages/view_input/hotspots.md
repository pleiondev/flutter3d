# Labels on parts, and flying to them

A product page often says what the parts are: a label on the shade, one
on the switch, one on the base, and a tap on a label brings that part
closer. Two widgets of `flutter3d_app` do it. `Anchored3D` pins an
ordinary Flutter widget over a point of the scene and moves it with the
camera. `OrbitCamera3DController` moves the orbit camera from code: it
flies to a point and frames a box, on one ease.

## Step 1: Where the labels stand

Each label stands on a point of its part's surface. Here the points are
written out; in a real viewer they usually come from a tap, since
`ModelViewer3D.onTap` hands over the point of the surface the finger
landed on (`ModelViewerTap.point`), and `Hotspot3D` is the same idea for
that widget. Points are `WorldPosition`s, as every place in the world is.
The box round the whole lamp is what "the whole lamp" frames.

{{code spots}}

## Step 2: Pin a widget to each point

`Anchored3D` is a child of the `Scene3D` and draws over the picture. Its
child is laid out and painted like any widget and takes its own taps,
focus and semantics. `alignment` and `offset` stand the chip a little
above its point, and `leader` draws the line down to it. With `occlude`
a label behind the lamp is hidden by a ray from the eye. With `clamp` a
label whose point leaves the view stays at the edge, the way a HUD marker
does. A hidden label is neither painted nor hit.

{{code labels}}

## Step 3: Fly to a part, or frame the lamp

`flyTo` takes any of target, distance, yaw and pitch, and eases the
orbit there. `frame` takes a box and finds the distance at which it fits
the view. A hand on the view outranks a move still playing, and a drag
stops the turntable. A move asked of a controller no orbit holds throws,
which is why the page checks `isAttached` first.

{{code fly}}

The controller also saves and restores where the orbit stands (`pose`
and `flyToPose`), which is what the viewer kit's bookmarks and navigation
cube use.

## Step 4: The view

The lamp, the labels and the orbit camera are siblings in one `Scene3D`.
The controller is handed to `OrbitCamera3D`, which attaches to it while
it is built.

{{code view}}

## Step 5: What the page checks

A label has to sit on its part, so each point has to be inside the box of
the mesh it names, give or take a centimetre. "The whole lamp" has to
frame the whole lamp, so its box has to hold every part.

{{code check}}

> **Note.** Under `SceneWidgets.mount` an anchored label shows nothing:
> there is no picture to draw it over. The page's test mounts the lamp
> that way and checks the geometry; the labels are drawn in the view.
