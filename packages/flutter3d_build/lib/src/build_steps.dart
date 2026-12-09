/// The steps a build runs: the engine's four, and any a project adds.
///
/// **The hook used to be a fixed sequence.** Models, then materials, then the
/// plugin list, written out in [buildAssets]. A project with a format of its
/// own — a baker for its terrain, an importer for a level editor's export —
/// had nowhere to put it but a second hook of its own, which ran in an order
/// nobody chose and declared its inputs separately. Now each of the three is
/// a [BuildStep] with a name, a project's own steps sit beside them, and one
/// scheduler orders them all by `after`/`before`.
///
/// **Not a plugin registry, and that is where it runs.** A plugin installs
/// into an engine at run time; a build step runs in `hook/build.dart`, before
/// the application is compiled, with no engine anywhere. So a plugin package
/// exports its steps, and the application's hook names them:
///
/// ```dart
/// import 'package:flutter3d_build/flutter3d_build.dart';
/// import 'package:hooks/hooks.dart';
/// import 'package:wind/build.dart';
///
/// void main(List<String> arguments) async {
///   await build(arguments, buildAssetsWith(<BuildStep>[WindBaker()]));
/// }
/// ```
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show ConstraintCycleException, ResourceException, orderByConstraints;

import 'backend_compilers.dart';
import 'build_assets.dart';
import 'convert.dart';
import 'layout.dart';
import 'material_build.dart';
import 'plugin_discovery.dart';
import 'shader_build.dart';

/// One thing a build does: an importer, a baker, a generated file.
///
/// **Ordered by name**, against the engine's own four ([models],
/// [materials], [plugins], [shaders]) and against each other. Where [after]
/// and [before] leave a choice, the engine's steps come first and a
/// project's follow in the order it gave them — so a step that says nothing
/// runs after the shaders, last.
///
/// **What it reads is declared to the hook.** [inputs] is asked after [run],
/// so a step may report what it actually read rather than guess it up
/// front; each path is handed to the hook as a dependency, and an edit to
/// any of them runs the build again. A step that reads a file it does not
/// list is a step whose change the next build does not notice.
///
/// `base`: extend it, so a member added later arrives with a default.
abstract base class BuildStep {
  /// A step; `const` so a subclass can be a constant.
  const BuildStep();

  /// The engine's model and texture conversion, `assets_src/` into
  /// `flutter3d_generated/`.
  static const String models = 'models';

  /// The engine's material compile, `.f3dmat` into shader bundles.
  static const String materials = 'materials';

  /// The engine's plugin discovery, which writes `lib/plugins.g.dart`.
  static const String plugins = 'plugins';

  /// The engine's shader build (D15, D19): the stages the project needs and
  /// its plugins' materials, compiled for the SDK the build runs on.
  static const String shaders = 'shaders';

  /// The engine's own steps, in the order they run.
  ///
  /// **The bare names of 1.0, frozen.** A step the engine adds in a later
  /// minor is named `f3d.<name>`, so it never takes a name a project's step
  /// already has; a project's or a package's step is `<package>.<name>`
  /// ([nameNote]).
  static const List<String> builtIn = <String>[
    models,
    materials,
    plugins,
    shaders,
  ];

  /// The prefix of every step the engine adds after 1.0.
  static const String enginePrefix = 'f3d.';

  /// What the build says about a project's step called [name], or null when
  /// the name is fine: a bare name, which an outside step should not take,
  /// or one under [enginePrefix], which is the engine's. Neither is
  /// refused, since a 1.0 build ran them; the build writes the note to its
  /// log and to [BuildStepsReport.notes].
  static String? nameNote(String name) => name.startsWith(enginePrefix)
      ? 'the build step "$name" is named under "$enginePrefix", the '
            'engine\'s; a later release may add a step of that name. Name it '
            '`<package>.<name>`'
      : name.contains('.')
      ? null
      : 'the build step "$name" has no namespace; the engine\'s steps are '
            'the bare ones (${builtIn.join(', ')}), and a project\'s is '
            '`<package>.<name>`';

  /// Unique among the steps of one build. The engine's own are taken.
  /// `<package>.<name>` for a step from outside the engine ([nameNote]).
  String get name;

  /// Steps this one runs after. A name no step has is ignored, as a loop
  /// constraint naming an absent system is.
  List<String> get after => const <String>[];

  /// Steps this one runs before.
  List<String> get before => const <String>[];

  /// Absolute paths of the files this step read, declared to the hook as
  /// dependencies. Asked after [run].
  List<String> inputs(BuildStepContext context) => const <String>[];

  /// Absolute paths of the files this step wrote, for the report. Asked
  /// after [run].
  List<String> outputs(BuildStepContext context) => const <String>[];

  /// Does the work. A throw fails the build, with this step's name in the
  /// message.
  FutureOr<void> run(BuildStepContext context);

  @override
  String toString() => 'BuildStep($name)';
}

/// What a [BuildStep] is handed: the project, where things go, and the
/// target the build is for.
final class BuildStepContext {
  /// The context for a build of [projectRoot]: logging to stdout, `auto`
  /// textures, every device class, only the stages the project needs, and
  /// shaders for any backend unless told otherwise.
  BuildStepContext({
    required this.projectRoot,
    this.sink,
    this.textures = TextureFamily.auto,
    this.deviceClasses,
    this.fullShaders = false,
    this.impellerCompute = false,
    this.shaderTarget = ShaderBuildTarget.any,
    this.decoders = const <ModelDecoder>[],
  });

  /// The project's own model readers, which the `models` step converts
  /// with beside the built-in ones (`runAssetBuild`); empty unless the hook
  /// was given some.
  final List<ModelDecoder> decoders;

  /// Whether the engine's bundle holds every stage, whatever the project
  /// declares — `--full-shaders`, or `fullShaders: true` among the hook's
  /// user defines.
  final bool fullShaders;

  /// Whether the engine's bundle carries its compute stages for Impeller
  /// where the Flutter building it has flutter_gpu's compute pass — the
  /// `impellerCompute: true` user define, since 1.0.0-rc.4.
  final bool impellerCompute;

  /// Which backends' sections the engine's bundle carries.
  final ShaderBuildTarget shaderTarget;

  /// The application's root: its `pubspec.yaml`, `assets_src/` and
  /// `flutter3d_generated/`.
  final Directory projectRoot;

  /// The sink the build was given, or null for stdout.
  final IOSink? sink;

  /// Where a step writes what it says.
  IOSink get log => sink ?? stdout;

  /// The compression family the platform being built for samples.
  final TextureFamily textures;

  /// The device classes this build carries, or null for every one the
  /// manifest names.
  final List<DeviceClass>? deviceClasses;

  /// Where sources are and where generated files go.
  late final AssetLayout layout = AssetLayout(projectRoot: projectRoot);
}

/// A build step that threw, named.
final class BuildStepException extends ResourceException {
  /// The failure of the step named [step], which threw [error].
  const BuildStepException(this.step, this.error);

  /// The step's name.
  final String step;

  /// What it threw.
  final Object error;

  @override
  Object get cause => error;

  @override
  String get message => 'build step "$step" failed: $error';

  @override
  String toString() => 'BuildStepException: $message';
}

/// What [runBuildSteps] did.
final class BuildStepsReport {
  /// The steps that [ran], with the [dependencies] and [outputs] they
  /// declared, and the [notes] about their names; none by default.
  const BuildStepsReport({
    required this.ran,
    required this.dependencies,
    required this.outputs,
    this.notes = const <String>[],
  });

  /// Every step's name, in the order it ran.
  final List<String> ran;

  /// Every step's [BuildStep.inputs], in run order: what the hook declares.
  final List<String> dependencies;

  /// Every step's [BuildStep.outputs], in run order.
  final List<String> outputs;

  /// [BuildStep.nameNote] for each of the project's steps it has one for,
  /// in run order: what the build wrote to its log before running them.
  final List<String> notes;
}

/// [steps] in the order they will run beside the engine's own four.
///
/// Throws an [ArgumentError] for a step named as one of the engine's or as
/// another step, and a [ConstraintCycleException] naming the steps of a cycle.
List<String> buildStepOrder(Iterable<BuildStep> steps) => <String>[
  for (final step in _ordered(_withBuiltIns(steps))) step.name,
];

/// Runs the engine's steps and [steps] against [projectRoot], in order.
///
/// Kept apart from [buildAssetsWith] for the reason [runAssetBuild] is: a
/// test calls it on a plain [Directory]. With no [steps] it does exactly
/// what the hook always did — models, then materials, then the plugin list —
/// and declares the same files in the same order.
///
/// A project's step that throws stops the build with a
/// [BuildStepException] naming it. The engine's own throw what they always
/// did ([MaterialBuildException], [PluginDiscoveryException]), whose
/// messages already name the file at fault.
Future<BuildStepsReport> runBuildSteps(
  Directory projectRoot, {
  Iterable<BuildStep> steps = const <BuildStep>[],
  IOSink? log,
  TextureFamily textures = TextureFamily.auto,
  List<DeviceClass>? deviceClasses,
  bool fullShaders = false,
  bool impellerCompute = false,
  ShaderBuildTarget shaderTarget = ShaderBuildTarget.any,
  List<ModelDecoder> decoders = const <ModelDecoder>[],
}) async {
  final context = BuildStepContext(
    projectRoot: projectRoot,
    sink: log,
    textures: textures,
    deviceClasses: deviceClasses,
    fullShaders: fullShaders,
    impellerCompute: impellerCompute,
    shaderTarget: shaderTarget,
    decoders: decoders,
  );
  final ordered = _ordered(_withBuiltIns(steps));
  final notes = <String>[
    for (final step in ordered)
      if (step is! _BuiltInStep) ?BuildStep.nameNote(step.name),
  ];
  for (final note in notes) {
    context.log.writeln('flutter3d_build: note: $note');
  }
  final ran = <String>[];
  final dependencies = <String>[];
  final outputs = <String>[];
  for (final step in ordered) {
    if (step is _BuiltInStep) {
      await step.run(context);
    } else {
      try {
        await step.run(context);
      } catch (error, stackTrace) {
        Error.throwWithStackTrace(
          BuildStepException(step.name, error),
          stackTrace,
        );
      }
    }
    ran.add(step.name);
    dependencies.addAll(step.inputs(context));
    outputs.addAll(step.outputs(context));
  }
  return BuildStepsReport(
    ran: List<String>.unmodifiable(ran),
    dependencies: List<String>.unmodifiable(dependencies),
    outputs: List<String>.unmodifiable(outputs),
    notes: List<String>.unmodifiable(notes),
  );
}

List<BuildStep> _withBuiltIns(Iterable<BuildStep> steps) {
  final given = List<BuildStep>.of(steps);
  final seen = <String>{...BuildStep.builtIn};
  for (final step in given) {
    if (BuildStep.builtIn.contains(step.name)) {
      throw ArgumentError.value(
        step.name,
        'steps',
        'is the name of one of the engine\'s build steps '
            '(${BuildStep.builtIn.join(', ')}); a step needs a name of its own',
      );
    }
    if (!seen.add(step.name)) {
      throw ArgumentError.value(
        step.name,
        'steps',
        'two build steps are named "${step.name}"',
      );
    }
  }
  return <BuildStep>[_Models(), _Materials(), _Plugins(), _Shaders(), ...given];
}

List<BuildStep> _ordered(List<BuildStep> steps) =>
    orderByConstraints<BuildStep>(
      steps,
      nameOf: (step) => step.name,
      after: (step) => step.after,
      before: (step) => step.before,
      what: 'build steps',
    );

/// One of the engine's own, which throw their own exceptions.
sealed class _BuiltInStep extends BuildStep {
  _BuiltInStep();

  /// The engine's steps run in the order they always did, whatever a
  /// project's step asks of the others; the shaders last of them, because
  /// they read what the models and the plugin list say.
  @override
  List<String> get after => switch (name) {
    BuildStep.materials => const <String>[BuildStep.models],
    BuildStep.plugins => const <String>[BuildStep.materials],
    BuildStep.shaders => const <String>[BuildStep.plugins],
    _ => const <String>[],
  };
}

final class _Shaders extends _BuiltInStep {
  ShaderBuildReport? _report;
  List<String> _read = const <String>[];

  @override
  String get name => BuildStep.shaders;

  /// A directory with no pubspec has no dependencies, so no backend to load
  /// a bundle; nor has a project no GPU backend is a dependency of.
  @override
  void run(BuildStepContext context) {
    if (!File('${context.projectRoot.path}/pubspec.yaml').existsSync()) {
      _report = null;
      return;
    }
    final discovery = discoverPlugins(context.projectRoot);
    _read = discovery.readFiles;
    _report = runShaderBuild(
      context.projectRoot,
      plugins: discovery,
      log: context.sink,
      full: context.fullShaders,
      compute: context.impellerCompute,
      target: context.shaderTarget,
    );
  }

  @override
  List<String> inputs(BuildStepContext context) => <String>[
    ...?_report?.dependencies,
    ..._read,
    // The manifest says which needs: what the bundle was written from.
    if (File('${context.projectRoot.path}/flutter3d_assets.yaml')
        case final manifest when manifest.existsSync())
      manifest.path,
  ];
}

final class _Models extends _BuiltInStep {
  AssetBuildReport? _report;

  @override
  String get name => BuildStep.models;

  @override
  Future<void> run(BuildStepContext context) async {
    _report = await runAssetBuild(
      context.projectRoot,
      log: context.sink,
      textures: context.textures,
      deviceClasses: context.deviceClasses,
      decoders: context.decoders,
    );
  }

  @override
  List<String> inputs(BuildStepContext context) =>
      _report?.dependencies ?? const <String>[];
}

final class _Materials extends _BuiltInStep {
  MaterialBuildReport? _report;

  @override
  String get name => BuildStep.materials;

  /// With the compilers of the backends from outside the engine the
  /// project depends on, when it is a package to discover them in.
  @override
  void run(BuildStepContext context) {
    PluginDiscovery? found;
    if (File('${context.projectRoot.path}/pubspec.yaml').existsSync()) {
      try {
        found = discoverPlugins(context.projectRoot);
      } on PluginDiscoveryException {
        // Not resolved yet: the plugins step says so in its own words.
        found = null;
      }
    }
    _report = runMaterialBuild(
      context.projectRoot,
      log: context.sink,
      registry: found == null ? null : discoveredCompilers(found),
    );
  }

  @override
  List<String> inputs(BuildStepContext context) =>
      _report?.dependencies ?? const <String>[];
}

final class _Plugins extends _BuiltInStep {
  List<String> _read = const <String>[];

  @override
  String get name => BuildStep.plugins;

  /// A directory with no pubspec — a test's bare asset folder — is not a
  /// package to discover anything for.
  @override
  void run(BuildStepContext context) {
    if (!File('${context.projectRoot.path}/pubspec.yaml').existsSync()) {
      _read = const <String>[];
      return;
    }
    final discovery = writeDiscoveredPlugins(context.projectRoot).discovery;
    final plugins = <String>{
      for (final package in discovery.packages) package.name,
    };
    for (final warning in <String>[
      ...discovery.warnings,
      ...context.layout.manifest.unclaimedSettingWarnings(plugins),
    ]) {
      context.log.writeln('flutter3d_build: $warning');
    }
    _read = discovery.readFiles;
  }

  @override
  List<String> inputs(BuildStepContext context) => _read;
}
