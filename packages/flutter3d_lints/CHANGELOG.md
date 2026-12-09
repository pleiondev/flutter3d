## 1.0.0-rc.4

- **Breaking: the Dart floor is 3.14.0**, the Dart that Flutter 3.50 comes
  with; it was 3.12.0. A project on an older Dart moves to 3.14 to take this
  release.
- **The migration diagnostics carry the 1.0.0-rc.4 table.**
  `game-CloudFetch-open` and `game-CloudPut-open` point a `switch` over
  `flutter3d_game`'s `CloudFetch` or `CloudPut` at the wildcard it now needs.

## 1.0.0-rc.3

**Two rules no longer crash the analysis server.** `flutter3d_migrate`
handed its one-placeholder message two arguments, and
`step_prefixes_dart_math` handed its message an argument it had no
placeholder for; either threw inside the plugin on the first file it
reported in, and the server printed an unexpected-error report for
every such file. Both report now, the import rule with the import as
written. Otherwise this version goes up with the rest of the engine.

## 1.0.0-rc.2

**Since the 2026-10-14 upload, two import rules and one JSON
document.** `avoid_engine_internal_imports` and `hide_flutter_matrix4`
are new, the `subscription` migration kind rewrites a handler slot into a
call that answers a `Registration`, and `migrate --json` prints one
document in the `f3d.cli` envelope. That last one breaks a script that
read a JSON object a line. The entry below says why this package stays
outside the 1.0 promise.

- **`migrate` reaches what the apps of 1.0.0-rc.1 left behind.** A class a
  record became is added to the `show` of the import that brings its
  library, where a creation or a rewrite writes it (`ButtonPair`,
  `ClearColor`); a required named parameter added with the value old
  calls get is passed in a call of a named constructor, which `dart fix`
  does not reach (`NativeLiquidHeat.water()`); a call of a function still
  there whose answer changed gets its TODO, and so does each read of the
  local holding such an answer that the new type does not fit; a handler
  that may be null keeps its assignment and a TODO rather than being
  subscribed; a closure that names no type for its parameter is wrapped
  for the old callback's shape; and a destructuring pattern over a
  conditional, or a list typed by a record's shape, gets a TODO where one
  of its values is the class now.
- **`migrate` follows a break onto the project's own subclass, and runs
  twice without writing twice.** A slot gone from an engine class is
  subscribed on a project's subclass of it too (`run.onChanged = emit` on
  a `PlatformerRun` is `run.listen(emit)`); a renamed extension member is
  matched on the type it extends, by the entry's `on:`; a rewrite into an
  extension of another library adds that import; a rewrite whose template
  calls the member it rewrites leaves a call that already fits it; seconds
  written as a number become a whole `Duration` constant, so a `const`
  creation stays one; a positional record where a class with named fields
  is expected becomes a creation of it, and a project's own record type
  meeting that class gets a TODO.
- **The `subscription` migration kind.** A slot that held one handler and
  became a method answering a `Registration`: `x.slot = handler` becomes
  `x.method(handler)`, and a `null` set or a read of the slot gets a TODO.
- **Breaking: `migrate --json` prints one document in the `f3d.cli`
  envelope.** `format`, `version` 1, `command` and `files`, a report a
  file, where it printed a bare JSON object a line; `flutter3d migrate`
  reads both, and refuses a newer `version` with a sentence. `--help`
  prints the usage to stdout and exits 0, an option it does not take
  exits 2 where it was dropped and the run went on, and a project that is
  not there exits 1. Its command line is snapshotted in
  `api/flutter3d_lints.cli` and held to the 1.0 promise, though the
  package's Dart API is not.
- **Two import rules.** `avoid_engine_internal_imports` warns on an
  import of an engine package's `internal.dart`, `builtin.dart` or
  `src/` from a project's own code: those are outside semver and change
  in a minor. `hide_flutter_matrix4` warns where Flutter's `Matrix4` and
  the engine's meet in one file with neither hidden, and its quick fix
  adds `hide Matrix4` to the Flutter import. `scanEngineImports` runs
  both over a unit for tooling of one's own.
- **The engine's number, outside the 1.0 promise.** Its signatures carry
  types of a package before 1.0 or of one that takes a major a year, so a
  release of that package may break this API in a minor, and the break is
  labelled here. SUPPORT.md names the four packages outside the promise;
  the number says which engine release this one goes with, and every pin
  the engine writes on it is the engine's own.

## 1.0.0-rc.1

- **Breaking: the rule classes are the package's own.**
  `StepReadsNoClock`, `StepTakesSeededRandom`, `StepUsesPortableMath`,
  `StepPrefixesDartMath`, `simulationRules()` and the plugin class
  `main.dart` registers them with are no longer exported: they extend
  classes of `analysis_server_plugin`, which is at 0.x, and a 1.x library
  naming them would break with its next minor. `flutter3d_lints.dart`
  exports `scanSimulationCode`, `SimulationFinding`, `SimulationRules` and
  `machineArithmetic`; the analyzer loads `main.dart`'s `plugin` as before.
- **A second pass changes nothing the first one wrote.** A callback a rule
  wraps, or a value it turns into a `Duration`, is left alone once it has
  the parameter's type; a hook's parameters rewritten whole win over a
  rename inside them, so the reads from the context are never written into
  a method that does not take it. A project named like one of the engine's
  packages (`flame_flutter3d_example`) has its own classes made `base`
  under a base class; a renamed class whose old name another engine
  package took since (`Unit`) is renamed as one `dart:core` shadows is; a
  record in a collection `for` or `if`, or a map's value, becomes the class
  it was typed as. A `rewrite` reaches a call of a field of a function type
  (`tool.run(session, arguments)`), and leaves a call with fewer arguments
  than its template reads, which is the new call already.
- **A hook that took nothing is migrated too.** A `hookContext` entry
  with no fields gives an override its new parameter and hands a call
  `const <Context>()`, which asks for nothing; `AssetSource.read` is the
  first.
- **The TODO stands where the error does.** A use further down a statement
  gets its TODO on the line above it; a gone function or class named as a
  value, each name of a gone library, each use of a name gone internal,
  each override of a type whose implementers have something to do, and
  each argument a changed call lost or now takes in another type, carry
  one. `--automatic` writes only what needs no person.
- **More is carried out with the resolved code.** A moved name is imported
  where a project reached it through its own re-export; a renamed member, a
  renamed named parameter, a class renamed under an import prefix, in a
  `show` or `hide`, or from a name the Dart SDK also has (`Match`); an
  implementer's declaration of a renamed member and its uses; a record built
  where the class it became goes (a return, a closure, a variable, an
  argument, a list); a renamed field of a record typedef; a call that
  became asynchronous, awaited in an `async` body (a test's callback, or a
  function that returns nothing, made `async` for it); a component read off
  a `LinearColor` the engine hands out (`.x` is `.r`).

- **A positional argument that became named is named for you.** `migrate`
  writes `settings: ` before the second argument of
  `AdaptiveQuality(table, s)`, and the same for each constructor whose
  optional positional arguments 1.0 made named (`AssetManifest`,
  `EnumHintValue`, `MaterialVariant`, `TraceDraw`, `ParticleGravity`).
  `dart fix` offers no fix for an extra positional argument, so this is
  where it happens. A call that passes the name as well keeps a TODO.
- **More of the move to 1.0 is written for you.** A colour passed as a
  `Vector3` or `Vector4` where 1.0 takes a `LinearColor` becomes one, as
  `LinearColor(r, g, b)` or `LinearColor.fromSrgb(r, g, b, a)` by how that
  colour was encoded, in an argument and in an assignment; a parameter
  that was renamed or changed its unit is rewritten (`arcDegrees: 100` to
  `arc: 100 * pi / 180`); a static member that is gone is rewritten through
  its class (`DesktopInput.defaultBindings()`); and a class renamed in a
  `const` creation, which `dart fix` cannot resolve, takes its new name. A
  value it cannot write once, and a read used as the old type, keep the
  TODO.
- **Code written against 0.8 is told what 1.0 changed, at each use.** Two
  more warnings come from the migration table:
  - `flutter3d_migrate` has a quick fix. It rewrites a deprecated capability
    getter on a `GraphicsDevice` into `features.has(...)` or `limits.…`,
    and turns `implements X` into `with X` on a `base` class, for the types
    1.0 made `base mixin class`es.
    It also moves named arguments that became an options object into it
    (`View3d(fov: 1)` to `View3d(view: ViewOptions(fov: 1))`), gives a
    `switch` over a type that stopped being an enum or sealed a wildcard
    that throws, reads `.$1` of a record that became a class through its
    getter, and turns a null check right beside a call that throws now into
    `try … on` the exception. The last two of those leave a TODO beside
    what they wrote, because a person decides what the new case or the
    caught exception does.
  - `flutter3d_migrate_by_hand` links the guide's line for a change a person
    has to make. A name 1.0 keeps to its package is reported once per
    import of that package, listing every such name the file uses, rather
    than at each use.

  Both use the resolved code, so a class of your own with a
  `supportsWireframe` is left alone. `dart fix` does not apply a plugin's
  fixes in bulk, so `dart run flutter3d_lints:migrate <project>` applies
  all of them across a project, puts a TODO above each use left for a
  person, and hides on a flutter3d import a name 1.0 started exporting
  that the project declares itself. `flutter3d_build:migrate` runs it.

- **A plugin's simulation code is held to the engine's rules.** Four
  analyzer rules, shipped as an analysis server plugin and enabled by
  listing the package under `plugins:` in `analysis_options.yaml`:
  `step_reads_no_clock`, `step_takes_seeded_random`,
  `step_uses_portable_math` and `step_prefixes_dart_math`. They are the
  rules `tool/structure.dart` holds this repository's packages to, put in
  the editor of anybody writing a step, because a replay is the same run
  only while every step computes the same thing on every machine.

- **Stronger than a text scan where a resolver can say more.** A
  transcendental is reported by what it resolves to, so a call through any
  prefix of `dart:math`, or through an unprefixed import, is found, and a
  class of the author's own named `Random` is not. A comment or a string
  that names a forbidden call is not reported.

- **Warnings, so enabling the plugin enables them.** Each can be turned off
  by name under `diagnostics:`, or silenced for a file that runs once a
  frame rather than in the step with
  `// ignore_for_file: flutter3d_lints/<rule>`.