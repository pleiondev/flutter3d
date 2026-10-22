/// The rasteriser state a pass is configured with, as one value.
///
/// Twelve places in this engine open-code the same block of `setViewport`,
/// `setScissor`, `setPrimitiveType`, `setCullMode`, `setBlend`,
/// `setDepthWrite`, `setDepthCompare`. Repeated state is where a whole class of
/// bug lives: the one that cost a session was `setDepthWrite(false)` being a
/// no-op on one backend, and it was invisible partly because there was no one
/// place to read what a pass was actually asking for.
///
/// **Every field is optional, and that is a correctness requirement rather than
/// a convenience.** A backend can disagree about what an *omitted* call means:
///
/// - On WebGL the setters are immediate calls against global GL state, and
///   `beginRenderPass` re-enables only depth test and scissor. An omitted field
///   inherits whatever the previous pass left.
///
/// There used to be a second entry here, and how it went away is the argument
/// for the rule rather than against it. Until SDK 3.47, *any* `setDepthWrite`
/// call turned depth writes on — `flutter_gpu`'s native setter ignored its
/// argument, and the software backend mirrored that deliberately — so emitting
/// a redundant `setDepthWrite(false)` where a site emitted nothing flipped
/// behaviour on two backends out of three. That is now fixed, and the field is
/// still optional, because the property being protected is that a pass says
/// exactly what it means to say and no more.
///
/// So the omissions in a pass's sequence are load-bearing, and a value object
/// with non-nullable fields and defaults would quietly change several passes.
/// Unset means *emit nothing*.
///
/// **No backend implements anything for this.** [PassStateApply] is an
/// extension, statically dispatched, built only from types this package already
/// promises. A virtual `setState` on [PassEncoder] would be a member two of the
/// three backends implement by fanning out to setters they already have — an
/// interface member that is a guess about a backend nobody has written.
///
/// It lives here rather than in the engine because of the backend that does not
/// exist yet: a Vulkan-shaped one has to accumulate this state and look a
/// pipeline up at `draw()`, and that needs something hashable to accumulate
/// into. Hence value equality, and hence this file.
library;

import 'command_encoder.dart';
import 'formats.dart';
import 'resources.dart';

/// Distinguishes "leave blending alone" from "turn blending off".
///
/// `setBlend(null)` disables blending and is a thing several passes want, so a
/// plain `BlendState?` cannot say which of the two was meant. A sentinel keeps
/// the natural spelling for both: omit the argument to say nothing, pass null
/// to say off.
const Object _unsetBlend = Object();

/// A pass's rasteriser state. Unset fields are not emitted.
///
/// **Every setter a pass has, since 1.0.0-rc.1**: the colour write mask,
/// the depth bias, the depth clamp and alpha to coverage joined the seven it
/// was written with, so a backend that accumulates state for a pipeline
/// object has the whole of it in one value. The four are gated by their
/// features, as the setters are; [PassStateApply.setState] emits them only
/// when set, so a state that never names them works on every device.
final class PassState {
  /// Creates a state in which every field not named is unset, which `setState`
  /// emits nothing for.
  ///
  /// Passing `blend: null` sets blending off, and leaving `blend` out leaves
  /// the pass's blending alone; [setsBlend] tells the two apart. Asserts that
  /// [stencilBack] comes with a [stencil].
  const PassState({
    this.viewport,
    this.scissor,
    this.primitiveType,
    this.polygonMode,
    this.cullMode,
    this.windingOrder,
    Object? blend = _unsetBlend,
    this.blendAttachment = 0,
    this.depthWrite,
    this.depthCompare,
    this.stencil,
    this.stencilBack,
    this.stencilReference,
    this.colorWriteMask,
    this.colorWriteMaskAttachment = 0,
    this.depthBias,
    this.depthClamp,
    this.alphaToCoverage,
  }) : blend = identical(blend, _unsetBlend) ? null : blend as BlendState?,
       setsBlend = !identical(blend, _unsetBlend),
       assert(
         stencilBack == null || stencil != null,
         'a back-face stencil state without a front one has no call to ride '
         'on: setStencil takes the front and, optionally, the back',
       );

  /// The viewport, a [PassViewport] since 1.0.0-rc.1 (`PassViewport.ofRect` for
  /// the pixels of a [ScreenRect]).
  final PassViewport? viewport;

  /// The scissor rectangle, in pixels; null leaves it alone.
  final ScreenRect? scissor;

  /// How the draws assemble vertices; null leaves it alone.
  final PrimitiveType? primitiveType;

  /// Whether triangles fill or draw as edges; null leaves it alone.
  final PolygonMode? polygonMode;

  /// Which faces are discarded; null leaves it alone.
  final CullMode? cullMode;

  /// Which winding is front-facing; null leaves it alone.
  final WindingOrder? windingOrder;

  /// What blending to set, when [setsBlend]. Null with [setsBlend] means off.
  final BlendState? blend;

  /// Whether blending is mentioned at all. False leaves the pass's alone.
  final bool setsBlend;

  /// The colour attachment [blend] is for, zero for the first; the default.
  final int blendAttachment;

  /// Whether passing fragments write depth; null leaves it alone.
  final bool? depthWrite;

  /// The depth test; null leaves it alone.
  final CompareFunction? depthCompare;

  /// The stencil test for front faces — and for back faces too, unless
  /// [stencilBack] says otherwise. Unset emits nothing, like every field here:
  /// a pass that never mentions the stencil keeps whatever it started with,
  /// which the contract says is [StencilState.disabled].
  final StencilState? stencil;

  /// A different test for back faces. Only meaningful beside [stencil]; the
  /// constructor asserts as much.
  final StencilState? stencilBack;

  /// The reference value the stencil test compares against.
  final int? stencilReference;

  /// The channels the draws may change — `PassEncoder.setColorWriteMask`,
  /// `DeviceFeature.colorWriteMask`.
  final ColorWriteMask? colorWriteMask;

  /// The colour attachment [colorWriteMask] is for.
  final int colorWriteMaskAttachment;

  /// The depth offset — `PassEncoder.setDepthBias`, `DeviceFeature.depthBias`.
  final DepthBias? depthBias;

  /// Whether depth is clamped rather than clipped —
  /// `PassEncoder.setDepthClamp`, `DeviceFeature.depthClamp`.
  final bool? depthClamp;

  /// Whether alpha becomes coverage — `PassEncoder.setAlphaToCoverage`,
  /// ignored where `DeviceFeature.alphaToCoverage` is absent.
  final bool? alphaToCoverage;

  /// This state with some fields replaced.
  ///
  /// Cannot clear a field: passing null means "leave it as it was", which is
  /// what every `copyWith` in this repository means. A state that needs a field
  /// unset is a different constant, and naming it is better than clearing one.
  PassState copyWith({
    PassViewport? viewport,
    bool clearViewport = false,
    ScreenRect? scissor,
    bool clearScissor = false,
    PrimitiveType? primitiveType,
    bool clearPrimitiveType = false,
    PolygonMode? polygonMode,
    bool clearPolygonMode = false,
    CullMode? cullMode,
    bool clearCullMode = false,
    WindingOrder? windingOrder,
    bool clearWindingOrder = false,
    Object? blend = _unsetBlend,
    int? blendAttachment,
    bool? depthWrite,
    bool clearDepthWrite = false,
    CompareFunction? depthCompare,
    bool clearDepthCompare = false,
    StencilState? stencil,
    bool clearStencil = false,
    StencilState? stencilBack,
    bool clearStencilBack = false,
    int? stencilReference,
    bool clearStencilReference = false,
    ColorWriteMask? colorWriteMask,
    bool clearColorWriteMask = false,
    int? colorWriteMaskAttachment,
    DepthBias? depthBias,
    bool clearDepthBias = false,
    bool? depthClamp,
    bool clearDepthClamp = false,
    bool? alphaToCoverage,
    bool clearAlphaToCoverage = false,
  }) => PassState(
    viewport: clearViewport ? null : viewport ?? this.viewport,
    scissor: clearScissor ? null : scissor ?? this.scissor,
    primitiveType: clearPrimitiveType
        ? null
        : primitiveType ?? this.primitiveType,
    polygonMode: clearPolygonMode ? null : polygonMode ?? this.polygonMode,
    cullMode: clearCullMode ? null : cullMode ?? this.cullMode,
    windingOrder: clearWindingOrder ? null : windingOrder ?? this.windingOrder,
    blend: identical(blend, _unsetBlend)
        ? (setsBlend ? this.blend : _unsetBlend)
        : blend,
    blendAttachment: blendAttachment ?? this.blendAttachment,
    depthWrite: clearDepthWrite ? null : depthWrite ?? this.depthWrite,
    depthCompare: clearDepthCompare ? null : depthCompare ?? this.depthCompare,
    stencil: clearStencil ? null : stencil ?? this.stencil,
    stencilBack: clearStencilBack ? null : stencilBack ?? this.stencilBack,
    stencilReference: clearStencilReference
        ? null
        : stencilReference ?? this.stencilReference,
    colorWriteMask: clearColorWriteMask
        ? null
        : colorWriteMask ?? this.colorWriteMask,
    colorWriteMaskAttachment:
        colorWriteMaskAttachment ?? this.colorWriteMaskAttachment,
    depthBias: clearDepthBias ? null : depthBias ?? this.depthBias,
    depthClamp: clearDepthClamp ? null : depthClamp ?? this.depthClamp,
    alphaToCoverage: clearAlphaToCoverage
        ? null
        : alphaToCoverage ?? this.alphaToCoverage,
  );

  @override
  bool operator ==(Object other) =>
      other is PassState &&
      other.viewport == viewport &&
      other.scissor == scissor &&
      other.primitiveType == primitiveType &&
      other.polygonMode == polygonMode &&
      other.cullMode == cullMode &&
      other.windingOrder == windingOrder &&
      other.blend == blend &&
      other.setsBlend == setsBlend &&
      other.blendAttachment == blendAttachment &&
      other.depthWrite == depthWrite &&
      other.depthCompare == depthCompare &&
      other.stencil == stencil &&
      other.stencilBack == stencilBack &&
      other.stencilReference == stencilReference &&
      other.colorWriteMask == colorWriteMask &&
      other.colorWriteMaskAttachment == colorWriteMaskAttachment &&
      other.depthBias == depthBias &&
      other.depthClamp == depthClamp &&
      other.alphaToCoverage == alphaToCoverage;

  @override
  int get hashCode => Object.hashAll(<Object?>[
    viewport,
    scissor,
    primitiveType,
    polygonMode,
    cullMode,
    windingOrder,
    blend,
    setsBlend,
    blendAttachment,
    depthWrite,
    depthCompare,
    stencil,
    stencilBack,
    stencilReference,
    colorWriteMask,
    colorWriteMaskAttachment,
    depthBias,
    depthClamp,
    alphaToCoverage,
  ]);

  @override
  String toString() {
    final parts = <String>[
      if (viewport != null) 'viewport',
      if (scissor != null) 'scissor',
      if (primitiveType != null) 'primitive: ${primitiveType!.name}',
      if (polygonMode != null) 'polygon: ${polygonMode!.name}',
      if (cullMode != null) 'cull: ${cullMode!.name}',
      if (windingOrder != null) 'winding: ${windingOrder!.name}',
      if (setsBlend) 'blend: ${blend == null ? 'off' : 'on'}',
      if (depthWrite != null) 'depthWrite: $depthWrite',
      if (depthCompare != null) 'depthCompare: ${depthCompare!.name}',
      if (stencil != null) 'stencil: ${stencil!.compare.name}',
      if (stencilBack != null) 'stencilBack: ${stencilBack!.compare.name}',
      if (stencilReference != null) 'stencilReference: $stencilReference',
      if (colorWriteMask != null) 'colorWriteMask: $colorWriteMask',
      if (depthBias != null) 'depthBias: $depthBias',
      if (depthClamp != null) 'depthClamp: $depthClamp',
      if (alphaToCoverage != null) 'alphaToCoverage: $alphaToCoverage',
    ];
    return 'PassState(${parts.join(', ')})';
  }
}

/// Applies a [PassState] to an encoder.
extension PassStateApply on PassEncoder {
  /// Emits one call per field [state] sets, and nothing for the rest.
  ///
  /// **The order is fixed and is not the order any site used before.** Several
  /// of the twelve sites this replaces emitted these in different orders —
  /// notably the two full-screen paths, one setting blend before depth and the
  /// other after — and one value object cannot reproduce all of them. Choosing
  /// a single order is therefore a deliberate change to what several passes
  /// emit, and it is safe for a reason worth stating rather than assuming:
  /// these are independent pieces of pass state, set before any draw. No
  /// backend's setter reads another's value. On WebGL they are separate GL
  /// calls whose relative order does not matter; on the other two they are
  /// fields of a descriptor read at draw time.
  ///
  /// Geometry first, then topology, then blending, then depth, then the
  /// stencil — which reads in the order a reader asks the questions: where,
  /// what shape, how combined, how occluded, and what the mask says. The four
  /// 1.0 setters follow.
  void setState(PassState state) {
    if (state.viewport != null) setViewport(state.viewport!);
    if (state.scissor != null) setScissor(state.scissor!);
    if (state.primitiveType != null) setPrimitiveType(state.primitiveType!);
    if (state.polygonMode != null) setPolygonMode(state.polygonMode!);
    if (state.cullMode != null) setCullMode(state.cullMode!);
    if (state.windingOrder != null) setWindingOrder(state.windingOrder!);
    if (state.setsBlend) {
      setBlend(state.blend, attachment: state.blendAttachment);
    }
    if (state.depthWrite != null) setDepthWrite(enabled: state.depthWrite!);
    if (state.depthCompare != null) setDepthCompare(state.depthCompare!);
    if (state.stencil != null) {
      setStencil(state.stencil!, back: state.stencilBack);
    }
    if (state.stencilReference != null) {
      setStencilReference(state.stencilReference!);
    }
    if (state.alphaToCoverage != null) {
      setAlphaToCoverage(enabled: state.alphaToCoverage!);
    }
    if (state.depthBias != null) setDepthBias(state.depthBias!);
    if (state.colorWriteMask != null) {
      setColorWriteMask(
        state.colorWriteMask!,
        attachment: state.colorWriteMaskAttachment,
      );
    }
    if (state.depthClamp != null) setDepthClamp(enabled: state.depthClamp!);
  }
}
