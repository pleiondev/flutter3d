/// Builds and caches the pipelines and fragment shaders a frame draws with.
///
/// **A part of `renderer.dart`, not a file of its own**, for the same reason
/// `renderer_shadow_pass.dart` is: these are `Renderer`'s own methods, reading
/// and filling `Renderer`'s private caches, and widening those caches to
/// public just to reach them from an ordinary library would be a worse trade
/// than sharing this library's privacy through a `part`. The fields
/// themselves — `_pipelineCache`, `_fragmentShaders`, `targetPool` — stay
/// declared in `renderer.dart`: a `part` shares a *library's* scope, not a
/// single class body split across files, and an extension can only add
/// methods and getters, never instance state.
///
/// Only *private* methods live in this extension. `Renderer.dispose`, which
/// releases what these two caches hold, is public API a host application has
/// to be able to call — and a private extension's members are only in scope
/// inside the library that declares it, so `dispose` is a genuine member of
/// `Renderer` in `renderer.dart` instead. Learned by trying it here first: a
/// test outside this library could not see it.
part of 'renderer.dart';

/// Read by [Renderer.fallbackAlbedo] and [Renderer.fallbackNormal] after
/// [Renderer.dispose] has cleared them.
const String _kDisposedMessage =
    'Renderer.dispose() has already been called; this renderer is no '
    'longer usable.';

extension _RendererResources on Renderer {
  /// The HDR format, chosen once. Half floats rather than full: the extra
  /// range of `r32g32b32a32Float` buys nothing for light values and doubles
  /// the bandwidth of every post-processing read.
  ///
  /// Asked of the backend rather than fixed here.
  ///
  /// It was a constant, which read as a property of the engine and was a
  /// property of one backend: the format is renderable on one of them with
  /// nothing to enable, and on WebGL2 only because the device requests an
  /// extension when it makes its context. A backend that could not render to
  /// it had no way to say so, and the failure would have been an incomplete
  /// framebuffer — every draw discarded, no error, a black frame and correct
  /// counters.
  TextureFormat get hdrFormat => device.hdrColorFormat;

  /// [model]'s fragment stage — its opaque variant when [opaque] is, and the
  /// debug twin of whichever it is when [debug] is, which the caller has
  /// asked [_opaqueStageFor] and [_debugStageFor] are there.
  ShaderHandle _fragmentShaderFor(
    LightingModel model, {
    bool opaque = false,
    bool debug = false,
  }) {
    if (debug) return _debugStageFor(model, opaque: opaque)!;
    if (opaque) return _opaqueStageFor(model)!;
    return _fragmentShaders.putIfAbsent(model.shaderName, () {
      // `pbrLayeredFull` from a bundle that has no such stage — one built
      // before it, or a backend's own — draws as the layered model, its
      // three textures undrawn, as the material drew before it asked.
      final shader =
          shaders[model.shaderName] ??
          (identical(model, LightingModel.pbrLayeredFull)
              ? shaders[LightingModel.pbrLayered.shaderName]
              : null);
      if (shader == null) {
        // D15: a project's bundle carries the lighting models it declared;
        // the refusal names the need that brings this one.
        throw MissingShaderStageException.forStage(
          model.shaderName,
          backend: device.backendName,
          detail: 'Material "${model.label}" lights with it.',
        );
      }
      return shader;
    });
  }

  /// [model]'s variant with no reachable `discard` — `A1.2` — or null when
  /// no shader library the renderer was given has one.
  ///
  /// By name, `Pbr` and `PbrOpaque`, as a skinned material vertex stage is
  /// found: the engine's six lit models ship one, and a model from anywhere
  /// else that ships one too is drawn through it on the same terms.
  ///
  /// **Never the backend's variant of a stage somebody replaced.** An
  /// application that hands the renderer its own `Unlit` and no
  /// `UnlitOpaque` means its stage to draw: paired with the backend's opaque
  /// variant, every opaque draw ran the engine's shader and the
  /// application's never ran at all. A replaced stage with no variant of its
  /// own draws through the plain stage, as a model without one does.
  ShaderHandle? _opaqueStageFor(
    LightingModel model,
  ) => _opaqueStages.putIfAbsent(model.shaderName, () {
    final name = model.shaderName;
    final opaque = shaders['${name}Opaque'];
    if (opaque == null) return null;
    final ownPlain = device.shaders[name];
    final replaced = ownPlain != null && !identical(shaders[name], ownPlain);
    final backendsVariant = identical(opaque, device.shaders['${name}Opaque']);
    return replaced && backendsVariant ? null : opaque;
  });

  /// The twin with the debug views compiled in of [model]'s plain stage, or
  /// of its opaque variant when [opaque] — `<stage>Debug`, the stage compiled
  /// with `F3D_DEBUG_VIEWS` — or null when no shader library the renderer
  /// was given has one.
  ///
  /// **The stages every frame draws carry no debug view.** A branch on a
  /// uniform no frame takes still cost a phone a tenth of its frame, so the
  /// views live in stages of their own, drawn only while a view is on
  /// (`_drawsDebugView`). One twin per variant, not per model: the twin of
  /// the opaque variant keeps the variant's missing `discard`, without which
  /// the compiled code, and a few pixels of the picture beside the view,
  /// differ. A stage without a twin draws as itself and shows no view, as a
  /// material that writes its own `main` always has.
  ///
  /// **Never the backend's twin of a stage somebody replaced**, for the
  /// reason [_opaqueStageFor] gives.
  ShaderHandle? _debugStageFor(LightingModel model, {required bool opaque}) {
    final stage = opaque ? '${model.shaderName}Opaque' : model.shaderName;
    return _debugStages.putIfAbsent(stage, () {
      final debug = shaders['${stage}Debug'];
      if (debug == null) return null;
      final own = device.shaders[stage];
      final replaced = own != null && !identical(shaders[stage], own);
      final backendsTwin = identical(debug, device.shaders['${stage}Debug']);
      return replaced && backendsTwin ? null : debug;
    });
  }

  PipelineHandle _pipelineFor(
    LightingModel model, {
    required bool skinned,
    bool instanced = false,
    bool lightmapped = false,
    bool opaque = false,
    bool debug = false,
  }) {
    final key = _pipelineKey(
      model,
      skinned: skinned,
      instanced: instanced,
      lightmapped: lightmapped,
      opaque: opaque,
      debug: debug,
    );
    // Timed, and over `FramePacing.stallThreshold` reported with what asked
    // for it — `A1.7`. The stages are resolved inside the timing: finding
    // and linking a material's stage is part of what the frame waits for.
    return _pipelineCache.putIfAbsent(
      key,
      () => _timedBuild(
        () {
          return device.createPipelineFrom(
            _pipelineStages(
              model,
              skinned: skinned,
              instanced: instanced,
              lightmapped: lightmapped,
              opaque: opaque,
              debug: debug,
            ),
          );
        },
        material: model.shaderName,
        vertexShader: model.vertexShaderName,
        geometry: instanced
            ? PipelineGeometry.instanced
            : skinned
            ? PipelineGeometry.skinned
            : lightmapped
            ? PipelineGeometry.lightmapped
            : PipelineGeometry.plain,
        opaque: opaque,
      ),
    );
  }

  /// [_pipelineFor] through `GraphicsDevice.createPipelineAsync`, for
  /// [Renderer.warmUpInSlices]: where the device compiles off the thread
  /// (WebGPU, WebGL2 with `KHR_parallel_shader_compile`) the link no longer
  /// holds up the loading screen, and where it cannot the future is already
  /// complete. Kept in the same cache under the same key; a pipeline a frame
  /// linked while this one was compiling wins, and this one goes back.
  ///
  /// **A link that was out when the stages changed is not cached.** A shader
  /// reload (`relinkShaders`) or a change of the added materials empties the
  /// cache while a link may still be compiling the stages of before; that
  /// link goes back when it completes, and the next use links the stages of
  /// now. A warm-up asked for after the change starts a link of its own
  /// rather than waiting on the old one.
  Future<void> _pipelineForAsync(
    LightingModel model, {
    required bool skinned,
    bool instanced = false,
    bool lightmapped = false,
    bool opaque = false,
    bool debug = false,
  }) {
    final key = _pipelineKey(
      model,
      skinned: skinned,
      instanced: instanced,
      lightmapped: lightmapped,
      opaque: opaque,
      debug: debug,
    );
    if (_pipelineCache.containsKey(key)) return Future<void>.value();
    final pending = _linking[key];
    if (pending != null) return pending;
    final link = _linkAsync(
      key,
      model,
      skinned: skinned,
      instanced: instanced,
      lightmapped: lightmapped,
      opaque: opaque,
      debug: debug,
    );
    _linking[key] = link;
    return link.whenComplete(() {
      // A link started after a reload may stand under the key by now.
      if (identical(_linking[key], link)) _linking.remove(key);
    });
  }

  Future<void> _linkAsync(
    String key,
    LightingModel model, {
    required bool skinned,
    required bool instanced,
    required bool lightmapped,
    required bool opaque,
    required bool debug,
  }) async {
    final generation = _stageGeneration;
    final pipeline = await device.createPipelineFromAsync(
      _pipelineStages(
        model,
        skinned: skinned,
        instanced: instanced,
        lightmapped: lightmapped,
        opaque: opaque,
        debug: debug,
      ),
    );
    if (generation != _stageGeneration || _pipelineCache.containsKey(key)) {
      pipeline.dispose();
    } else {
      _pipelineCache[key] = pipeline;
    }
  }

  /// The key [_pipelineFor] caches a pipeline under.
  String _pipelineKey(
    LightingModel model, {
    required bool skinned,
    required bool instanced,
    required bool lightmapped,
    required bool opaque,
    required bool debug,
  }) {
    assert(!(skinned && instanced), 'a skinned batch is not a thing here');
    assert(
      !(lightmapped && (skinned || instanced)),
      'a lightmap is baked onto a level, which is neither skinned nor batched',
    );
    // **The vertex stage is part of the key — `gfx-75n`.** It used to be the
    // fragment stage's name alone, which was complete while the vertex side was
    // fixed. Two materials that light the same way and displace differently
    // are two pipelines, and keying on the fragment name would have handed the
    // second one the first one's.
    final vertex = model.vertexShaderName;
    final name = vertex == null
        ? model.shaderName
        : '$vertex+${model.shaderName}';
    final variant = opaque ? '$name/opaque' : name;
    final staged = debug ? '$variant/debug' : variant;
    return instanced
        ? 'instanced/$staged'
        : skinned
        ? 'skinned/$staged'
        : lightmapped
        ? 'lightmapped/$staged'
        : staged;
  }

  /// The stages and the layout [_pipelineFor] links.
  PipelineDescriptor _pipelineStages(
    LightingModel model, {
    required bool skinned,
    required bool instanced,
    required bool lightmapped,
    required bool opaque,
    required bool debug,
  }) => instanced
      ? PipelineDescriptor(
          vertex:
              _materialVariantStage(model, VertexStageVariant.instanced) ??
              _instancedVertexShader,
          fragment: _fragmentShaderFor(model, opaque: opaque, debug: debug),
          layout: _kInstancedLayout,
        )
      : PipelineDescriptor(
          vertex: _vertexShaderFor(
            model,
            skinned: skinned,
            lightmapped: lightmapped,
          ),
          fragment: _fragmentShaderFor(model, opaque: opaque, debug: debug),
        );

  /// The vertex stage this draw goes through — `gfx-75n`.
  ///
  /// The engine's own unless the material brought one, which is the seam this
  /// row exists for. Instanced and lightmapped draws keep the engine's: both
  /// read a second buffer whose layout the engine declares, and a stage
  /// supplied from outside cannot be held to a layout it has never seen.
  ShaderHandle _vertexShaderFor(
    LightingModel model, {
    required bool skinned,
    required bool lightmapped,
  }) {
    final supplied = model.vertexShaderName;
    if (lightmapped) {
      return _materialVariantStage(model, VertexStageVariant.lightmapped) ??
          _lightmappedVertexShader;
    }
    if (supplied == null) {
      return skinned
          ? _skinnedVertexShader
          : lightmapped
          ? _lightmappedVertexShader
          : _vertexShader;
    }

    // One name, two stages: the skinned entry point is the given name with
    // `Skinned` on the end, the same relationship `MeshVertex` and
    // `MeshSkinnedVertex` already have. A material drawn only on props need
    // never ship the second, and one that is drawn on a character and did not
    // is told which name was wanted rather than silently drawing the bind pose.
    final wanted = skinned ? '${supplied}Skinned' : supplied;
    return _materialVertexShaders.putIfAbsent(wanted, () {
      final shader = shaders[wanted];
      if (shader == null) {
        throw MissingShaderStageException.forStage(
          wanted,
          backend: device.backendName,
          detail:
              'Material "${model.label}" asks for it as its vertex stage, '
              'and no shader library the renderer was given answers to it. '
              '${skinned ? 'This is the skinned half of "$supplied": a '
                        'material drawn on a skinned mesh needs both. ' : ''}'
              'Pass it to Renderer.create as `materials:`, or rebuild the '
              "backend's bundle with it in.",
        );
      }
      return shader;
    });
  }
}

extension _MaterialVariants on Renderer {
  /// [model]'s own vertex stage for [variant] — `<name>Instanced`,
  /// `<name>Lightmapped` — when it lists the variant (D22b), or null for
  /// the engine's. A listed stage no library answers to is refused by name,
  /// as a material's skinned half is.
  ShaderHandle? _materialVariantStage(
    LightingModel model,
    VertexStageVariant variant,
  ) {
    final supplied = model.vertexShaderName;
    if (supplied == null || !model.vertexVariants.contains(variant)) {
      return null;
    }
    final wanted = '$supplied${variant.suffix}';
    return _materialVertexShaders.putIfAbsent(wanted, () {
      final shader = shaders[wanted];
      if (shader == null) {
        throw MissingShaderStageException.forStage(
          wanted,
          backend: device.backendName,
          detail:
              'Material "${model.label}" lists it as its ${variant.name} '
              'vertex stage, and no shader library the renderer was given '
              'answers to it. Pass it to Renderer.create as `materials:`, or '
              "rebuild the backend's bundle with it in.",
        );
      }
      return shader;
    });
  }
}

/// The vertex layouts of the engine's geometry that a material's own vertex
/// stage reads (D22b): what `VertexStageVariant.instanced` is drawn with.
abstract final class MeshVertexLayouts {
  /// An instanced draw: the standard vertex in slot 0, one per vertex, and
  /// the instance's rows, colour and own four numbers in slot 1, one per
  /// instance (`i_row0`–`i_row2`, `i_color`, `i_data`).
  static VertexLayoutDescriptor get instanced => _kInstancedLayout;
}

/// The two slots an instanced draw binds: the standard vertex in slot 0, one
/// per vertex, and the placement in slot 1, one per instance.
///
/// Declared rather than read off the shader, because a shader's `in`
/// declarations say what the attributes are and not which buffer each comes
/// from; the split is what this spec exists to state, and `InstancedMeshNode`
/// says what slot 1 holds.
final VertexLayoutDescriptor _kInstancedLayout = VertexLayoutDescriptor(
  <BufferLayout>[
    BufferLayout(
      strideInBytes: VertexLayout.standard.strideInBytes,
      attributes: <InputAttribute>[
        for (final MapEntry(key: name, value: format)
            in const <String, VertexFormat>{
              'position': VertexFormat.float32x3,
              'normal': VertexFormat.float32x3,
              'texcoord': VertexFormat.float32x2,
              'tangent': VertexFormat.float32x4,
              'color': VertexFormat.float32x4,
            }.entries)
          InputAttribute(
            name: name,
            format: format,
            offsetInBytes: VertexLayout.standard.floatOffsetOf(name) * 4,
          ),
      ],
    ),
    const BufferLayout(
      strideInBytes: InstancedMeshNode.strideInBytes,
      stepMode: VertexStepMode.instance,
      attributes: <InputAttribute>[
        InputAttribute(name: 'i_row0', format: VertexFormat.float32x4),
        InputAttribute(
          name: 'i_row1',
          format: VertexFormat.float32x4,
          offsetInBytes: 16,
        ),
        InputAttribute(
          name: 'i_row2',
          format: VertexFormat.float32x4,
          offsetInBytes: 32,
        ),
        InputAttribute(
          name: 'i_color',
          format: VertexFormat.float32x4,
          offsetInBytes: 48,
        ),
        // `P8`: the instance's own four numbers, a material's `instance`.
        InputAttribute(
          name: 'i_data',
          format: VertexFormat.float32x4,
          offsetInBytes: 64,
        ),
      ],
    ),
  ],
);

// `Renderer.dispose` is not declared here. An extension's members are only
// in scope where the extension itself is — and this one is private, visible
// only inside this library — so a public method a host application must be
// able to call has to be a genuine member of the class, declared where the
// class is. Find it in `renderer.dart`, beside the fallback-texture getters
// it clears.
