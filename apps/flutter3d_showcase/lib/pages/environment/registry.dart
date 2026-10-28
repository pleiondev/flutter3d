/// What runs on each page of the `environment` category.
///
/// A page id maps to a builder that makes a fresh demo every time the page is
/// opened, so a demo's own state never survives a visit.
library;

import 'package:flutter3d_showcase/pages/environment/clustered_lights.dart';
import 'package:flutter3d_showcase/pages/environment/distance_fog.dart';
import 'package:flutter3d_showcase/pages/environment/grass_and_terrain.dart';
import 'package:flutter3d_showcase/pages/environment/image_based_lighting.dart';
import 'package:flutter3d_showcase/pages/environment/irradiance_field.dart';
import 'package:flutter3d_showcase/pages/environment/irradiance_updates.dart';
import 'package:flutter3d_showcase/pages/environment/lightmaps.dart';
import 'package:flutter3d_showcase/pages/environment/physical_sky.dart';
import 'package:flutter3d_showcase/pages/environment/planar_reflections.dart';
import 'package:flutter3d_showcase/pages/environment/procedural_sky.dart';
import 'package:flutter3d_showcase/pages/environment/reflection_probes.dart';
import 'package:flutter3d_showcase/pages/environment/room_lighting.dart';
import 'package:flutter3d_showcase/pages/environment/studio_lighting.dart';
import 'package:flutter3d_showcase/pages/environment/volumetric_fog.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// How to build each page of the category, by page id; joined into the app's
/// `kDemos`.
final Map<String, DemoBuilder> environmentDemos = <String, DemoBuilder>{
  'procedural-sky': ProceduralSkyDemo.new,
  'physical-sky': PhysicalSkyDemo.new,
  'distance-fog': DistanceFogDemo.new,
  'planar-reflections': PlanarReflectionsDemo.new,
  'clustered-lights': ClusteredLightsDemo.new,
  'volumetric-fog': VolumetricFogDemo.new,
  'image-based-lighting': ImageBasedLightingDemo.new,
  'reflection-probes': ReflectionProbesDemo.new,
  'irradiance-field': IrradianceFieldDemo.new,
  'irradiance-updates': IrradianceUpdatesDemo.new,
  'lightmaps': LightmapsDemo.new,
  'studio-lighting': StudioLightingDemo.new,
  'room-lighting': RoomLightingDemo.new,
  'grass-and-terrain': GrassAndTerrainDemo.new,
};
