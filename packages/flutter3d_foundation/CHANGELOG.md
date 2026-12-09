## 1.0.0-rc.4

- **Breaking: the Dart floor is 3.14.0**, the Dart that Flutter 3.50 comes
  with; it was 3.12.0. A project on an older Dart moves to 3.14 to take this
  release.
- **Logical-pixel geometry of its own.** `LogicalPoint`, `LogicalSize` and
  `LogicalRect` are immutable values for a place, an extent and a rectangle on
  a view, so a package that is not a widget no longer needs `dart:ui`'s
  `Offset`, `Size` and `Rect` to take a tap or bound an object on screen.
  `flutter3d` crosses each to Flutter's and back.
- **A value that says when it changes.** `ValueSignal` (read, `listen` with a
  `Registration`) and `SettableSignal` (set, `notify`, `close`) stand where
  `ValueListenable` and `ValueNotifier` did for a package without Flutter;
  `flutter3d`'s `asListenable` and `asSignal` cross between the two.

## 1.0.0-rc.3

- **Undotted backend ids are the engine's.** The five of 1.0 are frozen,
  a backend the engine adds later is `f3d.<name>` and an outside one
  `<package>.<name>`; `BackendId.normalize` never aliases a dotted name,
  and `BackendId.isEngine` says whether an id is the engine's to give.
- **An engine feature a document requires is `f3d.<kind>.<feature>`.**
  `FormatSpec.requirement` makes the name from the format's id, and a
  reader refuses a `requires` entry under `f3d.` it does not understand
  as a feature of a later flutter3d, saying to update, where a plugin's
  namespace still asks for the plugin.
- **The expression language has a vocabulary.** `ExpressionBuiltin.since`
  says the language version a builtin arrived in (one for all of 1.0) and
  `expressionLanguageVersion` the newest this build reads;
  `api/expression_language.vocabulary` lists every builtin and type with
  its version. A word added in a 1.x minor comes with that number raised
  and a version bump of every format that embeds the language.

## 1.0.0-rc.2

**Since the 2026-10-14 upload, a format keeps what it does not know, one
level down too.** `FormatDocument.nestedUnknownIn` and `writeNested` carry
a nested object's unknown keys through a read and a write, and
`FormatSpec.wholeNumber` reads a number. `FormatSpec.open` is `read`, and
the results that were records are final classes; `dart fix` and `migrate`
rewrite both.

- **`BackendId` lives here.** The one name a backend is matched by moved
  down from `flutter3d_hardware`, which re-exports it, so the plugin
  manifest and a compiler's refusal can name it. `BackendId.normalize`
  reads the engine's ids in any case and the names its devices give
  (`WebGL2`, `the software rasteriser`), and keeps any other name as
  written.
- **Breaking: `ShaderCompileException.target` is a `BackendId`.** The
  backend's id was a `String` beside `backend`, the name a person reads;
  `target: 'webgl'` is `target: BackendId.webgl`. `migrate` writes the
  wrapping; reads compile as before.
- **Breaking: `FormatSpec.open` is `FormatSpec.read`.** It checks a document
  the caller already holds and lifts it to the version this build writes:
  nothing is opened and nothing waits. Same arguments and refusals; `dart
  fix` renames the calls.
- **`FormatDocument.nestedUnknownIn` and `FormatDocument.writeNested`
  keep a nested object's unknown keys.** For the objects an editor
  rewrites, a pipeline's nodes and a plugin's entries: what a later minor
  added inside one is written back after the object's own keys.
- **`FormatSpec.wholeNumber` reads a number from a document.** A finite
  whole number, else null: `{"version": 1e999}` is infinity, which passed
  the old whole-number check and threw `UnsupportedError` from `toInt()`,
  and `FormatSpec.open` now refuses it in the format's own words.
- **Breaking: results that were records are final classes.** `Portable` and
  `WorldPosition` answered or held a record, which can never gain a field.
  Each answers a final class now, with the record's field names (a
  positional `$1` has a name of its own), `==` and `hashCode`. A field read
  compiles as before; a destructuring pattern names the class, and
  `flutter3d_build:migrate` rewrites the `$1` reads.

## 1.0.0-rc.1

- **`MaterialParameters` and its schema live here.** `MaterialParameters`,
  `ParameterKey`, `ParameterType`, `ParameterDeclaration`,
  `MaterialParameterSchema` and `MaterialParameterException` moved from
  `flutter3d_core`, so a level's material, which may not import the
  engine, holds the same type the renderer does. New: `MaterialParameters.of`
  (numbers by name, copied and checked), `[]` (the bound floats, for a hot
  path that writes in place), `[]=`, `names`, `isNotEmpty`, `copy` and
  `adopt` (a hot reload's new schema, in place).
- **`internal.dart` is outside semver, and the engine's packages ask for
  each other within one minor** (`'>=1.0.0-rc.1 <1.1.0'`), so a minor that
  changes the parser never resolves under a core built before it.
- **`ExpressionType.measuring` takes `components:` and
  `ExpressionParser.fail` `where:` by name**, so either can gain an option
  beside it.
- **Breaking: a crash reporter takes one `CrashContext`.** A
  `CrashReporter` is handed a `CrashContext` (new) with the `error`, its
  `stackTrace` and the `record` the log kept, so a minor can tell a
  reporter more without breaking one written against 1.0.
- **One severity, one kind of light and one pose for every package.**
  `Severity` (`note`, `warning`, `error`) is what a mesh check, an export,
  a level's validation and an `Issue` (new `severity:`, a warning unless
  said) report in. `LightType` moved here from the core, so a level, a
  modeller project and a model file hold the scene's kinds, `area` and a
  plugin's own among them. `RigidPose` (a position and an orientation,
  immutable, with `components` and `fromComponents`) is a tracked head,
  an XR pose, a ragdoll's bone and an element's body.
- **`ExpressionToken` takes `number:` by name**, so a token can carry more
  than its number in a minor.
- **`internal.dart` names the expression bytecode** (`ExpressionBytecode`
  and its version) for `flutter3d_physics_native`, whose C core runs it:
  still internal, not covered by semver for applications, its format
  versioned in its header.
- **The engine's expression language.** `parseExpression` reads text such
  as `1.8e-6 [Pa·s] * exp(1850 [K] / T)` or `T > 100 [°C] && p < 2 [bar]`
  into a typed `Expression` tree whose every node carries an
  `ExpressionType`: its components and the `Dimension` it measures, so a
  sum of a length and a time is refused where it is written. Numbers in a
  unit are kept in the coherent SI unit. `CompiledExpression` turns the
  tree into Dart closures once and runs it on `Portable` maths, the same
  bits on every platform, with values taken as `Quantity`s by name;
  `ExpressionCodec` writes the canonical text a document stores;
  `ExpressionVisitor` (with `visitUnknown`) is how a translator reads the
  tree. `ExpressionBuiltin` lists the functions, each with its unit rule;
  `Unit.coherent` names the coherent unit of a dimension.
- **`package:flutter3d_foundation/internal.dart`: what a host language
  stands on, outside the API.** `ExpressionParser`, the `base class` the
  material language extends, its `ExpressionToken`s and
  `tokenizeExpression`, and the operator arithmetic every evaluator shares
  (`applyExpressionOperator`, `broadcastExpressionArguments`). For the
  engine's own packages, as `flutter3d_shaders`' `internal.dart` is: a
  minor that grows the grammar may change them, so an application reads
  expressions through `parseExpression` and the types the main library
  names.
- **A refusal of bad bytes is still a `FormatException`.**
  `Flutter3dFormatException` implements it, so code that catches
  `on FormatException`, as 0.8 code does, keeps catching the engine's
  format refusals; `source` and `offset` are null unless a refusal knows
  them.
- **`UnsupportedCapabilityException`**, renamed from `UnsupportedCapability`
  so that what is thrown says so in its name, as every other exception of
  the engine does.

- **`PlacedEvent` is a `base mixin class`**: an event mixes it in beside
  the `BusEvent` it extends (`extends BusEvent with PlacedEvent`), and
  `direction` is null unless the event says otherwise.
- **`LinearColor.toSrgb()` returns an `SrgbColor`**, a final class with
  `r`, `g`, `b`, `a`, value equality and `toLinear()`, where it returned a
  record: the fields read as before, and a destructuring pattern names the
  class (`final SrgbColor(:r, :g, :b, :a) = color.toSrgb()`).
  `Portable.sinCos` and `WorldPosition.relativeTo` keep their records: a
  sine and a cosine, an offset's three components, maths that never grows.

- **`EngineLog`: what an engine says about itself, one log per engine.**
  Records at a `LogLevel` (`trace`, `debug`, `info`, `warning`, `error`, an
  open set with wire names) reach the listeners `listen` registers, and an
  error nothing caught goes through `reportCrash` to every `onCrash`
  reporter whatever the level, which is where a crash reporter is wired.
  No log is global, and none reads a clock unless it is handed one.
- **`FormatSpecs`, the formats one program knows.** A registry the
  packages that own formats add their `FormatSpec`s to, found by id, alias
  or the longest suffix of a path; a second format under a taken id or
  alias is refused. `flutter3d migrate --data` and `doctor` walk a project
  with it.
- **`Unit` and `Quantity`: a unit is a vector of dimension exponents and
  a scale.** SI's seven bases and the angle, so a lumen is not a candela
  and rad/s is not a hertz. Two units are equal when they measure the same
  dimension at the same size, whatever their symbols, so `N·m` is a joule.
  `Unit.parse` reads products, quotients, powers and SI prefixes (`kPa`,
  `J/(kg·K)`, `m/s²`, `s^-1`), and `toJson`/`fromJson` write the symbol
  where it reads back and the whole unit where it does not, so a base this
  build does not name survives. `Quantity` converts between units of one
  dimension (offsets included, so 20 °C is 293.15 K) and throws
  `UnitMismatchException` across dimensions; text that is not a unit is a
  `UnitFormatException`. The parameter schemas, the expression language,
  the probes and the property laws all take this one type.
- **`ShaderCompileException` says where.** It gains `stage`, `target` (the
  bundle section, `webgl` or `webgpu`), `line`, `column` and `excerpt`, or a
  list of `ShaderDiagnostic`s, each with its own place, and `toJson` for a
  tool. `ShaderDiagnostic.parseLog` reads GLSL's `ERROR: 0:12:` and the
  `file:14:7: error:` of glslang, Tint and Naga. The constructor of before
  still works.
- **`UnsupportedCapabilityException` and `Capability` are here**, so the core and
  the platforms refuse what they lack the way a device does. The refusal
  came from `flutter3d_hardware`; its `feature` is now a `Capability`, which
  `DeviceFeature` extends, and the sentence's "ask first" comes from
  `Capability.askedBy`.

- **`ShaderCompileException` and `AssetNotFoundException`**, the two
  failures every backend and loader share. The first, a
  `Flutter3dFormatException`, names the `shader` (or the pair a linker
  refused), the `backend` and the compiler's `log`; the second, a
  `ResourceException`, names the asset's `key` with an optional `detail`,
  and keeps the platform's own failure as its `cause`.
- **`FormatSpec.open` refuses a version below 1**, saying `"version"
  counts from 1`; `versionOf` returns the 0 or negative number the document
  holds where it used to answer 1.

- **The first release: the types every package shares, in a package of
  their own.** `Flutter3dException` and its four families,
  `DocumentFormatException`, `WorldPosition`, `LinearColor`, `Issue` and
  `IssueSink`, `FormatSpec`, `FormatDocument`, `FormatMigration`,
  `FormatRefusal` and `Registration` come from `flutter3d_plugin_api`, which
  re-exports them, so nothing written against it changes. The crossings
  into `vector_math` (`WorldPositionVector`, `Vector3Foundation`,
  `Vector4Foundation`, `LinearColorVector`) and `Portable` come from
  `flutter3d_physics`, which no longer exports them; `flutter3d_sim` and
  `flutter3d_core` still do. It depends on `vector_math` only, so the hardware
  layer, the shaders and the backends no longer need the plugin API to throw
  or to read a file.
- **`PlacedEvent`**, the shape of an event that says where it happened,
  comes from `flutter3d_particles`, so the elements' simulation can
  publish a placed event without depending on what draws it.