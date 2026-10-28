/// The one name a backend is matched by: [BackendId].
///
/// **Here, below every layer, since 1.0.0-rc.2**, so the plugin manifest,
/// a shader compiler's refusal and the device registry speak the same
/// word for a backend. It lived in `flutter3d_hardware`, which the plugin
/// API and this package cannot see, and they kept strings of their own
/// beside it; `flutter3d_hardware` re-exports it from here.
library;

/// A backend's id: the short, lower-case name a material compiler, a plugin
/// manifest, a shader section, a conformance report and the device registry
/// match a device by, compared exactly.
///
/// **A string with its spellings written down.** An extension type over
/// `String` that implements it, so a `BackendId` passes wherever a `String`
/// is taken, compares equal to the same string, and costs nothing at run
/// time. The constants are the engine's own five; an outside backend makes
/// its own with `const BackendId('my_vulkan.vulkan')`, and that name is
/// fixed for good once the backend ships, because every compiler and
/// manifest written for it matches it.
///
/// **An undotted id is the engine's; an outside backend's has a dot**,
/// `<package>.<name>`, since 1.0.0-rc.3. A 1.x minor may add a backend under
/// a bare id, or a spelling [normalize] reads as one of its own, and a bare
/// id an outside backend had taken would then be captured: its compilers,
/// its manifests' `backends` and its `RuntimeShaders` lookups would match
/// the engine's device. A dotted id is never an engine id and never an
/// alias, so it stays the outside backend's for good ([isEngineSpace]).
///
/// **One word set, written by people as well as code.** A manifest or a
/// setting a person typed goes through [normalize] first, which reads the
/// engine's own ids in any case and the names its devices give
/// (`GraphicsDevice.backendName`: `WebGL2`, `the software rasteriser`), so
/// `WebGL2`, `webgl2` and `webgl` are one backend.
extension type const BackendId(String name) implements String {
  /// The software rasteriser of `flutter3d_cpu`.
  static const BackendId cpu = BackendId('cpu');

  /// Flutter GPU on Impeller, `flutter3d_impeller`.
  static const BackendId impeller = BackendId('impeller');

  /// WebGL2 in a browser, `flutter3d_webgl`.
  static const BackendId webgl = BackendId('webgl');

  /// WebGPU in a browser, `flutter3d_webgpu`.
  static const BackendId webgpu = BackendId('webgpu');

  /// wgpu-native, `flutter3d_wgpu`: the drawing device and the compute
  /// sidecar both answer it. `WgpuAdapterExtension.draws` tells the two
  /// apart; a manifest's `backends: [wgpu]` admits both, which is what a
  /// plugin written for wgpu-native's WGSL wants.
  static const BackendId wgpu = BackendId('wgpu');

  /// The engine's own backends, in the order above. An outside backend is
  /// not among them and needs not be: any name is a backend's id.
  static const List<BackendId> values = <BackendId>[
    cpu,
    impeller,
    webgl,
    webgpu,
    wgpu,
  ];

  /// The spellings, lower-cased, that mean one of the engine's own five:
  /// each id, and the `GraphicsDevice.backendName` each device gives.
  static const Map<String, BackendId> _aliases = <String, BackendId>{
    'cpu': cpu,
    'the software rasteriser': cpu,
    'impeller': impeller,
    'webgl': webgl,
    'webgl2': webgl,
    'webgpu': webgpu,
    'wgpu': wgpu,
    'the wgpu sidecar': wgpu,
  };

  /// [name] as a backend id: one of [values] for one of the engine's own
  /// backends, by its id or its device's name in any case (`WebGL2`,
  /// `webgl2` and `webgl` are [webgl]), and any other name exactly as
  /// written.
  ///
  /// **Exact, not by prefix, for a backend from outside.** It is matched by
  /// its own id, the one its device answers: `webgpu-dawn` is not the
  /// engine's WebGPU, and `Vulkan` stays `Vulkan`. **A dotted name is never
  /// read as an alias**, whatever a later minor adds to the table, so
  /// `my_vulkan.vulkan` is always itself.
  static BackendId normalize(String name) => name.contains('.')
      ? BackendId(name)
      : _aliases[name.toLowerCase()] ?? BackendId(name);

  /// Whether [id] is in the engine's space: undotted, the spelling of the
  /// engine's own ids and of any a minor adds. An outside backend's id is
  /// dotted (`<package>.<name>`) and answers false. `doctor` and a
  /// registry may warn on an outside backend that answers true.
  static bool isEngineSpace(String id) => !id.contains('.');
}
