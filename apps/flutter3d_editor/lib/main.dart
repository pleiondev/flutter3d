// Not a fixed step: `notARepeatedApp` in tool/structure/repository.dart
// says why for this application.
// ignore_for_file: flutter3d_lints/step_reads_no_clock, flutter3d_lints/step_uses_portable_math

/// A level editor: open a document, move what is in it, write it back.
///
///     cd apps/flutter3d_editor
///     flutter run -d macos --dart-define=level=../flutter3d_demo_dungeon/assets/levels/crypt.json
///
/// **Desktop first: macOS, Windows and Linux — and a browser, with less.**
/// This application was written to save a file back over itself, which a
/// browser will not do. The web build (P11) keeps its documents in the page
/// instead and saves by download — see `src/disk/editor_disk.dart` — draws
/// through the games' WebGPU-or-WebGL2 backend (`src/backend.dart`), and
/// plays only a game somebody started themselves, by attaching to it
/// (`src/play/play_launch.dart`). A shader bundle to watch is desktop-only.
///
/// What is here is the shell: a window, a camera, a mouse and a keyboard. The
/// parts that can lose somebody's work are `package:flutter3d_editor_core`,
/// which needs no window and is tested without one — and is a package rather
/// than a directory here because a level linter and a service that validates an
/// uploaded level want the same code and cannot depend on an application.
/// Which screen to show, and what the strip along the bottom says, are in
/// `src/editor_cubit.dart` — see its own doc comment for why that is a `Cubit`
/// and this is not.
///
/// **The window is docked panels around the picture** (P11's shell): the
/// outliner and the palette down the left, the inspector, the material and
/// step panels down the right, the console and the render graph along the
/// bottom — each side resizable, foldable and remembered per person (see
/// `DockLayout` in `flutter3d_editor_widgets` and `src/layout_memory.dart`).
/// It used to be a full-screen `Stack` of `Positioned` overlays over the
/// level, every one of them hiding part of what was being edited. Every
/// command any key, button or panel runs is also in the command palette,
/// ⌘K.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart' show XTypeGroup;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/gestures.dart'
    show PointerScrollEvent, PointerSignalEvent;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter3d_app/flutter3d_app.dart'
    show
        DeviceSettings,
        EngineFrame,
        Flutter3dView,
        FrameClock,
        FrameInfo,
        LoopSettings,
        ViewSettings;
import 'package:flutter3d_editor_core/flutter3d_editor_core.dart';
import 'package:flutter3d_editor_play/attach.dart';
import 'package:flutter3d_editor_widgets/flutter3d_editor_widgets.dart'
    show
        DockArrangement,
        DockLayout,
        DockPanel,
        EditorPanelContext,
        EditorPanels,
        PaletteCommand,
        PaneFrames,
        PanelSelection,
        showCommandPalette;
import 'package:flutter3d_game/flutter3d_game.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'src/backend.dart';
import 'src/cutscene_preview.dart';
import 'src/disk/editor_disk.dart';
import 'src/document_events.dart';
import 'src/documents.dart';
import 'src/documents_dialog.dart';
import 'src/editor_bar.dart';
import 'src/editor_chooser.dart';
import 'src/editor_cubit.dart';
import 'src/editor_legend.dart';
import 'src/editor_panels.dart';
import 'src/editor_plugins.dart';
import 'src/editor_theme.dart';
import 'src/fly_camera.dart';
import 'src/layout_memory.dart';
import 'src/light_plan_dialog.dart';
import 'src/open_run_channel.dart';
import 'src/pane_views.dart';
import 'src/play/attach_note.dart';
import 'src/play/live_material.dart';
import 'src/play/play_launch.dart';
import 'src/play/play_screen.dart';
import 'src/playtest_report_screen.dart';
import 'src/plugin_panels.dart';
import 'src/recent_projects.dart';
import 'src/run_info.dart';
import 'src/run_info_screen.dart';
import 'src/scene_dressing.dart';
import 'src/shader_source.dart';
import 'src/terrain_view.dart';
import 'src/timeline_attach_screen.dart';
import 'src/timeline_client.dart';

/// The document opened on launch, when one is named on the command line.
///
/// **The define stays, and it is no longer the only way in.** `⌘O` and the rows
/// on the chooser open whatever a person picked out of the system's panel, and
/// the projects they picked before are offered back to them — see
/// `askForLevel` and `RecentProjects`. What a define is still exactly right for
/// is a level named by something that is not a person: the tests, the scripts,
/// and `flutter run` beside the levels in this repository, all of which know
/// the path already and have no hand to point with.
const String kLevelPath = String.fromEnvironment(
  'level',
  defaultValue: '../flutter3d_demo_dungeon/assets/levels/crypt.json',
);

/// A shader bundle to draw with and keep watching, or nothing.
///
/// `--dart-define=shaders=<path>.f3dshaders`, resolved the way [kLevelPath]
/// is. Loaded through `GraphicsDevice.loadShaders` and handed to the renderer
/// as `materials`, so every stage in it wins the name over the engine's; then
/// polled, so a rebuilt bundle shows on the next frame. See `ShaderWatch`,
/// and the README for the loop this is for.
const String kShadersPath = String.fromEnvironment('shaders');

/// What this editor calls itself when it takes ownership of a document.
const String kAuthor = 'apps/flutter3d_editor';

void main() => runApp(const EditorApp());

/// The editor as an application: [EditorScreen] under the editor's theme.
class EditorApp extends StatelessWidget {
  /// The editor with [plugins] installed, or the discovered ones when null.
  const EditorApp({super.key, this.plugins});

  /// The plugins to install in place of the ones `lib/plugins.g.dart`
  /// discovered; null installs those. See `EditorPlugins`.
  final List<Flutter3dPlugin>? plugins;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'flutter3d level editor',
    debugShowCheckedModeBanner: false,
    theme: editorTheme(),
    home: EditorScreen(plugins: plugins),
  );
}

/// The actions the camera is flown with.
///
/// Bound rather than read off the keys directly, because held movement is what
/// `InputState` is for — and because an editor is a thing people rebind.
abstract final class _Fly {
  static const GameAction forward = GameAction('flyForward');
  static const GameAction back = GameAction('flyBack');
  static const GameAction left = GameAction('flyLeft');
  static const GameAction right = GameAction('flyRight');
  static const GameAction down = GameAction('flyDown');
  static const GameAction up = GameAction('flyUp');
  static const GameAction fast = GameAction('flyFast');
}

/// The editor's one screen: the chooser, the level with its panels, or why
/// nothing opened, as [EditorCubit] says.
class EditorScreen extends StatefulWidget {
  /// A screen installing [plugins], or the discovered ones when null.
  const EditorScreen({super.key, this.plugins});

  /// See [EditorApp.plugins].
  final List<Flutter3dPlugin>? plugins;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen>
    with SingleTickerProviderStateMixin {
  /// Which document is open, why one is not, and what to say about the last
  /// thing that happened. See `EditorCubit`'s own doc comment for what stays
  /// out of it: the camera, the scene, and everything below that is read every
  /// frame rather than rebuilt on.
  final EditorCubit _cubit = EditorCubit();

  /// The installed plugins and what they brought: the inspector's components,
  /// the palette's entries and the commands ([EditorPlugins.pieces]), the
  /// tools an agent is offered, and the decoders every model is read with.
  ///
  /// **Installed again when a level of another project opens**, with that
  /// project's data plugins beside the compiled ones: see
  /// `EditorPlugins.forProject`. The decoders stay the first set's, since
  /// the viewport's dressing is made once with the device.
  late EditorPlugins _plugins = EditorPlugins(plugins: widget.plugins);

  /// What happens to the open document, said to [_plugins]: opening,
  /// closing, saving, undoing, the selection and the game played from it.
  late final DocumentEvents _documentEvents = DocumentEvents(log: _cubit.log)
    ..plugins = _plugins;

  /// The project root [_plugins] were installed for, or null for none yet.
  String? _pluginsRoot;

  /// The main-screen panel shown in the picture's place, by id, or null for
  /// the picture.
  String? _mainPanel;

  /// The documents this editor has had open, kept between launches.
  final RecentProjects _projects = RecentProjects();

  /// `HR5`: the game being played — the project this level belongs to, run
  /// with `flutter run`, or a game attached to by its VM service. Kept here
  /// rather than by [PlayScreen] so closing the panel leaves the game
  /// running; replaced when a level from another project is played, or
  /// another game attached to.
  PlayedGame? _run;

  /// What [_projects] said when the chooser last needed it.
  ///
  /// Read once rather than in `build`, because `_onTick` rebuilds this screen
  /// sixty times a second and a list that read a file each time would be sixty
  /// reads a second of a file that changes when somebody opens a level.
  List<String> _recent = const <String>[];

  GraphicsDevice? _device;
  Renderer? _renderer;
  Scene? _scene;

  /// The bundle [kShadersPath] named, kept current. Null when none was, and
  /// always in a browser — see `src/shader_source.dart`.
  WatchedShaders? _shaders;

  final CameraNode _camera = CameraNode(name: 'editor');
  final FlyCamera _fly = FlyCamera();

  /// Whether the level on screen placed decals or mirrors, which the
  /// viewport then draws, as the game would.
  bool _decals = false;
  bool _mirrors = false;

  /// Which of a material's numbers the viewport shows, or the lit picture.
  /// See the V key.
  DebugView _debugView = DebugView.off;

  /// The cutscene whose camera the viewport is playing, and how long it has
  /// been playing; null when the fly camera has the view.
  CutscenePreview? _preview;
  double _previewed = 0.0;

  final InputState _input = InputState();
  late final DesktopInput _keys = DesktopInput(
    state: _input,
    actions: ActionMap(actions: ActionSet.common, buttons: _bindings()),
  );
  final FocusNode _keyboard = FocusNode();

  /// The picture's own focus, which never takes the keys: a click on the
  /// level leaves them with [_keyboard], where every shortcut is read.
  final FocusNode _pictureFocus = FocusNode(
    canRequestFocus: false,
    skipTraversal: true,
  );

  late final CameraView _view = CameraView(
    camera: _camera,
    clearColor: _kClear,
  );

  static final LinearColor _kClear = LinearColor.fromSrgb(
    0.06,
    0.07,
    0.09,
    1.0,
  );

  /// How the picture is cut into panes, and where each flat one looks. One
  /// pane, the fly camera's, until the split button or `\` says otherwise,
  /// or until the split kept from last time has been read ([_readLayout]).
  EditorViewports _viewports = EditorViewports();

  /// Writes [_viewports] back a moment after the last change to them, as
  /// [_layoutWrite] does the panels, so a pan is one write.
  Timer? _viewportsWrite;

  /// A camera and a view per pane kept, for the picture once it is split.
  /// One pane draws through [_view], as the editor always has.
  late final PaneViews _panes = PaneViews(clearColor: _kClear);

  /// Draws the level's ground, in the terrain-layers material painted by
  /// [_mask]. Opened with the device, as [_dressing] is.
  TerrainView? _terrain;

  /// What a drag over the ground does, or null when a drag does what it
  /// always did. The terrain button steps through them.
  TerrainTool? _terrainTool;
  TerrainBrush _terrainBrush = const TerrainBrush();

  /// Which of the four layers [TerrainTool.paint] lays on, nought to three.
  int _paintLayer = 1;

  /// The sculpting or painting stroke the pointer is drawing; at most one of
  /// the two.
  TerrainStroke? _stroke;
  TerrainPaintStroke? _paint;

  /// The splat map as it was last read or written, so a save writes the
  /// picture only when the document's (`Editing.terrainLayers`, which undo
  /// moves with the level) is another one.
  TerrainLayerMask? _maskWritten;

  /// How long since the last dab, so a slow hand and a fast one raise the
  /// same hill in the same time.
  final Stopwatch _dabClock = Stopwatch();

  /// The pane the pointer went down in, held until it comes up, so a drag
  /// that wanders across a divide keeps the ray it started with.
  int? _pressedPane;

  /// Draws the selection box, the gizmos and their models. Opened once a
  /// device exists; everything it owns is the render loop's, not a screen
  /// rebuild's — see its own doc comment.
  SceneDressing? _dressing;

  Ticker? _ticker;

  /// How long since the last frame, and how long since the first.
  final FrameClock _frames = FrameClock();

  /// Whether the document has changed since the scene was built from it.
  bool _stale = false;
  bool _rebuilding = false;

  /// Where the docked panels are, as the person left them last time.
  ///
  /// The step panel (`edu-01`) and the material panel (`HR4`) used to be
  /// two booleans that floated a panel over the level; they are tabs of the
  /// right-hand side now, and their toolbar buttons show that tab.
  final LayoutMemory _layoutMemory = LayoutMemory();

  /// Where the panels are: the default until the saved layout has been read
  /// in [initState], which redraws them where they were left.
  DockArrangement _arrangement = const DockArrangement();

  /// Writes [_arrangement] back a moment after the last change, so a drag of
  /// a side's edge is one write rather than one per pointer move.
  Timer? _layoutWrite;

  /// The last frame the viewport drew, as the renderer answered it, for the
  /// render-graph view. Sampled four times a second rather than kept every
  /// frame: numbers that change sixty times a second cannot be read.
  FrameResult? _frameShown;
  final Stopwatch _frameSampled = Stopwatch()..start();

  /// `HR4`: what the material panel drags, on its way to the game [_run]
  /// has running, thirty times a second at most.
  late final ThrottledMaterials _liveMaterials = ThrottledMaterials(
    send: _sendMaterial,
  );

  /// The connection [_liveMaterials] sends through, to the game running now.
  GameMaterials? _gameMaterials;

  /// `HR3`: the open document as it was last read or written, which is the
  /// best guess at what a running game is playing. A save sends the game a
  /// patch from this rather than the whole level; the game checks the guess.
  String? _written;

  /// `rp-04`: the macOS side of file association calls back through this —
  /// a double-click on a `.f3drun` in Finder, or a drop on the dock icon.
  OpenRunChannel? _openRunChannel;

  /// The editor's own light, which the level does not contain.
  ///
  /// **A level you cannot see is a level you cannot edit.** The crypt is lit by
  /// six torches and is otherwise pitch black, which is right for a game and
  /// useless here: half the rooms are a black rectangle with a mark floating in
  /// it, and every question about what you are looking at starts with "is that
  /// broken or is it just dark". So the editor carries a lamp — a point light
  /// held where the camera stands — and says so, rather than quietly changing
  /// the level's own lighting.
  ///
  /// A point light with a range rather than a directional one, and the first
  /// version of this got it wrong: a [LightNode] is directional unless told
  /// otherwise, so the "lamp" was a sun along world −Z that never moved with
  /// the camera. Every surface facing the camera's home orientation — the
  /// crypt's iron door, squarely — caught it head on, blew past white and
  /// bloomed, and was reported as a light in a doorway where the level has
  /// none. A light carried at the eye falls off with distance instead, so the
  /// room somebody is in is lit and the far end of the level is the level's
  /// own business.
  ///
  /// Off with **B**, for anybody who wants to see the room the way a player
  /// will.
  LightNode? _lamp;

  /// Bright enough to read a room by, dimmer than the crypt's own torches
  /// (6.5 over 13 m), so the lamp shows the level without outshining it.
  static const double _kLampIntensity = 3.0;
  static const double _kLampRange = 12.0;

  @override
  void initState() {
    super.initState();
    _sayPlugins();
    _ticker = createTicker(_onTick)..start();
    _openRunChannel = OpenRunChannel(onPath: _openRunAt);
    unawaited(_open());
    unawaited(_readLayout());
  }

  Future<void> _readLayout() async {
    final saved = await _layoutMemory.read();
    final split = await _layoutMemory.readViewports();
    if (!mounted) return;
    // A panel moved or a view split before the read landed is the
    // person's, and wins.
    setState(() {
      if (_layoutWrite == null) _arrangement = saved;
      if (_viewportsWrite == null) _viewports = split;
    });
  }

  /// Writes the split of the picture down a moment after the last change.
  void _rememberViewports() {
    _viewportsWrite?.cancel();
    _viewportsWrite = Timer(
      const Duration(milliseconds: 400),
      () => unawaited(_layoutMemory.writeViewports(_viewports)),
    );
  }

  static Bindings _bindings() {
    final bindings = Bindings(<InputSource, GameAction>{});
    void bind(LogicalKeyboardKey key, GameAction action) =>
        bindings.bind(InputSource.key(key.keyId), action);

    bind(LogicalKeyboardKey.keyW, _Fly.forward);
    bind(LogicalKeyboardKey.keyS, _Fly.back);
    bind(LogicalKeyboardKey.keyA, _Fly.left);
    bind(LogicalKeyboardKey.keyD, _Fly.right);
    bind(LogicalKeyboardKey.keyQ, _Fly.down);
    bind(LogicalKeyboardKey.keyE, _Fly.up);
    bind(LogicalKeyboardKey.shiftLeft, _Fly.fast);
    bind(LogicalKeyboardKey.shiftRight, _Fly.fast);
    return bindings;
  }

  /// The document [_cubit] is open on, or null while there is none.
  Editing? get _editing => _ready?.editing;

  /// The cubit's state, narrowed to the one screen that has a document —
  /// null in every other state, which every reader here already treats
  /// [_editing] being null as standing for.
  EditorReady? get _ready {
    final state = _cubit.state;
    return state is EditorReady ? state : null;
  }

  Future<void> _open() async {
    try {
      final device = await openEditorDevice();
      if (!mounted) return;
      _device = device;

      // Where the document actually is — see `Documents`, and the launch that
      // found nothing because a bundle's working directory is `/`.
      final tried = editorDisk.searchFrom();

      // The shader bundle, before the renderer: it is the renderer's
      // `materials`, and a bundle that will not load is the same failure as
      // an engine shader that will not, reported the same way.
      final shaders = await openShaders(
        device,
        kShadersPath,
        from: tried,
        // The renderer's half: every pipeline linked so far is dropped and
        // the next frame links the refreshed stages.
        onRefreshed: (LoadedShaderLibrary library) {
          _renderer?.relinkShaders();
          _cubit.say('shaders: ${library.name} reloaded');
        },
        onRefused: (ShaderBundleException refused) =>
            _cubit.say('shaders: $refused'),
      );
      if (!mounted) return;
      _renderer = Renderer.create(device: device, materials: shaders?.library);
      _shaders = shaders;
      shaders?.start();
      _dressing = SceneDressing(device, decoders: _plugins.decoders);
      _terrain = TerrainView(device);
      final found = Documents.find(kLevelPath, from: tried, exists: _onDisk);
      if (found == null) {
        final templates = await _readTemplates();
        if (templates.isEmpty) {
          throw DocumentNotFound(
            Documents.couldNotFind(
              kLevelPath,
              Documents.candidates(kLevelPath, from: tried),
            ),
          );
        }
        if (!mounted) return;
        _recent = await _projects.read(exists: _onDisk);
        if (!mounted) return;
        _cubit.nothingFound(templates, path: kIsWeb ? null : kLevelPath);
        return;
      }
      await _openAt(found);
    } catch (error) {
      if (mounted) _cubit.failed(error);
    }
  }

  /// Whether there is a file at [path]. The one thing `Documents` and
  /// `RecentProjects` both want from a disk, and the seam both are tested
  /// without.
  static bool _onDisk(String path) => editorDisk.exists(path);

  /// Opens the document at [found], which is known to be there.
  ///
  /// **Every way into this editor arrives here**: the define, a row on the
  /// chooser, a template that has just written a project, and the open panel.
  /// So this is where a document becomes a recent project — one place, rather
  /// than one per way in, and after the parse rather than before it, so a file
  /// that turns out not to be a level is not offered back tomorrow.
  Future<void> _openAt(String found) async {
    try {
      final text = await editorDisk.readText(found);
      final editing = Editing.parse(text, path: found);
      _recent = await _projects.remember(found, exists: _onDisk);
      // Where this document's own `assets/…` live. A game never has to work
      // this out; an editor always does, because the level it has open belongs
      // to another application.
      final assetRoot = Documents.assetRootFor(
        found,
        hasAssets: editorDisk.hasDirectory,
      );
      final looks = await _readLooks(assetRoot);
      editing.terrainLayers = _maskWritten = await _readMask(
        TerrainLayerMask.pathFor(found, editing.level.heightfield),
      );
      // Closed while the plugins that heard it open are still installed.
      _documentEvents.close();
      await _installProjectPlugins(assetRoot);
      _standWhereThePlayerWould(editing.level);
      if (!mounted) return;
      _written = text;
      _cubit.opened(editing, assetRoot: assetRoot, looks: looks);
      _documentEvents.open(editing);
      await _build();
    } catch (error) {
      if (mounted) _cubit.failed(error);
    }
  }

  /// Puts the camera where somebody would be standing.
  ///
  /// **A level opened from above the ceiling is a level nobody can find their
  /// way around.** The camera used to start at four metres up looking down;
  /// four metres in a crypt is inside the ceiling, so the first thing anybody
  /// saw was the floor from inside the stonework.
  ///
  /// The spawn point if the document has one, because that is the one place in
  /// a level somebody has already decided is worth standing — and it is where
  /// whatever is being edited will be seen from. Otherwise the middle of what
  /// the brushes cover, backed off far enough to see some of it.
  void _standWhereThePlayerWould(Level level) {
    const eye = 1.7;
    for (final entity in level.entities) {
      if (!entity.type.contains('spawn')) continue;
      _fly.position.setValues(
        entity.position.x,
        entity.position.y + eye,
        entity.position.z,
      );
      _fly.yaw = 0.0;
      _fly.pitch = 0.0;
      return;
    }

    if (level.brushes.isEmpty) return;
    var minX = double.infinity, minZ = double.infinity, floor = double.infinity;
    var maxX = -double.infinity, maxZ = -double.infinity;
    for (final brush in level.brushes) {
      minX = math.min(minX, brush.min.x);
      maxX = math.max(maxX, brush.max.x);
      minZ = math.min(minZ, brush.min.z);
      maxZ = math.max(maxZ, brush.max.z);
      floor = math.min(floor, brush.max.y);
    }
    _fly.position.setValues(
      (minX + maxX) / 2,
      floor + eye,
      maxZ + math.max(maxX - minX, 8.0) * 0.25,
    );
    _fly.yaw = 0.0;
    _fly.pitch = 0.0;
  }

  /// Draws the document again, from the document.
  ///
  /// **The whole level, every time.** A change to one brush changes the mesh
  /// its whole material is batched into, so there is nothing smaller to
  /// rebuild — and an editor that tried to patch a batch would be an editor
  /// whose picture and document disagree, which is the one thing it must never
  /// be. Scheduled at most once a frame by [_onTick] instead, so holding an
  /// arrow key down does not queue fifty of them.
  Future<void> _build() async {
    final device = _device;
    final dressing = _dressing;
    final ready = _ready;
    if (device == null || dressing == null || ready == null) return;
    final editing = ready.editing;
    _rebuilding = true;
    try {
      final loaded = await LevelLoader().build(
        editing.level,
        device: device,
        registry: vocabularyOf(editing.level),
        readAsset: _readAsset,
      );
      if (!mounted) return;
      _scene = loaded.scene..add(_camera);
      for (final camera in _panes.cameras) {
        loaded.scene.add(camera);
      }
      _decals = loaded.wantsDecals;
      _mirrors = loaded.reflectors.isNotEmpty;
      _lamp = LightNode(
        type: LightType.point,
        color: LinearColor(1.0, 0.98, 0.94),
        intensity:
            (ready.lampOn ? _kLampIntensity : 0.0) * LightNode.legacyUnit,
        range: _kLampRange,
      )..setPosition(_fly.position.x, _fly.position.y, _fly.position.z);
      loaded.scene.add(_lamp!);
      if (kLevelOnly) {
        for (final light in List<LightNode>.of(loaded.scene.lights)) {
          loaded.scene.remove(light);
        }
      }
      dressing.textures = loaded.materialTextures;
      dressing.reset();
      dressing.placeGizmos(
        loaded.scene,
        editing,
        looks: ready.looks,
        hidden: ready.hidden,
        pieces: _plugins.pieces,
      );
      dressing.placeMarker(loaded.scene, editing);
      if (editing.level.heightfield case final Heightfield ground) {
        _terrain?.place(loaded.scene, ground, editing.terrainLayers);
      }
      unawaited(
        dressing
            .dressGizmos(
              loaded.scene,
              editing,
              looks: ready.looks,
              hidden: ready.hidden,
              assetRoot: ready.assetRoot,
              stillCurrent: () => mounted && identical(loaded.scene, _scene),
            )
            .then((_) {
              if (mounted) setState(() {});
            }),
      );
    } finally {
      _rebuilding = false;
    }
  }

  /// Every template this editor ships, out of its own bundle.
  ///
  /// A bundle cannot be listed, so what exists is written down: one index of
  /// the templates, one manifest each of their files.
  static Future<List<Template>> _readTemplates() async {
    try {
      final index =
          jsonDecode(await rootBundle.loadString('assets/templates/index.json'))
              as Map<String, Object?>;
      final names = (index['templates'] as List<Object?>? ?? const <Object?>[])
          .whereType<String>();
      return <Template>[
        for (final name in names)
          Template.parse(
            name,
            await rootBundle.loadString('assets/templates/$name/index.json'),
          ),
      ];
    } catch (error) {
      debugPrint('editor: could not read the templates ($error)');
      return const <Template>[];
    }
  }

  /// Writes a new project and opens the level in it.
  ///
  /// `tpl-03`: [name] is what a person typed into `EditorChooser`'s own
  /// dialog — `packageName` cleans it into both the directory's name and the
  /// pubspec's — and the project lands beside [kLevelPath]'s own directory,
  /// not inside it, so a second template does not have to fight the first
  /// one for the same folder. In a browser it lands in the page and is
  /// downloaded as a zip — see `EditorDisk.writeProject`.
  Future<void> _create(Template template, String name) async {
    final projectName = packageName(name);
    final root = editorDisk.newProjectRoot(kLevelPath, projectName);
    try {
      if (editorDisk.hasFilesUnder(root)) {
        _cubit.choosingSaid('$root is not empty');
        return;
      }

      final project = scaffold(
        template: template,
        project: projectName,
        sources: <String, Uint8List>{
          for (final file in template.files.keys)
            file: (await rootBundle.load(
              'assets/templates/${template.id}/$file',
            )).buffer.asUint8List(),
        },
      );

      final said = await editorDisk.writeProject(root, project);

      if (!mounted) return;
      // Straight into the new project's level: the "made N files" moment
      // is never on screen for it to be told apart from "opened N brushes" —
      // the picture is still a spinner until `_build` finishes either way.
      await _openAt('$root/assets/levels/first.json');
      // Except where it is news: a browser has just downloaded a zip, and
      // somebody should hear where their project went.
      if (said != null && mounted) _cubit.say(said);
    } catch (error) {
      if (mounted) _cubit.choosingSaid('could not create it: $error');
    }
  }

  /// Reads the game's own `editor.json`, if it keeps one.
  ///
  /// Never throws: a game that has not written one is the ordinary case, and a
  /// game whose file will not parse should lose its marks rather than its
  /// editor.
  static Future<Looks> _readLooks(String? root) async {
    if (root == null) return Looks.none;
    final path = '$root/$looksFile';
    try {
      if (!editorDisk.exists(path)) return Looks.none;
      return Looks.parse(await editorDisk.readText(path));
    } catch (error) {
      debugPrint('editor: could not read $looksFile ($error)');
      return Looks.none;
    }
  }

  /// Reads one of the edited application's own files.
  ///
  /// Off the disk rather than out of a bundle, because the bundle belongs to
  /// this editor and the file belongs to the game.
  Future<ByteData> _readAsset(AssetRequest request) async {
    final path = request.uri;
    final root = _ready?.assetRoot;
    if (root == null) throw StateError('no application around $path');
    return ByteData.sublistView(await editorDisk.readBytes('$root/$path'));
  }

  /// Puts the marker where the selection now is, or takes it away. A thin
  /// wrapper over [SceneDressing.placeMarker] that supplies the scene and the
  /// document, which is what most call sites already have to hand and none of
  /// them want to null-check twice.
  void _placeMarker() {
    // Every change of the selection ends here, so the plugins hear it here.
    _documentEvents.noteSelection();
    final dressing = _dressing;
    final scene = _scene;
    final editing = _editing;
    if (dressing == null || scene == null || editing == null) return;
    dressing.placeMarker(scene, editing);
  }

  void _changed(String said) {
    _documentEvents.noteSelection();
    _stale = true;
    _cubit.say(said);
  }

  void _onTick(Duration _) {
    // The ticker's argument is the frame's scheduled time, not the present;
    // `FrameClock` says why the wall is measured instead.
    final dt = _frames.nextFrameSeconds();
    if (_preview case final CutscenePreview preview) {
      _previewed += dt;
      if (_previewed >= preview.seconds) _endPreview();
    }

    _fly.step(
      dt.clamp(0.0, 0.1),
      _input,
      forward: _Fly.forward,
      back: _Fly.back,
      left: _Fly.left,
      right: _Fly.right,
      down: _Fly.down,
      up: _Fly.up,
      fast: _Fly.fast,
    );

    if (_stale && !_rebuilding) {
      _stale = false;
      unawaited(
        _build().then((_) {
          if (mounted) setState(() {});
        }),
      );
    }

    if (mounted) setState(() {});
  }

  // --- what the mouse does ---------------------------------------------------

  /// Where the pointer went down, and how far it has travelled since.
  ///
  /// **One button, and what a drag means is decided where it starts.** The
  /// first version put looking on the right button, which is a two-finger
  /// press-and-drag on a trackpad and was undiscoverable enough that the person
  /// it was built for could not get down the first corridor. So there are three
  /// meanings on one button and none of them is a modifier: a press that does
  /// not move is a click; a press that moves *off a bar of the selection box*
  /// drags the selected thing along that bar; a press that moves anywhere else
  /// turns the camera. Turning the camera is what most of the screen is, which
  /// is what keeps it the thing nobody has to be told about.
  Offset? _dragged;
  double _travelled = 0.0;

  /// The gesture in progress, when the press landed on a bar. Null while the
  /// pointer is turning the camera or doing nothing.
  ///
  /// **Decided at the press and not revisited.** Which of the two a drag is
  /// cannot be a question the camera asks again halfway through: a hand that
  /// slips off the bar it grabbed is still dragging the thing, and a pointer
  /// that swapped meanings mid-gesture would spin the view instead.
  AxisDrag? _grabbed;

  /// The handle of a plugin's gizmo the press landed on, how far along the
  /// ray it was, and where in the world it was taken. Null otherwise.
  ({DrawnMark mark, double distance, Vector3 from})? _handle;

  /// How far a pointer may move and still count as a click, in pixels.
  static const double _slop = 4.0;

  void _pointerDown(PointerDownEvent event, Size size) {
    _keyboard.requestFocus();
    final pressed = _viewports.press(
      Vector2(event.localPosition.dx, event.localPosition.dy),
      Vector2(size.width, size.height),
    );
    // A press in another pane edges that one: what the frames say is active.
    if (_viewports.layout.paneCount > 1) setState(() {});
    _pressedPane = pressed?.pane;
    _dragged = event.localPosition;
    _travelled = 0.0;
    // With a terrain tool in hand, a press on the ground starts a stroke and
    // nothing else; a press beside it does what a press always did.
    if (_beginTerrainStroke(event.localPosition, size)) {
      _handle = null;
      _grabbed = null;
      return;
    }
    _handle = _grabHandle(event.localPosition, size);
    _grabbed = _handle == null ? _grab(event.localPosition, size) : null;
  }

  /// Takes hold of a handle of a plugin's gizmo under [at], or answers null.
  ({DrawnMark mark, double distance, Vector3 from})? _grabHandle(
    Offset at,
    Size size,
  ) {
    final marks = _dressing?.marks ?? const <DrawnMark>[];
    if (marks.isEmpty || _ready?.placing != null) return null;
    final PaneRay(:from, :along) = _ray(at, size);
    final hit = markUnder(marks, from, along);
    if (hit == null) return null;
    final GizmoBounds(:min, :max) = hit.mark.bounds;
    final distance = Picking.hit(min, max, from, along) ?? 0.0;
    return (mark: hit, distance: distance, from: from + along * distance);
  }

  /// Ends a drag of a plugin gizmo's handle at [at]: the command its gizmo
  /// answers runs as one step, named on the bar. True when it ran.
  bool _dropHandle(
    ({DrawnMark mark, double distance, Vector3 from}) handle,
    Offset at,
    Size size,
  ) {
    final editing = _editing;
    if (editing == null) return false;
    final PaneRay(:from, :along) = _ray(at, size);
    final to = from + along * handle.distance;
    final command = _plugins.pieces.dragged(
      handle.mark,
      editing.level,
      from: handle.from,
      to: to,
    );
    if (command == null || !editing.history.run(command)) return false;
    _placeMarker();
    _changed('${handle.mark.gizmo}: ${command.says}');
    return true;
  }

  /// Takes hold of a bar of the selection box under [at], or answers null.
  ///
  /// **Nothing to hold while the palette is holding something**, because the
  /// next click is then a click that puts one down — and a press that both
  /// placed a monster and dragged the last one somewhere would be the palette
  /// row doing two things at once.
  AxisDrag? _grab(Offset at, Size size) {
    final editing = _editing;
    final dressing = _dressing;
    if (editing == null || dressing == null || _ready?.placing != null) {
      return null;
    }
    final PaneRay(:from, :along) = _ray(at, size);
    return AxisDrag.start(dressing.bars, editing, from, along);
  }

  void _pointerMove(PointerMoveEvent event, Size size) {
    final from = _dragged;
    if (from == null) return;
    if (_stroke != null || _paint != null) {
      _terrainDab(event.localPosition, size);
      return;
    }
    final by = event.localPosition - from;
    _travelled += by.distance;
    _dragged = event.localPosition;
    if (_travelled < _slop) return;

    // A gizmo's handle is dragged to where the pointer is let go, and its
    // command runs then: one step, as a bar's drag is.
    if (_handle != null) return;
    final drag = _grabbed;
    final editing = _editing;
    if (drag == null || editing == null) {
      // A flat pane has no direction to turn: a drag over it slides it.
      if (_flatPane(size) case (final pane, final height)) {
        pane.pan(Vector2(by.dx, by.dy), height);
        _rememberViewports();
        return;
      }
      _fly.look(Vector2(by.dx, by.dy));
      return;
    }
    // **Through the same gate as every other change, and quieter.** Marking
    // the document stale is what `_changed` does; `_onTick` then rebuilds at
    // most one level per frame, so a pointer reporting faster than the screen
    // draws costs one rebuild rather than one each — see `_build`, which is
    // the whole level every time. What is left out is the other half of
    // `_changed`: a sentence for the bar sixty times a second, saying what the
    // picture is already showing. Where it landed is said once, on the way up.
    final ray = _ray(event.localPosition, size);
    if (drag.moveTo(editing, ray.from, ray.along)) {
      _placeMarker();
      _stale = true;
    }
  }

  void _pointerUp(PointerUpEvent event, Size size) {
    final from = _dragged;
    final drag = _grabbed;
    final handle = _handle;
    _dragged = null;
    _grabbed = null;
    _handle = null;
    if (from == null) return;
    if (_stroke != null || _paint != null) {
      _pressedPane = null;
      _endTerrainStroke();
      return;
    }
    // Let go once the release has been traced: a click's ray is the pane's
    // it went down in.
    try {
      _release(event, size, from: from, drag: drag, handle: handle);
    } finally {
      _pressedPane = null;
    }
  }

  void _release(
    PointerUpEvent event,
    Size size, {
    required Offset from,
    required AxisDrag? drag,
    required ({DrawnMark mark, double distance, Vector3 from})? handle,
  }) {
    if (handle != null &&
        _travelled >= _slop &&
        _dropHandle(handle, event.localPosition, size)) {
      return;
    }

    final editing = _editing;
    // The whole drag becomes one step here, whatever it took to make it —
    // see `AxisDrag.finish`. A press that took hold of a bar and moved
    // nothing falls through to being the click it was.
    if (drag != null && editing != null && drag.finish(editing)) {
      _placeMarker();
      _changed('dragged ${editing.says}');
      return;
    }
    if (_travelled >= _slop) return;
    final placing = _ready?.placing;
    if (placing == null) {
      // Command- or control-click adds to the selection, as it does in the
      // outliner; read now, since the answer comes a frame later and the
      // key may be up by then.
      final keys = HardwareKeyboard.instance;
      final add = keys.isMetaPressed || keys.isControlPressed;
      unawaited(_pick(event.localPosition, size, add: add));
      return;
    }
    _put(placing, event.localPosition, size);
  }

  /// The wheel flies, because a trackpad has one and a corridor is long. Over
  /// a flat pane it zooms, about the point under the pointer.
  void _pointerSignal(PointerSignalEvent event, Size size) {
    if (event is! PointerScrollEvent) return;
    final hit = _viewports.local(
      Vector2(event.localPosition.dx, event.localPosition.dy),
      Vector2(size.width, size.height),
    );
    final pane = hit == null ? null : _viewports.shown[hit.pane];
    if (hit != null && pane != null && pane.angle.isFlat) {
      pane.zoom(
        math.pow(1.0015, event.scrollDelta.dy).toDouble(),
        at: hit.at,
        size: hit.size,
      );
      _rememberViewports();
      return;
    }
    _fly.position.addScaled(_fly.forward, -event.scrollDelta.dy * 0.05);
  }

  /// The ray a press at [at] on the picture [size] across is traced along:
  /// from the fly camera through the pixel in a perspective pane, or along
  /// a flat pane's axis from above the pixel.
  ///
  /// In the pane the pointer went down in while it is down, so a drag that
  /// wanders across a divide keeps the ray it started with.
  PaneRay _ray(Offset at, Size size) {
    final whole = Vector2(size.width, size.height);
    final index =
        _pressedPane ??
        _viewports.paneAt(at.dx / size.width, at.dy / size.height) ??
        0;
    final rect = _viewports.layout.rects[index];
    final paneSize = Vector2(whole.x * rect.width, whole.y * rect.height);
    final local = Offset(at.dx - rect.x * whole.x, at.dy - rect.y * whole.y);
    final pane = _viewports.shown[index];
    if (pane.angle.isFlat) {
      return pane.flatRay(Vector2(local.dx, local.dy), paneSize);
    }
    return PaneRay(
      _fly.position.clone(),
      _rayThrough(local, Size(paneSize.x, paneSize.y)),
    );
  }

  /// The flat pane the pointer went down in, and its height in pixels; null
  /// when it went down in a perspective one.
  (ViewportPane, double)? _flatPane(Size size) {
    final index = _pressedPane;
    if (index == null || index >= _viewports.layout.paneCount) return null;
    final pane = _viewports.shown[index];
    if (!pane.angle.isFlat) return null;
    return (pane, size.height * _viewports.layout.rects[index].height);
  }

  /// Which way a click at [at] points, in the world, through the fly
  /// camera's pane [size] across.
  Vector3 _rayThrough(Offset at, Size size) {
    final projection = _camera.projection;
    return Picking.through(
      Vector2(at.dx, at.dy),
      size: Vector2(size.width, size.height),
      forward: _fly.forward,
      right: _fly.right,
      up: _fly.up,
      fieldOfView: projection is PerspectiveProjection
          ? projection.fieldOfView
          : math.pi / 4,
    );
  }

  /// Puts one of whatever the palette is holding where the click landed.
  ///
  /// **On the surface that was clicked, not in the air in front of the
  /// camera.** A monster belongs on a floor and a torch on a wall, and asking
  /// somebody to place a thing in mid-air and then nudge it down to the ground
  /// is asking them to do the arithmetic a ray already did. Half a metre back
  /// along the ray, so the new thing stands on the surface rather than inside
  /// it.
  ///
  /// A click at the sky — or at nothing, in a level with a hole in it — puts it
  /// six metres ahead, which is far enough to see and near enough to walk to.
  void _put(Placeable what, Offset at, Size size) {
    final editing = _editing;
    final looks = _ready?.looks ?? Looks.none;
    if (editing == null) return;
    final PaneRay(:from, :along) = _ray(at, size);
    final hit = Picking.at(handlesOf(editing.level, looks: looks), from, along);
    // A flat pane's ray starts a long way back: one that meets nothing puts
    // the new thing on the plane the pane is centred on, under the pixel.
    final flat = _viewports.shown[_pressedPane ?? 0].angle.isFlat;
    final miss = flat ? ViewportPane.standOff : 6.0;
    final distance = hit == null
        ? miss
        : math.max(
            0.5,
            (Picking.hit(hit.min, hit.max, from, along) ?? miss) - 0.5,
          );

    editing.history.run(
      Place(
        what.kind,
        what.what,
        from + along * distance,
        properties: what.properties,
      ),
    );
    _placeMarker();
    _changed('placed ${editing.says}');
  }

  /// Selects whatever is under [at].
  ///
  /// **By the pixel, not by a ray against boxes.** The renderer draws the
  /// next frame once more as ids and reads the one pixel back, so what is
  /// selected is what is *on the screen* there: a monster's arm rather than
  /// the metre of air its box adds around it, the wall beside a torch rather
  /// than the torch whose box the wall was inside. `Picking.at` had a rule for
  /// that — anything that is not a wall wins within a metre of the nearest hit
  /// — and the rule was a guess about which of two boxes somebody meant. A
  /// pixel is not a guess.
  ///
  /// The answer comes a frame later, which is why this is asynchronous and why
  /// it checks the document is still the one it asked about.
  ///
  /// And the answer can be a failure rather than a node: the frame the question
  /// belonged to went down, the fence the web backend waits on never signalled,
  /// the GPU refused the copy. Caught here, because this is called unawaited
  /// from a pointer handler and an error nobody catches is an unhandled one in
  /// the zone — a red box for what is, to the person clicking, a click that
  /// found nothing.
  Future<void> _pick(Offset at, Size size, {bool add = false}) async {
    final renderer = _renderer;
    final editing = _editing;
    if (renderer == null || editing == null) return;
    // Traced now, while the pane the press went down in is still known.
    final ray = _ray(at, size);
    final MeshNode? node;
    try {
      node = await renderer.pickPixel(at.dx / size.width, at.dy / size.height);
    } on Object catch (error) {
      if (mounted) _cubit.say('could not pick: $error');
      return;
    }
    if (!mounted || !identical(editing, _editing)) return;
    final found = _handleUnder(node, ray, editing);
    if (add && found != null) {
      editing.toggle(found.kind, found.index);
    } else {
      editing.selectHandle(found);
    }
    _placeMarker();
    final count = editing.selection.length;
    _cubit.say(switch ((found, count)) {
      (null, _) => 'nothing there',
      (_, > 1) => '$count selected · ${editing.says}',
      _ => editing.says,
    });
  }

  /// The piece of the document a drawn [node] stands for, or null.
  ///
  /// Three answers. A mark, a silhouette or a model the dressing placed knows
  /// its handle — see `SceneDressing.owners`. The level's own geometry is one
  /// batch per material and knows no brush, so the brush is the nearest box
  /// along the ray through the click; on the face drawn at that pixel that is
  /// the face's own brush, which is exactly the ray's old job with the
  /// tie-breaking taken away from it. And the selection cage is drawn over
  /// whatever is selected, so a click on one of its bars means the thing
  /// inside it, which the ray still answers best.
  Handle? _handleUnder(MeshNode? node, PaneRay ray, Editing editing) {
    if (node == null) return null;
    final dressing = _dressing;
    final looks = _ready?.looks ?? Looks.none;
    final owned = dressing?.handleFor(node);
    if (owned != null) return owned;

    final PaneRay(:from, :along) = ray;
    final handles = handlesOf(editing.level, looks: looks);
    if (dressing?.isMarker(node) ?? false) {
      return Picking.at(handles, from, along);
    }
    final index = Picking.brushAt(editing.level.brushes, from, along);
    if (index == null) return null;
    for (final handle in handles) {
      if (handle.kind == Piece.brush && handle.index == index) return handle;
    }
    return null;
  }

  // --- what the keys do ------------------------------------------------------

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final pressed = HardwareKeyboard.instance;
    final command = pressed.isMetaPressed || pressed.isControlPressed;
    final key = event.logicalKey;

    // **A key typed into a panel's text box is that box's.** The panels sit
    // inside this listener, so a letter typed into the outliner's filter or
    // an inspector field would otherwise also reach here — an R that raises
    // the selected brush while somebody types "torch". Only the palette's
    // and the save's shortcuts reach past a focused field, because those are
    // never text.
    final typing = FocusManager.instance.primaryFocus != _keyboard;
    // By the key's place as well as its letter: under a Russian layout the
    // key marked K types л, and ⌘K should still open the palette.
    final physical = event.physicalKey;
    if (event is KeyDownEvent &&
        command &&
        (key == LogicalKeyboardKey.keyK ||
            physical == PhysicalKeyboardKey.keyK ||
            (pressed.isShiftPressed &&
                (key == LogicalKeyboardKey.keyP ||
                    physical == PhysicalKeyboardKey.keyP)))) {
      unawaited(_openCommandPalette());
      return KeyEventResult.handled;
    }
    if (typing) return KeyEventResult.ignored;

    if (event is! KeyDownEvent) return _keys.handleKeyEvent(event);
    final editing = _editing;
    if (editing == null) return _keys.handleKeyEvent(event);

    // **Every key that changes the document goes through the history.** Not
    // ceremony: the history is what names a step, what keeps a whole gesture to
    // one entry in the stack, and what a tool server will drive this document
    // with. A keystroke that reached past it would be a change of a kind the
    // rest of the editor cannot see.
    final history = editing.history;

    if (command && key == LogicalKeyboardKey.keyZ) {
      // Shift-command-Z goes the other way, which is what every editor on this
      // platform does and what this one could not do at all.
      pressed.isShiftPressed ? _redo() : _undo();
      return KeyEventResult.handled;
    }
    if (command && key == LogicalKeyboardKey.keyD) {
      _duplicate();
      return KeyEventResult.handled;
    }
    if (command && key == LogicalKeyboardKey.keyS) {
      unawaited(_save(copy: pressed.isShiftPressed));
      return KeyEventResult.handled;
    }
    if (command && key == LogicalKeyboardKey.keyO) {
      unawaited(_chooseAndOpen());
      return KeyEventResult.handled;
    }

    // V steps the viewport through the materials' numbers — `P6`'s debug
    // views: albedo, normal, roughness and the rest, each the colour it is —
    // and back to the lit picture. Shift steps back.
    if (!command && key == LogicalKeyboardKey.keyV) {
      _stepDebugView(back: pressed.isShiftPressed);
      return KeyEventResult.handled;
    }

    // Backslash cuts the picture into panes, one more step each press: two
    // side by side, two stacked, four, and back to one.
    if (!command && key == LogicalKeyboardKey.backslash) {
      _stepLayout();
      return KeyEventResult.handled;
    }

    // X cuts the plan above the floor, so an indoor level's rooms show
    // through their ceiling; shift and alt move the cut up and down.
    if (!command && key == LogicalKeyboardKey.keyX) {
      _cut(
        by: pressed.isShiftPressed
            ? 1.0
            : pressed.isAltPressed
            ? -1.0
            : 0.0,
      );
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.escape) {
      _escape();
      return KeyEventResult.handled;
    }

    final step = editing.grid;
    switch (key) {
      case LogicalKeyboardKey.arrowLeft:
        history.run(MoveSelectionBy(Vector3(-step, 0.0, 0.0)));
      case LogicalKeyboardKey.arrowRight:
        history.run(MoveSelectionBy(Vector3(step, 0.0, 0.0)));
      case LogicalKeyboardKey.arrowUp:
        history.run(MoveSelectionBy(Vector3(0.0, 0.0, -step)));
      case LogicalKeyboardKey.arrowDown:
        history.run(MoveSelectionBy(Vector3(0.0, 0.0, step)));
      // **R and F as well as the page keys**, because on the keyboard this is
      // being used on, Page Up is Fn and an arrow — a two-handed way to say
      // "up" while the other hand is on the mouse. The page keys stay: a
      // desktop keyboard has them, and taking a binding away from somebody who
      // has learnt it is worse than having two.
      case LogicalKeyboardKey.pageUp:
      case LogicalKeyboardKey.keyR:
        history.run(MoveSelectionBy(Vector3(0.0, step, 0.0)));
      case LogicalKeyboardKey.pageDown:
      case LogicalKeyboardKey.keyF:
        history.run(MoveSelectionBy(Vector3(0.0, -step, 0.0)));
      // **The same two keys, and what they mean depends on what is selected.**
      // A brush has a size; a light has a strength and no size at all. Giving
      // each its own pair would be two more keys to learn for one idea, which
      // is "more of this, less of this".
      case LogicalKeyboardKey.minus:
        history.run(
          editing.kind == Piece.light
              ? const Brighten(0.8)
              : Resize(_along(-step)),
        );
      case LogicalKeyboardKey.equal:
        history.run(
          editing.kind == Piece.light
              ? const Brighten(1.25)
              : Resize(_along(step)),
        );
      case LogicalKeyboardKey.comma:
        history.run(const Turn(-math.pi / 8));
      case LogicalKeyboardKey.period:
        history.run(const Turn(math.pi / 8));
      case LogicalKeyboardKey.keyB:
        _toggleLamp();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyL:
        _addLight();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.digit1:
        _cubit.setAxis(EditorAxis.x);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.digit2:
        _cubit.setAxis(EditorAxis.y);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.digit3:
        _cubit.setAxis(EditorAxis.z);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyN:
        _addBrush();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.delete:
      case LogicalKeyboardKey.backspace:
        _delete();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyG:
        _stepGrid();
        return KeyEventResult.handled;
      // The terrain brush's size, while a terrain tool is in hand.
      case LogicalKeyboardKey.bracketLeft when _terrainTool != null:
        _sizeTerrainBrush(0.8);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.bracketRight when _terrainTool != null:
        _sizeTerrainBrush(1.25);
        return KeyEventResult.handled;
      default:
        return _keys.handleKeyEvent(event);
    }

    _placeMarker();
    // Named rather than silent: a key that appears to do nothing is a key
    // somebody decides is broken, and the commonest reason one does nothing
    // here is that it is asking about a brush nobody has picked yet.
    final at = editing.where;
    _changed(
      at == null
          ? 'nothing selected — click something first'
          : 'at ${_meters(at)}',
    );
    return KeyEventResult.handled;
  }

  Vector3 _along(double amount) => switch (_ready?.axis ?? EditorAxis.x) {
    EditorAxis.x => Vector3(amount, 0.0, 0.0),
    EditorAxis.y => Vector3(0.0, amount, 0.0),
    EditorAxis.z => Vector3(0.0, 0.0, amount),
  };

  static String _meters(Vector3 v) =>
      '${v.x.toStringAsFixed(2)}, '
      '${v.y.toStringAsFixed(2)}, ${v.z.toStringAsFixed(2)}';

  // --- what the keys, the toolbar and the palette all do --------------------
  //
  // One method each, so a key, a button and a row of the command palette are
  // three ways of reaching the same thing rather than three copies of it.

  /// Takes back the last change, and says which.
  ///
  /// **Named, now that a step knows what it is.** "undone" told somebody
  /// that a key had worked; "undone move by 0.25, 0, 0" tells them what it
  /// took back, which is the thing they were about to check by looking.
  void _undo() {
    final history = _editing?.history;
    if (history == null) return;
    final what = history.undoSays;
    _documentEvents.undo();
    _placeMarker();
    _changed(switch ((what, history.canUndo)) {
      (null, _) => 'nothing to undo',
      (final it?, true) => 'undone $it',
      (final it?, false) => 'undone $it — back to the start',
    });
  }

  void _redo() {
    final history = _editing?.history;
    if (history == null) return;
    final what = history.redoSays;
    _documentEvents.redo();
    _placeMarker();
    _changed(switch ((what, history.canRedo)) {
      (null, _) => 'nothing to redo',
      (final it?, true) => 'redone $it',
      (final it?, false) => 'redone $it — back to the front',
    });
  }

  /// The prefab commands, for the palette: made from the selection, then
  /// what can be done to the selected instance.
  ///
  /// **Through the history like every other edit**, so each is one step of
  /// undo with the command's own sentence as its name.
  List<PaletteCommand> _prefabCommands(Editing editing) {
    final instance = editing.instance;
    final hasOverrides = instance?.overrides.isNotEmpty ?? false;
    final entities = editing.selection.any(
      (Picked it) => it.kind == Piece.entity,
    );
    void run(EditorCommand command) {
      if (editing.history.run(command)) {
        _placeMarker();
        _changed('${command.says} — ${editing.says}');
      } else {
        _changed('could not ${command.says}');
      }
    }

    return <PaletteCommand>[
      PaletteCommand(
        id: 'prefab.create',
        title: 'Make a prefab of the selection',
        enabled: entities,
        run: () => run(CreatePrefab(_freshPrefabId(editing.level))),
      ),
      PaletteCommand(
        id: 'prefab.place',
        title: 'Place another of this prefab',
        enabled: instance != null,
        run: () {
          if (instance == null) return;
          run(
            PlacePrefab(
              instance.prefab,
              instance.entity.position.toVector3Relative(WorldPosition.origin) +
                  Vector3(editing.grid * 8, 0.0, 0.0),
              yaw: instance.entity.yaw,
            ),
          );
        },
      ),
      PaletteCommand(
        id: 'prefab.apply',
        title: "Apply this instance's overrides to its prefab",
        enabled: hasOverrides,
        run: () => run(const ApplyOverrides()),
      ),
      PaletteCommand(
        id: 'prefab.revert',
        title: 'Revert this instance to its prefab',
        enabled: hasOverrides,
        run: () => run(const RevertOverrides()),
      ),
      PaletteCommand(
        id: 'prefab.unpack',
        title: 'Unpack this instance',
        enabled: instance != null,
        run: () => run(const UnpackPrefab()),
      ),
    ];
  }

  /// The first of `prefab 1`, `prefab 2`… the level does not have yet.
  static String _freshPrefabId(Level level) => Iterable<String>.generate(
    level.prefabs.length + 1,
    (int i) => 'prefab ${i + 1}',
  ).firstWhere((String id) => !level.prefabs.containsKey(id));

  void _duplicate() {
    final editing = _editing;
    if (editing == null) return;
    editing.history.run(const Duplicate());
    _placeMarker();
    _changed('duplicated as ${editing.says}');
  }

  void _delete() {
    final editing = _editing;
    if (editing == null) return;
    final count = editing.selection.length;
    editing.history.run(const Delete());
    _placeMarker();
    _changed(count > 1 ? 'deleted $count' : 'deleted');
  }

  /// Six metres in front, which is far enough to be looked at and near
  /// enough to be flown to.
  void _addBrush() {
    final editing = _editing;
    if (editing == null) return;
    editing.history.run(AddBrush(_fly.position + _fly.forward * 6.0));
    _placeMarker();
    _changed('added brush ${editing.selected}');
  }

  /// Four metres in front, which is far enough to light a room and near
  /// enough to be the room somebody is standing in.
  void _addLight() {
    final editing = _editing;
    if (editing == null) return;
    editing.history.run(AddLevelLight(_fly.position + _fly.ground * 4.0));
    _placeMarker();
    _changed('added ${editing.says}');
  }

  void _toggleLamp() {
    final on = _cubit.toggleLamp();
    // The node stays in the scene either way; a lamp at nought is a lamp
    // off, and there is no add/remove pair to get out of step with _build.
    _lamp?.intensity = on ? _kLampIntensity : 0.0;
  }

  /// **Not a command, and not in the history.** How coarse the grid is is
  /// a setting of the editor rather than anything in the document: no
  /// brush moves when it changes, nothing is written when the file is
  /// saved, and an undo that put the grid back to a quarter of a metre
  /// would be an undo that appears to have done nothing at all.
  void _stepGrid() {
    final editing = _editing;
    if (editing == null) return;
    editing.grid = switch (editing.grid) {
      0.25 => 1.0,
      1.0 => 0.0,
      _ => 0.25,
    };
    _cubit.say(editing.grid == 0.0 ? 'off the grid' : 'grid ${editing.grid}m');
  }

  /// V steps the viewport through the materials' numbers — `P6`'s debug
  /// views: albedo, normal, roughness and the rest, each the colour it is —
  /// and back to the lit picture. Shift steps back.
  void _stepDebugView({bool back = false}) {
    final views = DebugView.values;
    final at = views.indexOf(_debugView);
    final step = back ? views.length - 1 : 1;
    setState(() => _debugView = views[(at + step) % views.length]);
    _cubit.say(
      _debugView == DebugView.off
          ? 'the lit picture'
          : 'showing ${_debugView.name} — V for the next, shift-V back',
    );
  }

  /// Escape puts the palette down, and then gives up the selection. Two
  /// meanings for one key in the order somebody wants them: the thing you
  /// most want to undo is the one you did last.
  void _escape() {
    if (_preview != null) {
      _endPreview();
    } else if (_ready?.placing != null) {
      _cubit.setPlacing(null);
    } else {
      _editing?.select(null, null);
      _placeMarker();
      _cubit.say('nothing selected');
    }
  }

  /// Selects what an outliner row names — or, with [add], adds it to the
  /// selection or takes it out — and shows it in the viewport.
  void _selectFromOutliner(Picked picked, {required bool add}) {
    final editing = _editing;
    if (editing == null) return;
    if (add) {
      editing.toggle(picked.kind, picked.index);
    } else {
      editing.select(picked.kind, picked.index);
    }
    _placeMarker();
    final count = editing.selection.length;
    _cubit.say(count > 1 ? '$count selected · ${editing.says}' : editing.says);
  }

  /// Flies the camera to [picked], selecting it.
  void _flyTo(Picked picked) {
    final editing = _editing;
    final where = editing?.whereOf(picked);
    if (editing == null || where == null) return;
    if (!editing.isSelected(picked.kind, picked.index)) {
      editing.select(picked.kind, picked.index);
      _placeMarker();
    }
    _fly.frame(where);
    _viewports.frameAll(where);
    _cubit.say('looking at ${editing.says}');
  }

  /// Keeps [frame] for the render-graph view, a few times a second.
  void _keepFrame(FrameInfo frame) {
    if (_frameShown != null && _frameSampled.elapsedMilliseconds < 250) return;
    _frameShown = frame.result;
    _frameSampled.reset();
  }

  /// Puts the panels as [next] says, and writes that down a moment later.
  void _arrange(DockArrangement next) {
    setState(() => _arrangement = next);
    _layoutWrite?.cancel();
    _layoutWrite = Timer(
      const Duration(milliseconds: 400),
      () => unawaited(_layoutMemory.write(_arrangement)),
    );
  }

  /// Opens the panel called [id] on its tab.
  void _showPanel(String id, EditorReady state) {
    for (final panel in _panels(state)) {
      if (panel.id == id) _arrange(_arrangement.shown(panel));
    }
  }

  Future<void> _openCommandPalette() async {
    final state = _ready;
    if (state == null || !mounted) return;
    await showCommandPalette(context, _commands(state));
    // The palette took the focus; the keys go back to the level.
    if (mounted) _keyboard.requestFocus();
  }

  /// Installs the compiled plugins again with the data plugins of the
  /// project at [root], when it is not the project they were installed for.
  ///
  /// **The editor installs the project's plugins**: the `.f3dplugin`
  /// documents under its `assets/plugins`, whose `editor:` sections hint
  /// its inspectors and whose entity kinds fill its palette, and their Wasm
  /// modules. **No build**: the released editor reads them as files, and
  /// [again] reads them afresh for the same project, so a plugin being
  /// written is installed again without a restart. A Dart plugin the
  /// project installs is said in the console with the commands that build
  /// an editor with it.
  Future<void> _installProjectPlugins(
    String? root, {
    bool again = false,
  }) async {
    if (root == null || (root == _pluginsRoot && !again)) return;
    final installed = await EditorPlugins.forProject(
      root,
      listFiles: editorDisk.filesUnder,
      readBytes: editorDisk.readBytes,
      plugins: widget.plugins,
      platform: kIsWeb ? 'web' : defaultTargetPlatform.name.toLowerCase(),
    );
    if (!mounted) return;
    if (again) {
      // The same document stays open: the old set hears it close, the
      // new one hears it open, and the screen shows what the new one brought.
      setState(() => _plugins = installed);
      _documentEvents.reinstall(installed);
    } else {
      _plugins = installed;
      _documentEvents.plugins = installed;
    }
    _pluginsRoot = root;
    _mainPanel = null;
    _sayPlugins();
  }

  /// What a plugin's panel is built with: the open document, the selection,
  /// and a command run through the history, as the inspector's edits are.
  EditorPanelContext _panelContext(BuildContext context, EditorReady state) {
    final editing = state.editing;
    return EditorPanelContext(
      context: context,
      document: jsonDecode(editing.write()) as Map<String, Object?>,
      path: editing.path,
      selection: <PanelSelection>[
        for (final picked in editing.selection)
          PanelSelection(piece: picked.kind.name, index: picked.index),
      ],
      run: (Map<String, Object?> json) {
        final command = _plugins.pieces.readCommand(json);
        if (command == null || !editing.history.run(command)) return false;
        _placeMarker();
        _changed('${command.name} — ${editing.says}');
        return true;
      },
      say: _cubit.say,
    );
  }

  /// Puts what the asset browser's [path] places six metres ahead of the
  /// camera, through the plugin entry that lists it.
  void _placeAsset(String path) {
    final editing = _editing;
    final entry = _plugins.pieces.assetEntryFor(path);
    final place = entry?.entry.place;
    if (editing == null || place == null) return;
    final command = place(
      AssetPlacement(
        path: path,
        at: (_fly.position + _fly.forward * 6.0).toWorldPosition(),
        level: editing.level,
      ),
    );
    if (command == null || !editing.history.run(command)) {
      _cubit.say('${entry!.name} placed nothing for $path');
      return;
    }
    _placeMarker();
    _changed('placed $path — ${editing.says}');
  }

  /// Says in the console which plugins are installed, and why none are when
  /// one refused to install.
  void _sayPlugins() {
    for (final note in _plugins.notes) {
      _cubit.log.add(note);
    }
    final refusal = _plugins.refusal;
    if (refusal != null) {
      _cubit.log.add('plugins: none installed — $refusal', error: true);
      return;
    }
    for (final status in _plugins.statuses) {
      _cubit.log.add('plugins: $status');
    }
  }

  /// The plugins' commands that need no arguments, for the palette: each
  /// name [EditorPieces] reads back from nothing but itself.
  ///
  /// **Through the history like the editor's own**, so a plugin's command is
  /// undone with ⌘Z and said on the bar as any other. A command that needs
  /// arguments reads as null here and is offered only to a tool that can
  /// give them.
  List<PaletteCommand> _pluginCommands(EditorReady state) {
    final pieces = _plugins.pieces;
    return <PaletteCommand>[
      for (final name in pieces.commandNames)
        if (!editorCommandNames.contains(name))
          if (pieces.readCommand(<String, Object?>{'command': name})
              case final DocumentCommand command)
            PaletteCommand(
              id: 'plugin.$name',
              title: pieces.descriptionOf(name) ?? name,
              run: () {
                if (state.editing.history.run(command)) {
                  _changed('$name — ${state.editing.says}');
                }
              },
            ),
    ];
  }

  /// Every command the editor has, for the palette.
  ///
  /// **Each one is a method a key or a button already calls**, listed with
  /// that key, so the palette is a way of finding the editor's commands and
  /// not a second set of them that could drift from the first.
  List<PaletteCommand> _commands(EditorReady state) {
    final editing = state.editing;
    final history = editing.history;
    final selected = editing.piece != null;
    return <PaletteCommand>[
      PaletteCommand(
        id: 'save',
        title: 'Save',
        shortcut: '⌘S',
        run: () => unawaited(_save()),
      ),
      PaletteCommand(
        id: 'saveCopy',
        title: 'Save a copy',
        shortcut: '⇧⌘S',
        run: () => unawaited(_save(copy: true)),
      ),
      PaletteCommand(
        id: 'open',
        title: 'Open a level',
        shortcut: '⌘O',
        run: () => unawaited(_chooseAndOpen()),
      ),
      PaletteCommand(
        id: 'reloadPlugins',
        title: 'Reload the project\'s plugins',
        enabled: state.assetRoot != null,
        run: () =>
            unawaited(_installProjectPlugins(state.assetRoot, again: true)),
      ),
      PaletteCommand(
        id: 'undo',
        title: history.undoSays == null ? 'Undo' : 'Undo ${history.undoSays}',
        shortcut: '⌘Z',
        enabled: history.canUndo,
        run: _undo,
      ),
      PaletteCommand(
        id: 'redo',
        title: history.redoSays == null ? 'Redo' : 'Redo ${history.redoSays}',
        shortcut: '⇧⌘Z',
        enabled: history.canRedo,
        run: _redo,
      ),
      PaletteCommand(
        id: 'duplicate',
        title: 'Duplicate the selection',
        shortcut: '⌘D',
        enabled: selected,
        run: _duplicate,
      ),
      PaletteCommand(
        id: 'delete',
        title: 'Delete the selection',
        shortcut: '⌫',
        enabled: selected,
        run: _delete,
      ),
      PaletteCommand(
        id: 'deselect',
        title: 'Select nothing',
        shortcut: 'Esc',
        enabled: selected,
        run: _escape,
      ),
      PaletteCommand(
        id: 'flyTo',
        title: 'Fly to the selection',
        enabled: selected,
        run: () {
          if ((editing.kind, editing.selected) case (
            final Piece kind,
            final int index,
          )) {
            _flyTo(Picked(kind: kind, index: index));
          }
        },
      ),
      PaletteCommand(
        id: 'addBrush',
        title: 'Add a brush',
        shortcut: 'N',
        run: _addBrush,
      ),
      PaletteCommand(
        id: 'addLight',
        title: 'Add a light',
        shortcut: 'L',
        run: _addLight,
      ),
      PaletteCommand(
        id: 'lamp',
        title: state.lampOn
            ? "Turn the editor's lamp off"
            : "Turn the editor's lamp on",
        shortcut: 'B',
        run: _toggleLamp,
      ),
      PaletteCommand(
        id: 'grid',
        title: 'Change the grid',
        shortcut: 'G',
        run: _stepGrid,
      ),
      PaletteCommand(
        id: 'debugView',
        title: 'Show the next debug view',
        shortcut: 'V',
        run: _stepDebugView,
      ),
      for (final axis in EditorAxis.values)
        PaletteCommand(
          id: 'axis.${axis.name}',
          title: 'Resize along ${axis.name}',
          shortcut: '${axis.index + 1}',
          run: () => _cubit.setAxis(axis),
        ),
      PaletteCommand(
        id: 'fewerLights',
        title: 'Fewer lights',
        enabled: editing.level.lights.isNotEmpty,
        run: () => unawaited(_fewerLights()),
      ),
      PaletteCommand(
        id: 'behaviours',
        title: 'Behaviours',
        run: () => unawaited(_behaviors()),
      ),
      PaletteCommand(
        id: 'cutscenes',
        title: 'Cutscenes',
        run: () => unawaited(_cutscenes()),
      ),
      ..._prefabCommands(editing),
      PaletteCommand(
        id: 'play',
        title: kStartsGames ? 'Play the project' : 'Play an attached game',
        run: () => unawaited(_play(state)),
      ),
      PaletteCommand(
        id: 'attach',
        title: 'Attach to a running game',
        run: () => unawaited(_attachToRunningGame()),
      ),
      PaletteCommand(
        id: 'playtest',
        title: 'Open a playtest report',
        run: () => unawaited(_openPlaytestReport()),
      ),
      PaletteCommand(
        id: 'run',
        title: 'Open a run (.f3drun)',
        run: () => unawaited(_openRunFromPanel()),
      ),
      ..._pluginCommands(state),
      for (final panel in _panels(state))
        PaletteCommand(
          id: 'show.${panel.id}',
          title: 'Show the ${panel.title} panel',
          run: () => _arrange(_arrangement.shown(panel)),
        ),
      PaletteCommand(
        id: 'layout.reset',
        title: 'Put the panels back where they started',
        run: () => _arrange(const DockArrangement()),
      ),
    ];
  }

  /// Asks which document to open, and opens it.
  ///
  /// **It refuses while there is unsaved work, rather than asking.** Closing
  /// the window puts three buttons up — see [_askBeforeLeaving] — because
  /// closing is a thing somebody meant to do and there is no way back from it.
  /// `⌘O` sits one key from `⌘P` and two from `⌘I`, gets pressed by mistake,
  /// and would throw an afternoon away between two keystrokes. A sentence in
  /// the bar and the level still on screen costs one `⌘S` and loses nothing.
  Future<void> _chooseAndOpen() async {
    if (_editing?.isDirty ?? false) {
      _cubit.say('unsaved changes — ⌘S first, or ⇧⌘S for a copy');
      return;
    }
    final path = await askForLevel();
    if (path == null || !mounted) return;
    await _openAt(path);
  }

  /// Writes the document back, or says why it will not.
  Future<void> _save({bool copy = false}) async {
    final editing = _editing;
    if (editing == null) return;

    if (!copy && !editing.canOverwrite) {
      _cubit.say(
        'written by ${editing.generatedBy} — '
        'shift-save writes a copy instead',
      );
      return;
    }

    final path = copy ? await _freePathBeside(editing.path) : editing.path;
    try {
      // Said before the document is made, so what a plugin changes as it
      // is saved is in what is written.
      _documentEvents.saving(to: path);
      // A copy of a generated document takes ownership of itself. One that
      // still named the generator would invite somebody to run it again, and
      // running it again is exactly what throws the work away.
      final document = editing.write(claiming: copy ? kAuthor : null);
      // Atomically on a desktop, as a download in a browser — see
      // `EditorDisk.writeDocument`, which also says which happened.
      final said = await editorDisk.writeDocument(path, document);
      await _saveMask(path, force: copy);
      editing.history.saved();
      _documentEvents.saved(to: path);
      _cubit.say(said);
      // `HR3`: the game this level is playing in takes it too. Not a copy:
      // the running game plays the original, not the file beside it.
      if (!copy) {
        final base = _written;
        _written = document;
        unawaited(_pushToRunningGame(document, base: base));
      }
    } catch (error) {
      _cubit.say('could not write $path: $error');
    }
  }

  /// Sends a saved level to the game [_run] plays, when it is running,
  /// whether this editor started it or attached to it, and says in the
  /// status strip what the game did with it.
  ///
  /// As a patch from [base], the document this save wrote over, when the
  /// game is playing that; whole when it is not.
  Future<void> _pushToRunningGame(String document, {String? base}) async {
    if (_run?.state.value case PlayRunning(:final vmService)) {
      try {
        final answer = await pushLevel(vmService, document, base: base);
        _cubit.say(describeLevelApplied(answer));
      } catch (error) {
        _cubit.say('saved, but the running game did not take it: $error');
      }
    }
  }

  /// Sets [fields] on [material] in the game [_run] has running, when one
  /// is. Nothing is sent, and nothing said, when no game is running: the
  /// panel edits the level either way.
  Future<void> _sendMaterial(
    String material,
    Map<String, Object?> fields,
  ) async {
    if (_run?.state.value case PlayRunning(:final vmService)) {
      final link = _gameMaterials;
      final GameMaterials game;
      if (link != null && link.vmService == vmService) {
        game = link;
      } else {
        unawaited(link?.dispose());
        game = _gameMaterials = GameMaterials(
          vmService,
          onError: (Object error) =>
              _cubit.say('the running game did not take the material: $error'),
        );
      }
      await game.set(material, fields);
    }
  }

  /// A name beside [path] that nothing is using yet.
  ///
  /// **It used to be one name.** Shift-save always wrote `foo.edited.json`, so
  /// a second shift-save overwrote the first copy without asking — and the
  /// whole reason shift-save exists is that the original is generated and must
  /// not be touched, which makes the copy the only version of that work there
  /// is.
  static Future<String> _freePathBeside(String path) async {
    final stem = path.endsWith('.json')
        ? path.substring(0, path.length - 5)
        : path;
    final suffix = path.endsWith('.json') ? '.json' : '';
    var candidate = '$stem.edited$suffix';
    // Two hundred is a number nobody reaches and a loop that always ends.
    for (var n = 2; n < 200; n++) {
      if (!editorDisk.exists(candidate)) return candidate;
      candidate = '$stem.edited.$n$suffix';
    }
    return candidate;
  }

  @override
  void dispose() {
    // A layout changed in the last moment before closing is still kept.
    if (_layoutWrite?.isActive ?? false) {
      unawaited(_layoutMemory.write(_arrangement));
    }
    _layoutWrite?.cancel();
    if (_viewportsWrite?.isActive ?? false) {
      unawaited(_layoutMemory.writeViewports(_viewports));
    }
    _viewportsWrite?.cancel();
    _liveMaterials.dispose();
    unawaited(_gameMaterials?.dispose());
    _documentEvents
      ..close()
      ..dispose();
    unawaited(_run?.close());
    _openRunChannel?.dispose();
    _shaders?.dispose();
    _ticker?.dispose();
    _keyboard.dispose();
    _pictureFocus.dispose();
    unawaited(_keys.close());
    unawaited(_cubit.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    // **Closing threw the work away without a word.** The editor has tracked
    // `isDirty` and rendered "— unsaved" in its bar since it was written, and
    // then let the window go on the first ask. Nothing in this repository used
    // `PopScope` at all, and this is the one screen that holds a document
    // nothing can regenerate.
    canPop: !(_editing?.isDirty ?? false),
    onPopInvokedWithResult: (bool didPop, Object? _) {
      if (didPop) return;
      unawaited(_askBeforeLeaving());
    },
    child: BlocProvider.value(
      value: _cubit,
      child: BlocBuilder<EditorCubit, EditorState>(
        bloc: _cubit,
        builder: (BuildContext context, EditorState state) => switch (state) {
          EditorFailed(:final error) => DidNotStart(
            error,
            // The editor's own colours: a tool sits beside other tools,
            // and black with grey text is a game's screen rather than an
            // application's.
            background: const Color(0xFF14161A),
            foreground: const Color(0xFFFF8A80),
          ),
          EditorChoosing() => EditorChooser(
            state: state,
            levelPath: kLevelPath,
            recent: _recent,
            onCreate: _create,
            onOpen: _openAt,
          ),
          EditorOpening() => const _Loading(),
          EditorReady() => _editorScreen(state),
        },
      ),
    ),
  );

  /// Runs the light optimizer, shows what it found, and applies it as one
  /// step of undo if asked to.
  ///
  /// Looked at from where players start, four ways round — or, in a level
  /// with no spawn, from where the editor's camera is now, the same four
  /// ways — since that is where the lighting has to hold up.
  Future<void> _fewerLights() async {
    final editing = _editing;
    if (editing == null) return;
    final spawned = defaultLightViews(editing.level);
    final views = spawned.isNotEmpty
        ? spawned
        : <LightView>[
            for (var turn = 0; turn < 4; turn++)
              LightView(
                from: _fly.position.clone(),
                at:
                    _fly.position +
                    Vector3(
                      -math.sin(turn * math.pi / 2.0),
                      0.0,
                      -math.cos(turn * math.pi / 2.0),
                    ),
              ),
          ];
    // The lights as the optimizer was asked about them. The search takes a
    // while and the editor stays live, so a light moved or added meanwhile
    // would be dropped by a set made from the old ones.
    String lightsNow() => jsonEncode(<Object?>[
      for (final light in editing.level.lights) light.toJson(),
    ]);
    final asked = lightsNow();
    _cubit.say('looking for lights to spare…');
    final plan = await planLights(editing.level, views);
    if (!mounted || editing != _editing) return;
    if (!await showLightPlan(context, plan) || !mounted) {
      _cubit.say('lights left as they were');
      return;
    }
    if (lightsNow() != asked) {
      _cubit.say('the lights changed while they were judged; ask again');
      return;
    }
    editing.history.run(SetLights(plan.after, why: plan.says));
    _placeMarker();
    _changed(plan.says);
  }

  /// The level's behaviour trees, written through the history.
  Future<void> _behaviors() async {
    final editing = _editing;
    if (editing == null || !mounted) return;
    if (await showBehaviours(context, editing) && mounted) {
      _changed('behaviours written');
    }
  }

  /// The level's cutscenes, written through the history, and previewed in
  /// the viewport from the dialog.
  Future<void> _cutscenes() async {
    final editing = _editing;
    if (editing == null || !mounted) return;
    final changed = await showCutscenes(
      context,
      editing,
      preview: (Sequence scene) {
        _projection = _camera.projection;
        _preview = CutscenePreview(scene);
        _previewed = 0.0;
      },
    );
    if (!mounted) return;
    if (changed) _changed('cutscenes written');
    if (_preview case final CutscenePreview preview) {
      _cubit.say(
        'previewing ${preview.seconds.toStringAsFixed(1)} s of camera — '
        'Esc stops it',
      );
    }
  }

  /// What the camera's projection was before a preview took it.
  Projection? _projection;

  /// Gives the view back to the fly camera, where it was before.
  void _endPreview() {
    _preview = null;
    if (_projection case final Projection projection) {
      _camera.projection = projection;
    }
    _projection = null;
    _cubit.say('preview over');
  }

  /// Asks what to do about unsaved work, and does it.
  ///
  /// Three answers rather than two, because "save" is the one a person
  /// actually wants and a dialog offering only "lose it" or "stay" makes them
  /// do the saving themselves and then close again.
  Future<void> _askBeforeLeaving() async {
    final editing = _editing;
    if (editing == null || !mounted) return;

    final choice = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('This level has unsaved changes'),
        content: Text(editing.path),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop('stay'),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop('discard'),
            child: const Text('Close without saving'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop('save'),
            child: const Text('Save and close'),
          ),
        ],
      ),
    );

    if (!mounted || choice == null || choice == 'stay') return;
    if (choice == 'save') {
      await _save();
      // Only if it actually landed: a save that could not write is not a
      // reason to close, and the bar has already said why.
      if (!mounted || editing.isDirty) return;
    }
    Navigator.of(context).maybePop();
  }

  /// Every docked panel — see `src/editor_panels.dart`.
  List<DockPanel> _panels(EditorReady state) => editorPanels(
    state: state,
    log: _cubit.log,
    game: _run,
    frame: _frameShown,
    onSelect: _selectFromOutliner,
    onFlyTo: _flyTo,
    onChanged: (String what) => _changed('$what — ${state.editing.says}'),
    onLive: _liveMaterials.push,
    pieces: _plugins.pieces,
    plugins: _plugins.panels,
    panelContext: (BuildContext context) => _panelContext(context, state),
    assets: AssetBrowser(
      root: state.assetRoot,
      files: state.assetRoot == null
          ? const <String>[]
          : editorDisk.filesUnder('${state.assetRoot}/assets'),
      pieces: _plugins.pieces,
      onPlace: _placeAsset,
    ),
  );

  /// The picture, or the plugin's main-screen panel chosen in its place,
  /// under a row of tabs when a plugin brought one.
  Widget _center(EditorReady state, Widget picture) {
    final panels = _plugins.panels.mainScreen;
    if (panels.isEmpty) return picture;
    final chosen = panels.where((p) => p.id == _mainPanel).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        MainScreenTabs(
          panels: panels,
          chosen: chosen?.id,
          onChoose: (String? id) => setState(() => _mainPanel = id),
        ),
        Expanded(
          child: chosen == null
              ? picture
              : Builder(
                  builder: (BuildContext context) =>
                      EditorPanels.build(chosen, _panelContext(context, state)),
                ),
        ),
      ],
    );
  }

  /// The document is open: the bar, the panels docked around the picture,
  /// and the legend.
  Widget _editorScreen(EditorReady state) {
    final renderer = _renderer;
    final scene = _scene;
    if (renderer == null || scene == null) return const _Loading();
    const light = Color(0xFFE6EAF0);

    return Scaffold(
      backgroundColor: const Color(0xFF14161A),
      body: Focus(
        focusNode: _keyboard,
        autofocus: true,
        onKeyEvent: _onKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            EditorBar(
              state: state,
              onFewerLights: () => unawaited(_fewerLights()),
              onBehaviours: () => unawaited(_behaviors()),
              onCutscenes: () => unawaited(_cutscenes()),
              actions: <Widget>[
                IconButton(
                  icon: const Icon(Icons.search, color: light),
                  tooltip: 'Commands (⌘K)',
                  onPressed: () => unawaited(_openCommandPalette()),
                ),
                // `HR5`: runs the project this level belongs to.
                IconButton(
                  icon: const Icon(Icons.play_circle_outline, color: light),
                  tooltip: kStartsGames
                      ? 'Play the project'
                      : 'Play — in a browser, attach to a running game',
                  onPressed: () => unawaited(_play(state)),
                ),
                // `rp-02`, and `HR5` without a process: attaches to a game
                // already running elsewhere, over the same VM service
                // channel DevTools uses, and plays it in the same panel.
                IconButton(
                  icon: const Icon(Icons.podcasts, color: light),
                  tooltip: 'Attach to a running game',
                  onPressed: _attachToRunningGame,
                ),
                // `ai-02`: a heatmap `ai-01` wrote to disk, read back and
                // drawn over the level's own footprint.
                IconButton(
                  icon: const Icon(Icons.grain, color: light),
                  tooltip: 'Open a playtest report',
                  onPressed: _openPlaytestReport,
                ),
                // `rp-04`: the same screen file association and the open
                // panel both land on.
                IconButton(
                  icon: const Icon(Icons.bug_report, color: light),
                  tooltip: 'Open a run (.f3drun)',
                  onPressed: _openRunFromPanel,
                ),
                IconButton(
                  icon: Icon(
                    Icons.terrain,
                    color: _terrainTool == null ? light : Colors.amberAccent,
                  ),
                  tooltip: switch (_terrainTool) {
                    null => 'Sculpt and paint the ground',
                    final tool => 'Terrain: ${tool.name} (click for the next)',
                  },
                  onPressed: _stepTerrainTool,
                ),
                if (_terrainTool == TerrainTool.paint)
                  IconButton(
                    icon: const Icon(Icons.layers_outlined, color: light),
                    tooltip: 'Paint layer $_paintLayer (click for the next)',
                    onPressed: _stepPaintLayer,
                  ),
                IconButton(
                  icon: const Icon(Icons.view_quilt_outlined, color: light),
                  tooltip: 'Split the view (\\)',
                  onPressed: _stepLayout,
                ),
                // `edu-01` and `HR4`: the step and material panels are tabs
                // of the right-hand side; these show them.
                IconButton(
                  icon: const Icon(Icons.view_list_outlined, color: light),
                  tooltip: 'Show the lesson step panel',
                  onPressed: () => _showPanel('steps', state),
                ),
                IconButton(
                  icon: const Icon(Icons.palette_outlined, color: light),
                  tooltip: 'Show the material panel',
                  onPressed: () => _showPanel('materials', state),
                ),
              ],
            ),
            Expanded(
              child: DockLayout(
                arrangement: _arrangement,
                onChanged: _arrange,
                panels: _panels(state),
                center: _center(state, _viewport(renderer, scene)),
              ),
            ),
            EditorLegend(state: state),
          ],
        ),
      ),
    );
  }

  /// The picture, and the pointer that edits it.
  Widget _viewport(Renderer renderer, Scene scene) => LayoutBuilder(
    builder: (BuildContext context, BoxConstraints constraints) {
      // The picture's own size, not the window's: a click is turned into a
      // ray through the viewport, which the docked panels now make smaller
      // than the window and move away from its corner.
      final size = constraints.biggest;
      // **Only the picture listens.** The panels used to sit inside this
      // listener, so a click on a palette row was also a click into the
      // level behind it — picking whatever happened to be under the panel,
      // or placing a second one of whatever the row had just picked up. A
      // scroll over the list flew the camera at the same time as scrolling.
      // Docked beside the picture, they are outside it altogether.
      return Listener(
        onPointerDown: (PointerDownEvent event) => _pointerDown(event, size),
        onPointerMove: (PointerMoveEvent event) => _pointerMove(event, size),
        onPointerUp: (PointerUpEvent event) => _pointerUp(event, size),
        onPointerSignal: (PointerSignalEvent event) =>
            _pointerSignal(event, size),
        child: PaneFrames(
          panes: <Rect>[
            for (final r in _viewports.layout.rects)
              Rect.fromLTWH(r.x, r.y, r.width, r.height),
          ],
          labels: <String>[
            for (final pane in _viewports.shown) PaneViews.labelOf(pane),
          ],
          active: _viewports.active,
          onLabelTap: _stepPaneAngle,
          // The engine's own view, over the editor's device, renderer and
          // scene, drawing one pane or several (`ViewSettings.views`). A
          // new level is a new scene, and a new view over it.
          child: Flutter3dView(
            key: ObjectKey(scene),
            scene: scene,
            camera: _camera,
            device: DeviceSettings(
              device: renderer.device,
              renderer: renderer,
              presenter: presentEditorFrame,
              fallbackBanner: false,
            ),
            // The level is placed where its document says; nothing moves
            // the origin under the author.
            loop: const LoopSettings(originShift: null),
            focusNode: _pictureFocus,
            onBeforeFrame: (EngineFrame _) => _beforeDraw(),
            // The editor sees what every frame was: the render-graph
            // view's passes and counts.
            onFrame: (EngineFrame frame) => _keepFrame(frame.frame),
            view: ViewSettings(
              views: _split ? _panes.shown(_viewports) : <CameraView>[_view],
              warmUp: false,
              settings: RenderSettings(
                // The engine has had an outline pass since before there
                // was anything to outline — its own doc says "typically
                // whatever picking last selected" — and this is the first
                // caller it has ever had.
                //
                // Beside the marker, whatever else is selected and has
                // a node of its own to outline — a mark, a model; a
                // brush is batched into its material's mesh and shows
                // as selected in the outliner only.
                highlighted: <SceneNode>[
                  ?_dressing?.marker,
                  ..._alsoSelectedNodes(),
                ],
                // The level's own decals and mirrors, as the game
                // draws them: an author placing one sees it.
                decals: DecalSettings(enabled: _decals),
                debugView: DebugViewSettings(view: _debugView),
                planarReflections: PlanarReflectionSettings(enabled: _mirrors),
                // **No shadows, and not for speed.** With them on this
                // editor flickers: the picture alternates between the
                // scene and a nearly black one, on a camera nobody is
                // touching.
                //
                // Two separate faults were behind that, and only one of
                // them is fixed. The first was the finished frame being
                // drawn into while the compositor still had it — see
                // `Renderer`'s finished-frame textures, which now come
                // back when the backend says the GPU is done rather than
                // after a guessed number of frames. Switching shadows
                // back on after that fix brought the flicker straight
                // back, so the second one is real and is somewhere in the
                // shadow path.
                //
                // What is known about it, so the next person starts here
                // rather than where this started:
                //
                //  * It needs the hardware backend. The same scene
                //    rendered ten times through `CpuDevice`, shadows and
                //    all, is byte for byte the same picture.
                //  * It needs a still camera, which is why no game shows
                //    it: a frame that differs from its neighbour by a
                //    millimetre of camera hides anything.
                //  * The tile scheduler is not redrawing anything —
                //    instrumented, zero tiles scheduled per frame in the
                //    steady state — so whatever changes is not the atlas
                //    being refreshed with different content.
                //  * Both atlases are `devicePrivate` and stored, so it
                //    is not tile memory losing its contents.
                //
                // An editor loses nothing by it. What it is for is where
                // things *are*: a shadow under a crate says nothing a
                // wireframe does not, and the crypt's own torches light
                // the rooms either way.
                shadows: const ShadowSettings(enabled: false),
              ),
            ),
          ),
        ),
      );
    },
  );

  /// Where the eye is for the frame about to be drawn: the cutscene being
  /// previewed, or the fly camera with the lamp beside it, and every pane
  /// placed round it.
  void _beforeDraw() {
    // The tick ends a preview that is over; a frame only reads it, so
    // nothing is said from inside a paint.
    if (_preview?.placeOn(_camera, _previewed) ?? false) return;
    _fly.placeOn(_camera);
    // The lamp travels with the eye rather than hanging where the last
    // rebuild happened to leave it.
    _lamp?.setPosition(_fly.position.x, _fly.position.y, _fly.position.z);
    _placePanes();
  }

  /// Whether the picture is cut into panes; see [PaneViews.isSplit].
  bool get _split => PaneViews.isSplit(_viewports);

  /// Points every shown pane's view where its pane looks.
  void _placePanes() {
    if (_split) _panes.place(_viewports, _camera);
  }

  /// Steps the layout of panes: one, two side by side, two stacked, four.
  /// A flat pane opened for the first time is centred where the fly camera
  /// is looking, so it shows the part of the level being worked on.
  void _stepLayout() {
    final before = _viewports.layout.paneCount;
    final layout = _viewports.stepLayout();
    if (before == 1 && layout.paneCount > 1) {
      _viewports.frameAll(_fly.position + _fly.forward * 8.0);
    }
    setState(() {});
    _rememberViewports();
    _cubit.say(
      layout.paneCount == 1
          ? 'one view'
          : '${layout.paneCount} views: '
                '${_viewports.shown.map((ViewportPane p) => p.angle.name).join(', ')}',
    );
  }

  /// Steps what pane [index] looks at, from its label.
  void _stepPaneAngle(int index) {
    final pane = _viewports.panes[index];
    pane.angle = pane.angle.next;
    setState(() {});
    _rememberViewports();
    _cubit.say('view ${index + 1}: ${pane.angle.name}');
  }

  /// The plan the cut keys act on: the active pane when it looks down, or
  /// else the first shown pane that does; null when no plan is shown.
  ViewportPane? get _plan {
    final shown = _viewports.shown;
    final active = shown[_viewports.active.clamp(0, shown.length - 1)];
    if (identical(active.angle, ViewAngle.top)) return active;
    for (final pane in shown) {
      if (identical(pane.angle, ViewAngle.top)) return pane;
    }
    return null;
  }

  /// X: cuts the plan at the fly camera's height — the eye of somebody
  /// standing in the room, which is where an architect cuts a plan — or
  /// takes the cut away. Shift-X and alt-X raise and lower it a metre.
  void _cut({double by = 0.0}) {
    final plan = _plan;
    if (plan == null) {
      _cubit.say('no plan to cut — \\ splits the view, a label turns a pane');
      return;
    }
    final cut = plan.cut;
    plan.cut = switch ((cut, by)) {
      (null, _) => (_fly.position.y * 4.0).roundToDouble() / 4.0,
      (_?, 0.0) => null,
      (final at?, _) => at + by,
    };
    setState(() {});
    _rememberViewports();
    _cubit.say(switch (plan.cut) {
      null => 'plan: whole',
      final at => 'plan: cut at ${at.toStringAsFixed(2)} m',
    });
  }

  // --- the ground ------------------------------------------------------------

  /// Steps the terrain tool: off, raise, lower, smooth, flatten, paint, off.
  ///
  /// A level with no ground is given one first — flat, at the floor, under
  /// where the camera is — as one step of undo, so the button does something
  /// on every level rather than saying no on most of them.
  void _stepTerrainTool() {
    final editing = _editing;
    if (editing == null) return;
    if (editing.level.heightfield == null) {
      const samples = 129;
      const cell = 1.0;
      final corner = _fly.position + _fly.ground * 16.0;
      editing.history.remember('add ground');
      // New ground is unpainted; the old map goes with the old ground, and
      // comes back with it on undo.
      editing.terrainLayers = null;
      editing.level = withHeightfield(
        editing.level,
        Heightfield(
          columns: samples,
          rows: samples,
          cellSize: cell,
          heights: Float32List(samples * samples),
          origin: WorldPosition(
            (corner.x - samples * cell / 2).roundToDouble(),
            0.0,
            (corner.z - samples * cell / 2).roundToDouble(),
          ),
        ),
      );
      _changed('added flat ground — the terrain tools work on it');
    }
    const tools = TerrainTool.values;
    final now = _terrainTool;
    final at = now == null ? -1 : tools.indexOf(now);
    final next = at + 1 < tools.length ? tools[at + 1] : null;
    setState(() => _terrainTool = next);
    if (next == null) {
      _cubit.say('terrain: off');
      return;
    }
    final layer = identical(next, TerrainTool.paint)
        ? ' layer $_paintLayer'
        : '';
    _cubit.say(
      'terrain: ${next.name}$layer — drag over the ground; [ and ] size the '
      'brush (${_terrainBrush.radius.toStringAsFixed(1)} m)',
    );
  }

  /// Steps the layer [TerrainTool.paint] lays on, nought to three.
  void _stepPaintLayer() {
    setState(() => _paintLayer = (_paintLayer + 1) % 4);
    _cubit.say('painting layer $_paintLayer');
  }

  /// Makes the terrain brush [factor] times as wide.
  void _sizeTerrainBrush(double factor) {
    _terrainBrush = _terrainBrush.copyWith(
      radius: (_terrainBrush.radius * factor).clamp(0.5, 64.0),
    );
    _cubit.say('terrain brush: ${_terrainBrush.radius.toStringAsFixed(1)} m');
  }

  /// Starts a stroke of the terrain tool in hand where a press at [at] meets
  /// the ground; false, having started nothing, when no tool is in hand or
  /// the press is off the ground.
  bool _beginTerrainStroke(Offset at, Size size) {
    final tool = _terrainTool;
    final editing = _editing;
    final ground = editing?.level.heightfield;
    if (tool == null || editing == null || ground == null) return false;
    final PaneRay(:from, :along) = _ray(at, size);
    final hit = TerrainPicking.hit(ground, from, along);
    if (hit == null) return false;
    if (tool.sculpts) {
      final stroke = TerrainStroke.begin(editing, tool, _terrainBrush);
      if (stroke == null) return false;
      _stroke = stroke;
    } else {
      final paint = TerrainPaintStroke.begin(
        editing,
        _paintLayer,
        _terrainBrush,
      );
      if (paint == null) return false;
      _paint = paint;
    }
    _dabClock
      ..reset()
      ..start();
    _dabAt(hit, 0.05);
    return true;
  }

  /// One dab where the pointer at [at] meets the ground now.
  void _terrainDab(Offset at, Size size) {
    final ground = _stroke?.field ?? _editing?.level.heightfield;
    if (ground == null) return;
    final PaneRay(:from, :along) = _ray(at, size);
    final hit = TerrainPicking.hit(ground, from, along);
    if (hit == null) return;
    final seconds = (_dabClock.elapsedMicroseconds / 1e6).clamp(0.0, 0.1);
    _dabClock.reset();
    // Four brushes' strength a second.
    _dabAt(hit, seconds * 4.0);
  }

  void _dabAt(Vector3 hit, double scale) {
    final stroke = _stroke;
    if (stroke != null) {
      if (stroke.dab(hit.x, hit.z, scale: scale)) {
        _terrain?.heightsChanged(stroke.field);
      }
      return;
    }
    final paint = _paint;
    if (paint != null && paint.dab(hit.x, hit.z, scale: scale)) {
      _terrain?.maskChanged(paint.mask);
    }
  }

  /// Ends the stroke: a sculpt or a stroke of paint becomes one step of
  /// undo, and the scene is built again from the document. The splat map is
  /// written beside the level when the level is saved.
  void _endTerrainStroke() {
    final stroke = _stroke;
    final paint = _paint;
    _stroke = null;
    _paint = null;
    _dabClock.stop();
    if (stroke != null && stroke.finish()) {
      _changed(stroke.says);
      return;
    }
    if (paint != null && paint.finish()) {
      _changed('${paint.says} — written beside the level on save');
    }
  }

  /// The splat map at [path], or null when there is none or it cannot be
  /// read.
  Future<TerrainLayerMask?> _readMask(String path) async {
    if (!editorDisk.exists(path)) return null;
    try {
      return TerrainLayerMask.fromPng(await editorDisk.readBytes(path));
    } catch (error) {
      _cubit.say('could not read the ground\'s layers at $path: $error');
      return null;
    }
  }

  /// Writes the splat map where the ground of the level saved at
  /// [levelPath] names it, when it is another map than the one last read or
  /// written, or when [force]d for a copy.
  Future<void> _saveMask(String levelPath, {bool force = false}) async {
    final editing = _editing;
    final mask = editing?.terrainLayers;
    if (editing == null || mask == null) return;
    if (identical(mask, _maskWritten) && !force) return;
    final path = TerrainLayerMask.pathFor(levelPath, editing.level.heightfield);
    final slash = path.lastIndexOf('/');
    // Through the disk's own writer of files under a folder, which every
    // disk has — the desktop's, the browser's and the tests' in memory.
    await editorDisk.writeProject(
      slash < 0 ? '.' : path.substring(0, slash),
      <String, Uint8List>{path.substring(slash + 1): mask.toPng()},
    );
    _maskWritten = mask;
  }

  /// The drawn nodes standing for what is selected beside the primary.
  Iterable<SceneNode> _alsoSelectedNodes() {
    final editing = _editing;
    final dressing = _dressing;
    if (editing == null || dressing == null || editing.selection.length < 2) {
      return const <SceneNode>[];
    }
    final primary = (kind: editing.kind, index: editing.selected);
    return <SceneNode>[
      for (final MapEntry(key: node, value: handle) in dressing.owners.entries)
        if (editing.isSelected(handle.kind, handle.index) &&
            (kind: handle.kind, index: handle.index) != primary)
          node,
    ];
  }

  /// Opens `ai-02`'s own screen — the report itself is opened from inside
  /// it, since that is where the file picker and the "no report open" state
  /// already live. The open level's digest goes with it, for N7's heatmap of
  /// players' runs of exactly this document.
  Future<void> _openPlaytestReport() async {
    final levelHash = _editing?.level.digestHex;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PlaytestReportScreen(levelHash: levelHash),
      ),
    );
  }

  /// `rp-04`: opens a `.f3drun` at [path] — from `OpenRunChannel` (a
  /// double-click in Finder) or from [_openRunFromPanel]'s own dialogue.
  /// Not a scrubber: see `RunInfoScreen`'s own doc comment for why this
  /// editor says what the file claims rather than replaying it.
  Future<void> _openRunAt(String path) async {
    final Demo run;
    try {
      run = parseRunFile(await editorDisk.readText(path));
    } on DemoFormatException catch (error) {
      if (!mounted) return;
      _changed('could not read $path as a run: ${error.message}');
      return;
    } on FormatException catch (error) {
      if (!mounted) return;
      _changed('could not read $path as a run: $error');
      return;
    }
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => RunInfoScreen(run: run, sourceDescription: path),
      ),
    );
  }

  Future<void> _openRunFromPanel() async {
    const runFiles = XTypeGroup(
      label: 'flutter3d runs',
      extensions: <String>['f3drun'],
    );
    final path = await editorDisk.choose(runFiles);
    if (path == null || !mounted) return;
    await _openRunAt(path);
  }

  /// Opens the play panel on the project [state]'s level belongs to,
  /// starting a run of it when none is going — or, where no game can be
  /// started, says how to play instead. See `src/play/play_launch.dart`.
  Future<void> _play(EditorReady state) async {
    final path = state.editing.path;
    if (whyCannotPlay(path) case final String why) {
      _changed(why);
      return;
    }
    final run = gameFor(path, _run);
    if (!identical(run, _run)) {
      unawaited(_run?.close());
      _run = run;
    }
    _documentEvents.watch(run);
    if (run.state.value case PlayIdle() || PlayStopped()) {
      unawaited(run.start());
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PlayScreen(
          session: run,
          onTimeline: _openTimeline,
          picker: devicePickerFor(run),
        ),
      ),
    );
  }

  /// Attaches to the game at [uri] and opens the play panel on it: its
  /// console, hot reload and restart, timeline, and every save sent to it.
  ///
  /// **Refused while a game this editor started is running.** The editor
  /// plays one game at a time, and replacing that run would stop a game
  /// somebody is in the middle of; they stop it first, in its own panel.
  Future<void> _attach(String uri) async {
    final session = switch (_run) {
      final AttachedRun same when same.vmService == uri => same,
      final PlayedGame owned
          when owned.ownsTheGame && owned.state.value is! PlayStopped =>
        null,
      final other => () {
        unawaited(other?.close());
        return _run = AttachedRun(uri);
      }(),
    };
    if (session == null) {
      _changed(
        'a game started here is still running: stop it in the Play panel '
        'before attaching to another',
      );
      return;
    }
    _documentEvents.watch(session);
    if (session.state.value case PlayIdle() || PlayStopped()) {
      unawaited(session.start());
    }
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PlayScreen(session: session, onTimeline: _openTimeline),
      ),
    );
  }

  Future<void> _openTimeline(String uri) async {
    final TimelineClient client;
    try {
      client = await VmServiceTimelineClient.connect(uri);
    } catch (error) {
      if (!mounted) return;
      _changed('could not attach: $error');
      return;
    }
    if (!mounted) {
      await client.dispose();
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => TimelineAttachScreen(client: client),
      ),
    );
    await client.dispose();
  }

  Future<void> _attachToRunningGame() async {
    final controller = TextEditingController(text: 'http://127.0.0.1:8181/');
    final uri = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Attach to a running game'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            TextField(
              controller: controller,
              decoration: const InputDecoration(
                labelText: 'VM service URI',
                hintText: 'printed by the running game on startup',
              ),
              autofocus: true,
              onSubmitted: (String value) => Navigator.of(context).pop(value),
            ),
            if (attachNote(Uri.base, web: kIsWeb) case final String note) ...[
              const SizedBox(height: 12),
              Text(note),
            ],
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Connect'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (uri == null || uri.trim().isEmpty || !mounted) return;
    await _attach(uri.trim());
  }
}

/// Shown while the device is opening and while a document is being read —
/// nothing has gone wrong, there is simply nothing to draw yet.
final class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const Scaffold(
    backgroundColor: Color(0xFF14161A),
    body: Center(child: CircularProgressIndicator()),
  );
}
