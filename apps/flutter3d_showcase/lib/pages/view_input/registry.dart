/// What runs on each page of the `view_input` category.
///
/// A page id maps to a builder that makes a fresh demo every time the page is
/// opened, so a demo's own state never survives a visit.
library;

import 'package:flutter3d_showcase/pages/view_input/free_look.dart';
import 'package:flutter3d_showcase/pages/view_input/hotspots.dart';
import 'package:flutter3d_showcase/pages/view_input/instance_picking.dart';
import 'package:flutter3d_showcase/pages/view_input/off_axis_projection.dart';
import 'package:flutter3d_showcase/pages/view_input/orbit_controller.dart';
import 'package:flutter3d_showcase/pages/view_input/photo_mode.dart';
import 'package:flutter3d_showcase/pages/view_input/pixel_picking.dart';
import 'package:flutter3d_showcase/pages/view_input/projections.dart';
import 'package:flutter3d_showcase/pages/view_input/raycast.dart';
import 'package:flutter3d_showcase/pages/view_input/screen_bounds.dart';
import 'package:flutter3d_showcase/pages/view_input/tiled_render.dart';
import 'package:flutter3d_showcase/pages/view_input/transform_gizmo.dart';
import 'package:flutter3d_showcase/pages/view_input/transparent_stills.dart';
import 'package:flutter3d_showcase/pages/view_input/viewer_kit.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// How to build each page of the category, by page id; joined into the app's
/// `kDemos`.
final Map<String, DemoBuilder> viewInputDemos = <String, DemoBuilder>{
  'projections': ProjectionsDemo.new,
  'off-axis-projection': OffAxisProjectionDemo.new,
  'tiled-render': TiledRenderDemo.new,
  'orbit-controller': OrbitControllerDemo.new,
  'free-look': FreeLookDemo.new,
  'raycast': RaycastDemo.new,
  'pixel-picking': PixelPickingDemo.new,
  'screen-bounds': ScreenBoundsDemo.new,
  'photo-mode': PhotoModeDemo.new,
  'viewer-kit': ViewerKitDemo.new,
  'transform-gizmo': TransformGizmoDemo.new,
  'hotspots': HotspotsDemo.new,
  'transparent-stills': TransparentStillsDemo.new,
  'instance-picking': InstancePickingDemo.new,
};
