part of 'river_game.dart';

/// Which of the river's heavier looks are drawn: the jet's contrails, the
/// shockwave a hit throws across the picture, and the mist lying in the
/// canyon.
///
/// **Looks, and nothing else.** Each reads where the jet and the hits are
/// and writes only to the picture; none decides anything the run does, so a
/// game with every look on flies exactly as one with none.
///
/// [none] is the default until the player's settings are read: each look
/// costs a pass or a march a frame. Then [chosen] picks them, the player's
/// switch ([RiverSettingKeys.looks]) or, on `auto`, their quality preset
/// ([forQuality]).
final class RiverLooks {
  /// The looks named on, the rest off.
  const RiverLooks({
    this.trails = false,
    this.shockwaves = false,
    this.mist = false,
  });

  /// The looks [quality] draws now: the contrails as
  /// [GameEffect.ribbonTrails], the rings as [GameEffect.shockwave] (off
  /// under reduced motion too) and the mist as [GameEffect.fogVolumes].
  factory RiverLooks.forQuality(GameQuality quality) => RiverLooks(
    trails: quality.allows(GameEffect.ribbonTrails),
    shockwaves: quality.allows(GameEffect.shockwave),
    mist: quality.allows(GameEffect.fogVolumes),
  );

  /// The looks for [choice]: `on` every one, `off` none, and anything else,
  /// `auto`, what [quality] draws ([forQuality]).
  factory RiverLooks.forChoice(String choice, GameQuality quality) =>
      switch (choice) {
        'on' => full,
        'off' => none,
        _ => RiverLooks.forQuality(quality),
      };

  /// The looks the player chose in [settings], at [quality] on `auto`.
  factory RiverLooks.chosen(GameSettings settings, GameQuality quality) =>
      RiverLooks.forChoice(settings.valueOf(RiverSettingKeys.looks), quality);

  /// The player's preset as the river draws it: the standard rows, and only
  /// the three effects its looks are, so auto gives up the rings, then the
  /// mist, then the contrails before it shrinks the picture, and spends no
  /// late frames giving up effects the river never draws.
  static final GameQualityTable qualityTable = GameQualityTable(
    rows: GameQualityTable.standard.rows,
    effects: const <GameEffect>[
      GameEffect.shockwave,
      GameEffect.fogVolumes,
      GameEffect.ribbonTrails,
    ],
  );

  /// No look beyond the game's own.
  static const RiverLooks none = RiverLooks();

  /// Every look.
  static const RiverLooks full = RiverLooks(
    trails: true,
    shockwaves: true,
    mist: true,
  );

  /// Contrails off the jet's wingtips: two ribbons, rewritten each frame.
  final bool trails;

  /// A ring bending the picture round every hit, drawn as a pass over the
  /// finished frame on the frames one is running.
  final bool shockwaves;

  /// Banks of mist on the river, streamed round the jet a cell at a time
  /// and marched by the volumetric fog.
  final bool mist;

  @override
  bool operator ==(Object other) =>
      other is RiverLooks &&
      other.trails == trails &&
      other.shockwaves == shockwaves &&
      other.mist == mist;

  @override
  int get hashCode => Object.hash(trails, shockwaves, mist);

  @override
  String toString() =>
      'RiverLooks(trails: $trails, shockwaves: $shockwaves, mist: $mist)';
}

/// The settings this game reads, under `river.`.
abstract final class RiverSettingKeys {
  /// Which heavier looks are drawn: `auto` (as the quality preset draws
  /// them), `on` or `off`.
  static const SettingKey<String> looks = SettingKey<String>(
    'river.looks',
    fallback: 'auto',
  );

  /// The choices [looks] takes, in the order the settings row offers them.
  static const List<String> looksChoices = <String>['auto', 'on', 'off'];
}

/// One bank of mist, as the grid that streams them holds it.
final class MistBank {
  MistBank._(this.node);

  /// The volume, in the scene while the bank is built.
  final FogVolumeNode node;
}

/// The shockwave a hit sends across the picture, hosted on the river's own
/// renderer.
///
/// **The addon is a view plugin**, and a `Flutter3dView` installs one into
/// the renderer it opens. The river is drawn by the Flame host instead, so
/// this installs it there: [install], once the host hands the game its
/// renderer, with the run-time shaders that build the ring's stage for the
/// device. A device that cannot build it has the reason in [status], and
/// rings spawned on it go nowhere.
final class RiverShockwaves {
  /// Rings drawn with [addon].
  RiverShockwaves([ShockwaveAddon? addon]) : addon = addon ?? ShockwaveAddon();

  /// The addon rings are spawned on.
  final ShockwaveAddon addon;

  RuntimeShaders? _shaders;

  /// Whether the ring's step could not be built, and why: null once it was,
  /// and before [install] has run.
  String? get status => _shaders?.statuses[shockwaveStepName];

  /// The run-time shaders the stage is built with, once installed, for a
  /// test to wait on.
  RuntimeShaders? get shaders => _shaders;

  /// Installs the ring's step into [renderer], drawing on [device], under
  /// [loop]'s plugins' rules: once a renderer, and again on the next one
  /// when the river is opened afresh on a new device.
  void install({
    required Renderer renderer,
    required GraphicsDevice device,
    required EngineLoop loop,
    AssetBundle? bundle,
  }) {
    // The rings of the last renderer are not this one's to draw.
    addon.clear();
    final assets = bundle ?? rootBundle;
    final shaders = _shaders = RuntimeShaders(
      backend: device.backendId,
      loadShaders: device.loadShaders,
      addMaterials: renderer.renderSteps.addMaterials,
      // On Impeller the stage is the one the build compiled from
      // flutter3d_post's assets; elsewhere it is built from its source.
      prebuilt: (String stage) async {
        try {
          return await assets.load(pluginMaterialAssetFor(stage));
        } on Object {
          return null;
        }
      },
    );
    PluginManager(
      loop: loop,
      events: loop.events,
      registries: <PluginRegistry>[renderer.renderSteps, shaders],
      backend: device.backendId,
    ).installAll(<Flutter3dPlugin>[addon]);
  }

  /// A ring from [screen], in logical pixels on a canvas of [canvas], as
  /// strong as [strength] picture heights at its crest.
  void spawn(Vector2 screen, Vector2 canvas, {double strength = 0.03}) {
    if (canvas.x <= 0.0 || canvas.y <= 0.0) return;
    addon.spawn(
      Shockwave(
        x: screen.x / canvas.x,
        y: screen.y / canvas.y,
        strength: strength,
      ),
    );
  }
}

/// The river's heavier looks ([RiverLooks]), built with the river and kept
/// up once a frame.
extension RiverGameLooks on RiverGame {
  /// The contrails' life, seconds: long enough to read as a streak up the
  /// river behind a jet at cruise.
  static const double trailLife = 0.7;

  /// How far out from the jet's middle each contrail leaves, in metres.
  static const double trailSpan = 0.95;

  /// The side of a cell of mist, in metres along the river and across it.
  static const double mistCell = 30.0;

  /// How far round the point ahead of the jet the mist is built, in metres.
  static const double mistRadius = 26.0;

  /// How far ahead of the jet that point is, in metres up the river.
  static const double mistAhead = 22.0;

  /// The volumetric fog the mist is marched by: no fog of its own in the
  /// air, the volumes alone, out past the farthest bank built.
  static const VolumetricFogSettings mistMarch = VolumetricFogSettings(
    enabled: true,
    density: 0.0,
    steps: 32,
    distance: 90.0,
  );

  /// Builds the looks [RiverGame.looks] names: the contrails into the scene
  /// now, the mist round the jet as it flies.
  void _buildLooks(GraphicsDevice device, Scene scene) {
    if (looks.trails) _buildTrails(device, scene);
  }

  void _buildTrails(GraphicsDevice device, Scene scene) {
    final material = RibbonTrail.material(additive: true, name: 'contrail');
    for (final side in const <String>['left', 'right']) {
      final node = RibbonTrailNode(
        device: device,
        trail: RibbonTrail(
          capacity: 48,
          lifetimeSeconds: trailLife,
          width: 0.18,
          spacing: 0.6,
          color: const LinearColor(0.9, 0.95, 1.0, 0.55),
        ),
        material: material,
        name: 'contrail $side',
      );
      trails.add(node);
      scene.add(node);
    }
  }

  /// The contrails out of the scene, their buffers let go after the frames
  /// still drawing them.
  void _dropTrails() {
    for (final node in trails) {
      node.removeFromParent();
      _release(node.mesh as DeviceMesh);
    }
    trails.clear();
  }

  /// What [RiverGame.looks] changing from [was] does: the contrails built
  /// or taken away, the rings' step installed the first time they are
  /// wanted (and any running cleared when they are not), and the mist let
  /// go when it is turned off. Before the river is built only the rings
  /// are acted on; the build makes the rest.
  void _changeLooks(RiverLooks was) {
    if (built && looks.trails != was.trails) {
      looks.trails ? _buildTrails(_device, _scene) : _dropTrails();
    }
    if (built && was.mist && !looks.mist) mist.clear();
    final drawing = renderer;
    if (looks.shockwaves && _shockwaves == null && drawing != null) {
      _installShockwaves(drawing);
    }
    if (!looks.shockwaves) _shockwaves?.addon.clear();
  }

  /// Installs the rings' step into [drawing], making the rings the first
  /// time.
  void _installShockwaves(Renderer drawing) =>
      (_shockwaves ??= RiverShockwaves()).install(
        renderer: drawing,
        device: device,
        loop: engineLoop,
      );

  /// What a frame of the looks does once the run has stepped: the contrails
  /// follow the wingtips while the jet flies, and the mist is streamed round
  /// where the jet is going.
  void _showLooks(double dt) {
    if (trails.isNotEmpty) {
      final eye = camera3d.readScenePosition();
      final flying = phase == Phase.flying;
      final at = jet.scenePosition;
      for (final (i, node) in trails.indexed) {
        if (flying) {
          final side = i == 0 ? -1.0 : 1.0;
          node.trail.moveTo(Vector3(at.x + side * trailSpan, at.y, at.z + 0.4));
        }
        node.update(dt, eye);
      }
    }
    _streamMist();
  }

  /// Keeps the cells of mist round the point [mistAhead] up the river from
  /// the jet built, and lets the rest go: at most [FogVolumeNode.maxDrawn],
  /// which is all one frame draws.
  void _streamMist() {
    if (!looks.mist) return;
    final at = jet.scenePosition;
    mist.coverAround(
      at.x,
      at.z - mistAhead,
      cellSize: mistCell,
      radius: mistRadius,
      budget: 2,
    );
  }

  /// The bank of mist at the request's cell: lying on the water somewhere in
  /// it, as wide and long as most of the cell, or nothing where the cell's
  /// own seed says there is none. The same every time the cell is built.
  MistBank? _buildMist(ChunkGridBuild request) {
    final ChunkCell(:x, :z) = request.cell;
    final random = GameRandom(x * 92821 + z * 68917 + 5);
    if (random.nextDouble() > 0.7) return null;
    final node =
        FogVolumeNode(
            density: 0.06 + random.nextDouble() * 0.06,
            color: const LinearColor(0.82, 0.88, 0.95),
            edge: 0.6,
            name: 'mist $x,$z',
          )
          ..setPosition(
            (x + 0.3 + random.nextDouble() * 0.4) * mistCell,
            1.2,
            (z + 0.3 + random.nextDouble() * 0.4) * mistCell,
          )
          ..setScale(
            mistCell * (0.6 + random.nextDouble() * 0.3),
            2.8,
            mistCell * (0.6 + random.nextDouble() * 0.3),
          );
    _scene.add(node);
    return MistBank._(node);
  }

  void _dropMist(ChunkGridDrop<MistBank?> dropped) =>
      dropped.chunk?.node.removeFromParent();

  /// The contrails let go: a new jet does not trail the last one's.
  void _clearLooks() {
    for (final node in trails) {
      node.trail.clear();
    }
  }

  /// A ring across the picture from where [at] is drawn, as strong as
  /// [strength] picture heights at its crest; nothing without the look,
  /// while the preset turns rings off, or with [at] behind the camera.
  void _shockwaveAt(Vector3 at, {double strength = 0.03}) {
    final rings = shockwaves;
    if (rings == null || !looks.shockwaves || !shockwavesAllowed()) return;
    final screen = projector.toScreen(at);
    if (screen == null) return;
    rings.spawn(screen, size, strength: strength);
  }
}
