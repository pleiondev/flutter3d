// The grass stage's block — D50, `LightingModel.grass`: one layout, which
// the vertex stages that sway the blades and the fragment stage that lights
// them both declare, through the model's slot table (D21).
#ifndef GRASS_BLOCK_GLSL_
#define GRASS_BLOCK_GLSL_

uniform GrassInfo {
  /// The colour at a blade's root, over the base colour; the texture
  /// coordinate's v runs from nought at the root to one at the tip.
  vec3 rootColor;
  /// How much of a light behind a blade comes through it.
  float translucency;
  /// The colour at a blade's tip, over the base colour.
  vec3 tipColor;
  /// How tall a blade stands in the mesh's own space: where the bend is
  /// measured from, nought at the root and whole at this height.
  float bladeHeight;
  /// xy: the wind's direction across the ground (x and z); z: how far it
  /// pushes a tip, in metres; w: how fast its ripples run, in radians a
  /// second.
  vec4 wind;
  /// x: the ripples' wavenumber along the wind, per metre; y: how much a
  /// gust adds to the push; z: how wide a gust is, in metres.
  vec4 gust;
  /// Where the eye is, for the distance the blades thin out over.
  vec3 eye;
  /// The clock the wind runs on, in seconds.
  float time;
  /// x to y: the distance over which blades thin out and shrink away;
  /// nothing thins while y is not beyond x.
  vec4 lod;
}
grass;

#endif  // GRASS_BLOCK_GLSL_
