// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_reads_no_clock, flutter3d_lints/step_uses_portable_math

/// The scene pass: every mesh the camera can see, encoded into one draw list.
///
/// A `part` of `renderer.dart` — see `renderer_shadow_pass.dart` for why.
///
/// The largest of the passes by a wide margin, and the one everything else
/// exists to support: the shadow passes fill what it samples, the post passes
/// work on what it wrote.
///
/// Encoding one mesh node — pipeline, uniforms, textures, draw — lives next
/// door in `renderer_mesh_encode.dart`: it is a self-contained procedure
/// reused by the view-model pass, whereas what stays here is specific to
/// iterating this frame's views and building the render list they draw from.
part of 'renderer.dart';

extension _ScenePasses on Renderer {
  /// Draws every view of the world into the HDR target, submits it, and
  /// returns what the pass counted.
  ///
  /// Views share a single render pass and clear: viewports do not overlap in the
  /// split-screen case, and one pass is both cheaper and simpler than a pass per
  /// view. Views are drawn in ascending priority.
  ///
  /// The body of [_SceneNode], extracted before the node existed so that the
  /// move was verifiable on its own: it changed no behaviour, so the goldens had
  /// to match byte for byte, and a refactor that moves the picture moved
  /// something else too.
  ///
  /// It owns the render target, the command buffer and the pass, which is what
  /// a node has to own. Ordering against the shadow passes is by *submission* —
  /// they build and submit their own command buffers before this one, and the
  /// queue runs buffers in the order they were submitted. That is the fact that
  /// makes the graph cheap to adopt here: it has to derive a submission order,
  /// not take over how passes are built.
  ///
  /// [surfaceIsRead] is the graph's answer about the frame that is running, not
  /// a setting: it decides both whether the second attachment is present and
  /// whether the pass may multisample, and those two must agree.
  ///
  /// [split] draws the opaque half alone and keeps the rest for the
  /// transparent pass that follows a copy of the scene — `M3`, see
  /// `renderer_transmission_pass.dart`. The kept draws come back on the
  /// result.
  ///
  /// [shadows] is the same shape of answer: every map this pass samples, taken
  /// from the frame by the node that declared it and handed down rather than
  /// looked up here. The atlases used to be the exception — bound deep in
  /// [_encodeNode] straight out of a renderer field, because the view model
  /// reaches that same code through [RenderServices.encodeScene] and only one
  /// of the two callers declared the read. Two nodes and one binding site is
  /// still true; what changed is that each of them now answers for itself.
  ///
  /// [contributors] are handed in rather than looked up. A node that reaches
  /// into a global registry cannot be a node somebody else supplies, which is
  /// the whole point of the extension model — and the distinction it makes is
  /// the one the migration keeps running into: a contributor draws *into* this
  /// pass, so it takes the pass as an argument, while a node *owns* one and
  /// therefore cannot be handed one. That is why there are two contexts:
  /// `ContributorFrame` carries a pass and `RenderFrame` does not.
  _ScenePass _encodeScene({
    required Scene scene,
    required List<CameraView> ordered,
    required RenderSettings settings,
    required int width,
    required int height,
    required SceneShadows shadows,
    required _SceneProbes probes,
    required FramePassState passState,
    required int lightOverflowCount,
    required List<PassContributor> contributors,
    required bool surfaceIsRead,
    bool albedoIsRead = false,
    bool split = false,
    TextureHandle Function()? displayTarget,
  }) {
    final hdr = _hdrColor!;
    // `A3`: nothing left over from a frame whose composite did not run.
    _displayLayer = null;
    var culled = 0;
    final debugLines = 0;
    var lightOverflow = 0;
    // No multisampling while the surface buffer is wanted, and that is a
    // correctness matter rather than a budget one. Attachments in one target
    // must agree on sample count, so the surface buffer would be resolved by
    // averaging — and the average of two octahedrally encoded normals is not
    // the encoding of any normal. Every silhouette pixel would decode to a
    // direction belonging to neither face, which a reflection shows as a
    // fringe of wrong angles along every edge.
    //
    // A golden caught this before any reflection did: surface-buffer sat just
    // outside its tolerance, every differing pixel on an edge, and which
    // pixels differed changed between runs.
    //
    // Nor under weighted blended transparency — `R8`: its layers are drawn
    // after this pass against the depth it stores, into one-sample targets
    // the resolve reads, so the depth is one-sample too.
    final orderIndependent =
        settings.transparency == TransparencyMode.weightedBlended;
    // Nor on a frame split around a copy of the scene — `M3`: its second
    // pass loads the colour and the depth this one leaves, and the
    // multisampled pair is tile memory that keeps nothing past the pass.
    final defers = orderIndependent || split;
    // Nor on a frame that holds a display-referred surface — `A3`: its layer
    // is drawn after this pass against the depth it stores. Only with a
    // node to lend the layer's target; without one they draw as light.
    final display =
        displayTarget != null &&
        _DisplayPasses._holdsDisplayReferred(scene, ordered);
    final keeps = defers || display;
    // `A2.8`: one convention for the frame's depth, which every pass that
    // loads it after this one reads back from the field.
    final reversed = _reversedFor(settings);
    // `RenderSettings.multiview`: the views in the layers of one target, in
    // one pass, where the frame and the device allow — see
    // `renderer_multiview.dart`. Multisampled in its own layered target and
    // resolved where the device multisamples a multiview pass (since
    // 1.0.0-rc.3); one sample a pixel where it cannot, as WebGL2's
    // `OVR_multiview2` resolves nothing.
    final (frame: layered, declined: multiviewDeclined) = _multiviewFor(
      scene: scene,
      ordered: ordered,
      settings: settings,
      width: width,
      height: height,
      surfaceIsRead: surfaceIsRead || albedoIsRead,
      keeps: keeps,
      reversed: reversed,
      samples: _hdrMsaa?.sampleCount ?? 1,
    );
    final msaa = surfaceIsRead || keeps || layered != null ? null : _hdrMsaa;
    final layeredMsaa = layered?.colorMsaa;
    final deferred = <_DeferredTransparency>[];
    final displayViews = <_DeferredTransparency>[];
    // The clear color is linear light, as the scene target holds, and the
    // composite pass encodes it on the way out with everything else.
    final clear = ClearColor.fromLinear(ordered.first.clearColor);
    _depthReversed = reversed;
    _fittedNears.clear();
    final farDepth = _DepthConvention._farDepth(reversed: reversed);

    final colorAttachment = msaa == null
        ? ColorTarget(texture: hdr, clearValue: clear)
        : ColorTarget(
            texture: msaa,
            resolveTexture: hdr,
            storeAction: StoreAction.multisampleResolve,
            clearValue: clear,
          );

    // Attached only when something wants it. A pipeline may declare more
    // outputs than the target has attachments — the extra is discarded — so
    // the shaders write the surface unconditionally and this decides whether
    // anyone is listening. See ARCHITECTURE.md §2.
    final surface = surfaceIsRead ? _surfaceColor : null;
    final surfaceAttachment = surface == null
        ? null
        : (msaa == null
              ? ColorTarget(
                  texture: surface,
                  clearValue: ClearColor.transparentBlack,
                )
              : ColorTarget(
                  texture: _surfaceMsaa!,
                  resolveTexture: surface,
                  storeAction: StoreAction.multisampleResolve,
                  clearValue: ClearColor.transparentBlack,
                ));

    final pass = _turnDepth(
      device.beginRenderPass(
        layered != null
            ? RenderPassDescriptor(
                label: _passLabel,
                colors: <ColorTarget>[
                  if (layeredMsaa == null)
                    ColorTarget(texture: layered.color, clearValue: clear)
                  else
                    ColorTarget(
                      texture: layeredMsaa,
                      resolveTexture: layered.color,
                      storeAction: StoreAction.multisampleResolve,
                      clearValue: clear,
                    ),
                ],
                depth: DepthTarget(
                  texture: layered.depth,
                  clearValue: farDepth,
                ),
                viewMask: layered.viewMask,
                viewTransforms: layered.transforms,
              )
            : RenderPassDescriptor(
                label: _passLabel,
                colors: <ColorTarget>[
                  colorAttachment,
                  ?surfaceAttachment,
                  // `L5`: the albedo buffer, beside the surface buffer and only with
                  // it, so the attachments stay consecutive.
                  if (albedoIsRead && surfaceAttachment != null)
                    ColorTarget(
                      texture: _albedoColor!,
                      clearValue: ClearColor.transparentBlack,
                    ),
                ],
                // Clear to the far plane, nearer fragments win — one the ordinary
                // way round, nought reversed, and the encoder turns every test the
                // draws below name. Stored for the transparent layers when they are
                // drawn apart, for the transparent pass when the scene is split,
                // and for the display-referred layer.
                depth: keeps
                    ? DepthTarget(
                        texture: orderIndependent
                            ? _weightedBlendedTargets().depth
                            : _storedSceneDepth(),
                        clearValue: farDepth,
                        storeAction: StoreAction.store,
                      )
                    : DepthTarget(
                        texture: msaa == null
                            ? (_depthStencilSingle ?? _depthStencil!)
                            : _depthStencil!,
                        clearValue: farDepth,
                      ),
              ),
      ),
      reversed: reversed,
    );

    _targetOrigin[0] = _rowsFromBottom(layered?.color ?? hdr);
    // `R2`: while a resolve reconstructs the picture, the material maps are
    // read at the sharpness of the output rather than of the scene — the
    // scale's octaves, and half a level more, because the history averages
    // sixteen jittered reads and would soften a map read at its own level.
    // Nought otherwise, which is exactly what every map was read with before.
    final temporal =
        settings.antiAlias.temporal.enabled &&
        device.limits.maxColorAttachments > 1;
    _targetOrigin[1] = temporal
        ? math.log(settings.renderScale.clamp(0.1, 1.0)) / math.ln2 - 0.5
        : 0.0;
    // `L1`: the metal-rough model's multiple scattering, on or off, plus
    // two for `A6`'s geometric specular anti-aliasing — see
    // `_surfaceFlags`.
    _targetOrigin[2] = Renderer._surfaceFlags(settings);
    // `S3`: the frame's slice while a resolve runs, which turns the soft
    // shadow's taps anew each frame for the history to average; minus one
    // otherwise, and the turn stays put.
    _targetOrigin[3] = temporal ? (_frameIndex % 32).toDouble() : -1.0;
    // `P6`, `A5.22`: the channels a debug view shows in place of the light
    // either side of the wipe, and the column between them — the share of
    // the width times the width of the target the materials draw into,
    // which is the scene's and not the output's under a render scale.
    _beginDebugViews(settings, layered?.rect.width ?? hdr.width);
    final cameraPosition = vm.Vector3.zero();
    // A multiview pass walks the first view alone: its one render list and
    // its draws are every view's, carried to each by the pass's transforms.
    final walked = layered == null ? ordered.length : 1;
    if (layered != null) {
      for (final view in ordered) {
        _fittedNears.add(view.camera.projection.near);
      }
    }

    for (var viewNumber = 0; viewNumber < walked; viewNumber++) {
      final view = ordered[viewNumber];
      // Per view rather than once: the debug overlay at the end of each view
      // leaves the pass in line-drawing state, so the next view has to
      // re-establish its own.
      //
      // Viewport and scissor are set explicitly because both default to a
      // zero-sized rect, and nothing in the API complains about drawing into one.
      // Asked, not assumed. A backend without glPolygonMode — OpenGL ES has
      // none — refuses the request rather than filling the triangles instead,
      // and a refusal mid-frame is a crash where a declined setting is a
      // picture. Wireframe there needs line primitives from an index buffer
      // built for it, which is geometry work and not a backend's to invent.
      final wireframe =
          settings.wireframe && device.features.has(DeviceFeature.wireframe);

      // What the view may write: its rectangle of the target, or with the
      // views in layers, the whole of its layer.
      final targetRect =
          layered?.rect ??
          Renderer._viewportPixels(view.viewportFraction, width, height);
      // What it draws through: the same rectangle, or for a window of a
      // larger frame drawn exactly — `CameraViewSettings.window` — the whole
      // frame, placed so the window lands on the target, with the camera's
      // own projection for the length of this view. Everything below that
      // asks the view's size, its aspect, its height for a level of detail,
      // asks the frame's, as the frame itself would.
      final window = _windows[view];
      final exactWindow = window != null && window.exact;
      final viewRect = exactWindow
          ? ScreenRect(
              x: -window.window.left,
              y: -window.window.top,
              width: window.window.width,
              height: window.window.height,
            )
          : targetRect;
      final croppedProjection = view.camera.projection;
      if (exactWindow) view.camera.projection = window.whole;
      _drawingView(viewRect);
      pass.setState(
        Renderer._kSceneViewState.copyWith(
          viewport: PassViewport.ofRect(viewRect),
          scissor: targetRect,
          polygonMode: wireframe ? PolygonMode.line : PolygonMode.fill,
        ),
      );
      // That state names the depth test, so the tracker has to agree with it or
      // the first material of the next view would skip a call it needs. The
      // debug overlay at the end of a view leaves the test on `always`, which
      // is exactly the case this catches.
      passState.depthCompare = CompareFunction.less;
      // `P7`: the meshes of a multisampled pass on a device that can may
      // turn alpha into coverage — and keep the frame opaque under it, which
      // takes a `max` on the alpha (`_coverageEdgeBlend`). A device with
      // coverage and no `max` draws the hard cutoff and says so rather than
      // leave a translucent rim. The pass multisamples only without the
      // surface buffer, so its colour is the one attachment the blend is set
      // on and no second one needs a blend of its own.
      passState.coverageAvailable =
          msaa != null &&
          device.features.has(DeviceFeature.alphaToCoverage) &&
          device.features.has(DeviceFeature.minMaxBlend);

      final camera = view.camera;
      final viewMatrix = camera.viewMatrix;
      final viewProjection = _drawViewProjection(camera, viewRect, settings);

      // `L6`: the cells, cut with the matrix the draws use, so a fragment
      // finds its cell the way the builder placed the lights.
      _clustersActive =
          settings.clusteredLights &&
          !_frameLights.anyChannelled &&
          _frameLights.candidates.length > LightBuffer.maxLights;
      if (_clustersActive) {
        _lightClusters.build(
          _frameLights,
          viewProjection,
          near: camera.projection.near,
          far: _DepthConvention._finiteFar(camera.projection),
        );
        // This view's cells, so this view's list.
        _lightListEpoch++;
        // Settled now, before any draw chooses its lights: a view whose
        // cells outgrow the list texture draws through each draw's own tail,
        // and that tail has an edge the fade has to be on for. Settled later,
        // at the first bind, the draws had already chosen with no fade and
        // the eighth-slot hand-over popped (`light_fade_test.dart`).
        if (!_clusterRowsFit(_frameLights)) _clustersActive = false;
      }

      // Before the render list is built, because choosing a level changes which
      // nodes are visible and the list is built from what is.
      //
      // Driven here rather than left to the application, which is the fix for a
      // feature that was written, tested and then never actually ran: nothing
      // called select(), so every LOD group sat on its finest level for ever
      // and the whole thing was decoration.
      // Cards turned to this view before anything measures them: the LOD
      // groups below, the culling, the list. See `billboard_node.dart`.
      final cardView = BillboardView(
        camera: camera,
        viewportWidth: viewRect.width.toDouble(),
        viewportHeight: viewRect.height.toDouble(),
      );
      for (final card in scene.billboards) {
        card.faceView(cardView);
      }

      developer.Timeline.startSync('LodGroup.select');
      for (final group in scene.lodGroups) {
        // The view's own height in pixels, so a measured level is switched
        // by how many of them it would be wrong by.
        group.select(
          camera,
          viewportHeight: viewRect.height.toDouble(),
          policy: hooks.lodPolicy,
        );
      }
      developer.Timeline.finishSync();
      final frustum =
          layered?.frustum ?? _DepthConvention._viewFrustum(viewProjection);

      final visibleBefore = scene.meshes.length;
      developer.Timeline.startSync('Renderer.occlusion');
      // None in a multiview pass: a reading taken from the first view would
      // hide from the others what they can see.
      final occlusion = _occlusionFor(
        scene: scene,
        view: view,
        settings: settings,
        frustum: frustum,
        aspect: viewRect.width / viewRect.height,
        views: ordered.length,
        cull: layered == null,
      );
      developer.Timeline.finishSync();
      developer.Timeline.startSync('RenderList.build');
      _renderList.build(
        scene,
        view,
        viewMatrix: viewMatrix,
        frustum: frustum,
        occlusion: occlusion,
        viewIndex: _frameViewIndex(view),
        edges: settings.edges.enabled ? _featureEdges : null,
      );
      developer.Timeline.finishSync();

      developer.Timeline.startSync('RenderList.sort');
      _renderList.sort(view);
      developer.Timeline.finishSync();
      culled += visibleBefore - (_renderList.length - _renderList.edgeDraws);

      // `A2.8`, `A2.9`: what the view's depth is drawn through — the near
      // plane moved out to the nearest thing the list holds, and the depth
      // reversed where the frame is. [viewProjection] stays the camera's
      // own, for the culling above and the cells, which compare nothing
      // with the depth buffer.
      //
      // Fitted only where the frame really is reversed — the device's
      // answer, not the setting's: on a device without reversed depth the
      // fit buys nothing and still risks a stale box being clipped.
      // A view drawn as part of a larger picture brings the plane the whole
      // picture was fitted to (`CameraViewSettings.depthNear`), so every
      // part draws one surface at one depth.
      //
      // A multiview pass draws every view at its camera's own plane: one
      // fit for one view would be the wrong fit for the others, and the
      // transforms were made from those matrices.
      final near = !reversed || layered != null
          ? camera.projection.near
          : switch (view.settings.depthNear) {
              final pinned? => math.max(pinned, camera.projection.near),
              null => _fittedNear(view, contributors),
            };
      if (layered == null) _fittedNears.add(near);
      final drawMatrix =
          layered?.drawMatrices.first ??
          _rasterViewProjection(
            camera,
            viewRect,
            settings,
            reversed: reversed,
            near: near,
          );
      // A backdrop is passed over by the fit and drawn through the camera's
      // own plane, or a fitted plane past its few metres would cut it away —
      // see `_isBackdrop`. Made only when the planes differ and one is drawn.
      vm.Matrix4? backdropMatrix;
      vm.Matrix4 matrixFor(MeshNode node) {
        if (near <= camera.projection.near ||
            !_DepthConvention._isBackdrop(node)) {
          return drawMatrix;
        }
        return backdropMatrix ??= _rasterViewProjection(
          camera,
          viewRect,
          settings,
          reversed: reversed,
          near: camera.projection.near,
        );
      }

      // `C9`: a split mesh's clusters are culled against what its node was,
      // at the draw, with the matrix the draw uses. Not in a multiview pass,
      // whose one draw is every view's: a cluster facing away from the first
      // eye may face the second.
      _clusterView = layered != null
          ? null
          : _ClusterView(
              view: viewNumber,
              frustum: frustum,
              viewProjection: viewProjection,
              occlusion: occlusion,
            );

      camera.readViewOrigin(cameraPosition);
      // Version 5 of the material language: the camera and the size a
      // stage's `vertex` block faces what it draws to, this view's.
      _materialCamera(camera);
      _materialViewport(viewRect.width, viewRect.height);

      lightOverflow = lightOverflowCount;

      _cameraData[0] = cameraPosition.x;
      _cameraData[1] = cameraPosition.y;
      _cameraData[2] = cameraPosition.z;

      // The axis the surface buffer's depths are measured along, and the reason
      // it is read from the camera here and from the matrix elsewhere: this
      // pass has a camera node and the others do not. Both answer the same
      // question — see `viewAxisOf`.
      camera.readForward(_forward);
      _forwardData[0] = _forward.x;
      _forwardData[1] = _forward.y;
      _forwardData[2] = _forward.z;
      // `P7`: whether the eye is a point the rays meet at or only where an
      // orthographic camera was put — see `Orthographic` in `color.glsl`.
      _fogInfo.projection[0] = camera.projection is OrthographicProjection
          ? 1.0
          : 0.0;

      developer.Timeline.startSync('Renderer.encodeDraws');
      void encodeOne(MeshNode node) => _encodeNode(
        encoder: pass,
        node: node,
        scene: scene,
        settings: settings,
        viewProjection: matrixFor(node),
        shadows: shadows,
        probes: probes,
        lights: _frameLights,
        shadowSlots: _shadowSlots,
        state: passState,
      );

      void encodeHalf(List<int> indices) {
        for (var i = 0; i < indices.length; i++) {
          encodeOne(_renderList.itemAt(indices[i]).requireNode);
        }
      }

      // `M3`: on a split frame the glass waits for the copy of what is
      // behind it, and the rest of the opaque half is drawn as always.
      // `A3`: on a frame that holds one, the display-referred draws are kept
      // for their layer and leave both halves; on every other frame the
      // halves are the render list's own.
      bool scenic(int index) => !_DisplayPasses._isDisplayReferred(
        _renderList.itemAt(index).requireNode,
      );
      final sceneOpaque = display
          ? _renderList.opaque.where(scenic).toList()
          : _renderList.opaque;
      final sceneTransparent = display
          ? _renderList.transparent.where(scenic).toList()
          : _renderList.transparent;
      if (display) {
        final kept = <MeshNode>[
          for (final index in _renderList.opaque)
            if (!scenic(index)) _renderList.itemAt(index).requireNode,
          for (final index in _renderList.transparent)
            if (!scenic(index)) _renderList.itemAt(index).requireNode,
        ];
        if (kept.isNotEmpty) {
          displayViews.add(
            _DeferredTransparency(
              view: view,
              rect: viewRect,
              target: targetRect,
              viewProjection: vm.Matrix4.copy(drawMatrix),
              wireframe: wireframe,
              clustered: _clustersActive,
              eye: cameraPosition.clone(),
              forward: _forward.clone(),
              transparent: kept,
              transmissive: const <MeshNode>[],
            ),
          );
        }
      }

      final List<int> transmissive;
      final List<int> opaque;
      if (split) {
        bool glass(int index) => _TransmissionPasses._transmits(
          _renderList.itemAt(index).requireNode.material,
        );
        transmissive = sceneOpaque.where(glass).toList();
        opaque = _layeredLast(sceneOpaque.where((i) => !glass(i)).toList());
      } else {
        transmissive = const <int>[];
        // `RenderMaterial.depthLayer`: layered surfaces after the rest, so the
        // later of two coplanar faces wins where no bias separates them.
        opaque = _layeredLast(sceneOpaque);
      }
      if (settings.batchIdenticalDraws) {
        _encodeBatchedOpaque(
          indices: opaque,
          probes: probes,
          encode: encodeOne,
        );
      } else {
        encodeHalf(opaque);
      }
      // The section's caps, over the opaque half whose depth they are
      // tested against and before anything is reflected or blended over it.
      _encodeSectionCaps(
        encoder: pass,
        opaque: opaque,
        scene: scene,
        settings: settings,
        viewProjectionOf: matrixFor,
        shadows: shadows,
        probes: probes,
        lights: _frameLights,
        shadowSlots: _shadowSlots,
        state: passState,
      );
      // `P4`: each reflector's picture over its surfaces, while the depth
      // buffer holds exactly what the opaque half left — see
      // `renderer_planar_pass.dart`. Nothing at all without a reflector.
      _encodePlanarReflections(
        encoder: pass,
        scene: scene,
        view: view,
        viewNumber: viewNumber,
        // The target's rectangle: a reflection is looked up by where the
        // fragment is on the target, and was drawn for that rectangle.
        rect: targetRect,
        frustum: frustum,
        settings: settings,
        viewProjection: drawMatrix,
        shadows: shadows,
        state: passState,
      );
      // Between the two halves, which is the one place it can go. After the
      // opaque half, so every pixel already covered by geometry fails the depth
      // test before the sky's fragment stage runs — the software rasteriser
      // tests depth before calling the fragment shader, so this is real work
      // saved on the backend that can least afford it. Before the transparent
      // half, so glass has something behind it to blend with.
      _encodeSky(
        pass: pass,
        settings: settings,
        viewProjection: viewProjection,
        state: passState,
        scene: scene,
        reversed: reversed,
      );
      if (defers) {
        // Kept rather than drawn, with what the passes after this one need
        // to draw them as this view would have — `R8`, `M3`.
        // Copied into the renderer's own per-slot vectors rather than
        // cloned: a deferred view is read by the passes later in this frame
        // and by nothing after it, so the slot it stands in is free again by
        // the next frame, which takes no matrix and no vector of its own.
        final slot = deferred.length;
        deferred.add(
          _DeferredTransparency(
            view: view,
            rect: viewRect,
            target: targetRect,
            viewProjection: Renderer._deferredSlot(
              _deferredViewProjections,
              slot,
              vm.Matrix4.zero,
            )..setFrom(drawMatrix),
            wireframe: wireframe,
            clustered: _clustersActive,
            eye: Renderer._deferredSlot(_deferredEyes, slot, vm.Vector3.zero)
              ..setFrom(cameraPosition),
            forward: Renderer._deferredSlot(
              _deferredForwards,
              slot,
              vm.Vector3.zero,
            )..setFrom(_forward),
            transparent: <MeshNode>[
              for (final index in sceneTransparent)
                _renderList.itemAt(index).requireNode,
            ],
            transmissive: <MeshNode>[
              for (final index in transmissive)
                _renderList.itemAt(index).requireNode,
            ],
          ),
        );
      } else {
        encodeHalf(sceneTransparent);
      }
      // After everything that writes depth and everything that blends over
      // it, because a silhouette is drawn where the depth test *fails*: the
      // walls have to be in the buffer for a monster to be behind one. Before
      // the contributors, so a particle drawn without depth writes still
      // lands over a silhouette the way it lands over the monster itself.
      _encodeXray(
        encoder: pass,
        scene: scene,
        settings: settings,
        viewProjection: drawMatrix,
        shadows: shadows,
        lights: _frameLights,
        shadowSlots: _shadowSlots,
        state: passState,
      );
      developer.Timeline.finishSync();

      // `C9`: the view's own draws are done. A contributor may draw another
      // scene through another matrix, and its split meshes are not this
      // view's to cull.
      _clusterView = null;

      // Off before the contributors and the next view: a particle drawn with
      // a leaf's coverage still on would be speckled by its own alpha.
      if (passState.alphaToCoverage) {
        pass.setAlphaToCoverage(enabled: false);
        passState.alphaToCoverage = false;
      }
      passState.coverageAvailable = false;

      // `N6`: this view's lights, cells and all, for a contributor that
      // binds them. One that does not never asks, and nothing is built for it.
      _contributorLights.begin(_frameLights, settings);
      // After the resolve instead, when there is one — `R8` — or in the
      // transparent pass, when the scene is split — `M3`.
      // A contributor that throws is quarantined and the rest draw: the
      // registry asks each, and passes over one that threw before.
      final asking = renderSteps._store.contributors;
      for (final plugin in defers ? const <PassContributor>[] : contributors) {
        // `A5.22`: an overlay draws on its side of the wipe, and the next
        // contributor gets the view's scissor back.
        final narrowed =
            asking.isOverlay(plugin) &&
            settings.debugView.overlays != DebugWipeSide.both;
        if (narrowed) {
          pass.setScissor(
            _overlayScissor(settings.debugView, targetRect, width),
          );
        }
        asking.ask(
          plugin,
          'encode',
          () => plugin.encode(
            ContributorFrame(
              encoder: pass,
              device: device,
              services: this,
              settings: settings,
              width: width,
              height: height,
              view: view,
              views: _frameViews,
              viewIndex: _frameViewIndex(view),
              viewProjection: drawMatrix,
              frameIndex: _frameIndex,
              timeSeconds: _seconds,
              temporal: temporal,
              lights: _contributorLights,
              reversedDepth: reversed,
            )..state = passState,
          ),
        );
        if (narrowed) pass.setScissor(targetRect);
      }
      _contributorLights.end();

      // The crop back, for every pass after this one: they work on the
      // target, and see the window through it.
      if (exactWindow) view.camera.projection = croppedProjection;

      // The debug overlay is deliberately NOT drawn here. Anything written into
      // the HDR target is scene light: it would be tone mapped, and a bright
      // enough gizmo would bleed into the bloom. The overlay belongs on top of
      // the finished image, so it is drawn in the composite pass below.
    }
    // `S4`: the fog marches after this pass and reads the cells the view
    // drew with. Built here if no lit draw built them — the list compares
    // its rows first, so a view whose draws did costs a comparison — and
    // kept with its row count, because a later pass may rebuild the list
    // without cells before the fog runs. Only with the fog on: with it off
    // nothing here happens and nothing is uploaded. The flag is read again
    // after the build, which turns it off for a view whose cells would not
    // fit the texture; the list it returns then holds no cells to read.
    //
    // With several views the cells are the last view's, cut with its matrix
    // and looked up with that same matrix, so they stay consistent; a point
    // off that view's screen reads an edge cell.
    final fogCells = settings.volumetricFog.enabled && _clustersActive
        ? _buildLightList(_frameLights)
        : null;
    _fogCells = _clustersActive ? fogCells : null;
    _fogCellRows = _lightListRows;
    _clustersActive = false;

    // Submitted before the post passes: they sample this target, and the queue
    // orders command buffers by submission.
    developer.Timeline.startSync('CommandBuffer.submit');
    final stopwatch = Stopwatch()..start();
    pass.submit();
    stopwatch.stop();
    developer.Timeline.finishSync();
    // Each view's layer to its rectangle of the scene target, before
    // anything after this pass reads it.
    if (layered != null) _unfoldViews(layered, hdr);

    // `A3`: the display-referred layer, while the depth is the opaque
    // half's and before anything after this pass loads it.
    if (displayViews.isNotEmpty) {
      _displayLayer = _encodeDisplayLayer(
        target: displayTarget!(),
        scene: scene,
        views: displayViews,
        settings: settings,
        shadows: shadows,
        probes: probes,
        passState: passState,
      );
    }

    // A split frame's layers follow its transparent pass instead.
    if (orderIndependent && !split) {
      _encodeWeightedBlended(
        scene: scene,
        views: deferred,
        settings: settings,
        width: width,
        height: height,
        shadows: shadows,
        probes: probes,
        passState: passState,
        contributors: contributors,
        sceneDepth: surface,
      );
    }

    return _ScenePass(
      culled: culled,
      debugLines: debugLines,
      lightOverflow: lightOverflow,
      submitMicros: stopwatch.elapsedMicroseconds,
      deferred: split ? deferred : null,
      multiviewViews: layered?.views ?? 0,
      multiviewDeclined: multiviewDeclined,
      // `gfx-20n`. What the pass drew with, not what was asked for: `msaa`
      // above is null whenever the surface buffer is attached, and that is
      // the case a caller cannot otherwise see.
      msaaSamples: msaa == null
          ? (layeredMsaa?.sampleCount ?? 1)
          : device.preferredSampleCount,
      // **The device first, and the order is the point.** A device that
      // cannot multisample at all is the cause whatever else is true, and
      // blaming the surface buffer there would send somebody to remove an
      // effect that was never the reason. The buffer is named only where
      // multisampling was available and this frame gave it up.
      msaaDeclined: msaa != null || layeredMsaa != null
          ? null
          : (!device.features.has(DeviceFeature.offscreenMultisample)
                ? 'this device has no multisampled offscreen target'
                : (layered != null
                      ? 'the views are drawn in one multiview pass '
                            '(RenderSettings.multiview), which this device '
                            'cannot multisample'
                      : surfaceIsRead
                      ? 'a pass in this frame reads the surface buffer, and '
                            'attachments in one target must agree on sample '
                            'count'
                      : (orderIndependent
                            ? 'weighted blended transparency draws its '
                                  'layers against a one-sample depth'
                            : (split
                                  ? 'a transmissive draw reads a copy of the '
                                        'scene, and the multisampled targets '
                                        'keep nothing for the pass after it'
                                  : (display
                                        ? 'a display-referred surface is drawn '
                                              'after the scene against the '
                                              'depth it stores'
                                        : null))))),
    );
  }

  /// The test [view]'s render list is built against, or null for none —
  /// `C2`, `C3`.
  ///
  /// Through the view's own unjittered matrix in the engine's `[0, 1]` depth,
  /// whatever the device's convention: both methods compare depths with each
  /// other and never with the depth buffer, so they only have to agree among
  /// themselves. Nothing in wireframe, where no surface hides another.
  ///
  /// A frame without hi-Z throws the reading away. A reading kept across
  /// frames that did not ask for one describes a scene nothing has been
  /// watching, and would be reprojected the moment the setting came back.
  OcclusionTest? _occlusionFor({
    required Scene scene,
    required CameraView view,
    required RenderSettings settings,
    required vm.Frustum frustum,
    required double aspect,
    required int views,
    bool cull = true,
  }) {
    final mode = settings.wireframe ? OcclusionMode.none : settings.occlusion;
    if (mode != OcclusionMode.hiZ && _hiZ != null) {
      _hiZ!.reset();
      _hiZEpoch++;
    }
    if (!cull) return null;
    final camera = view.camera;
    switch (mode) {
      case OcclusionMode.none:
        return null;
      case OcclusionMode.software:
        return (_softwareOcclusion ??= SoftwareOcclusion()).prepare(
          meshes: scene.meshes,
          viewProjection: _finiteViewProjection(camera, aspect),
          frustum: frustum,
          eye: camera.readViewOrigin(),
          layerMask: view.layerMask,
          cullBackFaces: settings.backfaceCulling,
        );
      case OcclusionMode.hiZ:
        final hiZ = _hiZ ??= engineHiZOcclusion();
        // The pyramid reduces the whole frame for one camera, so with a
        // second view there is no reading to have; see `_DepthPyramidNode`.
        if (views != 1) return null;
        return hiZ.prepare(
          _finiteViewProjection(camera, aspect),
          eye: camera.readViewOrigin(),
          forward: camera.readForward(),
          camera: camera,
        );
    }
    // A mode a later version names and this one does not know culls
    // nothing, which is the answer that cannot hide what is visible.
    return null;
  }
}
