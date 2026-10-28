import 'package:flutter/material.dart';
import 'package:flutter3d_game/flutter3d_game.dart';

import '../l10n/game_localizations.dart';
import 'action_bindings_section.dart';
import 'privacy_section.dart';
import 'settings_panel_controls.dart';

/// One part of a settings screen: a heading and the rows under it, over a
/// [GameSettingsController].
///
/// **What a game offers is a list of these**, handed to `SettingsPanel` or
/// `SettingsOverlay`, rather than a dozen arguments of which a game used
/// some: [standard] is the panel every game had, and a game drops a section,
/// reorders them, or adds one of its own by extending this class.
///
/// `base`: extend it, do not implement it, so a member added in a 1.x
/// release arrives with a body.
abstract base class SettingsSection {
  /// A section; `const` so a subclass can be a constant.
  const SettingsSection();

  /// The rows of this section, reading the section's settings and changing
  /// them.
  Widget build(SettingsSectionContext section);

  /// The sections every game's panel had, in its order: the volumes of
  /// [buses], the controls when [defaultActions] is given, accessibility,
  /// [colors], [privacy], the mouse, the gamepad, and [credits].
  static List<SettingsSection> standard({
    List<AudioBus> buses = settableBuses,
    ActionMap Function()? defaultActions,
    bool actionTuning = false,
    String? Function(ActionDeclaration declaration)? actionLabel,
    ColorRoles? colors,
    Consents? privacy,
    required bool padConnected,
    Widget? credits,
  }) => <SettingsSection>[
    VolumesSection(buses: buses),
    if (defaultActions != null)
      ControlsSection(
        defaults: defaultActions,
        showsTuning: actionTuning,
        actionLabel: actionLabel,
      ),
    const AccessibilitySection(),
    if (colors != null && colors.roles.isNotEmpty) ColorsSection(colors),
    if (privacy != null) ConsentsSection(privacy),
    const MouseSection(),
    GamepadSection(isConnected: padConnected),
    if (credits != null) WidgetSection(credits),
  ];
}

/// A volume slider per bus.
///
/// Which buses is the game's: `busesIn(itsOwnBank)` offers the sliders its
/// sounds can reach and no others. A slider that is saved and applied and
/// that nothing in the game is heard through is a lie the panel tells.
final class VolumesSection extends SettingsSection {
  /// Sliders for [buses], every settable bus by default.
  const VolumesSection({this.buses = settableBuses});

  /// The buses offered, one slider each in order, each a volume from
  /// nought to one.
  final List<AudioBus> buses;

  @override
  Widget build(SettingsSectionContext section) {
    final context = section.context;
    final settings = section.settings;
    final words = Flutter3dGameLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        // Heading and slider merged into one node, so a reader names the
        // slider it is on rather than reading a heading and then a value.
        for (final bus in buses)
          MergeSemantics(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SettingsHeading(words.volume(bus.name)),
                Slider(
                  value: settings.settings.volumeOf(bus),
                  onChanged: (double value) => settings.setVolume(bus, value),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The controls: an [ActionBindingsSection] over the map the game's devices
/// read, with [defaults] for the day a player wants the shipped ones back.
final class ControlsSection extends SettingsSection {
  /// The controls, reset to what [defaults] builds; tuning rows hidden
  /// unless [showsTuning].
  const ControlsSection({
    required this.defaults,
    this.showsTuning = false,
    this.actionLabel,
  });

  /// The action map this game ships.
  final ActionMap Function() defaults;

  /// Whether the map's sensitivity and invert rows are shown.
  ///
  /// Off by default because [MouseSection] and [GamepadSection] already turn
  /// the look, and two controls for one number that each apply a factor is a
  /// look that turns at the product of both. A game that shapes its look on
  /// the bindings instead turns this on.
  final bool showsTuning;

  /// What an action of the game's own is called; see
  /// [ActionBindingsSection.actionLabel].
  final String? Function(ActionDeclaration declaration)? actionLabel;

  @override
  Widget build(SettingsSectionContext section) {
    final context = section.context;
    final settings = section.settings;
    final state = section.state;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SettingsHeading(Flutter3dGameLocalizations.of(context).controls),
        const SizedBox(height: 8),
        ActionBindingsSection(
          map: settings.rebinding.actions,
          waitingFor: state.waitingFor,
          waitingPart: state.waitingPart,
          conflicts: state.conflicts,
          actionLabel: actionLabel,
          onRebind: (RebindRequest request) =>
              settings.rebind(request.action, part: request.part),
          onReset: () => settings.reset(defaults()),
          onTuning: showsTuning
              ? (TuningChange change) => settings.setTuning(
                  change.action,
                  change.settings,
                  device: change.device,
                )
              : null,
        ),
      ],
    );
  }
}

/// What a player cannot play without: the camera's motion, a correction for
/// their colour vision, the high-contrast look, and sprinting that latches.
final class AccessibilitySection extends SettingsSection {
  /// The accessibility rows; they need nothing from the game.
  const AccessibilitySection();

  @override
  Widget build(SettingsSectionContext section) {
    final context = section.context;
    final settings = section.settings;
    final words = Flutter3dGameLocalizations.of(context);
    final current = settings.settings;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SettingsHeading(words.accessibility),
        const SizedBox(height: 8),
        SettingsValueSlider(
          label: words.cameraMotion,
          // The system's answer until the player gives one of their own, as
          // the high-contrast switch below: with reduce-motion on, the game
          // keeps none of the camera's flinch (`Accommodations.cameraMotion`),
          // and a slider that showed all of it would be the panel disagreeing
          // with the screen behind it.
          value:
              current.chosenValueOf(GameSettingKeys.cameraMotion) ??
              Accommodations.of(context).cameraMotion,
          max: 1.0,
          // A camera that flinches on every landing is what makes some
          // players ill, and the following is the game. This turns down the
          // first and leaves the second.
          onChanged: (double value) =>
              settings.setValue(GameSettingKeys.cameraMotion, value),
        ),
        SettingsChoiceRow(
          label: words.colorVision,
          // A correction for the player's own eyes: what their kind of
          // colour blindness runs together is moved to where they can tell
          // it apart. See `ColorVision.correct`.
          choices: words.colorVisionChoices,
          chosen: current.valueOf(GameSettingKeys.colorVision),
          onChanged: (int chosen) =>
              settings.setValue(GameSettingKeys.colorVision, chosen),
        ),
        SettingsSwitchRow(
          label: words.highContrast,
          // Shown as the system's answer until the player gives one of their
          // own, which is what the game will draw: a switch that read off
          // while the look was on would be the panel disagreeing with the
          // screen behind it.
          on: wantsHighContrast(current, Accommodations.of(context)),
          onChanged: (bool on) =>
              settings.setValue(GameSettingKeys.highContrast, on),
        ),
        SettingsSwitchRow(
          label: words.captions,
          // What the game says aloud, on screen as well: a player who cannot
          // hear the footsteps reads them. Off until the player turns it on.
          on: current.valueOf(GameSettingKeys.captions),
          onChanged: (bool on) =>
              settings.setValue(GameSettingKeys.captions, on),
        ),
        SettingsSwitchRow(
          label: words.holdToSprint,
          // Reads as the thing being turned off, because that is what a
          // player looks for: they know they cannot hold a key.
          on: !current.valueOf(GameSettingKeys.toggleSprint),
          onChanged: (bool hold) =>
              settings.setValue(GameSettingKeys.toggleSprint, !hold),
        ),
      ],
    );
  }
}

/// The colours the game gives meanings to, each a row the player can change.
final class ColorsSection extends SettingsSection {
  /// A row for each of [roles].
  const ColorsSection(this.roles);

  /// The colours the game gives meanings to; each role's choice is the
  /// value of its own setting.
  final ColorRoles roles;

  @override
  Widget build(SettingsSectionContext section) {
    final context = section.context;
    final settings = section.settings;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SettingsHeading(Flutter3dGameLocalizations.of(context).colors),
        const SizedBox(height: 8),
        // What each colour means, and the colour it is: a player who cannot
        // tell two marks apart moves one of them.
        for (final role in roles.roles)
          SettingsColourRow(
            label: role.label,
            choices: ColorRoles.choices(role),
            chosen: settings.settings.valueOf(role.setting),
            onChanged: (int chosen) => settings.setValue(role.setting, chosen),
          ),
      ],
    );
  }
}

/// The questions about the player's data: cloud saves, and sending runs.
final class ConsentsSection extends SettingsSection {
  /// A [PrivacySection] over [consents].
  const ConsentsSection(this.consents);

  /// Where the player's two answers are kept.
  final Consents consents;

  @override
  Widget build(SettingsSectionContext section) =>
      PrivacySection(consents: consents);
}

/// The mouse's look speed and its vertical invert.
///
/// **The right stick had a slider and the mouse had nothing.** For a
/// first-person game this is the most adjusted setting the genre has, and an
/// accessibility control as well: a player who cannot make large movements
/// needs it high, and one with a tremor needs it low. The range is a factor
/// either side of the game's own, `×0.25` to `×4`, because a number in
/// radians per pixel is not a thing anybody can set by feel.
final class MouseSection extends SettingsSection {
  /// The mouse rows; they need nothing from the game.
  const MouseSection();

  @override
  Widget build(SettingsSectionContext section) {
    final context = section.context;
    final settings = section.settings;
    final words = Flutter3dGameLocalizations.of(context);
    final current = settings.settings;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SettingsHeading(words.mouse),
        const SizedBox(height: 8),
        SettingsValueSlider(
          label: words.lookSpeed,
          value: current.valueOf(GameSettingKeys.mouseLook),
          min: 0.25,
          max: 4.0,
          onChanged: (double value) =>
              settings.setValue(GameSettingKeys.mouseLook, value),
        ),
        SettingsSwitchRow(
          label: words.invertVerticalLook,
          on: current.valueOf(GameSettingKeys.mouseInvertY),
          onChanged: (bool on) =>
              settings.setValue(GameSettingKeys.mouseInvertY, on),
        ),
      ],
    );
  }
}

/// The gamepad's dead zone and look speed, saying when no pad is connected.
final class GamepadSection extends SettingsSection {
  /// The gamepad rows, headed by whether [isConnected].
  const GamepadSection({required this.isConnected});

  /// Whether a controller answered this frame. **Asked, not assumed**: a game
  /// that passes a constant has a panel that says "none connected" over the
  /// sliders that set a stick's dead zone.
  final bool isConnected;

  /// A dead zone above this fraction of the stick's travel is a controller
  /// with a hole in the middle of it.
  /// The range matters more than the default: a dead zone can only be chosen
  /// with a controller in hand, and a range too narrow to reach the player's
  /// own stick would make the slider a decoration.
  static const double maxDeadZone = 0.4;

  @override
  Widget build(SettingsSectionContext section) {
    final context = section.context;
    final settings = section.settings;
    final words = Flutter3dGameLocalizations.of(context);
    final current = settings.settings;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SettingsHeading(words.gamepad(connected: isConnected)),
        const SizedBox(height: 8),
        SettingsValueSlider(
          label: words.deadZone,
          value: current.valueOf(GameSettingKeys.stickDeadZone),
          max: maxDeadZone,
          // Left of the mark a resting stick drifts; right of it there is a
          // hole in the middle of the travel. Both are visible in seconds.
          onChanged: (double value) =>
              settings.setValue(GameSettingKeys.stickDeadZone, value),
        ),
        SettingsValueSlider(
          label: words.rumble,
          value: current.valueOf(GameSettingKeys.padRumble),
          max: 1.0,
          // Nought keeps the motors still; the game still shows and sounds
          // what it would have shaken.
          onChanged: (double value) =>
              settings.setValue(GameSettingKeys.padRumble, value),
        ),
        SettingsValueSlider(
          label: words.lookSpeed,
          value: current.valueOf(GameSettingKeys.padLook),
          min: 200.0,
          max: 2600.0,
          onChanged: (double value) =>
              settings.setValue(GameSettingKeys.padLook, value),
        ),
      ],
    );
  }
}

/// The quality preset: low, medium, high, or auto, which follows what the
/// frames cost on this device and how warm it is — since 1.0.0-rc.3.
///
/// Shows the player's choice, or the default `GameQuality.presetOf` gives a
/// [phone] or a desktop until they make one, which is what the game draws: a
/// row that read "auto" while the game held medium would be the panel
/// disagreeing with the screen behind it. The game reads the setting back
/// through `GameQuality.update`.
final class QualitySection extends SettingsSection {
  /// The preset row, showing a [phone]'s default or a desktop's.
  const QualitySection({required this.phone});

  /// Whether the game runs on a phone, whose default is medium.
  final bool phone;

  @override
  Widget build(SettingsSectionContext section) {
    final context = section.context;
    final settings = section.settings;
    final words = Flutter3dGameLocalizations.of(context);
    final shown = GameQuality.presetOf(settings.settings, phone: phone);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SettingsHeading(words.graphics),
        const SizedBox(height: 8),
        SettingsChoiceRow(
          label: words.quality,
          choices: words.qualityChoices,
          chosen: QualityPreset.values.indexOf(shown),
          onChanged: (int chosen) => settings.setValue(
            GameSettingKeys.qualityPreset,
            QualityPreset.values[chosen].name,
          ),
        ),
      ],
    );
  }
}

/// A widget of the game's own as a section: what it owes the people whose
/// work it ships (a `CreditsSection`, since what a credit is differs per
/// game), or a row nothing here offers.
final class WidgetSection extends SettingsSection {
  /// A section that is [child].
  const WidgetSection(this.child);

  /// The game's widget, built as it is with no heading added.
  final Widget child;

  @override
  Widget build(SettingsSectionContext section) => child;
}

/// What [SettingsSection.build] is handed.
///
/// **One object, so a minor can hand a section more** — the panel's width,
/// the device the player last touched — without breaking a section written
/// against 1.0.
final class SettingsSectionContext {
  /// What a section built at [context] over [settings] and [state] is
  /// handed.
  const SettingsSectionContext({
    required this.context,
    required this.settings,
    required this.state,
  });

  /// Where in the tree the section is built.
  final BuildContext context;

  /// The settings the rows read and change.
  final GameSettingsController settings;

  /// The panel's own state: the binding it waits on, and the like.
  final SettingsState state;
}
