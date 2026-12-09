/// wgpu-native for visionOS: the pinned release's source, with the
/// multiview edits of `wgpu_native_multiview.dart` and the ones below,
/// built by cargo for `aarch64-apple-visionos` and
/// `aarch64-apple-visionos-sim` on stable Rust — since 1.0.0-rc.4,
/// experimental.
///
/// **Why edits at all.** wgpu-hal draws on Metal wherever
/// `target_vendor = "apple"` and knows visionOS, so the release's source
/// builds for it as it is. Two things are missing on top:
///
///  - wgpu-native closes its Metal functions of the C API
///    (`wgpuDeviceGetNativeMetalDevice`, `wgpuTextureGetNativeMetalTexture`,
///    the CAMetalLayer surface source) behind
///    `any(target_os = "ios", target_os = "macos")`; on visionOS they would
///    build as stubs that answer NULL. [wgpuVisionOsEdits] name visionos
///    beside the two, and keep the renderdoc feature (Linux and Android
///    only, in effect) off it as it is off iOS and macOS.
///  - the C API cannot take an `id<MTLTexture>` it did not make, and an
///    immersive space on visionOS draws only into such textures: the
///    compositor hands out new colour and depth textures each frame.
///    `wgpuDeviceCreateTextureFromMetalF3D` wraps one, through wgpu-hal's
///    `metal::Device::texture_from_raw` and wgpu-core's
///    `Global::create_texture_from_hal`; it builds on iOS and macOS too.
///
/// The hook has no visionOS target (the code assets name none), so nothing
/// builds this by itself: `tool/build_wgpu_native_visionos.dart` does, for
/// `examples/visionos_immersive`.
library;

import 'dart:io';

/// An exact text of a file, how many times it is there, and what takes
/// each place.
typedef WgpuSourceEdit = ({String file, String from, String to, int times});

/// The cfg that opens wgpu-native's Metal functions, and the same with
/// visionOS.
const String _appleCfg = 'any(target_os = "ios", target_os = "macos")';
const String _appleCfgVisionOs =
    'any(target_os = "ios", target_os = "macos", target_os = "visionos")';

/// The changes for visionOS, each made [WgpuSourceEdit.times] times. A text
/// that is there any other number of times fails the build, so a bump of
/// the release that moved one is told, never half applied.
const List<WgpuSourceEdit> wgpuVisionOsEdits = <WgpuSourceEdit>[
  (file: 'src/lib.rs', from: _appleCfg, to: _appleCfgVisionOs, times: 7),
  (file: 'src/conv.rs', from: _appleCfg, to: _appleCfgVisionOs, times: 2),
  (
    file: 'Cargo.toml',
    from:
        '[target.\'cfg(all(unix, not(target_os = "ios"), '
        'not(target_os = "macos")))\'.dependencies]\n',
    to:
        '[target.\'cfg(all(unix, not(target_os = "ios"), '
        'not(target_os = "macos"), not(target_os = "visionos")))\'.dependencies]\n',
    times: 1,
  ),
  (
    file: 'Cargo.toml',
    from:
        '[target.\'cfg(windows)\'.dependencies]\n'
        'hal = { workspace = true, features = ["dx12", "renderdoc"] }\n',
    to:
        '[target.\'cfg(windows)\'.dependencies]\n'
        'hal = { workspace = true, features = ["dx12", "renderdoc"] }\n'
        '\n'
        '# flutter3d: what wgpuDeviceCreateTextureFromMetalF3D names; the\n'
        '# versions wgpu-hal already locks.\n'
        '[target.\'cfg(target_vendor = "apple")\'.dependencies]\n'
        'objc2 = "0.6"\n'
        'objc2-metal = { version = "0.3", default-features = false, '
        'features = ["std", "MTLResource", "MTLTexture"] }\n',
    times: 1,
  ),
  (
    file: 'ffi/wgpu.h',
    from: '    void *wgpuTextureGetNativeMetalTexture(WGPUTexture texture);\n',
    to:
        '    void *wgpuTextureGetNativeMetalTexture(WGPUTexture texture);\n'
        '\n'
        '    /**\n'
        '     * flutter3d: a texture over an `id<MTLTexture>` made elsewhere, which\n'
        '     * `descriptor` describes as wgpu is to see it (its usage, format,\n'
        '     * size and layers those of the Metal texture). The texture is\n'
        '     * retained while the WGPUTexture lives. Returns NULL when the\n'
        '     * backend is not Metal or `metalTexture` is NULL.\n'
        '     */\n'
        '    WGPUTexture wgpuDeviceCreateTextureFromMetalF3D(WGPUDevice device, '
        'void *metalTexture, WGPUTextureDescriptor const *descriptor);\n',
    times: 1,
  ),
  (
    file: 'src/lib.rs',
    from:
        '#[no_mangle]\n'
        'pub unsafe extern "C" fn wgpuTextureAddRef(texture: native::WGPUTexture) {\n',
    to:
        '$_createTextureFromMetal'
        '#[no_mangle]\n'
        'pub unsafe extern "C" fn wgpuTextureAddRef(texture: native::WGPUTexture) {\n',
    times: 1,
  ),
];

/// The function the last edit adds, before `wgpuTextureAddRef`.
const String _createTextureFromMetal = r'''
/// flutter3d: a texture over an `id<MTLTexture>` made elsewhere, such as the
/// drawable a compositor hands out each frame, which `descriptor` describes
/// as wgpu is to see it. The texture is retained while the `WGPUTexture`
/// lives; NULL where the backend is not Metal or the texture is NULL.
#[no_mangle]
pub unsafe extern "C" fn wgpuDeviceCreateTextureFromMetalF3D(
    device: native::WGPUDevice,
    metal_texture: *mut c_void,
    descriptor: Option<&native::WGPUTextureDescriptor>,
) -> native::WGPUTexture {
    #[cfg(all(any(target_os = "ios", target_os = "macos", target_os = "visionos"), feature = "metal"))]
    {
        use objc2::rc::Retained;
        use objc2::runtime::ProtocolObject;
        use objc2_metal::MTLTexture;
        let (device_id, context, error_sink) = {
            let device = device.as_ref().expect("invalid device");
            (device.id, &device.context, &device.error_sink)
        };
        let descriptor = descriptor.expect("invalid descriptor");
        let Some(raw) = Retained::retain(metal_texture as *mut ProtocolObject<dyn MTLTexture>) else {
            return std::ptr::null();
        };
        let desc = wgt::TextureDescriptor {
            label: string_view_into_label(descriptor.label),
            size: conv::map_extent3d(&descriptor.size),
            mip_level_count: descriptor.mipLevelCount,
            sample_count: descriptor.sampleCount,
            dimension: conv::map_texture_dimension(descriptor.dimension)
                .unwrap_or(wgt::TextureDimension::D2),
            format: conv::map_texture_format(descriptor.format)
                .expect("invalid texture format for texture descriptor"),
            usage: from_u64_bits(descriptor.usage)
                .expect("invalid texture usage for texture descriptor"),
            view_formats: Vec::new(),
        };
        let (layers, depth) = match desc.dimension {
            wgt::TextureDimension::D3 => (1, desc.size.depth_or_array_layers),
            _ => (desc.size.depth_or_array_layers, 1),
        };
        let raw_type = raw.textureType();
        let hal_texture = hal::metal::Device::texture_from_raw(
            raw,
            desc.format,
            raw_type,
            layers,
            desc.mip_level_count,
            hal::CopyExtent {
                width: desc.size.width,
                height: desc.size.height,
                depth,
            },
        );
        let (texture_id, error) =
            context.create_texture_from_hal(Box::new(hal_texture), device_id, &desc, None);
        if let Some(cause) = error {
            handle_error(error_sink, cause, desc.label, "wgpuDeviceCreateTextureFromMetalF3D");
        }
        Arc::into_raw(Arc::new(WGPUTextureImpl {
            context: context.clone(),
            id: texture_id,
            error_sink: error_sink.clone(),
            surface_id: None,
            has_surface_presented: Arc::default(),
            data: TextureData {
                usage: descriptor.usage,
                dimension: descriptor.dimension,
                size: descriptor.size,
                format: descriptor.format,
                mip_level_count: descriptor.mipLevelCount,
                sample_count: descriptor.sampleCount,
            },
        }))
    }
    #[cfg(not(all(any(target_os = "ios", target_os = "macos", target_os = "visionos"), feature = "metal")))]
    {
        let _ = (device, metal_texture, descriptor);
        std::ptr::null()
    }
}

''';

/// [source] with [wgpuVisionOsEdits] made; the first text that is not
/// there as many times as it should be, or null when every edit was made.
String? applyWgpuVisionOsEdits(Directory source) {
  for (final edit in wgpuVisionOsEdits) {
    final file = File('${source.path}/${edit.file}');
    if (!file.existsSync()) return '${edit.file} is missing';
    final text = file.readAsStringSync();
    final found = edit.from.allMatches(text).length;
    if (found != edit.times) {
      return '${edit.file} holds $found times, not ${edit.times}:\n${edit.from}';
    }
    file.writeAsStringSync(text.replaceAll(edit.from, edit.to));
  }
  return null;
}

/// What cargo needs beside it to build for [triple], a visionOS one:
/// bindgen's clang pointed at the SDK of the device or of the simulator,
/// which `xcrun` finds. Empty for any other triple, or without Xcode.
Map<String, String> wgpuNativeVisionOsEnvironment(String triple) {
  final (sdk, clangTarget) = switch (triple) {
    'aarch64-apple-visionos' => ('xros', 'arm64-apple-xros'),
    'aarch64-apple-visionos-sim' => (
      'xrsimulator',
      'arm64-apple-xros-simulator',
    ),
    _ => (null, null),
  };
  if (sdk == null) return const <String, String>{};
  final result = Process.runSync('xcrun', <String>[
    '--sdk',
    sdk,
    '--show-sdk-path',
  ]);
  if (result.exitCode != 0) return const <String, String>{};
  final path = (result.stdout as String).trim();
  return <String, String>{
    'BINDGEN_EXTRA_CLANG_ARGS_${triple.replaceAll('-', '_')}':
        '--target=$clangTarget -isysroot $path',
  };
}
