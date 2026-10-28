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
/// its own with `const BackendId('acme_vulkan.vulkan')`, and that name is
/// fixed for good once the backend ships, because every compiler and
/// manifest written for it matches it.
///
/// **Undotted ids are the engine's.** The five of 1.0 ([values]) are frozen
/// as they are, a backend the engine adds later is `f3d.<name>`, and an
/// outside backend is `<package>.<name>`, so no later engine constant or
/// [normalize] alias can take a name an outside compiler, manifest or
/// shader section already matches by. [normalize] never aliases a dotted
/// name. `doctor` notes a plugin manifest naming an undotted backend that
/// is not one of the five.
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

  /// wgpu-native through the sidecar library, `flutter3d_wgpu`.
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
  /// engine's WebGPU, and `Vulkan` stays `Vulkan`.
  static BackendId normalize(String name) => name.contains('.')
      ? BackendId(name)
      : _aliases[name.toLowerCase()] ?? BackendId(name);

  /// Whether [id] is a name only the engine gives a backend: one of the
  /// five undotted ids of 1.0, or `f3d.<name>`. An outside backend's
  /// `<package>.<name>` is not, and neither is any other undotted name,
  /// which an outside backend should not take.
  static bool isEngine(String id) =>
      values.contains(id) || id.startsWith('f3d.');
}
