/// Screen distortion: [ShockwaveAddon], rings that run out from a point
/// across the finished picture, bending it and fringing it with colour.
///
/// Not one of the six families, and not in `standardAddons`: a ring is an
/// event a game spawns on the instance it installed, not a setting a preset
/// switches on. Its stage is this package's own (`assets_src/`), built
/// through `RuntimeShaders`.
library;

export 'src/distortion/shockwave_addon.dart';
