// The frame loop CompositorServices asks for: per frame, one drawable with
// one view per eye; each view is drawn into its slice (layered) or its own
// texture (dedicated) with that eye's projection, then presented.
//
// This is the Metal stand-in for the wgpu device: the same loop hands the
// drawable's colour and depth textures to wgpu once wgpu-native can wrap
// an MTLTexture it did not make (see tasks/rc4-wgpu-standalone.md).
import ARKit
import CompositorServices
import Metal
import simd

final class Renderer: @unchecked Sendable {
  private let layerRenderer: LayerRenderer
  private let device: MTLDevice
  private let queue: MTLCommandQueue
  private let pipeline: MTLRenderPipelineState
  private let depthState: MTLDepthStencilState
  private let session = ARKitSession()
  private let world = WorldTrackingProvider()
  private var lastTime = CACurrentMediaTime()
  private var angle: Float = 0
  private var placement: simd_float4x4?
  private var frameCount = 0

  init(layerRenderer: LayerRenderer) {
    self.layerRenderer = layerRenderer
    device = layerRenderer.device
    queue = device.makeCommandQueue()!
    let library = device.makeDefaultLibrary()!
    let descriptor = MTLRenderPipelineDescriptor()
    descriptor.vertexFunction = library.makeFunction(name: "cube_vertex")
    descriptor.fragmentFunction = library.makeFunction(name: "cube_fragment")
    descriptor.colorAttachments[0].pixelFormat = layerRenderer.configuration.colorFormat
    descriptor.depthAttachmentPixelFormat = layerRenderer.configuration.depthFormat
    pipeline = try! device.makeRenderPipelineState(descriptor: descriptor)
    let depth = MTLDepthStencilDescriptor()
    depth.depthCompareFunction = .greater  // reverse Z, as the compositor wants
    depth.isDepthWriteEnabled = true
    depthState = device.makeDepthStencilState(descriptor: depth)!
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
    if frameCount == 0 {
      print("f3d: layout \(layerRenderer.configuration.layout) views \(drawable.views.count) textures \(drawable.colorTextures.count) size \(drawable.colorTextures[0].width)x\(drawable.colorTextures[0].height)x\(drawable.colorTextures[0].arrayLength)")
    }
    let untilPresent = LayerRenderer.Clock.Instant.epoch
      .duration(to: drawable.frameTiming.presentationTime).components
    let presentation = Double(untilPresent.seconds) + Double(untilPresent.attoseconds) * 1e-18
    let anchor = world.queryDeviceAnchor(atTimestamp: presentation)
    drawable.deviceAnchor = anchor
    let originFromDevice = anchor?.originFromAnchorTransform ?? matrix_identity_float4x4

    let now = CACurrentMediaTime()
    let scene = SceneState.shared.current
    angle += scene.spin * Float(now - lastTime)
    lastTime = now
    // In front of where the head was when the space opened: the first device
    // anchor (identity where tracking has none yet), 1.2 m ahead.
    if placement == nil, anchor != nil || frameCount > 120 { placement = originFromDevice }
    frameCount += 1
    let originFromModel = (placement ?? originFromDevice) * translation(0, 0, -1.2)
      * rotation(angle, axis: SIMD3(0, 1, 0)) * rotation(angle * 0.6, axis: SIMD3(1, 0, 0))

    let commands = queue.makeCommandBuffer()!
    for (index, view) in drawable.views.enumerated() {
      let map = view.textureMap
      let pass = MTLRenderPassDescriptor()
      pass.colorAttachments[0].texture = drawable.colorTextures[map.textureIndex]
      pass.colorAttachments[0].slice = map.sliceIndex
      pass.colorAttachments[0].loadAction = .clear
      pass.colorAttachments[0].storeAction = .store
      pass.colorAttachments[0].clearColor = MTLClearColor(
        red: Double(scene.clear.x), green: Double(scene.clear.y), blue: Double(scene.clear.z), alpha: 1)
      pass.depthAttachment.texture = drawable.depthTextures[map.textureIndex]
      pass.depthAttachment.slice = map.sliceIndex
      pass.depthAttachment.loadAction = .clear
      pass.depthAttachment.storeAction = .store
      pass.depthAttachment.clearDepth = 0
      let encoder = commands.makeRenderCommandEncoder(descriptor: pass)!
      encoder.setViewport(map.viewport)
      encoder.setRenderPipelineState(pipeline)
      encoder.setDepthStencilState(depthState)
      encoder.setCullMode(.none)
      let viewFromOrigin = (originFromDevice * view.transform).inverse
      var clipFromModel = drawable.computeProjection(viewIndex: index) * viewFromOrigin * originFromModel
      encoder.setVertexBytes(&clipFromModel, length: MemoryLayout<simd_float4x4>.size, index: 0)
      encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 36)
      encoder.endEncoding()
    }
    drawable.encodePresent(commandBuffer: commands)
    commands.commit()
    frame.endSubmission()
  }
}

private func translation(_ x: Float, _ y: Float, _ z: Float) -> simd_float4x4 {
  var m = matrix_identity_float4x4
  m.columns.3 = SIMD4(x, y, z, 1)
  return m
}

private func rotation(_ angle: Float, axis: SIMD3<Float>) -> simd_float4x4 {
  simd_float4x4(simd_quatf(angle: angle, axis: simd_normalize(axis)))
}
