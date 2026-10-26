import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show LinearColor;

import 'scene.dart';
import 'scene_node.dart';

/// The shape of a [FogVolumeNode]: a box or a sphere.
///
/// A set a later version may add to, so a `final class` with const values
/// rather than an enum: compare against the values, not with a `switch` that
/// names every case.
final class FogVolumeShape {
  const FogVolumeShape._(this.name, this.code);

  /// The node's unit cube, from minus a half to a half on every axis: a
  /// room's haze, a corridor of smoke, mist over a pool.
  static const FogVolumeShape box = FogVolumeShape._('box', 0);

  /// The sphere inscribed in that cube, half a unit across its radius
  /// (an ellipsoid where the node is scaled unevenly): a cloud of steam, the
  /// smoke over a fire, a ball of dust.
  static const FogVolumeShape sphere = FogVolumeShape._('sphere', 1);

  /// Every shape, in the order they are listed above.
  static const List<FogVolumeShape> values = <FogVolumeShape>[box, sphere];

  /// The shape called [name], or null for a name this version does not know.
  static FogVolumeShape? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The shape's name, as its constant is called, and what a file writes.
  final String name;

  /// What the march reads for it (`volume_shape.x` in
  /// `post/volumetric_fog.frag`).
  final int code;

  @override
  String toString() => 'FogVolumeShape.$name';
}

/// A box or a sphere of fog of its own: thicker air, in a colour of its own,
/// inside [shape] — `F15`, since 1.0.0-rc.3.
///
/// **The shape is this node's unit cube**, from minus a half to a half on
/// every axis, or the sphere inside it, so the node's position, rotation and
/// scale are the volume's: scale it to the room's size, or to the cloud's.
///
/// **Marched by the volumetric fog, so drawn only where it is on.**
/// `RenderSettings.volumetricFog` adds [density] to the air's own wherever a
/// step of its march falls inside a volume, and scatters the light it
/// catches there by [color] instead of the air's albedo; the sun, its
/// shadow, the ambient and the clustered lights light it as they light the
/// air. With the air's own density at nought the volumes are the only fog
/// there is. None is drawn unless one is placed, and none past the fog's
/// `distance`. The march takes the fog's `steps` along the whole ray, so a
/// volume much smaller than a step's length is caught by some rays and
/// missed by others: raise the steps, or shorten the distance, for small
/// ones.
///
/// At most [maxDrawn] are drawn in a frame, the first attached first; one
/// with [density] at nought or less, or hidden
/// ([SceneNode.isVisibleInHierarchy]), takes no place.
final class FogVolumeNode extends SceneNode {
  /// A box of fog 0.2 per metre thick, white, with a soft edge a tenth of
  /// its size deep, unless said otherwise.
  ///
  /// Asserts that [edge] is within nought to one.
  FogVolumeNode({
    this.shape = FogVolumeShape.box,
    this.density = 0.2,
    this.color = LinearColor.white,
    this.edge = 0.1,
    super.name,
  }) : assert(edge >= 0.0 && edge <= 1.0, 'a share of the half size');

  /// A box or a sphere.
  FogVolumeShape shape;

  /// The extinction σ the volume adds to the air inside it, per metre, as
  /// `VolumetricFogSettings.density` is: 0.2 keeps about a third of what is
  /// five metres behind it; 2.0 is smoke a hand cannot be seen through.
  double density;

  /// The volume's albedo: what it tints the light it scatters, linear. Its
  /// alpha is not read.
  LinearColor color;

  /// How much of the way in from the surface the fog fades in over, as a
  /// share of the half size: nought is a hard edge, one fades from the
  /// surface all the way to the centre.
  double edge;

  /// The most volumes one frame draws: the march reads each one at every
  /// step, so the count is the pass's cost.
  static const int maxDrawn = 8;

  @override
  void onAttachedToScene(Scene scene) => scene.registerFogVolume(this);

  @override
  void onDetachedFromScene(Scene scene) => scene.unregisterFogVolume(this);
}
