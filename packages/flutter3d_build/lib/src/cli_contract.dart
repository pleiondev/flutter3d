/// What the `flutter3d` command promises to scripts and CI from 1.0: its
/// exit codes, the shape of its `--json` output, and the list of its
/// subcommands.
///
/// **Frozen like the Dart API.** A script that checks `$? -eq 3` or reads
/// `.reports[0].outcome` is a caller, and strict semver covers it: a
/// subcommand, a flag or an exit code is not removed or renamed within a
/// major, and the `--json` output only grows. `api/flutter3d_build.cli` is the
/// whole surface as `flutter3d help --surface` prints it, and the structure
/// check fails when the two differ, so a change to it is a change somebody
/// reviewed.
library;

/// The exit codes every `flutter3d` subcommand answers with.
///
/// A subcommand uses the ones that apply to it; none uses a number outside
/// this list.
abstract final class CliExit {
  /// It did what it was asked, or there was nothing to do.
  static const int ok = 0;

  /// It tried and failed: a file it could not read or write, an input it
  /// could not convert, a step that broke. The output says which.
  static const int failure = 1;

  /// It was asked wrongly: an unknown subcommand or option, a missing
  /// argument. The usage goes to stderr. Asked for with `-h`, `--help` or
  /// `flutter3d help <command>`, the usage is an answer instead: stdout,
  /// and [ok].
  static const int usage = 2;

  /// It declined, or found something out of date: `--check` with changes
  /// pending (`init --check`, `plugins --check`), a target that is not empty,
  /// a tool it needs that is not installed. Nothing was changed.
  static const int refused = 3;

  /// It would have written over a file with other contents, and was not
  /// given `--overwrite`. Nothing was written. Only `convert` answers this.
  static const int wouldOverwrite = 4;

  /// Every code, with what it means, for the help text and the README.
  static const Map<int, String> meanings = <int, String>{
    ok: 'ok',
    failure: 'failed',
    usage: 'usage error',
    refused: 'refused, or out of date under --check',
    wouldOverwrite: 'would overwrite (convert)',
  };
}

/// The version of the `--json` output's shape, written in every document a
/// subcommand prints with `--json` as the envelope's `version`.
///
/// **Its own number, not the package's.** It moves only when the shape does:
/// a key added is a minor bump, and nothing is removed or retyped within a
/// major.
const int cliJsonVersion = 1;

/// [body] as a subcommand's `--json` document: the format envelope every
/// flutter3d JSON document starts with (`format` `f3d.cli`, `version`
/// [cliJsonVersion], `requires`, `generator`), then `command`, then the
/// subcommand's own keys, whose shapes [cliJsonBodies] lists.
Map<String, Object?> cliJson(String command, Map<String, Object?> body) =>
    <String, Object?>{
      'format': 'f3d.cli',
      'version': cliJsonVersion,
      'requires': const <String>[],
      'generator': 'flutter3d',
      'command': command,
      ...body,
    };

/// The keys each subcommand's `--json` document carries after `command`,
/// as `flutter3d help --surface` prints them and
/// `api/flutter3d_build.cli` commits them, so a key removed or renamed is a
/// change somebody reviews. `?` marks a key that may be absent; `[...]` a
/// list of the object that follows.
const Map<String, String> cliJsonBodies = <String, String>{
  'convert':
      '{output, dryRun, reports: [{input, format, outcome, error?, author?, '
      'license?, copyright?, written, mapped, dropped, warnings}]}',
  'doctor': '{checks: [{name, status, detail, fix?}]}',
  'doctor vendor':
      '{reference, pinned, file, generated, bytes, license, author?, name?, '
      'rewritten: [{file, references}], notes}',
  'plugins':
      '{check, path, current? (with --check), written? (without), '
      'plugins: [{package, import, class}], excluded: [{package, import, '
      'class}], warnings}',
  'shaders':
      '{ran, written, bytes, full, needs, stages, totalStages, materials}',
  'pipeline':
      '{verb, file? (check), backends? (check): [{backend, id, tier, off, '
      'nodes, runs, cannotRun: [{pass, reason}], error?}], from? (diff), '
      'to? (diff), added?, removed?, moved?: [{node, from, to}], changed?: '
      '[{node, fields}], anchorsAdded?, anchorsRemoved?, offAdded?, '
      'offRemoved?, offWhenChanged?}',
  'render':
      '{output, models: [{input, outcome, error?, written, warnings, '
      'milliseconds?}]}',
};

/// The subcommands, in the order `flutter3d help` lists them.
const List<String> cliCommands = <String>[
  'convert',
  'create',
  'init',
  'plugins',
  'shaders',
  'migrate',
  'lights',
  'lightmap',
  'visibility',
  'cells',
  'pipeline',
  'render',
  'decode-worker',
  'doctor',
  'help',
];

/// The options one subcommand reads: [flags] alone, [valued] with the
/// argument after them (or `--name=value`).
///
/// **The parser's first look, the same for every command.** Each command
/// answers an option that is not here with [CliExit.usage] before it reads
/// anything else, so `--knd=viewer` is refused rather than dropped, and a
/// test holds each set to the flags its usage text names, both ways.
final class CliOptionSet {
  /// The set of [flags] and [valued] options; both empty by default, which
  /// refuses every option but `-h` and `--help`.
  const CliOptionSet({
    this.flags = const <String>{},
    this.valued = const <String>{},
  });

  /// The options that stand alone, such as `--dry-run`.
  final Set<String> flags;

  /// The options that take a value, such as `--output <dir>`.
  final Set<String> valued;

  /// The first argument in [arguments] that looks like an option and is
  /// none of [flags], [valued], `-h` or `--help`; null when there is none.
  ///
  /// The argument after a [valued] option is its value, whatever it looks
  /// like, so `--density -1` names no unknown option.
  String? unknownIn(List<String> arguments) {
    for (var i = 0; i < arguments.length; i++) {
      final argument = arguments[i];
      if (!argument.startsWith('-') || argument == '-') continue;
      final equals = argument.indexOf('=');
      final name = equals < 0 ? argument : argument.substring(0, equals);
      if (name == '-h' || name == '--help' || flags.contains(name)) continue;
      if (valued.contains(name)) {
        if (equals < 0) i++;
        continue;
      }
      return argument;
    }
    return null;
  }
}

/// What each subcommand reads, by the words that name it (`create plugin`
/// for the form of `create` that makes a plugin).
const Map<String, CliOptionSet> cliOptions = <String, CliOptionSet>{
  'convert': CliOptionSet(
    flags: <String>{
      '--dry-run',
      '--overwrite',
      '--split',
      '--no-materials',
      '--json',
      '--no-mips',
      '--impostor',
      '--chunks',
    },
    valued: <String>{
      '-o',
      '--output',
      '--asset-prefix',
      '--report',
      '--textures',
      '--lods',
    },
  ),
  'create': CliOptionSet(flags: <String>{'--list'}),
  'create project': CliOptionSet(valued: <String>{'--kind', '--name'}),
  'create plugin': CliOptionSet(
    valued: <String>{'--kind', '--name', '--target'},
  ),
  'init': CliOptionSet(flags: <String>{'--check', '--force'}),
  'plugins': CliOptionSet(flags: <String>{'--check', '--json'}),
  'shaders': CliOptionSet(
    flags: <String>{'--full-shaders', '--json'},
    valued: <String>{'--target'},
  ),
  'migrate': CliOptionSet(
    flags: <String>{'--dry-run', '--data', '--backup', '--no-pub-get'},
    valued: <String>{'--from', '--lints-from'},
  ),
  'lights': CliOptionSet(
    flags: <String>{'--dry-run'},
    valued: <String>{
      '--optimize',
      '--poses',
      '--state',
      '-o',
      '--out',
      '--preview',
      '--classes',
    },
  ),
  'lightmap': CliOptionSet(
    flags: <String>{'--direct'},
    valued: <String>{'--density', '--bounces', '--samples'},
  ),
  'visibility': CliOptionSet(valued: <String>{'--cell'}),
  'cells': CliOptionSet(
    flags: <String>{'--layered', '--ground'},
    valued: <String>{'--cell', '-o', '--output'},
  ),
  'pipeline': CliOptionSet(
    flags: <String>{'--json'},
    valued: <String>{'--backend', '--tier', '--view', '--eye', '--format'},
  ),
  'render': CliOptionSet(
    flags: <String>{'--turntable', '--frames', '--shadows', '--json'},
    valued: <String>{
      '-o',
      '--output',
      '--size',
      '--yaw',
      '--pitch',
      '--frame-ms',
      '--background',
    },
  ),
  'decode-worker': CliOptionSet(),
  'doctor': CliOptionSet(flags: <String>{'--json'}),
  'doctor vendor': CliOptionSet(flags: <String>{'--dry-run', '--json'}),
  'help': CliOptionSet(flags: <String>{'--surface'}),
};

/// The sentence every command refuses an unknown option with, before its
/// usage on stderr.
String unknownOption(String option) => 'Unknown option $option.';

/// What `flutter3d` prints with no arguments or `help`.
const String flutter3dUsage =
    '''
Usage: flutter3d <command> [arguments]

Commands:
  convert   Bring models, materials and scenes from other tools in: glTF,
            OBJ, STL, PLY, USD, MaterialX, Unity prefabs and scenes, Godot
            scenes, and FBX and .blend through FBX2glTF or Blender.
  create    A new project (create project <dir> [--kind viewer|arcade]) or
            plugin (create plugin --kind <kind> --name <name>).
  init      Wire the build hook into an existing project.
  plugins   Write lib/plugins.g.dart from the dependencies' plugin markers,
            or check that it is current (--check).
  shaders   Write the engine's shader bundle for the stages this project
            needs (--full-shaders for every one), as the build hook does.
  migrate  Move a project written against flutter3d 0.8 to 1.0.
  lights    Fewer lights for a level, judged by the pictures they make.
  lightmap  Bake the light a level's walls throw on each other, beside it.
  visibility
            Bake which cells of a level see which, beside it.
  cells     Cut a level into the files a streamed world loads cell by cell.
  pipeline  Check a pipeline document against each backend, compare two,
            or draw one (check, diff, graph).
  render    A model's thumbnail and turntable, drawn with no GPU.
  decode-worker
            Compile the browser's decode worker for a web build.
  doctor    Check the SDKs and the optional tools.
  help      This text, or a command's: flutter3d help <command>.

  flutter3d --version prints the version of flutter3d_build.

Exit codes:
  0  ok
  1  failed
  2  usage error
  3  refused, or out of date under --check
  4  would overwrite (convert)

-h, --help and flutter3d help <command> print a command's usage to stdout
and exit 0; an option a command does not take exits 2.

--json, where a command takes it, prints one JSON document with
"format": "f3d.cli" and "version": $cliJsonVersion.

Every command also runs as `dart run flutter3d_build:<command>`, and
decode-worker as `dart run flutter3d_build:decode_worker`.''';

/// What `flutter3d help plugins` prints.
const String pluginsUsage = '''
Usage: flutter3d plugins [--check] [--json]

Writes lib/plugins.g.dart: the plugins this project's dependencies declare
with a `flutter3d_plugins:` marker, as a plugin group, adjusted by this
project's own `flutter3d_plugins:` the way the group's code would be:
`without:` (a package, a library such as flutter3d_post/motion.dart, or one
class after a #), `set:` (a class to construct with the arguments written)
and `with:` (a class to add).

  --check   Write nothing; exit 3 when lib/plugins.g.dart is missing or is
            not what the dependencies declare, 0 when it is current.
  --json    Print the result as JSON (format f3d.cli).''';

/// What `flutter3d help shaders` prints.
const String shadersUsage = '''
Usage: flutter3d shaders [--full-shaders] [--target native|web|any] [--json]

Writes flutter3d_generated/shaders/flutter3d.f3dshaders, the engine's shader
bundle, with the stages this project needs: the base every renderer opens
with, the lighting its converted models name, impostors when a rule bakes
them, the needs listed under `shaders:` in flutter3d_assets.yaml and the
ones its plugins declare. Every installed plugin's .f3dmat is compiled
beside it. The build hook does the same on every build; this is the same
step by hand, and what prints the bundle's size.

  --full-shaders  Every stage, whatever is declared (what the editor
                  carries). In the hook: `fullShaders: true` under
                  hooks: user_defines: <this project's name>: in
                  pubspec.yaml.
  --target        Which sections: native (Impeller), web (WebGL2) or any,
                  the default.
  --json          Print the result as JSON (format f3d.cli).''';

/// What `flutter3d help help` prints.
const String helpUsage = '''
Usage: flutter3d help [<command>]
       flutter3d help --surface   every command's help, as committed in
                                  api/flutter3d_build.cli''';

/// What `flutter3d help create` prints.
const String createUsage = '''
Usage: flutter3d create project <dir> [--kind <kind>] [--name <package>]
       flutter3d create plugin --kind <kind> --name <name> [--target <dir>]
       flutter3d create --list

A project is one of:
  scene    one lit sphere in a Scene3D, the default
  viewer   a model a drag turns and a pinch or a scroll brings closer
  arcade   a Flame game over a 3D layer, through flame_flutter3d
The level genres (platformer, shooter, racing, strategy) are made by the
level editor. --list prints the plugin kinds.

Exits 3 when the target directory is not empty, 2 for a kind or an option
it does not know.''';

/// `flutter3d convert`'s help.
const String convertUsage = '''
Usage: flutter3d convert <input...> [-o <dir>] [options]

Converts models, materials and scenes into the engine's formats. Each input
becomes ONE <name>.f3d bundle: the model with its lights and cameras, its
materials and textures, material language programs (.f3dmat), and its scene
as prefab documents, with the models a scene names carried inside. --split
writes the separate files instead; with it, each format becomes:

  glTF, GLB, OBJ+MTL, STL, PLY   -> <name>.f3d, materials/*.fmat
  .ply/.spz splat capture        -> <name>.f3dsplat
  FBX (FBX2glTF or Blender)      -> <name>.f3d via glTF
  .blend (Blender)               -> <name>.f3d via glTF
  USDA, USDZ (.usdc via usdcat)  -> <name>.f3d, materials/*.fmat,
                                    <name>.level.json with prefabs
  MaterialX .mtlx                -> materials/*.fmat, or *.f3dmat for a graph
  Unity .prefab, .unity          -> <name>.level.json with prefabs,
                                    models/*.f3d, materials/*.fmat
  Unity .mat                     -> materials/*.fmat
  Godot .tscn                    -> <name>.level.json with prefabs
  Godot .tres material           -> materials/*.fmat

An input may be a file, a directory (every recognised file under it) or a
glob ('assets/**.prefab', quoted so the shell leaves it alone). The format
is read from the extension, and from the first bytes when the extension
says nothing.

Options:
  -o, --output <dir>      Where to write (default: the current directory).
  --dry-run               Read everything, report what would be written, and
                          write nothing.
  --overwrite             Replace files that exist with different contents.
                          Without it the run writes nothing when any would be
                          replaced, and exits 4. A file that already holds
                          exactly what would be written is not a conflict.
  --asset-prefix <path>   What the paths a level document names start with
                          (default: the output directory as given, when it is
                          relative). Level paths are asset paths.
  --split                 Write the separate files listed above (.fmat,
                          .f3dmat, textures, models, .level.json) beside the
                          .f3d instead of one bundle per input.
  --no-materials          Do not write a model's materials as .fmat files.
  --report <file>         Also write the report as JSON.
  --json                  Print the report as JSON (format f3d.cli) instead
                          of text.
  --textures <family>     auto | bc | etc2 | astc | universal | basis | none,
                          for the images inside a .f3d (see dart run
                          flutter3d_build:convert).
  --no-mips               No mip chains for compressed images.
  --lods <ratios>         Levels of detail, e.g. 0.5,0.25.
  --impostor              Bake an octahedral impostor per model.
  --chunks[=<triangles>]  Split large static meshes into culled clusters.
  -h, --help              Show this text.

Exit codes: 0 converted; 1 an input failed; 2 usage; 3 a needed external
tool (FBX2glTF, Blender, usdcat) is not installed; 4 an output exists with
different contents and --overwrite was not given.
''';

/// What `flutter3d help init` prints, and what `init` prints to stderr
/// after an unknown option or a second project directory.
const String initUsage = '''
Usage: dart run flutter3d_build:init [options] [project-directory]

Writes hook/build.dart, a pubspec.yaml dev_dependencies: flutter3d_build
line, a pubspec.yaml flutter: assets: entry for the generated directory,
and a .gitignore line for it — everything ap-05's build hook needs to run
on every build. project-directory defaults to the current directory.

Options:
  --check      Report what a run would change, without changing it. Exits
               3 if anything is pending, 0 if nothing is.
  --force      Overwrite hook/build.dart even if its content does not
               match what init writes. Otherwise a hook a person has
               edited is left alone and reported instead of overwritten.
  -h, --help   Show this text.

Exit codes: 0 done, or nothing to do; 1 the directory is not there, or
hook/build.dart was edited by hand and is left alone (with --check too);
2 usage; 3 changes pending under --check.
''';

/// What `flutter3d help visibility` prints.
const String visibilityUsage = '''
usage: dart run flutter3d_build:visibility [--cell <metres>] <level.json> ...

Bakes which cells of each level can see which into <level>.visibility.json
beside it, the sidecar LevelLoader reads. Deterministic: two bakes of one
level are the same bytes, so a committed table that differs from a fresh
bake is a level nobody re-baked.

  --cell <metres>   the side of a cell; default 3

Exit codes: 0 every level baked; 1 one could not be read; 2 usage.
''';

/// What `flutter3d help cells` prints.
const String cellsUsage = '''
usage: dart run flutter3d_build:cells [--cell <metres>] [--layered] [--ground]
           [-o <dir>] <level.json> ...

Cuts each level along a grid into the files a streamed world loads cell by
cell, named by the level's own name: <level>.json for what every cell
shares, <level>@<cell>.json for each cell, and the manifest
<level>.cells.json, written last. Each file is written whole or not at all,
and a cell file of an earlier cut that the new manifest does not name is
deleted. Deterministic: two cuts of one level are the same bytes, so a
committed set that differs from a fresh cut is a level nobody cut again.

  --cell <metres>     the side of a cell; default 16
  --layered           cut in height too, into cubes instead of columns
  --ground            cut the heightfield along the grid as well, instead
                      of keeping it whole in the shared part
  -o, --output <dir>  where to write; default: cells/ beside each level

Exit codes: 0 every level cut; 1 one could not be read, or its shared part
would be written over it; 2 usage.
''';

/// What `flutter3d help pipeline` prints.
const String pipelineUsage = '''
usage: dart run flutter3d_build:pipeline check <file.pipeline.json>
           [--backend <name>]... [--tier <n>] [--view <tag>]... [--eye <eye>]
           [--json]
       dart run flutter3d_build:pipeline diff <a.pipeline.json> [<b>] [--json]
       dart run flutter3d_build:pipeline graph <file.pipeline.json>
           [--format dot|mermaid]

check applies an f3d.pipeline document to each backend's frame, its when:
conditions read for that backend, and names the passes the backend cannot
run. No GPU: each backend is a profile of what it reports at least, on the
software rasteriser; a plugin's node is checked by what it declares.
diff names what the second pipeline changes from the first (from the
standard pipeline, given one file). graph draws the frame, boxed by anchor,
each node joined to what it reads from. "standard" in place of a file is
the engine's own pipeline.

  --backend <name>  cpu, impeller, impeller-gles, webgl or webgpu; check
                    asks each by default; repeat for several
  --tier <n>        the effect tier the conditions are read at, 0 to 3
  --view <tag>      a tag of the view drawn through; repeat for several
  --eye <eye>       left or right
  --format <how>    dot (the default) or mermaid, for graph
  --json            print the answer as JSON (format f3d.cli), for check
                    and diff

diff and graph read the conditions only when one of --backend, --tier,
--view or --eye is given.

Exit codes: 0 done (check: every backend runs every pass); 1 a file could
not be read or applied; 2 usage; 3 check found a pass a backend cannot run.
''';

/// What `flutter3d help render` prints.
const String renderUsage = '''
Usage: flutter3d render <model...> [-o <dir>] [options]

Draws each model on the software rasteriser, with no GPU, lit as a studio
lights a product, over a transparent background: <name>.png, a still from
three-quarters above, and with --turntable <name>.turntable.png, one
animated PNG of the model turning once round, which a browser plays in an
<img>. The same model gives the same bytes on every machine, so a
catalogue can be rebuilt in CI and compared. A model is a glTF, GLB, OBJ,
STL or PLY file, or a directory of them.

  -o, --output <dir>      Where to write (default: the current directory).
  --size <n>|<w>x<h>      Pixels; default 512, at most 4096 a side.
  --yaw <degrees>         Round from the front, towards the model's right;
                          default 45. Where a turntable starts.
  --pitch <degrees>       Up from level; default 30.
  --turntable[=<frames>]  Also write the turn, 36 frames unless given.
  --frames                With --turntable, also write each frame as
                          <name>_000.png and on.
  --frame-ms <ms>         How long each frame of the turn shows; default 83.
  --background <colour>   #rrggbb, or transparent (the default).
  --shadows               The key light casts a shadow.
  --json                  Print the report as JSON (format f3d.cli).

Exit codes: 0 every model drawn; 1 a model could not be read or drawn;
2 usage.
''';

/// What `flutter3d help decode-worker` prints.
const String decodeWorkerUsage = '''
usage: dart run flutter3d_build:decode_worker [<output>]

Compiles the engine's decoders into the script a web build's Web Worker
runs, web/flutter3d_decode_worker.js by default, the name
WebDecodeWorker.use loads. It is compiled from flutter3d_core as this
project resolves it, so run it again after an upgrade: a page and a worker
from two releases do not talk, and the page then decodes in place.

Exit codes: 0 compiled; 1 the compiler failed, or flutter3d_core is not
in this project; 2 usage.
''';

/// What `dart run flutter3d_build:lights` prints when it is asked wrongly.
const String lightsUsage = '''
usage: dart run flutter3d_build:lights --optimize <level.json> [options]

Fewer lights that light the level the way it is lit now. Every light is
drawn alone in software from the views; lights others already cover are
removed, close pairs are merged, and the rest are retuned, keeping only
changes whose picture stays close to the original.

  --poses <file.json>   where players stood: a JSON list of poses
                        ({"t", "p": [x, y, z], "y"}), as a game's GhostRecorder
                        writes them while it plays a .f3drun back. May be
                        given more than once. Without one, the views are four
                        headings from every player spawn.
  --state <file.json>   a lighting state the level must look right
                        under: {"name": "noon", "lights": [...]}, the lights
                        written as the level writes them and never changed.
                        May be given more than once, and the level is then
                        judged under each; a state with no lights is night.
  -o, --out <path>      where to write the level; default: over the input
  --preview <dir>       write before.png and after.png of the first view
  --dry-run             say what would change and write no level
  --classes <names>     phone,web,desktop: write one level per device class
                        beside the output (level.phone.json, ...), each
                        optimised to its class's tolerance (the nearest
                        flutter3d_assets.yaml's lightDifference for the
                        class, or the preset's), and leave the level
                        itself alone
''';

/// What `flutter3d help lightmap` prints.
const String lightmapUsage = '''
usage: dart run flutter3d_build:lightmap [options] <level.json> ...

Bakes the light a level's walls throw on each other into
<level>.lightmap.bin beside each level, the sidecar the level loader reads.
Deterministic: two bakes of one level are the same bytes, so a committed
map that differs from a fresh bake is a level nobody re-baked.

  --density <n>   texels per metre of face; default 4
  --bounces <n>   how many times light bounces; default 2
  --samples <n>   rays a texel sends each bounce; default 64
  --direct        bake the direct light and its shadows in as well, to look
                  at the unwrap; a shipped map leaves them to the renderer
''';

/// What `flutter3d help migrate` prints.
const String migrateUsage = '''
Moves a project written against an earlier flutter3d (0.8 or later) to
this release, through every migration table after the one it is on.

  dart pub global run flutter3d_build:migrate [options] <project dir>

  --dry-run           change a copy beside the project, report, remove it
  --data              lift the data files to the versions this build
                      writes, in place, instead of migrating the code;
                      reports `file: vN → vM` and what was not carried over
  --backup            with --data, keep each file as it was as
                      <file>.v<N>.bak
  --from <version>    the release the project is on (default: what its
                      pubspec.lock resolves); every table after it applies
  --no-pub-get        only the pubspec and the imports
  --lints-from <dir>  run flutter3d_lints:migrate from that checkout

Exit codes: 0 migrated, or nothing to migrate; 1 the directory has no
pubspec.yaml, or a step failed; 2 usage.
''';

/// What `flutter3d help doctor` prints.
const String doctorUsage =
    'Usage: flutter3d doctor [--json]\n'
    '       flutter3d doctor vendor <reference> [--dry-run] [--json]\n\n'
    'Checks the Dart and Flutter SDKs against the versions SUPPORT.md '
    'promises, and finds the optional programs: impellerc, glslangValidator '
    'and naga for building materials, FBX2glTF, Blender and usdcat for '
    'flutter3d convert. Run in a project, it also checks the shader hook, '
    'the asset lines and the shader bundle, the keys that turn Flutter GPU '
    'on in each Info.plist and the Android manifest, and names the data '
    'files below the version this build writes, which `flutter3d migrate '
    '--data` lifts. Exits 1 when a required SDK is too old or a project '
    'check finds a problem.\n\n'
    '  --json   Print the checks as JSON (format f3d.cli): {"checks": [...]}.\n\n'
    'doctor vendor copies a model on the hub (<uuid>@<n>, with an optional '
    '#sha256= and an optional hub: in front) into assets_src/hub/, its hash '
    'checked, and its licence into assets_src/hub/ATTRIBUTION.md; under '
    'lib/, test/ and assets/ it rewrites a hub:<reference> path to the '
    "copy's and a HubAssetSource of the reference to a BundleAssetSource of "
    'the converted file. Exits 1 when the hub refuses the model.\n\n'
    '  --dry-run   Fetch and check the model, write nothing, and say what '
    'would be rewritten.\n'
    '  --json      Print what was done as JSON (format f3d.cli).';

/// The whole surface, as `flutter3d help --surface` prints it and
/// `api/flutter3d_build.cli` commits it: the top-level usage, then each
/// subcommand's own help under a `== <command> ==` line.
String cliSurface() {
  const usages = <String, String>{
    'convert': convertUsage,
    'create': createUsage,
    'init': initUsage,
    'plugins': pluginsUsage,
    'shaders': shadersUsage,
    'migrate': migrateUsage,
    'lights': lightsUsage,
    'lightmap': lightmapUsage,
    'visibility': visibilityUsage,
    'cells': cellsUsage,
    'pipeline': pipelineUsage,
    'render': renderUsage,
    'decode-worker': decodeWorkerUsage,
    'doctor': doctorUsage,
    'help': helpUsage,
  };
  final sections = <String>[
    '== flutter3d ==\n$flutter3dUsage',
    for (final command in cliCommands)
      if (usages[command] case final String text)
        '== $command ==\n${text.trimRight()}',
    '== --json ==\n$_jsonBodies',
  ];
  return '${sections.join('\n\n')}\n';
}

/// [cliJsonBodies], a line a subcommand.
String get _jsonBodies => <String>[
  for (final MapEntry(:key, :value) in cliJsonBodies.entries) '$key $value',
].join('\n');
