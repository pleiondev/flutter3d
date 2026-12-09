part of 'hot_swap.dart';

/// Reads the current text of a material's `.f3dmat` source, or null when it
/// cannot be read now.
typedef MaterialSourceRead = Future<String?> Function();

/// Compiles a material's source into a bundle for the running backend;
/// throws a `RuntimeShadersException` saying why it cannot.
typedef MaterialSourceCompile = ShaderBundle Function(
  MaterialSourceCompileRequest request,
);

/// What a [MaterialSourceCompile] is asked to compile: the [source], the
/// file it came [from], and the [backend] it runs on.
///
/// The one argument of the hook, so what a later compiler needs (a stage,
/// the device's limits) arrives as a member and no compiler passed today
/// breaks.
final class MaterialSourceCompileRequest {
  /// [source], read from [from], for [backend].
  const MaterialSourceCompileRequest({
    required this.source,
    required this.from,
    this.backend,
  });

  /// The `.f3dmat` text.
  final String source;

  /// The file it was read from, as an error names it.
  final String from;

  /// The backend the bundle is for, as `GraphicsDevice.backendId` names
  /// it; null when the registration named none.
  final BackendId? backend;
}

/// Reads the current bytes of a pipeline document, or null when they cannot
/// be read now.
typedef PipelineBytesSource = Future<Uint8List?> Function();

/// Reads the current bytes of a level's file, or null when they cannot be
/// read now.
typedef LevelBytesSource = Future<Uint8List?> Function();

/// Builds the level again from its file's bytes, in place of the one the
/// game runs; throws, leaving the old level standing, when it cannot.
typedef LevelRebuild = Future<void> Function(LevelRebuildRequest request);

/// What a [LevelRebuild] is asked to build: the file's new [bytes], its
/// [path], and the [loop] whose state the swap keeps.
///
/// The one argument of the hook, so what a later swap tells a game (the
/// level it replaces, what changed) arrives as a member and no rebuild
/// passed today breaks.
final class LevelRebuildRequest {
  /// [bytes] read from [path], for the run on [loop].
  const LevelRebuildRequest({
    required this.bytes,
    required this.path,
    this.loop,
  });

  /// The level file as it reads now.
  final Uint8List bytes;

  /// The file, as it was registered.
  final String path;

  /// The loop whose state is captured before the rebuild and put back
  /// after; null when the registration keeps none.
  final EngineLoop? loop;
}

/// A material's source, watched so an edit is compiled while the game runs
/// on a backend that compiles at run time.
final class _MaterialSource {
  _MaterialSource(
    this.path,
    this.library,
    this.read,
    this.compile,
    this.backend,
    this.fingerprint,
    this.onRefreshed,
  );

  final String path;
  final WeakReference<LoadedShaderLibrary> library;
  final MaterialSourceRead read;
  final MaterialSourceCompile compile;
  final BackendId? backend;
  int? fingerprint;
  final void Function(ByteData bytes)? onRefreshed;
}

/// A frame pipeline written as data (`f3d.pipeline`) and applied to a
/// renderer, kept so a changed file takes the old document's place — see
/// [HotSwap.loadPipeline].
///
/// **The old document stays until the new one is in.** A swap reads the
/// new document, takes the old one's anchors and nodes back and applies the
/// new; one that does not parse, or names an anchor, a step or a kind this
/// renderer does not have, is refused, and the old one is applied again.
final class SwappablePipeline extends _Watched {
  SwappablePipeline._(
    super.path,
    this.renderer,
    PipelineDocument document,
    this._registration,
    super._read,
    super._fingerprint,
  ) : _document = ValueNotifier<PipelineDocument>(document);

  /// The renderer the document is applied to.
  final Renderer renderer;

  /// The document applied now; a new one after each swap that took.
  PipelineDocument get document => _document.value;

  /// [document], for a game that has to hear when it changes: the steps it
  /// switches off are a setting ([settingsFor]), read again then.
  ValueListenable<PipelineDocument> get changes => _document;

  final ValueNotifier<PipelineDocument> _document;
  Registration? _registration;

  /// [settings] with [document]'s switched-off steps off, as
  /// `RendererSteps.settingsFor` makes them.
  RenderSettings settingsFor(RenderSettings settings) =>
      renderer.renderSteps.settingsFor(document, settings);

  /// Whether [cancel] took the document out of the frame.
  bool get isCanceled => _registration == null;

  /// Takes the document's anchors and nodes out of the frame. A swap after
  /// this leaves it out.
  void cancel() {
    _registration?.cancel();
    _registration = null;
  }

  /// Puts [bytes] in place of [document]. Why not, when it did not.
  String? _adopt(Uint8List bytes) {
    if (isCanceled) return null;
    final PipelineDocument next;
    try {
      next = PipelineDocument.parse(utf8.decode(bytes));
    } on DocumentFormatException catch (refusal) {
      return refusal.message;
    } on FormatException catch (refusal) {
      return 'a pipeline is not UTF-8 text: ${refusal.message}';
    }
    _registration?.cancel();
    try {
      _registration = renderer.renderSteps.fromDocument(next);
    } on ArgumentError catch (refusal) {
      // The old document applied once and nothing it names has gone, so it
      // applies again.
      _registration = renderer.renderSteps.fromDocument(document);
      return '"${refusal.invalidValue}" ${refusal.message}';
    }
    _document.value = next;
    return null;
  }
}

/// A level a game runs, kept so a changed file builds it again while the
/// run goes on — see [HotSwap.registerLevel].
///
/// **The run's state is kept by its snapshot.** Before the level is built
/// again the loop's state is captured (`EngineLoop.capture`), and put back
/// after (`EngineLoop.restore`): the entities stand where they stood, the
/// health and the scores are what they were, and the walls, the lights and
/// the materials are the new file's. A state that no longer fits the new
/// level (a part the new level does not register) is said in the report;
/// the new level then runs from where it starts.
final class SwappableLevel extends _Watched {
  SwappableLevel._(
    super.path,
    super._read,
    this._rebuild,
    this.loop,
    super._fingerprint,
  );

  /// The loop whose state is kept across a swap; null keeps none.
  final EngineLoop? loop;

  final LevelRebuild _rebuild;

  /// Builds the level from [bytes], keeping [loop]'s state. Why not, when
  /// it did not.
  Future<String?> _adopt(Uint8List bytes) async {
    final running = loop;
    final kept = running?.capture();
    try {
      await _rebuild(
        LevelRebuildRequest(bytes: bytes, path: path, loop: running),
      );
    } on Object catch (error) {
      return '$error';
    }
    if (running != null && kept != null) {
      try {
        running.restore(kept);
      } on Object catch (error) {
        return 'built again, and the run\'s state did not fit it, so it '
            'runs from where the level starts: $error';
      }
    }
    return null;
  }
}
