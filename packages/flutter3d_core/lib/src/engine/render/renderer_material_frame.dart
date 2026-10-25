/// What a stage written in the material language's version 5 reads of the
/// frame it is drawn in: the time, where on its target a fragment is, and
/// the camera a `vertex` block faces things to.
///
/// A `part` of `renderer.dart` — see `renderer_shadow_pass.dart` for why.
part of 'renderer.dart';

/// The values the renderer writes over a version 5 stage's frame members
/// (`materialFrameMember`, `materialCameraMembers`) on every draw, each the
/// list the member is bound from.
final class _MaterialFrameValues {
  /// `f3d_frame`: the time, the seconds since the frame before, the frame's
  /// number, and the rows of the target being drawn where its row zero is
  /// the bottom.
  final Float32List frame = Float32List(4);
  final Float32List cameraPosition = Float32List(3);
  final Float32List cameraRight = Float32List(3);
  final Float32List cameraUp = Float32List(3);
  final Float32List viewport = Float32List(2);

  /// The time of the frame before, by the renderer's own clock, for its
  /// `deltaTime`; null before the first.
  double? lastSeconds;

  /// The frame's `MaterialGlobals`, and each of its values by the member a
  /// `globals` declaration reads it through: made again only when the
  /// globals change.
  MaterialGlobals globals = MaterialGlobals.none;
  Map<String, Float32List> globalMembers = const <String, Float32List>{};

  Float32List? valueOf(String member) => switch (member) {
    materialFrameMember => frame,
    'f3d_camera_position' => cameraPosition,
    'f3d_camera_right' => cameraRight,
    'f3d_camera_up' => cameraUp,
    'f3d_viewport' => viewport,
    _ => member.startsWith(materialGlobalPrefix)
        ? globalMembers[member]
        : null,
  };
}

/// Each renderer's [_MaterialFrameValues], beside it for `_drawViewSizes`'
/// reason.
final Expando<_MaterialFrameValues> _materialFrames =
    Expando<_MaterialFrameValues>('material frame');

/// The frame members each lighting model's own blocks declare, with each
/// one's width, worked out once per model: none for every model the engine
/// ships.
final Expando<Map<String, int>> _frameMembersOfModels =
    Expando<Map<String, int>>('material frame members');

/// Every member a version 5 stage may declare for the renderer to fill.
const List<String> _materialFrameMembers = <String>[
  materialFrameMember,
  'f3d_camera_position',
  'f3d_camera_right',
  'f3d_camera_up',
  'f3d_viewport',
];

extension _MaterialFrame on Renderer {
  _MaterialFrameValues get _materialFrame =>
      _materialFrames[this] ??= _MaterialFrameValues();

  /// Starts a frame's values: its time from [clock] — the view's, or the
  /// renderer's own when it is `MaterialTime.rendererClock` — and the
  /// camera and size of [first], which the passes before the scene's (the
  /// shadows, the depth pre-draw) draw a stage's `vertex` block with.
  void _beginMaterialFrame(
    MaterialTime clock,
    CameraView first,
    int width,
    int height, {
    MaterialGlobals globals = MaterialGlobals.none,
  }) {
    final values = _materialFrame;
    if (values.globals != globals) {
      values
        ..globals = globals
        ..globalMembers = <String, Float32List>{
          for (final MapEntry(:key, :value) in globals.values.entries)
            '$materialGlobalPrefix$key': Float32List.fromList(value),
        };
    }
    if (clock.isRendererClock) {
      final seconds = _seconds;
      values.frame
        ..[0] = seconds
        ..[1] = seconds - (values.lastSeconds ?? seconds)
        ..[2] = _frameIndex.toDouble();
      values.lastSeconds = seconds;
    } else {
      values.frame
        ..[0] = clock.seconds
        ..[1] = clock.deltaSeconds
        ..[2] = clock.frame.toDouble();
    }
    _materialCamera(first.camera);
    final rect = Renderer._viewportPixels(
      first.viewportFraction,
      width,
      height,
    );
    values.viewport
      ..[0] = rect.width.toDouble()
      ..[1] = rect.height.toDouble();
  }

  /// Says the draws that follow face [camera]: its place and its right and
  /// up axes, in scene space.
  void _materialCamera(CameraNode camera) {
    final values = _materialFrame;
    final m = camera.sceneMatrix.storage;
    final origin = camera.readViewOrigin();
    values.cameraPosition
      ..[0] = origin.x
      ..[1] = origin.y
      ..[2] = origin.z;
    _unit(values.cameraRight, m[0], m[1], m[2]);
    _unit(values.cameraUp, m[4], m[5], m[6]);
  }

  /// Says the draws that follow go into a view [width] by [height] pixels:
  /// what `viewport` reads.
  void _materialViewport(int width, int height) {
    _materialFrame.viewport
      ..[0] = width.toDouble()
      ..[1] = height.toDouble();
  }

  /// [given] with every frame member [lighting]'s blocks declare, or
  /// [given] names, written over with this frame's value — the time, the
  /// camera, a global the frame's `MaterialGlobals` sets, and [rows] as the
  /// target's rows from the bottom for `fragCoord`. [given] itself when
  /// there is none, which is every material before version 5.
  ///
  /// A global the frame does not set, or sets at another width than the
  /// member's, keeps what [given] holds: the default its material declared.
  Map<String, Float32List> _withMaterialFrame(
    LightingModel? lighting,
    Map<String, Float32List> given, {
    required double rows,
  }) {
    final declared = lighting == null
        ? <String, int>{
            for (final MapEntry(:key, :value) in given.entries)
              if (_isFrameMember(key)) key: value.length,
          }
        : _frameMembersOfModels[lighting] ??= <String, int>{
            for (final block in lighting.slots.blocks)
              for (final member in block.members)
                if (_isFrameMember(member.name))
                  member.name: member.type.components,
          };
    if (declared.isEmpty) return given;
    final values = _materialFrame..frame[3] = rows;
    return <String, Float32List>{
      ...given,
      for (final MapEntry(key: member, value: components) in declared.entries)
        if (values.valueOf(member) case final value?
            when value.length == components)
          member: value,
    };
  }
}

/// Whether [member] is one the renderer fills: the frame's, the camera's,
/// or a global's.
bool _isFrameMember(String member) =>
    _materialFrameMembers.contains(member) ||
    member.startsWith(materialGlobalPrefix);

void _unit(Float32List out, double x, double y, double z) {
  final length = math.sqrt(x * x + y * y + z * z);
  final scale = length > 0.0 ? 1.0 / length : 0.0;
  out
    ..[0] = x * scale
    ..[1] = y * scale
    ..[2] = z * scale;
}
