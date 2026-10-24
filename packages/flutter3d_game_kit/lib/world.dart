/// The world around the part a game simulates: [Daylight], the hour of the
/// day with its sun, moon and physical sky, [Horizon], the ground and a
/// level surface going on from the simulated square's edge out to the
/// horizon, and [GrassField], grass over a terrain streamed in chunks round
/// the eye by a [ChunkGrid].
///
/// A library, not a plugin: a game moves the day and adds the horizon where
/// it builds its scene, and nothing here registers with the engine. The
/// water of `flutter3d_effects` is lit by the day with `lightWater`, from
/// `flutter3d_game_physics`' `elements.dart`.
library;

export 'src/world/chunk_grid.dart';
export 'src/world/daylight.dart';
export 'src/world/grass_field.dart';
export 'src/world/horizon.dart';
