/// Physics contacts heard: the `ContactEvent`s a step publishes turned
/// into impact, scrape and roll cues through a table of materials
/// ([ContactSoundTable]) and played as [ContactSounds], the same on every
/// replay of a tape.
///
/// A library, not a plugin: a game hands its steps' contacts to
/// [ContactSounds.step] and plays them on its own audio scene, and nothing
/// here registers with the engine.
library;

export 'src/contacts/contact_sounds.dart';
