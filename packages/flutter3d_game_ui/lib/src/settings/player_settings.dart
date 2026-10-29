import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:flutter/widgets.dart';
import 'package:flutter3d_game/flutter3d_game.dart';

import '../access/gameplay_captions.dart';
import 'settings_overlay.dart';
import 'settings_sections.dart';

/// What a player chose, kept and drawn, for a game that has no settings of
/// its own — since 1.0.0-rc.3.
///
/// **The parts every game owes a player, in one place**: the settings file
/// and the panel's controller, the quality preset ([quality], whose
/// `adaptive` the view draws with), the colour-vision correction and the
/// high-contrast look on every frame ([drawn]), and the captions of what the
/// game says aloud ([captions], shown by [overlays] while the player has them
/// on). A game with a panel of its own already holds each of these and
/// does not need this; a small game that held none gets them all with a
/// handful of calls:
///
/// ```dart
/// late final PlayerSettings _player =
///     PlayerSettings(appName: 'valley', phone: isPhone, onChanged: rebuild);
///
/// void initState() { super.initState(); _player.load(); }
/// void didChangeDependencies() {
///   super.didChangeDependencies();
///   _player.useSystem(Accommodations.of(context));
/// }
/// // onCreated: (engine) => _player.useDevice(engine.device)
/// // view: ViewSettings(settings: _player.drawn(look),
/// //     quality: _player.quality.adaptive)
/// // children: [..., ..._player.overlays()]
/// ```
///
/// **A look, never the simulation.** Nothing here is read by a step.
final class PlayerSettings {
  /// The settings of [appName], kept in [storage] (the platform's own when
  /// null), for a game on a [phone] or not, its effects placed by [table]
  /// (the standard one when null); [onChanged] is told after every change
  /// the player makes and every effect [quality] gives up for room or
  /// brings back, which is when the game builds again, and [onIssue] what
  /// the file could not read (printed when null).
  PlayerSettings({
    required String appName,
    Storage? storage,
    required this.phone,
    GameQualityTable? table,
    this.onChanged,
    IssueSink? onIssue,
  }) : file = SettingsFile(
         appName: appName,
         storage: storage,
         onIssue: onIssue,
       ),
       quality = GameQuality.of(
         const GameSettings(),
         const Accommodations(),
         phone: phone,
         table: table,
         onEffectsChanged: (_) => _tellAfterFrame(onChanged),
       ) {
    _panel = GameSettingsController(
      settings: _settings,
      file: file,
      apply: _apply,
    );
  }

  /// Whether the game runs on a phone, whose quality default is medium.
  final bool phone;

  /// Where the settings are kept.
  final SettingsFile file;

  /// The panel's controller: each change written to [file] and applied.
  GameSettingsController get panel => _panel;
  late final GameSettingsController _panel;

  /// How much the game draws, from the player's preset.
  final GameQuality quality;

  /// What the game says aloud, as captions: hand it to `SpokenEvents`'
  /// `captions:`, which also takes each line down when its hold is over.
  final CaptionLog captions = CaptionLog();

  /// Told after every change the player makes.
  final void Function()? onChanged;

  /// [told], now or after the frame being drawn.
  ///
  /// An effect is given up for room in the middle of a frame: the view
  /// times the frame it just drew and the host's build runs inside layout.
  /// A game's [onChanged] builds again, and asking for a build there is
  /// refused ("setState() called during build"), so a change that arrives
  /// while the frame's callbacks run is told once the frame is done.
  static void _tellAfterFrame(void Function()? told) {
    if (told == null) return;
    final binding = SchedulerBinding.instance;
    if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      binding.addPostFrameCallback((_) => told());
    } else {
      told();
    }
  }

  GameSettings _settings = const GameSettings();
  Accommodations _system = const Accommodations();
  ColorVisionLook? _vision;

  /// What the player chose, as it is now.
  GameSettings get settings => _settings;

  /// Whether the player has captions on.
  bool get showsCaptions => _settings.valueOf(GameSettingKeys.captions);

  /// Reads what the player chose last time into [panel]; until it has read,
  /// the game draws with the defaults. Never throws: a file that will not
  /// read is the defaults and an issue.
  Future<void> load() async {
    final read = await file.read();
    if (_disposed) return;
    panel.update((_) => read);
  }

  /// Takes what the system says about the player (reduced motion, more
  /// contrast) as the fallback of their own settings: called from
  /// `didChangeDependencies`, with `Accommodations.of(context)`.
  void useSystem(Accommodations system) {
    _system = system;
    quality.update(_settings, _system, phone: phone);
  }

  /// Makes the colour-vision tables on [device], the one the view draws on:
  /// called once it is open.
  void useDevice(GraphicsDevice device) => _vision = ColorVisionLook(device);

  /// [frame] as this player sees it: their colour vision, once [useDevice]
  /// has been called, and the high-contrast look, from the settings with the
  /// system's answer as the fallback.
  RenderSettings drawn(RenderSettings frame) => switch (_vision) {
    final ColorVisionLook vision => vision.applyTo(frame, _settings, _system),
    null => frame.copyWith(
      highContrast: highContrastOf(
        _settings,
        _system,
        base: frame.highContrast,
      ),
    ),
  };

  /// What goes over the game: the captions while the player has them on,
  /// and the settings gear with its panel of the accessibility rows, the
  /// quality preset and [extra] — the game's own sections, after them.
  /// [opening] runs as the panel opens: a game lets go of the keys there.
  List<Widget> overlays({
    List<SettingsSection> extra = const <SettingsSection>[],
    void Function()? opening,
  }) => <Widget>[
    if (showsCaptions) GameplayCaptions(log: captions),
    SettingsOverlay(
      settings: panel,
      sections: <SettingsSection>[
        const AccessibilitySection(),
        QualitySection(phone: phone),
        ...extra,
      ],
      opening: opening ?? () {},
    ),
  ];

  bool _disposed = false;

  /// Lets go of the panel's controller.
  void dispose() {
    _disposed = true;
    panel.dispose();
  }

  void _apply(GameSettings settings) {
    _settings = settings;
    quality.update(settings, _system, phone: phone);
    onChanged?.call();
  }
}
