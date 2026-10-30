/// `RenderSettings.multiview`: a frame's views drawn in one scene pass, into
/// the layers of one target, where the frame and the device allow — since
/// 1.0.0-rc.3.
///
/// A `part` of `renderer.dart` — see `renderer_shadow_pass.dart` for why.
///
/// **What is decided here, and what is not.** The scene pass asks
/// [_Multiview._multiviewFor] before it opens; the answer is either a
/// [_MultiviewFrame], with the layered target, each view's matrix and the
/// transform that takes the first view's clip space to it, or the sentence
/// saying why the frame draws its views a viewport at a time as it always
/// has. Everything after the scene pass is untouched: the layers are copied
/// to the views' rectangles of the scene target as soon as the pass is
/// submitted, and every later pass reads the picture it always read.
part of 'renderer.dart';

/// What a frame drawn in one multiview pass draws with.
final class _MultiviewFrame {
  _MultiviewFrame({
    required this.color,
    required this.depth,
    required this.rect,
    required this.targets,
    required this.drawMatrices,
    required this.transforms,
    required this.frustum,
    this.colorMsaa,
  });

  /// The layered colour target, a layer per view, in the scene's format:
  /// what the layers are copied out of.
  final TextureHandle color;

  /// Its depth, a layer per view; multisampled as [colorMsaa] is, where
  /// there is one.
  final TextureHandle depth;

  /// The multisampled layered colour the pass draws into and resolves into
  /// [color], or null where the pass draws one sample a pixel — since
  /// 1.0.0-rc.3, on a device with `DeviceFeature.multiviewMultisample`.
  final TextureHandle? colorMsaa;

  /// One layer's rectangle: every view draws through it.
  final ScreenRect rect;

  /// Each view's rectangle of the scene target, where its layer is copied.
  final List<ScreenRect> targets;

  /// Each view's draw matrix, at the camera's own near plane.
  final List<vm.Matrix4> drawMatrices;

  /// Each view's draw matrix times the inverse of the first's:
  /// `RenderPassDescriptor.viewTransforms`.
  final List<Float32List> transforms;

  /// What the one render list is culled against: every view's frustum.
  final vm.Frustum frustum;

  /// How many views the pass draws.
  int get views => targets.length;

  /// Every view, a bit each.
  int get viewMask => (1 << views) - 1;
}

/// A frustum that keeps what any of several views can see: the render list
/// a multiview pass draws is culled once for all of them.
///
/// **Only the box test is the union**, which is the one the render list
/// asks; the planes are the first view's, which the tree reads to accept a
/// whole branch inside them, and a branch inside the first view is inside
/// the union.
final class _ViewsFrustum extends vm.Frustum {
  _ViewsFrustum(this._each) {
    copyFrom(_each.first);
  }

  final List<vm.Frustum> _each;

  @override
  bool intersectsWithAabb3(vm.Aabb3 aabb) {
    for (final frustum in _each) {
      if (frustum.intersectsWithAabb3(aabb)) return true;
    }
    return false;
  }
}

extension _Multiview on Renderer {
  /// Whether [ordered] is drawn in one multiview pass this frame, and with
  /// what; or why not, null when nothing asked.
  ///
  /// [surfaceIsRead], [keeps] and [albedoIsRead] are the scene pass's own
  /// answers: a pass that attaches the surface buffer or keeps its depth
  /// for a pass after it draws a viewport at a time, since the passes after
  /// it read those per view from the scene target's rectangles.
  ///
  /// [samples] is what the frame multisamples with, one for none: above
  /// one, on a device that multisamples a multiview pass, the layers are
  /// drawn with as many and resolved; elsewhere the pass draws one sample a
  /// pixel, as it did before 1.0.0-rc.3.
  ({_MultiviewFrame? frame, String? declined}) _multiviewFor({
    required Scene scene,
    required List<CameraView> ordered,
    required RenderSettings settings,
    required int width,
    required int height,
    required bool surfaceIsRead,
    required bool keeps,
    required bool reversed,
    int samples = 1,
  }) {
    if (!settings.multiview) return (frame: null, declined: null);
    String? why() {
      final views = ordered.length;
      if (views < 2) return 'the frame has one view';
      if (!device.features.has(DeviceFeature.multiview)) {
        return 'this device has no multiview';
      }
      if (views > device.limits.maxMultiviewViews) {
        return 'the frame has $views views and this device draws at most '
            '${device.limits.maxMultiviewViews} at once';
      }
      if (!device.features.has(DeviceFeature.textureArrays) ||
          !device.features.has(DeviceFeature.textureCopy)) {
        return 'this device cannot copy layers into the scene target';
      }
      if (surfaceIsRead) {
        return 'a pass in this frame reads the surface buffer, per view';
      }
      if (keeps) {
        return 'a pass after the scene loads its depth, per view';
      }
      final first = Renderer._viewportPixels(
        ordered.first.viewportFraction,
        width,
        height,
      );
      for (final view in ordered) {
        if (_windows[view] != null) {
          return 'a view is drawn as a window of a larger frame';
        }
        final rect = Renderer._viewportPixels(
          view.viewportFraction,
          width,
          height,
        );
        if (rect.width != first.width || rect.height != first.height) {
          return 'the views are not all the same size';
        }
      }
      if (settings.clusteredLights &&
          !_frameLights.anyChannelled &&
          _frameLights.candidates.length > LightBuffer.maxLights) {
        return 'the frame has more lights than the list holds, and their '
            'cells are cut per view';
      }
      if (scene.billboards.isNotEmpty) {
        return 'the scene has billboards, which turn to each view';
      }
      if (settings.planarReflections.enabled && scene.reflectors.isNotEmpty) {
        return 'planar reflections are drawn per view';
      }
      return null;
    }

    final declined = why();
    if (declined != null) return (frame: null, declined: declined);

    final first = Renderer._viewportPixels(
      ordered.first.viewportFraction,
      width,
      height,
    );
    final rect = ScreenRect(
      x: 0,
      y: 0,
      width: first.width,
      height: first.height,
    );
    final drawMatrices = <vm.Matrix4>[
      for (final view in ordered)
        _rasterViewProjection(
          view.camera,
          rect,
          settings,
          reversed: reversed,
          near: view.camera.projection.near,
        ),
    ];
    final inverse = vm.Matrix4.copy(drawMatrices.first);
    if (inverse.invert() == 0.0) {
      return (frame: null, declined: 'the first view\'s matrix has no inverse');
    }
    final views = ordered.length;
    final hdrFormat = _hdrColor!.format;
    final multisampled =
        samples > 1 && device.features.has(DeviceFeature.multiviewMultisample);
    TextureHandle layered(
      TextureHandle? kept,
      TextureFormat format, {
      int sampleCount = 1,
    }) {
      if (kept != null &&
          kept.width == rect.width &&
          kept.height == rect.height &&
          kept.depthOrArrayLayers == views &&
          kept.format == format &&
          kept.sampleCount == sampleCount) {
        return kept;
      }
      _destroyAfterFrame(kept);
      return device.createTexture(
        TextureDescriptor(
          width: rect.width,
          height: rect.height,
          format: format,
          dimension: TextureDimension.d2Array,
          depthOrArrayLayers: views,
          sampleCount: sampleCount,
          usage: sampleCount > 1
              ? TextureUsage.renderTarget
              : TextureUsage.standard,
          storageMode: sampleCount > 1
              ? StorageMode.deviceTransient
              : StorageMode.devicePrivate,
          label: sampleCount > 1 ? 'scene views, multisampled' : 'scene views',
        ),
      );
    }

    final color = _multiviewColor = layered(_multiviewColor, hdrFormat);
    final depthSamples = multisampled ? samples : 1;
    final depth = _multiviewDepth = layered(
      _multiviewDepth,
      device.defaultDepthStencilFormat,
      sampleCount: depthSamples,
    );
    final TextureHandle? colorMsaa;
    if (multisampled) {
      colorMsaa = _multiviewColorMsaa = layered(
        _multiviewColorMsaa,
        hdrFormat,
        sampleCount: samples,
      );
    } else {
      colorMsaa = null;
      _destroyAfterFrame(_multiviewColorMsaa);
      _multiviewColorMsaa = null;
    }
    return (
      frame: _MultiviewFrame(
        color: color,
        depth: depth,
        colorMsaa: colorMsaa,
        rect: rect,
        targets: <ScreenRect>[
          for (final view in ordered)
            Renderer._viewportPixels(view.viewportFraction, width, height),
        ],
        drawMatrices: drawMatrices,
        transforms: <Float32List>[
          for (final matrix in drawMatrices)
            Float32List.fromList((matrix * inverse as vm.Matrix4).storage),
        ],
        frustum: _ViewsFrustum(<vm.Frustum>[
          for (final view in ordered)
            _DepthConvention._viewFrustum(
              _drawViewProjection(view.camera, rect, settings),
            ),
        ]),
      ),
      declined: null,
    );
  }

  /// Copies each view's layer of [frame]'s target to its rectangle of
  /// [scene], where every pass after the scene reads it.
  void _unfoldViews(_MultiviewFrame frame, TextureHandle scene) {
    final copies = device.beginTransferPass(label: '$_passLabel (views)');
    for (var i = 0; i < frame.views; i++) {
      final target = frame.targets[i];
      copies.copyTextureToTexture(
        TextureCopyLocation(frame.color, z: i),
        TextureCopyLocation(scene, x: target.x, y: target.y),
        width: math.min(frame.rect.width, target.width),
        height: math.min(frame.rect.height, target.height),
      );
    }
    copies.submit();
  }
}
