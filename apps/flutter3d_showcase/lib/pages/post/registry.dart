/// What runs on each page of the `post` category.
///
/// A page id maps to a builder that makes a fresh demo every time the page is
/// opened, so a demo's own state never survives a visit.
library;

import 'package:flutter3d_showcase/pages/post/adaptive_resolution.dart';
import 'package:flutter3d_showcase/pages/post/ambient_occlusion.dart';
import 'package:flutter3d_showcase/pages/post/anti_aliasing.dart';
import 'package:flutter3d_showcase/pages/post/auto_exposure.dart';
import 'package:flutter3d_showcase/pages/post/bloom.dart';
import 'package:flutter3d_showcase/pages/post/color_grading.dart';
import 'package:flutter3d_showcase/pages/post/colour_vision.dart';
import 'package:flutter3d_showcase/pages/post/debug_views.dart';
import 'package:flutter3d_showcase/pages/post/depth_of_field.dart';
import 'package:flutter3d_showcase/pages/post/disabled_passes.dart';
import 'package:flutter3d_showcase/pages/post/effect_history.dart';
import 'package:flutter3d_showcase/pages/post/high_contrast.dart';
import 'package:flutter3d_showcase/pages/post/horizon_occlusion.dart';
import 'package:flutter3d_showcase/pages/post/lens_effects.dart';
import 'package:flutter3d_showcase/pages/post/light_shafts.dart';
import 'package:flutter3d_showcase/pages/post/local_exposure.dart';
import 'package:flutter3d_showcase/pages/post/lut_grading.dart';
import 'package:flutter3d_showcase/pages/post/motion_blur.dart';
import 'package:flutter3d_showcase/pages/post/msaa.dart';
import 'package:flutter3d_showcase/pages/post/render_post.dart';
import 'package:flutter3d_showcase/pages/post/screen_space_reflections.dart';
import 'package:flutter3d_showcase/pages/post/shockwave.dart';
import 'package:flutter3d_showcase/pages/post/spatial_upscale.dart';
import 'package:flutter3d_showcase/pages/post/surface_buffer.dart';
import 'package:flutter3d_showcase/pages/post/temporal_anti_aliasing.dart';
import 'package:flutter3d_showcase/pages/post/tone_mapping.dart';
import 'package:flutter3d_showcase/pages/post/viewport_shading.dart';
import 'package:flutter3d_showcase/pages/post/xray.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// How to build each page of the category, by page id; joined into the app's
/// `kDemos`.
final Map<String, DemoBuilder> postDemos = <String, DemoBuilder>{
  'bloom': BloomDemo.new,
  'ambient-occlusion': AmbientOcclusionDemo.new,
  'adaptive-resolution': AdaptiveResolutionDemo.new,
  'anti-aliasing': AntiAliasingDemo.new,
  'auto-exposure': AutoExposureDemo.new,
  'tone-mapping': ToneMappingDemo.new,
  'surface-buffer': SurfaceBufferDemo.new,
  'color-grading': ColorGradingDemo.new,
  'lut-grading': LutGradingDemo.new,
  'light-shafts': LightShaftsDemo.new,
  'msaa': MsaaDemo.new,
  'render-post': RenderPostDemo.new,
  'screen-space-reflections': ScreenSpaceReflectionsDemo.new,
  'disabled-passes': DisabledPassesDemo.new,
  'depth-of-field': DepthOfFieldDemo.new,
  'viewport-shading': ViewportShadingDemo.new,
  'xray': XrayDemo.new,
  'temporal-anti-aliasing': TemporalAntiAliasingDemo.new,
  'motion-blur': MotionBlurDemo.new,
  'spatial-upscale': SpatialUpscaleDemo.new,
  'horizon-occlusion': HorizonOcclusionDemo.new,
  'local-exposure': LocalExposureDemo.new,
  'high-contrast': HighContrastDemo.new,
  'lens-effects': LensEffectsDemo.new,
  'debug-views': DebugViewsDemo.new,
  'colour-vision': ColourVisionDemo.new,
  'shockwave': ShockwaveDemo.new,
  'effect-history': EffectHistoryDemo.new,
};
