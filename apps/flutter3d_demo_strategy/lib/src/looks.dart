/// The looks a map can be drawn with, each a setting (`StrategyLooks`): the
/// ground in layers, grass on it, and mist lying in the river's valley.
///
/// **They read the match and never write it.** The layers are painted from
/// the map's own heights and from where the halls and seams stand, the
/// grass grows where that painting leaves the ground green, and the mist is
/// laid along the river's course; none of them is consulted by a step, so a
/// match drawn with every look and one drawn with none are the same match,
/// and every recording replays the same under either.
///
/// **Off on a phone unless chosen.** The crowd already spends a phone's
/// frame; the layers add a texture read a pixel, the grass a few thousand
/// instances and the mist a march, so `auto` leaves them for a desktop and a
/// browser on one.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_demo_content/map_world.dart' show MapWater;
import 'package:flutter3d_foundation/flutter3d_foundation.dart' show Portable;
import 'package:flutter3d_game_kit/world.dart'
    show GrassField, GrassGround, GrassSettings, grassBladeMesh;
import 'package:flutter3d_sim/flutter3d_sim.dart' show Heightfield;

import 'ground_paint.dart';

/// How far a tile of the layered ground goes before it repeats, in metres.
const double layerTileMetres = 8.0;

/// The four tiles side by side, two by two, as the terrain-layers material
/// reads its atlas: grass top left (layer nought, everywhere), earth top
/// right, rock bottom left and sand bottom right — the order the splat
/// map's red, green and blue lay them over the grass. Every tile must be the
/// same square size.
Rgba8Image layerAtlas({
  required Rgba8Image grass,
  required Rgba8Image earth,
  required Rgba8Image rock,
  required Rgba8Image sand,
}) {
  final int tile = grass.width;
  final int side = tile * 2;
  final pixels = Uint8List(side * side * 4);
  void put(Rgba8Image image, int column, int row) {
    for (var y = 0; y < tile; y++) {
      final int from = y * tile * 4;
      final int to = ((row * tile + y) * side + column * tile) * 4;
      pixels.setRange(to, to + tile * 4, image.pixels, from);
    }
  }

  put(grass, 0, 0);
  put(earth, 1, 0);
  put(rock, 0, 1);
  put(sand, 1, 1);
  return Rgba8Image(width: side, height: side, pixels: pixels);
}

/// The ground in the terrain-layers material: [atlas] laid by [splat]
/// alone, the heights and slopes the material could also lay its layers by
/// left out — the splat map was painted from them already, with the halls'
/// wear and the shore the material cannot know.
RenderMaterial layeredGround(
  GraphicsDevice device, {
  required Rgba8Image atlas,
  required Rgba8Image splat,
}) {
  Float32List vec(List<double> values) => Float32List.fromList(values);
  return RenderMaterial(
    name: 'layered ground',
    lighting: LightingModel.terrainLayers,
    parameters: MaterialParameters.over(<String, Float32List>{
      // White tints, so each tile is its own colour; rough, as earth is.
      'layer0': vec(<double>[1.0, 1.0, 1.0, 0.95]),
      'layer1': vec(<double>[1.0, 1.0, 1.0, 0.95]),
      'layer2': vec(<double>[1.0, 1.0, 1.0, 0.85]),
      'layer3': vec(<double>[1.0, 1.0, 1.0, 0.9]),
      // The mask alone decides.
      'soften': vec(<double>[2.0, 0.08, 1.0, 0.0]),
      'atlas': vec(<double>[layerTileMetres, atlas.width / 2.0, 0.0, 0.0]),
    }),
    extraTextures: <String, TextureHandle>{
      'material_layers': uploadRgba8(device, atlas),
      'material_layer_mask': uploadRgba8(
        device,
        splat,
        colorSpace: TextureColorSpace.linear,
      ),
    },
  );
}

/// Grass over [ground] where [splat] leaves it green, below [slope] radians
/// and above [waterLevel], drawn with blades uploaded through [device].
///
/// **Streamed round where the map camera looks, not round the camera.** The
/// camera hangs fifty metres up, past any distance a blade is worth drawing
/// at, so [GrassField.update] is handed the point on the ground the view is
/// centred on, and the field keeps sixty metres of grass round it.
GrassField grassOver(
  GraphicsDevice device, {
  required Heightfield ground,
  required Rgba8Image splat,
  double? waterLevel,
  double slope = 0.55,
}) => GrassField(
  ground: GrassGround.heightfield(
    ground,
    mask: (double x, double z) => grassWeightAt(splat, ground, x, z),
    maxSlope: slope,
    minHeight: (waterLevel ?? double.negativeInfinity) + 0.6,
  ),
  blade: DeviceMesh.upload(device, grassBladeMesh()),
  material: RenderMaterial(
    name: 'grass',
    lighting: LightingModel.grass,
    baseColor: LinearColor(0.34, 0.52, 0.2),
    roughness: 0.8,
  ),
  settings: const GrassSettings(
    density: 3.0,
    chunkSize: 10.0,
    viewDistance: 60.0,
    fullDensityDistance: 25.0,
    minBladeHeight: 0.35,
    maxBladeHeight: 0.8,
  ),
  seed: 7,
);

/// Mist in the river's valley: a long soft box of fog over every stretch of
/// [water]'s course, lying a metre and a half deep on the ground there.
///
/// Drawn only through the volumetric fog ([mistFog]), whose air has no
/// density of its own here, so the boxes are the only fog there is.
List<FogVolumeNode> valleyMist(MapWater water, Heightfield ground) {
  final List<Vector2> course = water.course;
  return <FogVolumeNode>[
    for (var i = 0; i + 2 < course.length; i += 2)
      _stretch(course[i], course[i + 2], ground),
  ];
}

FogVolumeNode _stretch(Vector2 from, Vector2 to, Heightfield ground) {
  final double x = (from.x + to.x) / 2.0;
  final double z = (from.y + to.y) / 2.0;
  final double length = (to - from).length;
  final double floor = math.min(
    ground.heightAt(from.x, from.y),
    ground.heightAt(to.x, to.y),
  );
  return FogVolumeNode(
      density: 0.35,
      color: LinearColor(0.86, 0.9, 0.95),
      edge: 0.45,
      name: 'mist',
    )
    ..setPosition(x, floor + 0.9, z)
    ..setRotationYawPitchRoll(
      -Portable.atan2(to.y - from.y, to.x - from.x),
      0.0,
      0.0,
    )
    ..setScale(length + 6.0, 3.0, 14.0);
}

/// The volumetric fog [valleyMist] is drawn through: no air of its own, far
/// enough to reach the valley from where the map camera hangs, and enough
/// steps that a box a few metres thick is not missed between two of them.
const VolumetricFogSettings mistFog = VolumetricFogSettings(
  enabled: true,
  density: 0.0,
  steps: 48,
  distance: 140.0,
);
