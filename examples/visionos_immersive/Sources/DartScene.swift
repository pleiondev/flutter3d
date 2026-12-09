// The Dart side: a headless FlutterEngine (no FlutterViewController, no
// view) that runs dart/lib/main.dart, which steers the renderer through the
// two C symbols below over dart:ffi. The engine is reached through the
// Objective-C runtime only: its headers are iOS headers, and nothing of it
// but `init` and `run` is used.
import Foundation

/// What the Dart scene last asked for; read by the render thread each frame.
final class SceneState: @unchecked Sendable {
  static let shared = SceneState()
  private let lock = NSLock()
  private var clear = SIMD3<Float>(0.02, 0.03, 0.08)
  private var spin: Float = 0.4
  private(set) var fromDart = false

  func set(clear value: SIMD3<Float>) { lock.withLock { clear = value; fromDart = true } }
  func set(spin value: Float) { lock.withLock { spin = value; fromDart = true } }
  var current: (clear: SIMD3<Float>, spin: Float) { lock.withLock { (clear, spin) } }
}

@_cdecl("f3d_immersive_set_clear")
public func f3dImmersiveSetClear(_ r: Float, _ g: Float, _ b: Float) {
  SceneState.shared.set(clear: SIMD3(r, g, b))
}

@_cdecl("f3d_immersive_set_spin")
public func f3dImmersiveSetSpin(_ radiansPerSecond: Float) {
  SceneState.shared.set(spin: radiansPerSecond)
}

enum DartScene {
  nonisolated(unsafe) private static var engine: NSObject?

  /// Starts the engine once; logs and leaves the Metal defaults when the
  /// engine is not there (a build without vendor/).
  static func start() {
    guard engine == nil else { return }
    guard let type = NSClassFromString("FlutterEngine") as? NSObject.Type else {
      print("f3d: no FlutterEngine in the app: the scene stays on its defaults")
      return
    }
    let made = type.init()
    let ran = made.perform(NSSelectorFromString("run"))
    print("f3d: headless engine started: \(ran != nil)")
    engine = made
  }
}
