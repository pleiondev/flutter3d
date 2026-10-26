import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  /// Whether this launch is a golden run: `tool/golden.sh` names the scene in
  /// the environment.
  ///
  /// **A golden run never shows itself and never takes focus.** It used to
  /// open its window in front of whatever the person at the machine was doing,
  /// once a scene, and a window that was then covered stopped drawing — so the
  /// run both interrupted the work and was broken by it. Now the application
  /// does not activate, has no Dock icon, and keeps its window off every
  /// screen; the frames are drawn by the runner's own timer
  /// (`GoldenRunner.drive`), which does not wait for a display.
  private static let golden =
    !(ProcessInfo.processInfo.environment["FLUTTER3D_GOLDEN"] ?? "").isEmpty

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    if MainFlutterWindow.golden {
      // Prohibited rather than accessory: an accessory application may still
      // be activated, and this one must not be, by anything.
      NSApp.setActivationPolicy(.prohibited)
      // Same size, so the view's metrics are what a shown window would have,
      // but far to the left of any screen.
      setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
    }

    super.awakeFromNib()
  }

  /// Keeps a golden run's window where it was put. AppKit pulls a window back
  /// onto a screen when it is ordered in.
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    MainFlutterWindow.golden ? frameRect : super.constrainFrameRect(frameRect, to: screen)
  }

  /// A golden window is ordered in behind everything, without becoming key.
  override func makeKeyAndOrderFront(_ sender: Any?) {
    if MainFlutterWindow.golden {
      orderBack(sender)
    } else {
      super.makeKeyAndOrderFront(sender)
    }
  }

  override func orderFront(_ sender: Any?) {
    if MainFlutterWindow.golden {
      orderBack(sender)
    } else {
      super.orderFront(sender)
    }
  }

  override var canBecomeKey: Bool { MainFlutterWindow.golden ? false : super.canBecomeKey }

  override var canBecomeMain: Bool { MainFlutterWindow.golden ? false : super.canBecomeMain }
}
