/// The OpenXR extensions a session asks for, and what each one lets it do.
library;

import 'package:flutter3d_app/flutter3d_app.dart' show XrCapability;

import 'openxr_runtime.dart';

/// The extension names a session enables, and the [XrCapability] each
/// gives.
///
/// **One table, so a capability is never reported for an extension the
/// runtime did not enable.** A session's `XrSession.capabilities` is what
/// [capabilitiesOf] reads off an opened runtime, and the port enables
/// exactly [requested]: a capability, the extension behind it and the
/// call that uses it agree in one place.
abstract final class OpenXrExtensions {
  /// `XR_KHR_vulkan_enable2`: the graphics binding the native port draws
  /// its swapchains through.
  static const String vulkan = 'XR_KHR_vulkan_enable2';

  /// `XR_KHR_android_create_instance`: an instance on Android.
  static const String androidCreateInstance = 'XR_KHR_android_create_instance';

  /// `XR_EXT_hand_tracking`.
  static const String handTracking = 'XR_EXT_hand_tracking';

  /// `XR_FB_passthrough`: the cameras as a layer.
  static const String passthrough = 'XR_FB_passthrough';

  /// `XR_KHR_composition_layer_cylinder`.
  static const String cylinderLayer = 'XR_KHR_composition_layer_cylinder';

  /// `XR_EXT_local_floor`: a floor-level space where the session began.
  static const String localFloor = 'XR_EXT_local_floor';

  /// `XR_MSFT_unbounded_reference_space`.
  static const String unbounded = 'XR_MSFT_unbounded_reference_space';

  /// `XR_FB_display_refresh_rate`.
  static const String refreshRate = 'XR_FB_display_refresh_rate';

  /// `XR_META_environment_depth`: the room's depth, an image per eye, which
  /// hides the scene behind a hand or a table.
  static const String environmentDepth = 'XR_META_environment_depth';

  /// Interaction profiles beyond the core ones, bound where enabled: hands
  /// as controllers, Pico 4's and Touch Plus.
  static const List<String> profiles = <String>[
    'XR_EXT_hand_interaction',
    'XR_BD_controller_interaction',
    'XR_META_touch_controller_plus',
  ];

  /// Every extension a session asks for: each enabled where the runtime
  /// lists it, and each one the shim uses.
  static Set<String> get requested => <String>{
    vulkan,
    androidCreateInstance,
    handTracking,
    passthrough,
    cylinderLayer,
    localFloor,
    unbounded,
    refreshRate,
    environmentDepth,
    ...profiles,
  };

  /// What a runtime described by [system] can do.
  ///
  /// Immersive VR always: a head-mounted display is what was asked for.
  /// Immersive AR and passthrough where the room shows through, by a blend
  /// mode or the passthrough layer. Hands where the extension is enabled
  /// and the system says it tracks them. Haptics and quad layers are core
  /// OpenXR; cylinder layers need their extension. Depth occlusion where
  /// the environment depth extension is enabled and the system says it
  /// measures the room. Eye gaze, anchors, planes, scene meshes and light
  /// estimation are extensions this version does not bind, so they are
  /// refused by name.
  static Set<XrCapability> capabilitiesOf(OpenXrSystemInfo system) {
    final has = system.extensions.contains;
    final showsRoom =
        system.blendModes.any((OpenXrBlendMode mode) => mode.showsRoom) ||
        has(passthrough);
    return <XrCapability>{
      XrCapability.immersiveVr,
      if (showsRoom) ...<XrCapability>[
        XrCapability.immersiveAr,
        XrCapability.passthrough,
      ],
      if (has(handTracking) && system.handTracking) XrCapability.hands,
      XrCapability.haptics,
      XrCapability.quadLayers,
      if (has(cylinderLayer)) XrCapability.cylinderLayers,
      if (has(environmentDepth) && system.environmentDepth)
        XrCapability.depthOcclusion,
    };
  }
}
