// The frame loop CompositorServices asks for: per frame, one drawable with
// one view per eye; each view's frame is drawn by wgpu (flutter3d_wgpu's
// C surface, csrc/) into an image of its own, then drawn over the view's
// slice (layered) or texture (dedicated) of the drawable, which wgpu sees
// through f3d_wgpu_image_from_metal; then presented.
//
// The scene is a cube; Dart steers its clear colour and spin (DartScene).
import ARKit
import CompositorServices
import Metal
import simd

/// The cube, its corners and faces from the vertex index, a colour a face.
private let cubeWGSL = """
struct Uniforms { clip_from_model: mat4x4<f32> };
@group(0) @binding(0) var<uniform> u: Uniforms;
struct Out { @builtin(position) position: vec4<f32>, @location(0) color: vec3<f32> };
var<private> corners: array<vec3<f32>, 8> = array<vec3<f32>, 8>(
  vec3(-1.0, -1.0, -1.0), vec3(1.0, -1.0, -1.0), vec3(1.0, 1.0, -1.0), vec3(-1.0, 1.0, -1.0),
  vec3(-1.0, -1.0, 1.0), vec3(1.0, -1.0, 1.0), vec3(1.0, 1.0, 1.0), vec3(-1.0, 1.0, 1.0));
var<private> faces: array<u32, 36> = array<u32, 36>(
  4u, 5u, 6u, 4u, 6u, 7u, 1u, 0u, 3u, 1u, 3u, 2u, 5u, 1u, 2u, 5u, 2u, 6u,
  0u, 4u, 7u, 0u, 7u, 3u, 7u, 6u, 2u, 7u, 2u, 3u, 0u, 1u, 5u, 0u, 5u, 4u);
var<private> colors: array<vec3<f32>, 6> = array<vec3<f32>, 6>(
  vec3(0.95, 0.35, 0.25), vec3(0.25, 0.6, 0.95), vec3(0.3, 0.85, 0.45),
  vec3(0.95, 0.8, 0.25), vec3(0.8, 0.4, 0.9), vec3(0.4, 0.9, 0.9));
@vertex fn vertex_main(@builtin(vertex_index) i: u32) -> Out {
  var out: Out;
  out.position = u.clip_from_model * vec4<f32>(corners[faces[i]] * 0.25, 1.0);
  out.color = colors[i / 6u];
  return out;
}
@fragment fn fragment_main(in: Out) -> @location(0) vec4<f32> { return vec4<f32>(in.color, 1.0); }
"""

/// The webgpu.h number of a C enum constant, as the f3d_wgpu words carry it.
private func n<T: RawRepresentable>(_ value: T) -> UInt32 where T.RawValue: BinaryInteger {
  UInt32(truncatingIfNeeded: value.rawValue)
}

/// A double as two words, its low word first (f3d_wgpu_render_begin).
private func words(_ value: Double) -> [UInt32] {
  [UInt32(truncatingIfNeeded: value.bitPattern), UInt32(truncatingIfNeeded: value.bitPattern >> 32)]
}

/// The frame wgpu draws a view into, and what it draws with.
private final class Frame {
  let color: OpaquePointer
  let depth: OpaquePointer
  let colorView: UnsafeMutableRawPointer
  let depthView: UnsafeMutableRawPointer
  let width: Int
  let height: Int

  init?(gpu: OpaquePointer, width: Int, height: Int) {
    let usage = UInt32(WGPUTextureUsage_RenderAttachment | WGPUTextureUsage_TextureBinding)
    guard
      let color = f3d_wgpu_image_create(
        gpu, n(WGPUTextureDimension_2D), n(WGPUTextureFormat_RGBA8Unorm), usage,
        UInt32(width), UInt32(height), 1, 1, 1),
      let depth = f3d_wgpu_image_create(
        gpu, n(WGPUTextureDimension_2D), n(WGPUTextureFormat_Depth32Float),
        UInt32(WGPUTextureUsage_RenderAttachment), UInt32(width), UInt32(height), 1, 1, 1)
    else { return nil }
    self.color = color
    self.depth = depth
    colorView = f3d_wgpu_image_view(color, n(WGPUTextureViewDimension_2D), n(WGPUTextureAspect_All), 0, 1, 0, 1)
    depthView = f3d_wgpu_image_view(depth, n(WGPUTextureViewDimension_2D), n(WGPUTextureAspect_All), 0, 1, 0, 1)
    self.width = width
    self.height = height
  }

  deinit {
    f3d_wgpu_view_release(colorView)
    f3d_wgpu_view_release(depthView)
    f3d_wgpu_image_release(color)
    f3d_wgpu_image_release(depth)
  }
}

final class Renderer: @unchecked Sendable {
  private let layerRenderer: LayerRenderer
  private let queue: MTLCommandQueue
  private let gpu: OpaquePointer
  private let pipeline: OpaquePointer
  private let uniforms: OpaquePointer
  private let group: UnsafeMutableRawPointer
  private let target: OpaquePointer
  private var frames: [Frame] = []
  private let session = ARKitSession()
  private let world = WorldTrackingProvider()
  private var lastTime = CACurrentMediaTime()
  private var angle: Float = 0
  private var placement: simd_float4x4?
  private var frameCount = 0

  init(layerRenderer: LayerRenderer) {
    self.layerRenderer = layerRenderer
    queue = layerRenderer.device.makeCommandQueue()!
    print("f3d: f3d_wgpu ABI \(f3d_wgpu_abi_version())")
    gpu = f3d_wgpu_open_on(UInt32(F3D_WGPU_BACKEND_METAL), 0)!
    var name = [CChar](repeating: 0, count: 256)
    f3d_wgpu_adapter_name(gpu, &name, 256)
    print("f3d: wgpu adapter \(String(cString: name)), backend \(f3d_wgpu_adapter_backend(gpu))")
    var error = [CChar](repeating: 0, count: 1024)
    let module = f3d_wgpu_module_create(gpu, cubeWGSL, &error, 1024)
    guard let module else { fatalError("f3d: the cube's module: \(String(cString: error))") }
    defer { f3d_wgpu_module_release(module) }
    let keep = n(WGPUStencilOperation_Keep)
    let always = n(WGPUCompareFunction_Always)
    let description: [UInt32] =
      // One group: a uniform at binding 0, for the vertex stage, 64 bytes.
      [1, 1, 0, UInt32(WGPUShaderStage_Vertex), 0, 0, 64]
      // No vertex buffers: the cube comes from the vertex index.
      + [0]
      + [n(WGPUPrimitiveTopology_TriangleList), 0, n(WGPUFrontFace_CCW), n(WGPUCullMode_None), 0]
      // Depth, reverse Z as the compositor wants: nearer is greater.
      + [1, n(WGPUTextureFormat_Depth32Float), n(WGPUOptionalBool_True), n(WGPUCompareFunction_Greater),
         always, keep, keep, keep, always, keep, keep, keep, 0xFF, 0xFF, 0, 0, 0]
      + [1, 0]
      + [1, n(WGPUTextureFormat_RGBA8Unorm), 0, 0, 0, 0, 0, 0, 0, UInt32(WGPUColorWriteMask_All)]
    guard
      let made = f3d_wgpu_pipeline_create(
        gpu, module, "vertex_main", module, "fragment_main", description, UInt32(description.count),
        &error, 1024)
    else { fatalError("f3d: the cube's pipeline: \(String(cString: error))") }
    pipeline = made
    uniforms = f3d_wgpu_buffer_create_for(gpu, 64, UInt32(F3D_WGPU_USE_UNIFORM))!
    var binding: UInt32 = 0
    var resource: UnsafeMutableRawPointer? = UnsafeMutableRawPointer(uniforms)
    var offset: UInt64 = 0
    var size: UInt64 = 64
    group = f3d_wgpu_bind_group_create(pipeline, 0, &binding, &resource, &offset, &size, 1)!
    target = f3d_wgpu_target_create(gpu)!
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

  private func lastError() -> String {
    var error = [CChar](repeating: 0, count: 1024)
    f3d_wgpu_take_error(gpu, &error, 1024)
    return String(cString: error)
  }

  /// The drawable's [texture] as wgpu sees it, made for drawing into.
  private func wrap(_ texture: MTLTexture, format: WGPUTextureFormat) -> OpaquePointer? {
    let image = f3d_wgpu_image_from_metal(
      gpu, Unmanaged.passUnretained(texture).toOpaque(), n(WGPUTextureDimension_2D), n(format),
      UInt32(WGPUTextureUsage_RenderAttachment), UInt32(texture.width), UInt32(texture.height),
      UInt32(texture.arrayLength), UInt32(texture.mipmapLevelCount))
    if image == nil { print("f3d: wgpu would not wrap the drawable: \(lastError())") }
    return image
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

    // The drawable's textures, wrapped for this frame only: the compositor
    // hands out new ones each time.
    let colors = drawable.colorTextures.map { wrap($0, format: WGPUTextureFormat_BGRA8UnormSrgb) }
    let depths = drawable.depthTextures.map { wrap($0, format: WGPUTextureFormat_Depth32Float) }
    defer {
      colors.forEach { f3d_wgpu_image_release($0) }
      depths.forEach { f3d_wgpu_image_release($0) }
    }
    for (index, view) in drawable.views.enumerated() {
      let map = view.textureMap
      guard let color = colors[map.textureIndex] else { continue }
      let texture = drawable.colorTextures[map.textureIndex]
      if frames.count <= index || frames[index].width != texture.width || frames[index].height != texture.height {
        guard let made = Frame(gpu: gpu, width: texture.width, height: texture.height) else {
          print("f3d: no frame image: \(lastError())")
          continue
        }
        if frames.count <= index { frames.append(made) } else { frames[index] = made }
      }
      let image = frames[index]
      let viewFromOrigin = (originFromDevice * view.transform).inverse
      var clipFromModel = drawable.computeProjection(viewIndex: index) * viewFromOrigin * originFromModel
      f3d_wgpu_buffer_write(gpu, uniforms, 0, &clipFromModel, 64)
      let pass: [UInt32] =
        [1, 0, 0xFFFF_FFFF, n(WGPULoadOp_Clear), n(WGPUStoreOp_Store)]
        + words(Double(scene.clear.x)) + words(Double(scene.clear.y)) + words(Double(scene.clear.z))
        + words(1) + [0xFFFF_FFFF]
        + [1, 1, n(WGPULoadOp_Clear), n(WGPUStoreOp_Store), Float(0).bitPattern, 0, 0, 0, 0, 0]
      var views: [UnsafeMutableRawPointer?] = [image.colorView, image.depthView]
      let render = f3d_wgpu_render_begin(gpu, pass, UInt32(pass.count), &views, 2)
      f3d_wgpu_render_pipeline(render, pipeline)
      f3d_wgpu_render_bind_group(render, 0, group, nil, 0)
      f3d_wgpu_render_draw(render, 36, 1, 0, 0)
      if f3d_wgpu_render_end(render) != 1 { print("f3d: the cube's pass: \(lastError())") }
      // The frame over the view's slice; the depth the compositor reads
      // cleared to the far plane (reverse Z), the cube's own depth staying
      // in the frame's image.
      if f3d_wgpu_target_draw(target, image.color, color, depths[map.textureIndex], UInt32(map.sliceIndex), 0) != 1 {
        print("f3d: the frame into the drawable: \(lastError())")
      }
    }
    // wgpu submits on a queue of its own: the present waits for it here.
    f3d_wgpu_finish(gpu)
    let commands = queue.makeCommandBuffer()!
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
