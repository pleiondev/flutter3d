// The frame loop CompositorServices asks for: per frame, one drawable with
// one view per eye. The Dart scene draws it (DartScene): the engine's
// renderer on the wgpu drawing device, each view through its pose and
// projection, into the drawable's textures (wrapped by
// f3d_wgpu_image_from_metal for the frame), its depth into the drawable's
// depth. This thread fills the frame's description, waits for Dart, then
// presents. Before Dart has attached, the frame is cleared.
import ARKit
import CompositorServices
import Metal
import simd

/// The depth range the compositor is told (ImmersiveConfiguration) and the
/// engine's cameras use, in metres.
let immersiveNear: Float = 0.1
let immersiveFar: Float = 100

/// Where the head is taken to be when tracking has no pose: standing, 1.6 m
/// above the space's origin on the floor. The simulator has none.
private let standingHead = translation(0, 1.6, 0)

final class Renderer: @unchecked Sendable {
  private let layerRenderer: LayerRenderer
  private let queue: MTLCommandQueue
  private let session = ARKitSession()
  private let world = WorldTrackingProvider()
  private let description = UnsafeMutablePointer<F3dImmersiveFrame>.allocate(capacity: 1)
  private var frameCount: UInt64 = 0
  private var drawnByDart: UInt64 = 0

  init(layerRenderer: LayerRenderer) {
    self.layerRenderer = layerRenderer
    queue = layerRenderer.device.makeCommandQueue()!
    description.initialize(to: F3dImmersiveFrame())
  }

  func run() {
    Task { try? await session.run([world]) }
    while true {
      switch layerRenderer.state {
      case .paused: layerRenderer.waitUntilRunning()
      case .invalidated: return
      default: autoreleasepool { frame() }
      }
    }
  }

  private func frame() {
    guard let frame = layerRenderer.queryNextFrame() else { return }
    frame.startUpdate()
    frame.endUpdate()
    guard let timing = frame.predictTiming() else { return }
    LayerRenderer.Clock().wait(until: timing.optimalInputTime)
    frame.startSubmission()
    guard let drawable = frame.queryDrawable() else { return }
    let untilPresent = LayerRenderer.Clock.Instant.epoch
      .duration(to: drawable.frameTiming.presentationTime).components
    let presentation = Double(untilPresent.seconds) + Double(untilPresent.attoseconds) * 1e-18
    let anchor = world.queryDeviceAnchor(atTimestamp: presentation)
    drawable.deviceAnchor = anchor
    let originFromDevice = anchor?.originFromAnchorTransform ?? standingHead
    if frameCount == 0 {
      let color = drawable.colorTextures[0]
      print("f3d: layout \(layerRenderer.configuration.layout) views \(drawable.views.count) textures \(drawable.colorTextures.count) size \(color.width)x\(color.height)x\(color.arrayLength) colour \(color.pixelFormat.rawValue) tracked \(anchor != nil)")
    }
    frameCount += 1
    describe(drawable, originFromDevice: originFromDevice)
    if DartFrames.shared.drawn(description, timeout: 2) {
      drawnByDart += 1
      if drawnByDart == 1 { print("f3d: frame \(frameCount) drawn by the Dart scene") }
    } else {
      if DartFrames.shared.isAttached { print("f3d: frame \(frameCount) not drawn by Dart in time") }
      clear(drawable)
    }
    let commands = queue.makeCommandBuffer()!
    drawable.encodePresent(commandBuffer: commands)
    commands.commit()
    frame.endSubmission()
  }

  /// The frame's description, as Dart reads it: the textures, and each
  /// view's pose in the space's origin and projection.
  private func describe(_ drawable: LayerRenderer.Drawable, originFromDevice: simd_float4x4) {
    var made = F3dImmersiveFrame()
    made.index = frameCount
    made.near_plane = immersiveNear
    made.far_plane = immersiveFar
    let textures = min(drawable.colorTextures.count, 2)
    let views = min(drawable.views.count, 2)
    made.texture_count = UInt32(textures)
    made.view_count = UInt32(views)
    withUnsafeMutableBytes(of: &made.textures) { raw in
      let out = raw.bindMemory(to: F3dImmersiveTexture.self)
      for i in 0..<textures {
        let color = drawable.colorTextures[i]
        let depth = i < drawable.depthTextures.count ? drawable.depthTextures[i] : nil
        out[i] = F3dImmersiveTexture(
          color: Unmanaged.passUnretained(color).toOpaque(),
          depth: depth.map { Unmanaged.passUnretained($0).toOpaque() },
          width: UInt32(color.width), height: UInt32(color.height),
          layers: UInt32(color.arrayLength),
          color_srgb: color.pixelFormat == .bgra8Unorm_srgb ? 1 : 0)
      }
    }
    withUnsafeMutableBytes(of: &made.views) { raw in
      let out = raw.bindMemory(to: F3dImmersiveView.self)
      for i in 0..<views {
        let view = drawable.views[i]
        var described = F3dImmersiveView()
        store(originFromDevice * view.transform, into: &described.origin_from_view)
        store(drawable.computeProjection(viewIndex: i), into: &described.projection)
        described.texture = UInt32(view.textureMap.textureIndex)
        described.slice = UInt32(view.textureMap.sliceIndex)
        out[i] = described
      }
    }
    description.pointee = made
  }

  /// Every layer of the drawable's textures cleared, colour to black and
  /// depth to the far plane: a frame Dart did not draw.
  private func clear(_ drawable: LayerRenderer.Drawable) {
    guard let commands = queue.makeCommandBuffer() else { return }
    for (i, color) in drawable.colorTextures.enumerated() {
      let pass = MTLRenderPassDescriptor()
      pass.colorAttachments[0].texture = color
      pass.colorAttachments[0].loadAction = .clear
      pass.colorAttachments[0].storeAction = .store
      pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
      if i < drawable.depthTextures.count {
        pass.depthAttachment.texture = drawable.depthTextures[i]
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .store
        pass.depthAttachment.clearDepth = 0
      }
      pass.renderTargetArrayLength = color.arrayLength
      commands.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
    }
    commands.commit()
  }
}

/// [matrix], column-major, into a C array of sixteen floats.
private func store(_ matrix: simd_float4x4, into out: inout (Float, Float, Float, Float, Float, Float, Float, Float, Float, Float, Float, Float, Float, Float, Float, Float)) {
  withUnsafeMutableBytes(of: &out) { raw in
    let floats = raw.bindMemory(to: Float.self)
    for column in 0..<4 {
      for row in 0..<4 { floats[column * 4 + row] = matrix[column][row] }
    }
  }
}

private func translation(_ x: Float, _ y: Float, _ z: Float) -> simd_float4x4 {
  var m = matrix_identity_float4x4
  m.columns.3 = SIMD4(x, y, z, 1)
  return m
}
