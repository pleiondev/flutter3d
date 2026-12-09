// The Dart side: a headless FlutterEngine (no FlutterViewController, no
// view) that runs dart/lib/main.dart, which draws each frame with the
// engine's renderer on the wgpu drawing device. The engine is reached
// through the Objective-C runtime only: its headers are iOS headers, and
// nothing of it but `init` and `run` is used.
//
// The frames cross through the two C symbols below, which Dart binds with
// @Native and the process's own symbols (no native assets: the hook has no
// visionOS): Dart attaches a listener, and the render thread hands it each
// frame and waits until Dart says it is drawn.
import Foundation

/// The render thread's side of the hand-over.
final class DartFrames: @unchecked Sendable {
  static let shared = DartFrames()
  private let lock = NSLock()
  private var draw: F3dImmersiveDraw?
  private var done: UInt64 = 0
  private let signal = DispatchSemaphore(value: 0)

  var isAttached: Bool { lock.withLock { draw != nil } }

  func attach(_ draw: F3dImmersiveDraw?) {
    lock.withLock { self.draw = draw }
    print("f3d: the Dart scene attached")
  }

  func finished(_ index: UInt64) {
    lock.withLock { done = max(done, index) }
    signal.signal()
  }

  /// Hands [frame] to Dart and waits until it is drawn, or until [timeout]
  /// has passed; whether it was drawn.
  func drawn(_ frame: UnsafeMutablePointer<F3dImmersiveFrame>, timeout: TimeInterval) -> Bool {
    guard let draw = lock.withLock({ self.draw }) else { return false }
    let index = frame.pointee.index
    draw(frame)
    let deadline = DispatchTime.now() + timeout
    while lock.withLock({ done < index }) {
      if signal.wait(timeout: deadline) == .timedOut { return false }
    }
    return true
  }
}

@_cdecl("f3d_immersive_attach")
public func f3dImmersiveAttach(_ draw: F3dImmersiveDraw?) {
  DartFrames.shared.attach(draw)
}

@_cdecl("f3d_immersive_frame_done")
public func f3dImmersiveFrameDone(_ index: UInt64) {
  DartFrames.shared.finished(index)
}

enum DartScene {
  nonisolated(unsafe) private static var engine: NSObject?

  /// Starts the engine once; logs and leaves the frames cleared when the
  /// engine is not there (a build without vendor/).
  static func start() {
    guard engine == nil else { return }
    guard let type = NSClassFromString("FlutterEngine") as? NSObject.Type else {
      print("f3d: no FlutterEngine in the app: the frames stay cleared")
      return
    }
    let made = type.init()
    let ran = made.perform(NSSelectorFromString("run"))
    print("f3d: headless engine started: \(ran != nil)")
    engine = made
  }
}
