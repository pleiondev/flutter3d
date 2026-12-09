// The scene opens straight into a full immersive space: the default scene
// role in Info.plist is the immersive one, so there is no window first.
import CompositorServices
import Metal
import SwiftUI

struct ImmersiveConfiguration: CompositorLayerConfiguration {
  func makeConfiguration(
    capabilities: LayerRenderer.Capabilities,
    configuration: inout LayerRenderer.Configuration
  ) {
    // The engine's frame holds sRGB bytes: a colour format that does not
    // encode them again where the compositor offers one, the sRGB one
    // otherwise (the target then decodes the frame first).
    let formats: [MTLPixelFormat]
    if #available(visionOS 26.0, *) {
      formats = capabilities.supportedColorFormats(options: [])
    } else {
      formats = capabilities.supportedColorFormats
    }
    configuration.colorFormat = formats.contains(.bgra8Unorm) ? .bgra8Unorm : .bgra8Unorm_srgb
    configuration.depthFormat = .depth32Float
    // Reverse Z, far first: what the engine's depth is written for.
    configuration.defaultDepthRange = SIMD2(immersiveFar, immersiveNear)
    // Layered: both eyes in one texture array, one slice each; this is the
    // layout a multiview pass (view mask 0b11) draws in one go.
    let layered = capabilities.supportedLayouts(options: []).contains(.layered)
    configuration.layout = layered ? .layered : .dedicated
  }
}

@main
struct VisionImmersiveApp: App {
  @State private var style: ImmersionStyle = .full

  init() { DartScene.start() }

  var body: some Scene {
    ImmersiveSpace(id: "scene") {
      CompositorLayer(configuration: ImmersiveConfiguration()) { layerRenderer in
        let renderer = Renderer(layerRenderer: layerRenderer)
        let thread = Thread { renderer.run() }
        thread.name = "flutter3d render"
        thread.start()
      }
    }
    .immersionStyle(selection: $style, in: .full)
  }
}
