// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// The picking pass: every visible mesh drawn again as its id, and one pixel
/// of that read back per question asked.
///
/// A `part` of `renderer.dart` — see `renderer_shadow_pass.dart` for why these
/// are extensions on `Renderer` rather than files of their own.
///
/// **Why a pass rather than a ray.** A ray against bounds answers "which box
/// did I point at", and a box is not the thing: a monster's box is a metre
/// wider than the monster, a torch's box overlaps the wall it hangs on, and a
/// batch of brushes is one box for a whole room. The pixel under the cursor
/// belongs to exactly one draw, and the rasteriser already decided which. So
/// the scene is drawn once more with a stage that writes the draw's number
/// instead of its colour, and the answer is read off the picture — which is
/// what makes it exact by construction rather than by a tie-breaking rule.
///
/// It costs a scene's worth of draws on the frame it runs, which is why it
/// runs only on a frame something asked ([Renderer.pick]) and never
/// otherwise: the node is inactive with no question pending, and an inactive
/// node is culled before it costs a texture.
part of 'renderer.dart';

/// One question the next frame's id pass answers: what is drawn at a point
/// ([_PixelPick]), or what is drawn everywhere ([_FramePick]).
///
/// **Two kinds of one question, on one queue**, because both are answered by
/// the same pass reading the same target: a frame that has either pending
/// draws the ids once, and each question reads the part of it it wants.
sealed class _PickRequest {
  Completer<Object?> get _completer;

  /// Asks [device] for this question's part of [target], queued behind the
  /// pass that filled it, and answers from what comes back. [nodes] maps an
  /// id back to its node, one-based.
  ///
  /// **Asked through `Future.sync`**, because a device refuses synchronously:
  /// `readbackRegionOf` throws before any future exists, and so does a WebGL2
  /// context that has lost its fence or a flutter_gpu copy that is turned
  /// down. Called bare, the first refusal would come out of the node and fail
  /// the whole frame — the picture with it — where what it is is one question
  /// that cannot be answered. Wrapped, it lands in the handler below, the
  /// question is completed with the error the caller is told to catch, and
  /// every other question in the list still gets asked.
  ///
  /// Both answers check before they complete. A frame that fails after the
  /// node has run answers its questions with the failure — see the catch in
  /// `render` — and the device still hands back what it read; the readback
  /// arriving second at a completer already finished would throw from inside
  /// a `then`, where nothing is listening.
  ///
  /// [depths], when the pass drew one, is read at the same region beside
  /// the ids, and both are handed to [_answer] together.
  void ask(
    GraphicsDevice device,
    TextureHandle target,
    _IdMap ids, {
    TextureHandle? depths,
  }) {
    final region = _regionOf(target);
    Future<List<ByteData>>.sync(
      () => Future.wait(<Future<ByteData>>[
        device.readback(target, region: region),
        if (depths != null) device.readback(depths, region: region),
      ]),
    ).then(
      (List<ByteData> pixels) {
        if (_completer.isCompleted) return;
        _completer.complete(
          _answer(
            pixels.first,
            pixels.length > 1 ? pixels[1] : null,
            target,
            ids,
          ),
        );
      },
      onError: (Object error, StackTrace stack) {
        if (_completer.isCompleted) return;
        _completer.completeError(error, stack);
      },
    );
  }

  /// The part of the id target this question reads; null is all of it.
  ScreenRect? _regionOf(TextureHandle target);

  /// What [pixels] — [_regionOf]'s bytes of the id target, and of the depth
  /// target in [depths] where the pass drew one — say to this question.
  Object? _answer(
    ByteData pixels,
    ByteData? depths,
    TextureHandle target,
    _IdMap ids,
  );

  /// Answers a question no frame will ever answer, from `Renderer.dispose`.
  void abandon();
}

/// The id in the three low bytes of the RGBA8 pixel at [offset] of [pixels]:
/// red is the lowest, as `_encodeObjectIds` writes it.
int _idAt(ByteData pixels, int offset) =>
    pixels.getUint8(offset) |
    (pixels.getUint8(offset + 1) << 8) |
    (pixels.getUint8(offset + 2) << 16);

/// What the numbers of one frame's id target name — encoding revision 2 of
/// `f3d.object_ids`.
///
/// **A run of numbers a draw, as long as the draw has copies.** A plain mesh
/// takes one number; an instanced batch of n takes n in a row, the first for
/// its instance 0, and the id stage adds the instance's own index to the
/// batch's first number, so the pixel says which copy drew it and the batch
/// is still found from it. Runs are handed out in the order drawn, from one,
/// so zero — the clear — stays "nothing here".
final class _IdMap {
  /// The meshes the pass drew, in the order drawn.
  final List<MeshNode> nodes = <MeshNode>[];

  /// Each drawn mesh's first number, ascending.
  final List<int> _firsts = <int>[];

  /// Each drawn mesh's run: 1, or its instance count when its copies were
  /// numbered.
  final List<int> _spans = <int>[];

  /// Whether each drawn mesh's copies were numbered.
  final List<bool> _instanced = <bool>[];

  /// The number the next draw starts at.
  int _next = 1;

  /// The most numbers three bytes hold.
  static const int _limit = 0xFFFFFF;

  /// Hands [node] its run and returns its first number. [instances] is the
  /// batch's count, or null for a mesh that is not a batch; a batch whose
  /// run would pass [_limit] takes one number and is not numbered by copy —
  /// [isNumbered] then answers false for it.
  int add(MeshNode node, {int? instances}) {
    final first = _next;
    final numbered = instances != null && first + instances - 1 <= _limit;
    final span = numbered ? instances : 1;
    nodes.add(node);
    _firsts.add(first);
    _spans.add(span);
    _instanced.add(numbered);
    _next += span;
    return first;
  }

  /// Whether the last mesh [add]ed has its copies numbered.
  bool get isNumbered => _instanced.last;

  /// The drawn mesh [id] belongs to, as an index into [nodes], or -1 for
  /// nothing — zero, or a number past every run, which is a byte the pass
  /// did not write.
  int indexOf(int id) {
    if (id <= 0 || id >= _next) return -1;
    // The last run whose first number is at most [id].
    var low = 0;
    var high = _firsts.length - 1;
    while (low < high) {
      final mid = (low + high + 1) >> 1;
      if (_firsts[mid] <= id) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    return id < _firsts[low] + _spans[low] ? low : -1;
  }

  /// Which copy of drawn mesh [index] number [id] names, or -1 when that
  /// mesh's copies were not numbered.
  int instanceOf(int index, int id) =>
      _instanced[index] ? id - _firsts[index] : -1;
}

/// What is drawn at one point — [Renderer.pick].
final class _PixelPick extends _PickRequest {
  _PixelPick(this.request);

  /// Where, as fractions of the frame from the top left.
  final PickRequest request;

  final Completer<PickResult?> completer = Completer<PickResult?>();

  @override
  Completer<Object?> get _completer => completer;

  @override
  ScreenRect _regionOf(TextureHandle target) => ScreenRect(
    x: (request.u * target.width).floor().clamp(0, target.width - 1),
    y: (request.v * target.height).floor().clamp(0, target.height - 1),
    width: 1,
    height: 1,
  );

  /// The ray through the pixel this pick reads, in the view drawn there, or
  /// null when no view covers it. Set by the pass that draws the ids.
  _PickRay? ray;

  /// The scene's origin when the frame was drawn, which the result's
  /// [PickResult.position] is reckoned from. Set with [ray].
  WorldPosition origin = WorldPosition.origin;

  /// What the contributors answered, less what the section cut took away;
  /// what a mesh hides is taken away when the depth comes back. Set by the
  /// pass, for a request that asked the contributors.
  List<ContributorHit> heard = const <ContributorHit>[];

  @override
  PickResult? _answer(
    ByteData pixels,
    ByteData? depths,
    TextureHandle target,
    _IdMap ids,
  ) {
    final id = _idAt(pixels, 0);
    final index = ids.indexOf(id);
    // The depth only where an id is: a byte the pass wrote for a mesh it
    // numbered, never one under the clear.
    final ray = this.ray;
    final depth = index < 0 || depths == null || ray == null
        ? null
        : ray.distanceAt(_pickDepthAt(depths));
    // Before the result, so a holder is filled before its future completes.
    request.contributors?.fill(<ContributorHit>[
      for (final hit in heard)
        if (!_hidden(hit, depth)) hit,
    ]);
    if (index < 0) return null;
    final instance = ids.instanceOf(index, id);
    final point = depth == null ? null : ray!.pointAt(depth);
    return PickResult(
      ids.nodes[index],
      instanceIndex: instance < 0 ? null : instance,
      depth: depth,
      point: point,
      position: point == null
          ? null
          : origin.translated(point.x, point.y, point.z),
    );
  }

  /// Whether [hit] lies behind the mesh [depth] along the ray reached.
  ///
  /// **A hair of slack**, one part in ten thousand of the mesh's distance:
  /// the mesh's depth went through float32 on the device, and a point a
  /// contributor draws on a surface — a label on a wall, a cloud scanned
  /// off it — should not lose to the surface it sits on by a rounding.
  bool _hidden(ContributorHit hit, double? depth) {
    if (depth == null || !hit.occludable) return false;
    final ray = this.ray!;
    final point = hit.point;
    final along =
        hit.distance ??
        (point == null
            ? null
            : (point - ray.origin).dot(ray.direction).toDouble());
    return along != null && along > depth + depth * 1e-4;
  }

  /// Nothing, which is what a pick that finds no mesh answers too.
  @override
  void abandon() => completer.complete(null);
}

/// The ray one pixel pick reads along, and the view axis its depths are
/// measured on: what turns the depth the id pass wrote into a distance along
/// the ray and a point in the scene.
final class _PickRay {
  _PickRay({
    required this.origin,
    required this.direction,
    required this.eye,
    required this.forward,
  });

  /// On the camera's near plane, in scene space.
  final vm.Vector3 origin;

  /// Unit length.
  final vm.Vector3 direction;

  /// The view's eye and forward axis, as the depth stage was handed them.
  final vm.Vector3 eye;
  final vm.Vector3 forward;

  /// How far along this ray the point is whose depth on the view axis is
  /// [depth], or null for no depth or a ray along the view's plane.
  double? distanceAt(double? depth) {
    if (depth == null) return null;
    final slope = direction.dot(forward);
    if (slope <= 0.0) return null;
    return (depth - (origin - eye).dot(forward)) / slope;
  }

  /// The point [distance] along this ray.
  vm.Vector3 pointAt(double distance) => direction * distance + origin;
}

/// The depth on the view axis `EncodePickDepth` wrote into the RGBA8 texel
/// at the start of [pixels], or null for the clear: the exponent biased by
/// 127 in alpha, the mantissa's 23 bits below its leading one in red, green
/// and blue, low byte first.
double? _pickDepthAt(ByteData pixels) {
  final biased = pixels.getUint8(3);
  if (biased == 0) return null;
  final bits = _idAt(pixels, 0);
  return (1.0 + bits / 8388608.0) * math.pow(2.0, biased - 127).toDouble();
}

/// What is drawn at every pixel — [Renderer.captureObjectIds].
final class _FramePick extends _PickRequest {
  final Completer<ObjectIdFrame> completer = Completer<ObjectIdFrame>();

  @override
  Completer<Object?> get _completer => completer;

  @override
  ScreenRect? _regionOf(TextureHandle target) => null;

  @override
  ObjectIdFrame _answer(
    ByteData pixels,
    ByteData? depths,
    TextureHandle target,
    _IdMap map,
  ) {
    final ids = Uint32List(target.width * target.height);
    final instances = Int32List(ids.length);
    // Neighbouring pixels are mostly the same draw, so the last run found is
    // asked first and the search runs only at an edge.
    var lastId = 0;
    var lastIndex = -1;
    var lastInstance = -1;
    for (var i = 0; i < ids.length; i++) {
      final id = _idAt(pixels, i * 4);
      if (id != lastId) {
        lastId = id;
        lastIndex = map.indexOf(id);
        lastInstance = lastIndex < 0 ? -1 : map.instanceOf(lastIndex, id);
      }
      // A number past every run is a byte the pass did not write, which the
      // pixel pick reads as nothing; the frame says the same.
      ids[i] = lastIndex + 1;
      instances[i] = lastInstance;
    }
    return ObjectIdFrame(
      width: target.width,
      height: target.height,
      ids: ids,
      nodes: List<MeshNode>.unmodifiable(map.nodes),
      instances: instances,
    );
  }

  /// An error rather than an empty frame: a picture of nothing would read as
  /// a scene with nothing in it, and the scene was never drawn.
  @override
  void abandon() => completer.completeError(
    StateError('the renderer was disposed before a frame answered'),
    StackTrace.current,
  );
}

/// Answers every question in [picks] still open with [error]: the frame they
/// were asked of did not happen.
///
/// Still open, and not simply every one, because the id pass may already have
/// handed a question to the device, and the device's own answer checks the
/// same way before it completes — whichever of the two arrives second at a
/// finished completer would otherwise throw from inside a `then`, where nothing
/// is listening. Called from both catches in `Renderer.render`: the one around
/// building the frame, where an application node reading a name nothing writes
/// fails, and the one around running it.
void _failPicks(List<_PickRequest> picks, Object error, StackTrace stack) {
  for (final pick in picks) {
    if (!pick._completer.isCompleted) {
      pick._completer.completeError(error, stack);
    }
  }
}

extension _PickPass on Renderer {
  /// The id stage, resolved on first use rather than at `Renderer.create`,
  /// like the particle and sky stages: an application whose bundle predates
  /// it should fail to *pick*, not fail to start.
  ShaderHandle get _objectIdShader {
    final shader = shaders['ObjectId'];
    if (shader == null) {
      throw StateError(
        'The bundle has no "ObjectId" fragment shader, which picking by pixel '
        'draws with. Rebuild it with tool/build_shaders.sh.',
      );
    }
    return shader;
  }

  /// The id stage with the depth beside it — `object_id_depth.frag` — or
  /// null for a bundle built before it, whose picks then answer without a
  /// depth rather than failing.
  ShaderHandle? get _objectIdDepthShader => shaders['ObjectIdDepth'];

  PipelineHandle _objectIdPipelineFor({
    required bool skinned,
    required bool instanced,
    required ShaderHandle fragment,
  }) {
    final variant = instanced
        ? 'instanced/'
        : skinned
        ? 'skinned/'
        : '';
    return _pipelineCache.putIfAbsent(
      '$variant${fragment.name}',
      () => instanced
          ? device.createPipelineFrom(
              PipelineDescriptor(
                vertex: _instancedVertexShader,
                fragment: fragment,
                layout: _kInstancedLayout,
              ),
            )
          : device.createPipelineFrom(
              PipelineDescriptor(
                // The lightmapped stage is left out on purpose: it reads the
                // same layout as the plain one and differs only in what it
                // hands the fragment stage, which this one ignores.
                vertex: skinned ? _skinnedVertexShader : _vertexShader,
                fragment: fragment,
              ),
            ),
    );
  }

  /// Draws every visible mesh of every view into [target] as its id, submits,
  /// and answers each of [picks] from one pixel of it.
  ///
  /// Returns how many meshes were drawn. The ids are runs handed out in the
  /// order drawn from one — one number a mesh, one a copy for a batch, as
  /// [_IdMap] says — so zero, the clear, is "nothing here", and the map that
  /// reads them back is this frame's alone: the readback answers a frame or
  /// two later, and by then the scene may have changed, which is why each
  /// question holds the map rather than a field.
  int _encodeObjectIds({
    required FrameResources resources,
    required TextureHandle target,
    required Scene scene,
    required List<CameraView> ordered,
    required RenderSettings settings,
    required int width,
    required int height,
    required List<_PickRequest> picks,
  }) {
    developer.Timeline.startSync('Renderer.objectIds');
    // Scratch, through the frame's own source so the release waits out the
    // frames in flight — the same reason the shadow passes take theirs there.
    final depth = resources.transient(
      RenderTargetDescriptor(
        width: target.width,
        height: target.height,
        format: device.defaultDepthStencilFormat,
        storageMode: StorageMode.deviceTransient,
      ),
    );
    // A pick of one point takes the depth beside the id, in a second RGBA8
    // target of the frame's size, read at the same pixel; a frame that only
    // asked for every pixel's id (`captureObjectIds`) draws the id alone, as
    // rc.2 did. A bundle without the depth stage draws the id alone too, and
    // so does a device of one colour attachment (Impeller's OpenGL ES path),
    // where a second target is a pass beginRenderPass refuses; their picks
    // answer with no depth.
    final depthStage =
        device.limits.maxColorAttachments > 1 &&
            picks.any((_PickRequest pick) => pick is _PixelPick)
        ? _objectIdDepthShader
        : null;
    final fragment = depthStage ?? _objectIdShader;
    final depths = depthStage == null
        ? null
        : resources.transient(
            RenderTargetDescriptor(
              width: target.width,
              height: target.height,
              format: TextureFormat.r8g8b8a8UNormInt,
            ),
          );
    final pass = device.beginRenderPass(
      RenderPassDescriptor(
        label: _passLabel,
        colors: <ColorTarget>[
          // Zero is the id nothing has, so the clear is the answer for a pixel
          // no mesh reaches — and zero is the depth of no surface.
          ColorTarget(texture: target, clearValue: ClearColor.transparentBlack),
          if (depths != null)
            ColorTarget(
              texture: depths,
              clearValue: ClearColor.transparentBlack,
            ),
        ],
        depth: DepthTarget(texture: depth),
      ),
    );

    final ids = _IdMap();
    final mvp = vm.Matrix4.identity();
    for (final view in ordered) {
      final rect = Renderer._viewportPixels(
        view.viewportFraction,
        width,
        height,
      );
      // The scene pass's own state, with two things it leaves per material
      // decided once: no blending — an id is not a colour and half of one is
      // nothing — and the fill mode, since a wireframe of ids would pick the
      // wall behind every face.
      pass.setState(
        Renderer._kSceneViewState.copyWith(
          viewport: PassViewport.ofRect(rect),
          scissor: rect,
          polygonMode: PolygonMode.fill,
          blend: null,
        ),
      );

      final camera = view.camera;
      final aspect = rect.width / rect.height;
      final viewProjection = _viewProjection(camera, aspect);
      if (depths != null) {
        // The axis the depth stage measures on, the one `_pickRayAt` turns
        // the depth back along: the view's eye and forward, in scene space.
        _pickDepthInfo.eye.setAll(0, camera.readViewOrigin().storage);
        _pickDepthInfo.forward.setAll(0, camera.readForward().storage);
      }
      _renderList.build(
        scene,
        view,
        viewMatrix: camera.viewMatrix,
        frustum: _DepthConvention._viewFrustum(viewProjection),
      );

      // Opaque then transparent, the order the scene draws them, so the depth
      // test between the two halves answers the same way it did on screen.
      bool? boundSkinned;
      bool? boundInstanced;
      for (final index in <int>[
        ..._renderList.opaque,
        ..._renderList.transparent,
      ]) {
        final node = _renderList.itemAt(index).requireNode;
        final mesh = node.mesh;
        if (mesh is! DrawableGeometry || mesh.indexCount == 0) continue;
        final instanced = node is InstancedMeshNode ? node : null;
        if (instanced != null && instanced.count == 0) continue;
        final skeleton = node.skeleton;
        final skinned = skeleton != null;
        final batched = instanced != null;

        if (boundSkinned != skinned || boundInstanced != batched) {
          pass.bindPipeline(
            _objectIdPipelineFor(
              skinned: skinned,
              instanced: batched,
              fragment: fragment,
            ),
          );
          boundSkinned = skinned;
          boundInstanced = batched;
        }

        final material = node.material;
        pass.setWindingOrder(
          node.isSceneMirrored
              ? WindingOrder.clockwise
              : WindingOrder.counterClockwise,
        );
        pass.setCullMode(
          settings.backfaceCulling && !material.doubleSided
              ? CullMode.backFace
              : CullMode.none,
        );
        // **`?? true`, where the scene pass has `?? !blend`, and the
        // difference is a decision rather than an oversight.** A blended
        // surface is picked as though it were opaque: glass, a marker, an
        // additive flash all answer with themselves and not with what is seen
        // through them. That is what an editor wants — a click selects the
        // thing clicked, and a pane of glass is a thing — and it is what
        // matching the scene pass would give anyway, since the id stage does
        // not blend: the pane writes its number over the box either way, and
        // all the write decides is which of two *transparent* surfaces at one
        // pixel wins. Writing makes that the nearer one whatever order they
        // were drawn in; not writing makes it whichever was drawn last.
        //
        // A material that says it is drawn but not there — a backdrop — keeps
        // that here: it writes no depth, so what is behind it is what a click
        // on it finds. The one way to be seen through *and* picked through is
        // the masked one below, where the fragment is discarded in both passes
        // and there is no surface at that pixel at all.
        pass.setDepthWrite(enabled: material.depthWrite ?? true);
        pass.setDepthCompare(material.depthCompare ?? CompareFunction.less);

        final id = ids.add(node, instances: instanced?.count);
        final numbered = instanced != null && ids.isNumbered;

        pass.bindVertexBuffer(mesh.vertices, mesh.vertexCount);
        pass.bindIndexBuffer(mesh.indices, mesh.indexType, mesh.indexCount);
        if (instanced != null) {
          pass.bindVertexData(
            numbered ? _numberedInstances(instanced) : instanced.instanceBytes,
            instanced.count,
            slot: 1,
          );
        }

        final stage = batched
            ? _instancedVertexShader
            : skinned
            ? _skinnedVertexShader
            : _vertexShader;
        final modelMatrix = node.sceneMatrix;
        mvp
          ..setFrom(viewProjection)
          ..multiply(modelMatrix);
        _frameInfo.mvp.setAll(0, mvp.storage);
        _frameInfo.model.setAll(0, modelMatrix.storage);
        _frameInfo.normalMatrix.setAll(0, node.sceneNormalMatrix.storage);
        pass.bindBlock(stage, _frameInfo);
        _bindMorph(pass, stage, node.morph);
        if (instanced != null) {
          _bindInstanceMorph(pass, stage, instanced);
        }
        if (skeleton != null) {
          skeleton.update(modelMatrix);
          _skinInfo.jointMatrices.setAll(0, skeleton.matrices);
          pass.bindBlock(_skinnedVertexShader, _skinInfo);
        }

        // **What the scene pass throws away is thrown away here too.** A
        // masked material — glTF's `MASK`: a fence, a leaf, a grate —
        // discards every fragment whose alpha falls under its cutoff, and
        // what is on the screen through the hole is the thing behind it. The
        // id stage samples the same texture against the same cutoff, so a
        // click through the hole answers with what the eye sees there rather
        // than with the plane the hole is cut in. The cutoff is negative for
        // a material that is not masked, the encoding `material2.x` already
        // uses, and the tint's alpha rides beside it because the scene pass
        // multiplies the texel by that as well.
        // **Hashed counts as masked here, at a fixed half.** `gfx-16n`'s mode
        // keeps a random half-ish of its pixels, and a click is one pixel:
        // answering it with noise would make picking a leaf a coin toss that
        // changed with the camera. Half is the honest middle — a click near
        // the opaque core of a leaf hits, one at its faded edge does not, and
        // the answer is the same twice running.
        final masked =
            material.alphaMode == MaterialAlphaMode.mask ||
            material.alphaMode == MaterialAlphaMode.hashed;
        final cutoff = material.alphaMode == MaterialAlphaMode.hashed
            ? 0.5
            : material.alphaCutoff;
        _idInfo.id
          ..[0] = (id & 0xFF) / 255.0
          ..[1] = ((id >> 8) & 0xFF) / 255.0
          ..[2] = ((id >> 16) & 0xFF) / 255.0
          ..[3] = 1.0;
        // z: one when the batch's copies are numbered, and the stage then
        // adds the instance's index — carried in its record's own four
        // numbers, see [_numberedInstances] — to the batch's first number.
        _idInfo.mask
          ..[0] = masked ? cutoff : -1.0
          ..[1] = material.baseColor.a
          ..[2] = numbered ? 1.0 : 0.0
          ..[3] = 0.0;
        pass.bindBlock(fragment, _idInfo);
        if (depths != null) pass.bindBlock(fragment, _pickDepthInfo);
        // A tap through a section cut finds what the cut opened.
        _bindClip(pass, fragment, node, settings);
        // For every draw, not only the masked ones: the stage declares the
        // sampler, and a sampler a stage has that nothing was bound to is
        // undefined on one backend and a dropped draw on another. An unmasked
        // material's texture is sampled and ignored, which is what the scene
        // pass does with it as well.
        pass.bindTexture(
          fragment,
          _kAlbedoTextureSlot,
          material.albedo ?? fallbackAlbedo,
          sampler: material.albedoSampler,
        );

        // Through the node's range, as the colour pass draws it: a layer a
        // slicer hides is not there to be clicked.
        pass.drawMeshNode(node, bound: mesh.indexCount);
      }
    }
    pass.submit();

    // Each point's ray, and the contributors asked along it, on the host
    // while the scene is as the pass drew it: the readback answers a frame or
    // two later. What the cut took away is dropped now; what a mesh hides
    // waits for the depth, and the holder is filled when it comes, before the
    // pick's future completes.
    for (final pick in picks) {
      if (pick is! _PixelPick) continue;
      final request = pick.request;
      final at = _pickRayAt(
        request,
        ordered,
        target,
        width,
        height,
        settings.clipping,
      );
      if (at == null) {
        // No view under the point: nothing to ask, nothing hidden.
        request.contributors?.fill(const <ContributorHit>[]);
        continue;
      }
      pick
        ..ray = at.ray
        ..origin = scene.origin;
      if (request.contributors == null) continue;
      // One that throws is quarantined, and hit nothing.
      final asking = renderSteps._store.contributors;
      pick.heard = <ContributorHit>[
        for (final contributor in asking.active)
          if (asking.ask(
                contributor,
                'hitTest',
                () => contributor.hitTest(at.context),
              )
              case final hit?)
            if (!_cutAway(hit, at.ray, scene, settings.clipping)) hit,
      ];
    }

    // After the submit, so the copy is queued behind the pass that fills the
    // target — which is the whole of what `readback` promises about order.
    // How each question reads it, and why a refusal is one question's answer
    // rather than the frame's failure, is `_PickRequest.ask`.
    for (final pick in picks) {
      pick.ask(device, target, ids, depths: pick is _PixelPick ? depths : null);
    }
    developer.Timeline.finishSync();
    return ids.nodes.length;
  }

  /// Whether [cut] takes [hit] away: a hit that is [ContributorHit.clippable]
  /// and placed — by its position, or by its distance along [ray] — in the
  /// part the cut removes, as the id stage discards a mesh's fragment there.
  bool _cutAway(
    ContributorHit hit,
    _PickRay ray,
    Scene scene,
    ClippingSettings cut,
  ) {
    if (!cut.enabled || !hit.clippable) return false;
    final distance = hit.distance;
    final at = hit.point ?? (distance == null ? null : ray.pointAt(distance));
    return at != null && cut.clips(scene.toWorld(at));
  }

  /// The ray through the centre of the pixel the id pass reads for
  /// [request], in the last of [ordered] drawn there, and the question a
  /// contributor is asked along it; null when no view covers the pixel.
  ///
  /// The ray is unprojected through the camera's own matrix for the view's
  /// aspect, the construction `Raycaster.setFromNdc` makes, so a contributor
  /// is asked along the same line a cast through the same point would take,
  /// and the depth the id pass wrote is turned back into a distance along it.
  ({_PickRay ray, ContributorHitContext context})? _pickRayAt(
    PickRequest request,
    List<CameraView> ordered,
    TextureHandle target,
    int width,
    int height,
    ClippingSettings clipping,
  ) {
    // The pixel the id pass reads, in the frame's own pixels.
    final x =
        ((request.u * target.width).floor().clamp(0, target.width - 1) + 0.5) *
        width /
        target.width;
    final y =
        ((request.v * target.height).floor().clamp(0, target.height - 1) +
            0.5) *
        height /
        target.height;
    final index = ordered.lastIndexWhere((CameraView view) {
      final rect = Renderer._viewportPixels(
        view.viewportFraction,
        width,
        height,
      );
      return x >= rect.x &&
          x < rect.x + rect.width &&
          y >= rect.y &&
          y < rect.y + rect.height;
    });
    if (index < 0) return null;
    final view = ordered[index];
    final rect = Renderer._viewportPixels(view.viewportFraction, width, height);
    final ndcX = (x - rect.x) / rect.width * 2.0 - 1.0;
    final ndcY = 1.0 - (y - rect.y) / rect.height * 2.0;
    final inverse = view.camera.viewProjection(rect.width / rect.height)
      ..invert();
    final near = inverse.perspectiveTransform(vm.Vector3(ndcX, ndcY, 0.0));
    final far = inverse.perspectiveTransform(vm.Vector3(ndcX, ndcY, 1.0));
    final ray = LocalRay(near, far - near)..normalizeDirection();
    return (
      ray: _PickRay(
        origin: vm.Vector3.copy(ray.origin),
        direction: vm.Vector3.copy(ray.direction),
        eye: view.camera.readViewOrigin(),
        forward: view.camera.readForward(),
      ),
      context: ContributorHitContext(
        ray: ray,
        view: view,
        viewIndex: index,
        request: request,
        viewportWidth: rect.width.toDouble(),
        viewportHeight: rect.height.toDouble(),
        clipping: clipping,
      ),
    );
  }

  /// [batch]'s drawn instances with each record's own four numbers replaced
  /// by its index, for the id pass alone.
  ///
  /// **The instance's number rides where a material's `instance` does**,
  /// because the instanced vertex stage already hands those four numbers to
  /// the fragment as they are, and every fragment stage of the bundle pairs
  /// with it: the id stage reads the first of them and no vertex stage
  /// changes. A copy rather than the batch's own buffer, which is the game's,
  /// and a new one for every draw, because a device may read what it was
  /// handed only when the pass is submitted. Exact as a float: an index
  /// under 2^24 is, and [_IdMap] numbers no run past that.
  ByteData _numberedInstances(InstancedMeshNode batch) {
    const stride = InstancedMeshNode.floatsPerInstance;
    final records = Float32List.fromList(
      Float32List.sublistView(batch.instanceBytes),
    );
    for (var i = 0; i < batch.count; i++) {
      records[i * stride + 16] = i.toDouble();
    }
    return ByteData.sublistView(records);
  }
}
