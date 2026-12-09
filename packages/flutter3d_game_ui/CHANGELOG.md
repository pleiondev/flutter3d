## 1.0.0-rc.4

- **Breaking: the Flutter floor is 3.50.0**, in every package that names
  Flutter; it was 3.47.0, and the Dart floor is the 3.14.0 that Flutter 3.50
  comes with; it was 3.12.0. A project on an older Flutter moves to 3.50 to
  take this release.

## 1.0.0-rc.3

- **An effect given up inside a frame is told after it.** Auto quality
  gives an effect up while a frame is drawn, inside layout where a host
  builds, and `PlayerSettings` called the game's `onChanged` there, whose
  rebuild Flutter refuses ("setState() called during build"). A change
  that arrives during the frame's callbacks is now told once the frame is
  done.
- **The HUD over actors works over a game's own view.** `ActorHud` and
  `ActorHealthBar` are drawn in an `AnchorLayer3D` over a `Flutter3dView`
  as they are among a `Scene3D`'s children, following their actor and
  hiding behind a wall there too; a game that drives its view itself no
  longer places its bars by hand.
- **A label added after `applyLater` is said through the late atlas.**
  `GameLabels` remembers that the locale was last applied through
  `applyLater`, and a label added afterwards, or re-read when a level's
  words are laid over the game's, is set with `TextNode.setText` there; it
  set the text at once, which an atlas whose rasteriser answers later
  refuses with a `StateError`.
- **The settings offer quality presets.** `QualitySection` is a row of
  Low, Medium, High and Auto, showing the device's default until the
  player picks one, written under `GameSettingKeys.qualityPreset` for
  `GameQuality` to read.
- **Captions and rumble have their rows.** The accessibility section gains
  a captions switch, the gamepad section a rumble strength.
- **A debug overlay says what draws the frames.** `BackendReadout` is a
  `HudLine` with the backend a person knows it by and, with a
  `GameQuality`, the level drawn at and the preset that chose it.
- **A small game gets the player's settings in one object.**
  `PlayerSettings` holds the settings file and the panel's controller,
  the `GameQuality` the view draws with, the colour-vision and
  high-contrast looks on every frame (`drawn`) and the captions log, and
  `overlays` puts the captions and the gear with the accessibility rows
  and the quality preset over the game. Its `onChanged` is told too when
  the quality gives an effect up for room on auto or brings one back, so
  the game builds again without it.
- **A spoken table keeps its captions' clock.** `SpokenEvents` with
  `captions:` steps the log to each frame's step, so a line goes when its
  hold is over without a call from the game.
- **A reaction is felt in a pad.** `padMotorsOf` turns a `Reaction`'s
  haptic pulses and camera jolts into one `PadMotors` for the frame.
- **A sign in the scene speaks the player's language.** `GameLabels`
  remembers the key each `TextNode` says and sets its text to the words
  of a `GameStrings` table in the locale applied (`apply`, `applyIn`
  with a context, `applyLater` for an atlas that answers later), again
  whenever the locale or the table changes.
- **A health bar follows its actor and hides behind a wall.** `ActorHud`
  stands a widget over a node or a `WorldPosition` in a `Scene3D`, lifted
  above it, kept at the edge of the view while the actor is off it and
  hidden while a surface is in the way: the game's skin over `Anchored3D`,
  which does the anchoring. `ActorHealthBar` is one, told to a screen
  reader as "Health" and a percentage (`Flutter3dGameLocalizations.health`).
- **A footstep shows a caption.** `Spoken.sounds` makes a `SpokenEvents`
  row of the sounds a cue sheet decides, put into words by a
  `CaptionTable`; `SpokenEvents(captions:)` writes each sentence into a
  `CaptionLog` as well as saying it (`speak: false` only captions), and
  `GameplayCaptions` draws the log's lines over the game.
- **A level in a second locale shows its strings.** `GameStrings` holds a
  game's own words by key and language, read in the locale Flutter
  resolved (region, then language, then the table's fallback), from the
  table a level keeps under `strings` (`GameStrings.inLevel`; the level
  reader keeps the key and writes it back) or a file of the game's.
  `GameStringsScope` puts one over a subtree, `GameText` draws a key
  through it, a cutscene's subtitle is read through it, and
  `translatorFor` hands a `CaptionTable` the captions in the same
  language. A text that is no key shows as written. An entry of the
  table that is not a language, and a row that is not text (a later
  version's plural forms), are skipped rather than refused and kept in
  `unknown`, which `toJson` writes back where they were.

## 1.0.0-rc.2

- **Breaking: one concept has one spelling.** A field of view is
  `fieldOfView` (where it was `fovY`, `yfov` or `fov`), a ray is cast with
  `rayCast` and half a size is `halfExtents`, as the rest of the engine
  names them: `Lens.at`, `Lens.fovYAt`, `Lens.widened`. The same values
  under the one name; serialized keys are unchanged, and `dart fix` renames
  the calls, the arguments and the overrides.
- **Breaking: `TuningChange.tuning` is `settings`, with the parameters of
  `RolesApart`.** A parameter or a field that holds a `…Settings` is named
  `settings`, as every other one is, where some were `tuning`, `config` or
  `options`: the same value under one name. `dart fix` renames the arguments
  and the fields.
- **Breaking: `PrivacySection.onChanged` is `onAnswered`.** It is handed
  nothing, where every other `onChanged` is handed the new value. `dart fix`
  renames it.
- **Breaking: results that were records are final classes.** `TouchButton`
  answered or held a record, which can never gain a field. Each answers a
  final class now, with the record's field names (a positional `$1` has a
  name of its own), `==` and `hashCode`. A field read compiles as before; a
  destructuring pattern names the class, and `flutter3d_build:migrate`
  rewrites the `$1` reads.
- **Breaking: `LicenseEntry` is `LicenseSection`.** `LicenseEntry` and
  `LicenseRecord` changed with it: `package:flutter/foundation.dart` exports
  a `LicenseEntry`, the license registry's, so a credits screen importing
  both had to hide one. `dart fix` renames it.

## 1.0.0-rc.1

- **Breaking: `SpokenEvents` is `flutter3d_game_ui.spoken_events`** by
  default, where it was `flutter3d_addon_access.spoken_events`. A run
  recorded under the old id reads as naming the new one.
- **Breaking: every widget and painter is a `final class`.** A widget is
  composed, not extended, and a new option on one is then an addition: a
  plain class could be implemented, so it could never gain a field.
- **Breaking: a photo control and a settings section take one context.**
  `PhotoControls.steer` takes a `PhotoSteerContext` (new) with the camera,
  the frame's seconds, the input and the look, which `PhotoMode` reuses
  every frame; `SettingsSection.build` takes a `SettingsSectionContext`
  (new) with the build context, the settings and the panel's state. A game's
  own control or section then keeps compiling when a minor hands it more.
- **Every widget here keeps WCAG 2.2 at level AA**, and
  `test/accessibility_test.dart` (tag `accessibility`) holds each screen to
  it at the platform text size and at twice it, over a white frame and a
  black one: labelled targets of 24 pixels or more, text contrast measured
  from the pixels, every line on the platform's `textScaler` and none cut
  off.
- **`Wcag` and `ContrastPair` are new** (`theme.dart`): the numbers AA asks
  for, the WCAG contrast ratio, and a pair of colours with the ratio it
  keeps over every grey frame from black to white, a control counted by
  the better of its face and its rim. `GameUiTheme.contrastPairs` names
  every pair the widgets draw.
- **`GameUiTheme`'s defaults are the ones that pass.** The touch controls
  are dark faces with a light rim, where they were a third of white over
  the picture; `panel` is darker, `error` and `hudLabel` lighter, the maps'
  colours moved to keep three to one. Two tokens are new: `sheet` (what a
  title or an ending puts over the game) and `notice` (the amber line on
  it). `GameUiTheme.controlsTheme` gives Flutter's own controls on these
  dark panels a dark scheme seeded from `accent`, so a light app theme no
  longer puts a purple button on the settings scrim.
- **No colour is typed into a widget any more.** `HudTallyStyle.color`,
  `HudBanner.color`, `EndingSheet.titleColor` and `MiniMapPainter`'s three
  colours are nullable and fall back to the theme; `EndingSheet.backdrop`
  is the opacity of `GameUiTheme.sheet`. A tally, a banner, a cutscene's
  subtitle and its skip button sit on `panel`, and the settings gear has a
  panel behind it.
- **The text grows with the player's text size and is never cut.** The
  heads-up label column, the settings columns and the share strip grow
  with the `textScaler`; a touch control's label grows up to what its face
  holds and is scaled back into it rather than clipped.
- **`FlashLimit` is new** (`access.dart`): a full-screen brightness held to
  three flashes in any second (WCAG 2.3.1). `CutsceneOverlay` sends its
  fade through one, so a sequence that strobes is drawn at the limit, and
  is a `StatefulWidget` for it.
- **The camera-motion slider shows the system's answer** until the player
  gives one, as the high-contrast switch does: with reduce-motion on it
  reads nought, which is what the game keeps.
- **A screen reader can name and use every control.** `TouchStick` and
  `SteeringBand` take a `label` (default `Flutter3dGameLocalizations.stick`
  and `steering`, new, in English and Russian); `TitleSheet` and
  `TapToRestart` are buttons a reader's double tap begins or restarts; a
  volume slider carries its bus's name; a banner, a cutscene's subtitle,
  the photo bar's last sentence, the share strip's answer and the unsaved
  settings line are live regions.

- **`RoleRings.of` answers a `LinearColor`**, the colour
  `ActorVisuals.outlineOf` and `FixtureVisuals.outlineOf` take now.

- **Photo mode's sprint flies faster again.** `ActionPhotoControls` and
  `KeyPhotoControls` scale the time by `PhotoControls.fastFactor` rather
  than the intent, which `PhotoCamera.fly` cut back to length one, so the
  sprint key had no effect.

- **Every widget around a game is here.** The touch controls, the settings
  panel and its sections, the privacy questions, the automap, the credits,
  the loss screen, `GameUiTheme` and `Flutter3dGameLocalizations` come from
  `flutter3d_game`. Two new libraries hold what had no home here:
  `settings.dart` (the panel) and `theme.dart` (the colours and the words);
  the rest joined `touch.dart`, `hud.dart` and `screens.dart`.
- **Breaking: one widget per job.** `TouchCluster` is `TouchControls`, which
  gained its numbered slots and its corner switch (`toggle:` is `corner:`);
  a game that hands neither gets the stick and row it had. `Pedal` is
  `TouchButton.pedal`, the same held button in the shape of a pedal. The
  credits are one file: `Credit`, `CreditsSection`, `CreditLedger` and
  `LicenseRecord` together. `MiniMap` and `AutomapView` stay two widgets,
  because a course's outline and the cells a player has walked are two
  different maps.

- **`Portable` comes from `flutter3d_foundation`**, so the lens no longer
  needs the physics package.

- **Breaking: `ReelShot.film(clearColor:)` takes a `LinearColor`**, linear
  as `RenderView.clearColor` is, where it took an sRGB `Vector4`:
  `LinearColor.fromSrgb(r, g, b, a)` draws the same picture.
- **Breaking: `RoleRings` reads the settings through a function**,
  `RoleRings(roles, () => controller.settings)`, since `GameSettings` is a
  value and a change makes a new one; `RolesApart.apply` returns the
  settings with the moved roles written in rather than editing them.
- **Breaking: an ending's number is `EndingTally`**, not `Tally`, which is
  the simulation's counter in `flutter3d_sim`; a game importing both no
  longer hides one.
- **`MiniMap`, `Pedal` and `SteeringBand` read `GameUiTheme`.**
  `MiniMap.playerColor` and `othersColor` are nullable and default to the
  theme's `miniMapPlayer` and `miniMapOthers`; its line and box are
  `miniMapTrack` and `miniMapBackdrop`, and `MiniMapPainter.trackColor`
  is new. The pedals and the steering band take the `touch*` roles.
- **New: one package for what was six.** `flutter3d_addon_hud`,
  `flutter3d_addon_touch`, `flutter3d_addon_access`, `flutter3d_addon_screens`,
  `flutter3d_addon_photo_mode`, `flutter3d_addon_capture` are libraries of this
  package now: `hud.dart`, `touch.dart`, `access.dart`, `screens.dart`,
  `photo_mode.dart`, `capture.dart`, each with the API its package had, and
  `flutter3d_game_ui.dart` exports them all. `dart run flutter3d_build:migrate`
  moves a project's dependencies and imports; the packages' own histories are in
  `doc/changelogs/`.

### `hud.dart`, from `flutter3d_addon_hud` 1.0.0-rc.1

- **Breaking: public constants are lowerCamelCase, without the k prefix,
  as Effective Dart asks.** `kBeaconGlow` is `beaconGlow`. The values are
  the same; `dart fix` carries the renames.
- **Breaking: American spelling in identifiers, as Flutter and Dart
  use.** `accentColour` is `accentColor`, `colour` is `color`,
  `metresPerSecond` is `metersPerSecond`, `othersColour` is `othersColor`,
  `playerColour` is `playerColor`. Only the Dart names changed: a file
  keeps the keys it was written with, and `dart fix` carries the renames.
- **Breaking: the HUD's colours are the theme's.** `HudLine.defaultAccent`
  and `HudLine.labelWidth` are gone; `GameUiTheme` (a `ThemeExtension` in
  `flutter3d_game`) holds the accent, the label colour, the label column's
  width and the panel's background, with the old values as its fallback.
  `HudLine.accentColor` is nullable and overrides the theme's accent.
  `Speedometer` says its unit in the player's language.

- **The HUD pieces the demos each drew for themselves.** `HudPanel` and
  `HudLine` from racing, `HudTally` and `HudBanner` from the platformer and
  strategy (one widget each now, with a `HudTallyStyle` for the ink and the
  sizes that differed), and the `Speedometer`, which takes metres a second
  rather than a race's readout.

- **The minimap draws any course.** `MiniMap` takes an outline and a list of
  markers, the first the player's, and fits the course to its box.
  `MiniMapPainter.place` says where a point lands, for a HUD that lays out
  its own frame.

- **A hint is a rule.** `MomentHint` is a sentence and the moment it is
  true; `MomentHints` says each of several once, one a step, until
  `forget`. The dungeon's first-shot hint is one.

- **An objective that can be found in the dark.** `lightBeacon` raises what
  already glows on an object to `beaconGlow`, normalised so a second call
  changes nothing.

- **The stereo HUD panel is part of this package.** `StereoHudPanel` builds
  a HUD once and redraws it from a `ValueListenable`, for a surface in front
  of a stereo camera. Too small for a package of its own.

### `touch.dart`, from `flutter3d_addon_touch` 1.0.0-rc.1

- **Breaking: `TouchDrive`'s labels come from the player's language.**
  `throttleLabel`, `brakeLabel` and `handbrakeLabel` are nullable, null for
  `Flutter3dGameLocalizations`'s words; a game's own still override.

- **The controls bind to actions of every kind.** `SteeringBand.axis` and
  `TouchDrive.steer` write the wheel as one `AxisAction` beside the two
  magnitudes, and `TouchCluster.stickAction` puts the stick on any
  `DualAxisAction`.

- **Breaking: `SteeringBand`, `TouchCluster`, `TouchDrive`** as the snapshot
  counts it: a new optional field on each. No caller changes.

- **An analogue axis under a thumb.** `SteeringBand` writes how far left or
  right of centre the thumb is as two actions' magnitudes, sets the idle side
  to nought so a key held on the same machine cannot steer against it, and
  withdraws both on release so the keyboard has them back.

- **A pedal is a held button with a name.** `Pedal` presses its action while
  one finger is on it, lets go on lift, cancel or unmount, and says its label
  to a screen reader.

- **Two layouts, each for a kind of game.** `TouchDrive` is a band and pedals
  with one button in the far corner, never wanted mid-corner. `TouchCluster`
  is a stick, a cluster of buttons, numbered slots and a switch, placed by how
  often each is wanted and how bad it is to press by mistake.

- **Out of the demos.** The racing demo's band, pedals and layout, and the
  dungeon demo's cluster, moved here; each demo keeps only which of its
  actions go where.

### `access.dart`, from `flutter3d_addon_access` 1.0.0-rc.1

- **Breaking: one suffix for settings, Settings, and Descriptor in the
  HAL.** `GameConfig` is `GameSettings`. Every settings class is `final`
  with a `const` constructor and a `copyWith` over every field; a nullable
  field is reset with `copyWith(clearX: true)`. `dart fix` carries the
  renames.
- **Breaking: `announceTo` and `announceToImplicitView` speak in the
  platform's direction.** Their `direction` defaulted to left to right, so a
  sentence in Arabic or Hebrew was read in the wrong order; null now asks
  the platform's language (`platformTextDirection`), and `announceIn(context)`
  speaks on the context's view in its ambient `Directionality`. A caller that
  passed a direction is unchanged.

- **Rings in the colour a player chose.** `RoleRings` gives the
  high-contrast look's ring colour for a role, read from the settings on
  every call, so a change in the panel is the ring's colour on the next
  frame. The dungeon's rings are built on it; which things are worth a ring
  stays the game's question.

- **Roles moved apart for the player's eyes.** `RolesApart.choicesFor` says
  which palette colour each colliding role should take for the deficiency
  the player named, and `apply` writes it into the settings. With none named
  it moves nothing.

- **What happens, said to a screen reader.** `SpokenEvents` is a view plugin
  on the bus's frame channel: a table of event types and sentences, said as
  announcements through Flutter's semantics. The same sentence waits a number
  of steps before it is said again; the limit is counted in steps, so it
  needs no clock. Nothing is written back, so the game is the same with it
  installed.

### `screens.dart`, from `flutter3d_addon_screens` 1.0.0-rc.1

- **Breaking: a field of view is `fovY`**, in radians, wherever this package
  names one (docs/CONTRACTS.md).
- **Breaking: American spelling in identifiers, as Flutter and Dart
  use.** `colour` is `color`, `licence` is `license`, `LicenceEntry` is
  `LicenseEntry`, `LicenceRecord` is `LicenseRecord`, `licenceUrl` is
  `licenseUrl`. Only the Dart names changed: a file keeps the keys it was
  written with, and `dart fix` carries the renames.
- **Breaking: one home for `Credit`.** The barrel re-exported `Credit` and
  `CreditsSection` from `flutter3d_game`, so the type had two libraries to be
  imported from; it no longer does. Import `flutter3d_game`.

- **Breaking: `EndingSheet.creditsHeading` comes from the player's
  language.** It is nullable, null for
  `Flutter3dGameLocalizations.artInThisGame`. `creditsFootnote` on
  `EndingSheet` and `TitleSheet` is the game's own line under the credits,
  since `CreditsSection` no longer has a default one.

- **The screens around play, out of the games.** `TitleSheet`, `EndingSheet`
  with `Tally` and `TallyView`, and `CutsceneOverlay` were laid out by hand in
  the platformer, the dungeon and racing, the same way each time. A game now
  hands them its words and its numbers and keeps nothing of the layout.

- **Credits held to the licence record.** `CreditLedger` is the list a game
  ships with `owed` and `untraced`, which five games wrote out identically.
  `LicenseRecord` reads the `LICENSES.md` beside the models, in both shapes
  the games keep it in, and `disagreementsWith` names every file the record
  does not mention and every licence or author the two state differently.
  The games' tests used to search the record's text for a file name.

- **A lens that keeps the view on a narrow screen.** `Lens` is the
  platformer's single base projection with `widened`, and adds `at`: below
  its `designAspect` the vertical field of view opens so the horizontal one
  stays what it was designed to be.

### `photo_mode.dart`, from `flutter3d_addon_photo_mode` 1.0.0-rc.1

- **Breaking: a boolean reads as a question, and no `bool` is positional.**
  `PhotoMode.active` is `isActive`; `PhotoMode.manualExposure` is
  `usesManualExposure`; `PhotoMode.busy` is `isBusy`. `dart fix` carries the
  renames.
- **Breaking: the photo bar's words come from `Flutter3dGameLocalizations`.**
  `PhotoMode.walkingKeys` and `PhotoMode.exposureKeys` are gone, and
  `keysHint` is nullable: null shows the walking keys in the player's
  language, and a game with other keys still passes its own line. The
  package depends on `flutter3d_game` for them.

- **One photo mode for every game.** `PhotoMode` and `PhotoBar` hold the
  engine's `PhotoCamera` and `PhotoFilter` together and own the filter,
  tilt, zoom and capture keys while it is open. Four demos had their own
  copy; they build this one now.

- **The game says how its keys fly the camera.** `ActionPhotoControls` reads
  the game's own actions and mouse, `KeyPhotoControls` the keyboard as held,
  with the arrows turning it if the game asks. Either is read, never
  stepped: the loop is paused and nothing of the flying reaches the run.

- **Its lens, not a default one.** The picture is taken through the lens the
  game hands in, zoomed, so a far plane or a chase camera's widened view
  survives the moment photo mode opens.

- **A game whose keys would stick says so.** `takesEveryKey` keeps every key
  and its release while photo mode is open, so a throttle held when the
  picture was framed is not still held when the run comes back.

- **Aperture, shutter and ISO** (`B6.22`). `PhotoMode.exposure` is a
  `PhysicalCamera` the keys 1 to 6 move a third of a stop at a time, and 0
  hands the exposure back to the game; `enter(camera:)` starts the dials at
  the game's own. `PhotoMode.settings` applies it once a dial is turned —
  the physical camera on, auto exposure off — and, with the game's depth of
  field on, focuses at the camera's aperture. `PhotoBar` shows the setting
  and the keys.

### `capture.dart`, from `flutter3d_addon_capture` 1.0.0-rc.1

- **Breaking: `reelOut` is gone; `Reel.out` is the game's.** The folder was
  a constant read from `--dart-define=REEL_OUT`, so every game on the engine
  answered to one variable. `Reel.out` defaults to `reel`, and an entry point
  that wants the define reads it itself.

- **Breaking: `ShareStrip`'s words come from `Flutter3dGameLocalizations`.**
  `shareLabel`, `codeHint` and `openLabel` are nullable; null says them in
  the player's language (English and Russian ship), and a game's own words
  still override. The package depends on `flutter3d_game` for them.

- **A game filmed frame by frame.** `Reel` and `ReelShot` step nothing
  themselves: a game places its camera and steps its world `reelFrameStep`
  a frame, and `film` draws the frame at full size and writes it as
  `<out>/<shot>/frame_NNNN.png`. Five demos filmed the 0.9 reel with their
  own PNG writers and folder shelves; they film through this now.

- **One tile unless asked.** A frame is drawn whole by default, so a pass
  that reads its neighbours is not cut at a tile's edge; a reel that wants
  photo mode's tiles says so.

- **A hole stops the reel.** A frame that could not be written throws with
  the shelf's sentence, rather than leaving a numbered sequence with one
  missing for an encoder to stumble on.

- **Sharing in a sentence.** `ShareStrip` files the run just played and
  says its code, and opens a friend's; every answer is a sentence, because
  a share that failed silently is a code nobody can open. Its words are the
  game's.
