## 1.0.0-rc.4

- **Breaking: the Flutter floor is 3.50.0**, in every package that names
  Flutter; it was 3.47.0, and the Dart floor is the 3.14.0 that Flutter 3.50
  comes with; it was 3.12.0. A project on an older Flutter moves to 3.50 to
  take this release.

## 1.0.0-rc.3

- **A picture cut into panes wears its frames.** `PaneFrames` draws over
  the picture the line between panes, an edge round the active one and
  each pane's name in its corner, tappable through `onLabelTap`. The panes
  are plain rectangles of one picture, so the frames take none of its
  pointer and a single pane is the picture alone.
- **The layout file's id is `f3d.dockLayout`.** `DockArrangement` writes
  the lowerCamelCase id every engine format uses (`formatId`) and reads the
  `f3d.dock-layout` rc.2 wrote as the same thing (`formatAliases`).

## 1.0.0-rc.2

**Since the 2026-10-14 upload, a panel runs a typed command.** A panel id
taken twice is a `NameTakenException`, and the results that were records
are final classes, which `migrate` rewrites.

- **A panel id taken is a `NameTakenException`.** `EditorPanels.addPanel`
  refused it with an `ArgumentError`; it is the `PluginException` every
  other registry throws, naming whose it is.
- **A panel runs a typed command.** `EditorPanelContext.runCommand` takes
  an `EditorCommandValue`, a plugin's command class or the editor's own,
  so a misspelled key is a compile error in the panel rather than a
  command that does nothing.
- **Breaking: results that were records are final classes.** `ColorField`
  answered or held a record, which can never gain a field. Each answers a
  final class now, with the record's field names (a positional `$1` has a
  name of its own), `==` and `hashCode`. A field read compiles as before; a
  destructuring pattern names the class, and `flutter3d_build:migrate`
  rewrites the `$1` reads.

## 1.0.0-rc.1

- **Breaking: `ColorField` and `NumberField` are `final class`es.** Wrap
  one rather than extending it; a new option is then an addition.
- **A plugin's panel is published under its namespace**,
  `<namespace>.<id>` (`PluginManifest.namespace`), not under its whole id;
  an id in another namespace is refused with a `PluginException`.
- **A plugin adds panels and docks.** `EditorPanels` (new) is the registry
  a plugin adds an `EditorPanel` to, published as `<namespace>.<id>`:
  docked to a side, or, with no side, a main-screen panel shown in the
  picture's place. A panel is built with an `EditorPanelContext`: the open
  document as JSON, the selection (`PanelSelection`), and `run`, which
  changes the document by a command. A panel that throws shows the error in
  its place. The package depends on `flutter3d_plugin_api` for it.
- **Breaking: `NumberUnit` is an open set**, a class with constants rather
  than an enum, so a unit a later minor adds breaks no `switch`. The
  constants, `values` and `name` are as they were.
- **Breaking: public constants are lowerCamelCase, without the k prefix,
  as Effective Dart asks.** `kLabelBesideFrom` is `labelBesideFrom`. The
  values are the same; `dart fix` carries the renames.
- **Breaking: a boolean reads as a question, and no `bool` is positional.**
  `DockArrangement.withCollapsed` takes `{required bool folded}`. `dart fix`
  carries the renames.
- **Breaking: American spelling in identifiers, as Flutter and Dart
  use.** `centre` is `center`, `metres` is `meters`. Only the Dart names
  changed: a file keeps the keys it was written with, and `dart fix`
  carries the renames.
- **A stored dock arrangement carries its version.** `DockArrangement.toJson`
  writes the format envelope (`"format": "f3d.dock-layout"`, `"version": 1`)
  ahead of the layout, and `fromJson` reads a file without it as version 1
  and a newer one as the default layout rather than misreading it.

- **1.0.0 is a promise: strict semver from there.** This release candidate
  already keeps it. A patch fixes bugs and
  breaks nothing, a minor adds, and a break waits for a major. The whole
  public API is stable, with no experimental exceptions, and is held to the
  snapshot in `api/`. A deprecated name stays until the next major and for
  at least six months, and says what replaces it.
  [CONTRIBUTING.md](https://github.com/pleiondev/flutter3d/blob/main/CONTRIBUTING.md#the-api-is-a-snapshot)
  has the rules, and
  [SUPPORT.md](https://github.com/pleiondev/flutter3d/blob/main/SUPPORT.md)
  says which releases get fixes and on which platforms.

- **Panels docked around a picture.** `DockLayout` puts `DockPanel`s down
  the left, the right and along the bottom of a centre widget, as tabs; each
  side is resized by dragging its edge, folded to a strip of icons and
  opened again, and a panel can be moved to another side from its tab's
  menu. What is where is a `DockArrangement`, plain data with a JSON form
  that reads back whatever it can of a file it half understands, so a
  caller keeps it per person between launches. The centre keeps its place
  in the tree whatever the panels do, so a 3D view is not rebuilt because a
  side was folded.

- **A command palette.** `showCommandPalette` lists `PaletteCommand`s and
  narrows them as somebody types: the letters must appear in order, and
  initials and runs of letters rank above letters scattered through a word
  (`fuzzyScore`, `rankCommands`). Arrows and Enter choose; a command that
  cannot run now is listed dimmed with its shortcut and refuses.

- **A slider can show its value live while it is dragged.**
  `RangeSliderField.onPreview` and `FieldRow.onPreview` are called with every
  stepped value the thumb passes; `onChanged`/`onWrite` still come once, where
  the drag ends. The editor uses it to show a material in a running game.

Its `flutter3d_*` dependencies ask for `^1.0.0`.

## 0.8.0

**Moves with the stack to 0.8.0**, whose `flutter3d_hardware` changes
`PassEncoder.bindTexture` to return `bool` and makes every backend forget its
bindings at `bindPipeline`. Nothing in this package changed.

Its `flutter3d_*` dependencies ask for `^0.8.0`.

## 0.7.1

**Released with the rest of the stack at 0.7.1.** Nothing in this package
changed. The release it resolves against builds from pub.dev again and no
longer crashes Metal on the first unlit draw.

Its `flutter3d_*` dependencies ask for `^0.7.1`.

## 0.7.0

- **The first publication, and the number skips.** 0.1.0, 0.2.0 and 0.3.0
  below were numbers this package carried inside the workspace; none of them
  reached pub.dev, so nobody outside saw the ones passed over. It goes out at
  0.7.0 with the rest of the shelf so that one number names one tree and
  `^0.7.0` on any `flutter3d_*` package resolves against every other.
  `doc/boundary-0.7.0.md` has the list of the thirteen that begin here.
- **`flutter3d_formats` is `flutter3d_core`.** The package the hints come from
  was folded into `flutter3d_core`, which is the dependency now, at `^0.7.0`.
  `RangeHint`, `ColorHint`, `TextureHint` and `EnumHint` are imported from
  `package:flutter3d_core/formats.dart`. The invariant stands: never
  `flutter3d_editor_core`, never `flutter3d_model_core`.
- **`NumberField` reads arithmetic and units.** `evaluateNumber(text, unit:)`
  takes the four operators, brackets and `pi`, and a `NumberUnit` of `plain`,
  `metres` or `degrees`. Under `metres` a suffix of `mm`, `cm`, `dm`, `m`,
  `km`, `in` or `ft` converts to metres; under `degrees`, `deg`, `rad` and
  `turn` convert to degrees; `plain` refuses every suffix, and an unknown one
  answers null. A comma is still read as a decimal point and a result that is
  not finite is refused. `NumberField` takes `unit`, and `NumberField.parse`
  takes it as a named parameter, so `parse('1/3')` now returns a value.
- **`NumberField` can be nudged.** Up and Down move the value by `step`, 0.1 by
  default, Shift multiplies that by ten and Ctrl or Cmd by a tenth, and the
  label is a horizontal scrub handle at one step a pixel. `labelWidth` is a
  parameter, default 18.
- **`NumberField.show` stops printing a small number as zero.** It used three
  decimal places for everything, so an STL read at a scale of 0.001 displayed
  `0`. A magnitude of 0.01 and above still gets three places, one of 0.0001
  and above gets six, anything smaller eight.
- **A dense row gets a dense field.** `EditorWidgetsTheme.denseFields` is true
  when `rowHeight` is under 40, and `fieldPadding()` answers 6 pixels of
  vertical padding then and `(rowHeight - 24) / 2` otherwise. The text boxes
  in `NumberField`, `ColorField` and `RangeSliderField` take `isDense` and
  their `contentPadding` from the two. The theme's defaults are unchanged.
- **`RangeSliderField` puts its label above the slider in a narrow row.** When
  the row is narrower than the label, the value box and `kLabelBesideFrom`,
  150 pixels, the label is stacked and the slider keeps its length. The
  constructor is unchanged.
- **Sliders and `SectionLabel` take their look from outside.**
  `RangeSliderField` and `ColorField` no longer wrap themselves in a
  `SliderTheme` with a 3-pixel track and a 6-pixel thumb; they draw with the
  ambient `sliderTheme`. `SectionLabel`'s default style is 11 points, weight
  400, letter spacing 0.88 in `colorScheme.outline`, where it was
  `labelMedium` in `onSurfaceVariant` at 0.6. An application that relied on
  either default sees a different picture and sets the theme or passes
  `style`.

## 0.3.0

- **`TexturePathField`, `ColorSwatchField`, `HintTextBox`/`NumbersRow` and
  `FieldRow` — `ui-27`'s own P2, moved verbatim from
  `apps/flutter3d_editor`'s own `editor_inspector.dart`.** `TexturePathField`
  (with `FilePickerDialog` and the `PathOffers` typedef it takes a listing
  through) is the level editor's own "path on disk" model for a
  `TextureHint`, from before an editor could list a project's own assets for
  a caller to hand in. `ColorSwatchField` (with `ColorPaletteDialog`) is a
  swatch and a twelve-hue grid over a `ColorHint`'s own value — not
  `ColorField`, which is a full HSV picker with a hex box built for a
  different caller; the level format's colour hint never asked for hue and
  saturation sliders. `HintTextBox` and `NumbersRow` are `FieldRow`'s own
  fallback for a value nothing has hinted: one text box, and a row of them
  for a vector, with the same `Focus(onKeyEvent: skipRemainingHandlers)` that
  keeps a name being typed into one of them from being read as a tool
  shortcut by an ancestor.
- `FieldRow` itself is the point of the four: one row, typed by a
  `MaterialHint` when there is one — a slider for a `RangeHint`, a picker for
  a `ColorHint`, a path field for a `TextureHint`, a dropdown for an
  `EnumHint` — and by the value's own type when there is not, assembled from
  `RangeSliderField`/`EnumField` (this package's own P1) and the four widgets
  above. `apps/flutter3d_editor`'s own `EditorInspector` and `MaterialPanel`
  now import it from here rather than keeping their own copy;
  `editor_inspector.dart` re-exports `FieldRow`/`PathOffers`/`nothingToOffer`
  so nothing that already imported them from that file has to change its own
  import. Its own controls draw with `Theme.of(context)`'s defaults rather
  than the level editor's hard-coded dark palette until `ui-27`'s own E1
  gives that application an explicit `ColorScheme` — an accepted, temporary
  mismatch, not a regression: no test here or in `apps/flutter3d_editor`
  checks colour.
- 23 new tests in `field_row_test.dart`, including one pinning the exact
  `Focus`-swallows-the-keystroke behaviour and one pinning `apps/
  flutter3d_editor`'s own colour-hint test's count of exactly four
  `TextField`s per row.

## 0.2.0

- **`RangeSliderField`, `EnumField` and `TextureSlotRow` — `ui-27`'s own P1,
  each merging two existing implementations rather than picking one.**
  `RangeSliderField` reconciles the level editor's hint-driven slider (a
  nullable `step` that snaps and rounds a drag's own value, an `editable`
  text box for a value that may sit outside `[min, max]`) with the
  modeller's own lighter row (an optional internal `label` column, no box —
  a two-decimal number beside the thumb is enough). `EnumField` reconciles
  the editor's "show what a document has, even when the picker's own list
  does not offer it" with the modeller's own fallback for a value nothing
  has set. `TextureSlotRow` merges the modeller's production row — a name or
  `"None"` beside `Choose…`/`Clear` — with a richer, previously unwired row's
  own optional thumbnail, `w×h · weight` subtitle and format badge; the
  three stay out of the row entirely when a caller has none of them to hand
  in yet, so `apps/flutter3d_modeler`'s own material panel renders exactly
  as it did before this step.
- `flutter3d_formats` joins this package's dependencies — the first of the
  three reads `RangeHint`, the second `EnumHintValue`; the package's own
  invariant (never `flutter3d_editor_core`, never `flutter3d_model_core`)
  holds unchanged.

## 0.1.0

- **The first three, moved verbatim.** `SectionLabel`, `NumberField` and
  `ColorField` out of `apps/flutter3d_modeler`, unchanged in behaviour, plus
  `EditorWidgetsTheme` (`rowHeight`/`labelWidth`/`fieldRadius`/
  `thumbnailSize`) so a row's own size comes from one place instead of each
  editor's own constant. `SectionLabel` gains `style`/`padding` overrides
  wide enough to reproduce `apps/flutter3d_editor`'s own denser look, which
  is why the level editor can move onto this widget later without a second
  copy of it — `ui-27`'s P0.