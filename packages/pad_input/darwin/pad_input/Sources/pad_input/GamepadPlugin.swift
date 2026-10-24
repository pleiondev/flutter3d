import CoreHaptics
import GameController

#if os(macOS)
import FlutterMacOS
#else
import Flutter
import UIKit
#endif

/// Reads a controller through `GameController.framework` and forwards what it
/// says.
///
/// ## One source for macOS and iOS
///
/// The framework is the same framework on both, down to the property names, so
/// two copies of this file would be two copies to fix. `sharedDarwinSource` in
/// the pubspec is what lets one serve both; the only differences are which
/// Flutter module to import and which notification means "the player has gone
/// away", and both are three lines.
///
/// ## What is deliberately not here
///
/// **No arithmetic and no decisions**, the same rule the Android side follows.
/// The values go out in a fixed order and `lib/src/darwin_mapping.dart` decides
/// what they mean — including the one thing Apple does differently from
/// everybody else, which is that a stick's y is positive *upwards*. Flipping it
/// here would put it where no test could see it.
///
/// The order below is the order that file reads: the slot, six axes, then one
/// value per button in `PadButton.known`'s order. That list and
/// `GCExtendedGamepad` agree because both are the physical layout of a
/// controller, and a test on the Dart side checks the count.
///
/// ## One slot a player
///
/// Every controller the framework reports is read, each in a slot: the first
/// to connect is slot nought, the next slot one, and a slot a controller leaves
/// is the next one's. The slot is its `playerIndex`, so the light on the
/// controller says which player holds it, and every message carries it.
public class GamepadPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private static let eventChannelName = "dev.flutter3d/gamepad/events"
  private static let rumbleChannelName = "dev.flutter3d/gamepad/rumble"

  /// Six axes and seventeen buttons — see the class doc on the order.
  private static let axisCount = 6

  /// As many as `GCControllerPlayerIndex` has lights for, and as
  /// `GamepadPlatform.maxPads` says.
  private static let slotCount = 4

  private var sink: FlutterEventSink?
  private var controllers: [GCController?] = Array(repeating: nil, count: slotCount)
  private var observers: [NSObjectProtocol] = []

  /// Each controller's haptic engine, made on its first rumble and kept, and
  /// the pattern it is playing now.
  private var engines: [ObjectIdentifier: CHHapticEngine] = [:]
  private var players: [ObjectIdentifier: CHHapticPatternPlayer] = [:]

  public static func register(with registrar: FlutterPluginRegistrar) {
    let instance = GamepadPlugin()
    #if os(macOS)
      let messenger = registrar.messenger
    #else
      let messenger = registrar.messenger()
    #endif
    let channel = FlutterEventChannel(name: eventChannelName, binaryMessenger: messenger)
    channel.setStreamHandler(instance)
    let rumble = FlutterMethodChannel(name: rumbleChannelName, binaryMessenger: messenger)
    registrar.addMethodCallDelegate(instance, channel: rumble)
  }

  // MARK: - Listening

  public func onListen(
    withArguments _: Any?, eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    sink = events
    observe()
    // Whatever is already paired. A controller connected before the game started
    // produces no notification and would otherwise stay invisible until the
    // player turned it off and on again.
    for candidate in GCController.controllers() {
      adopt(candidate)
    }
    return nil
  }

  public func onCancel(withArguments _: Any?) -> FlutterError? {
    for observer in observers {
      NotificationCenter.default.removeObserver(observer)
    }
    observers.removeAll()
    for controller in controllers {
      controller?.extendedGamepad?.valueChangedHandler = nil
    }
    controllers = Array(repeating: nil, count: GamepadPlugin.slotCount)
    sink = nil
    return nil
  }

  private func observe() {
    let centre = NotificationCenter.default
    observers.append(
      centre.addObserver(
        forName: .GCControllerDidConnect, object: nil, queue: .main
      ) { [weak self] note in
        self?.adopt(note.object as? GCController)
      })

    observers.append(
      centre.addObserver(
        forName: .GCControllerDidDisconnect, object: nil, queue: .main
      ) { [weak self] note in
        guard let self, let gone = note.object as? GCController,
          let slot = self.controllers.firstIndex(where: { $0 === gone })
        else { return }
        self.controllers[slot] = nil
        self.release(gone)
        // The Dart side zeroes before it passes the news on, so a controller
        // whose battery dies mid-corner cannot leave the throttle where it was.
        self.sink?(["event": "disconnected", "slot": slot])
        // A pad paired while every slot was taken may be waiting. Taking it is
        // what makes swapping controllers work without a relaunch.
        for candidate in GCController.controllers() {
          self.adopt(candidate)
        }
      })

    // Losing the player, which is not the same as losing the pad. Handled
    // natively, as `Flutter3dPointerLockPlugin` handles focus loss and for its reason:
    // the last values before the window went away are the ones the pad would
    // otherwise stay in, and a stick left half over keeps walking behind
    // whatever is now on screen.
    #if os(macOS)
      let away = NSApplication.didResignActiveNotification
    #else
      let away = UIApplication.willResignActiveNotification
    #endif
    observers.append(
      centre.addObserver(forName: away, object: nil, queue: .main) { [weak self] _ in
        self?.sink?(["event": "relaxed"])
      })
  }

  // MARK: - Rumble

  /// `rumble` with the `slot`, the `strong` and `weak` strengths from nought
  /// to one and the `millis` to run, nought to stop: answered true when the
  /// controller's haptics took it.
  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "rumble" else {
      result(FlutterMethodNotImplemented)
      return
    }
    let arguments = call.arguments as? [String: Any] ?? [:]
    let slot = arguments["slot"] as? Int ?? -1
    guard slot >= 0, slot < controllers.count, let controller = controllers[slot] else {
      result(false)
      return
    }
    result(
      rumble(
        controller,
        strong: arguments["strong"] as? Double ?? 0.0,
        weak: arguments["weak"] as? Double ?? 0.0,
        millis: arguments["millis"] as? Int ?? 0))
  }

  /// One continuous haptic event for the time asked: as strong as the
  /// stronger motor, and as sharp as the light motor's share, since Core
  /// Haptics speaks in intensity and sharpness rather than in two motors.
  /// What the strengths mean stays the Dart side's; this only says them in
  /// the framework's words.
  private func rumble(_ controller: GCController, strong: Double, weak: Double, millis: Int)
    -> Bool
  {
    guard let haptics = controller.haptics else { return false }
    let key = ObjectIdentifier(controller)
    try? players[key]?.stop(atTime: CHHapticTimeImmediate)
    players[key] = nil
    if millis <= 0 || (strong <= 0.0 && weak <= 0.0) { return true }
    do {
      let engine: CHHapticEngine
      if let held = engines[key] {
        engine = held
      } else {
        guard let made = haptics.createEngine(withLocality: .default) else { return false }
        engines[key] = made
        engine = made
      }
      // Started every time: an engine the system stopped while the
      // application was away starts again, and a running one is left be.
      try engine.start()
      let total = strong + weak
      let event = CHHapticEvent(
        eventType: .hapticContinuous,
        parameters: [
          CHHapticEventParameter(
            parameterID: .hapticIntensity, value: Float(min(1.0, max(strong, weak)))),
          CHHapticEventParameter(
            parameterID: .hapticSharpness, value: Float(total > 0.0 ? weak / total : 0.0)),
        ],
        relativeTime: 0,
        duration: Double(millis) / 1000.0)
      let player = try engine.makePlayer(with: CHHapticPattern(events: [event], parameters: []))
      try player.start(atTime: CHHapticTimeImmediate)
      players[key] = player
      return true
    } catch {
      engines[key] = nil
      return false
    }
  }

  /// Lets go of a controller's haptics when it goes.
  private func release(_ controller: GCController) {
    let key = ObjectIdentifier(controller)
    try? players[key]?.stop(atTime: CHHapticTimeImmediate)
    players[key] = nil
    engines[key]?.stop(completionHandler: nil)
    engines[key] = nil
  }

  // MARK: - The controller

  /// Gives [candidate] the first free slot, and its player light.
  private func adopt(_ candidate: GCController?) {
    guard let candidate, let pad = candidate.extendedGamepad else { return }
    guard !controllers.contains(where: { $0 === candidate }) else { return }
    guard let slot = controllers.firstIndex(where: { $0 == nil }) else { return }

    controllers[slot] = candidate
    candidate.playerIndex = GCControllerPlayerIndex(rawValue: slot) ?? .indexUnset
    sink?([
      "event": "connected",
      "slot": slot,
      "name": candidate.vendorName ?? "",
    ])

    pad.valueChangedHandler = { [weak self] pad, _ in
      self?.forward(pad, slot: slot)
    }
    // Once immediately: the handler fires on change, and a stick already held
    // when the game started has not changed since.
    forward(pad, slot: slot)
  }

  private func forward(_ pad: GCExtendedGamepad, slot: Int) {
    guard let sink else { return }

    // Fixed order, and the Dart side reads it by index. The slot, the sticks,
    // then the triggers as travel, then a value per button.
    var sample: [Double] = [
      Double(slot),
      Double(pad.leftThumbstick.xAxis.value),
      Double(pad.leftThumbstick.yAxis.value),
      Double(pad.rightThumbstick.xAxis.value),
      Double(pad.rightThumbstick.yAxis.value),
      Double(pad.leftTrigger.value),
      Double(pad.rightTrigger.value),
    ]
    sample.reserveCapacity(1 + GamepadPlugin.axisCount + 17)

    // `PadButton.known`'s order, which is the physical layout: the four face
    // buttons by position, the d-pad, the shoulders, the triggers, the stick
    // clicks, then menu, options and home.
    let buttons: [GCControllerButtonInput?] = [
      pad.buttonA, pad.buttonB, pad.buttonX, pad.buttonY,
      pad.dpad.up, pad.dpad.down, pad.dpad.left, pad.dpad.right,
      pad.leftShoulder, pad.rightShoulder,
      pad.leftTrigger, pad.rightTrigger,
      pad.leftThumbstickButton, pad.rightThumbstickButton,
      pad.buttonMenu, pad.buttonOptions, pad.buttonHome,
    ]
    for button in buttons {
      guard let button else {
        // A control this pad does not have — plenty have no home button and
        // older ones have no clickable sticks. Nought rather than a gap, so the
        // indices stay where the Dart side expects them.
        sample.append(0.0)
        continue
      }
      // A bit, and only a bit — the framework's own `isPressed`, so nobody here
      // decides what counts as pressed. A trigger's travel is already in the
      // axes above and does not need sending twice.
      sample.append(button.isPressed ? 1.0 : 0.0)
    }

    sink(FlutterStandardTypedData(float64: Data(bytes: sample, count: sample.count * 8)))
  }
}
