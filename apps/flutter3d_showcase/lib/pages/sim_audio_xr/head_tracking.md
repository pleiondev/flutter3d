# Head tracking

`HeadTracker` promises one thing: a `pose` that says which way the head is
turned. `SensorHeadTracker`, the real implementation, reads that from a
phone's rotation sensor. This page cannot run on one, so it implements the
same interface by hand, driven by a drag of the pointer, and the rig on the
other end cannot tell the two apart.

## Step 1: A tracker that is not a sensor

{{code tracker}}

## Step 2: Feed the pose to the rig

`StereoRig.applyHead` reads a pose's rotation and position and points the
head node with them, whichever kind of tracker produced it.

{{code apply}}

Drag across the page and the view turns, the same way turning a phone would.

## Step 3: Check that turning the head turns the gaze

{{code turn}}

`StereoRig.gaze` reads where the head is looking in world space. Dragging
the pointer changes the tracker's pose, and applying that pose visibly
turns it.

## Step 4: A head that moves, not only turns

A phone's rotation sensor knows which way the head is turned and nothing
about where it is. A headset knows both. Since 1.0.0-rc.3 the engine runs on
a headset through OpenXR (`OpenXrSession` in `flutter3d_openxr`, for Meta
Quest, Android XR, Pico, SteamVR and Monado), and each frame it reads the
head's full pose: orientation and position, with each eye's own. That pose is
the same `RigidPose` this page's tracker makes, so a rig fed by a headset is
fed exactly as it is here.

This tracker stands in for the position too: a vertical drag leans the head
forward or back by up to 40 centimetres.

{{code lean}}

Drag up and down and the posts come closer and go away while the view keeps
its heading. The page checks that leaning moves the head's position, not
only its direction.
