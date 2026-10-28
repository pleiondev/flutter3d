/// How a decoded camera projects — glTF's own two, perspective and
/// orthographic, and no others: the core specification defines exactly
/// these two `camera.type` values.
///
/// **Not `Projection`, the engine's own type in `flutter3d`.** This package
/// cannot depend on the engine (formats sits below it), and the two answer
/// different questions besides: `Projection` builds a matrix for a given
/// aspect ratio at render time, while this is what the *file* said —
/// `aspectRatio` may be absent on purpose, meaning "follow the viewport",
/// which `Projection` has no way to represent since it is always handed a
/// concrete one.
abstract final class ModelCameraProjection {
  const ModelCameraProjection();
}

/// `camera.perspective` — a field of view and a near plane, an aspect ratio
/// and a far plane that both may be absent.
final class ModelPerspectiveCamera extends ModelCameraProjection {
  /// A perspective of [fieldOfView] radians from [znear]; a null [aspectRatio]
  /// follows the viewport and a null [zfar] is infinite.
  const ModelPerspectiveCamera({
    required this.fieldOfView,
    this.aspectRatio,
    required this.znear,
    this.zfar,
  });

  /// Vertical field of view, in radians.
  ///
  /// **`fieldOfView` because it is glTF's field**, spelled as the specification
  /// spells it so a reader and a writer map one name to one key, like
  /// [znear] and [zfar]. Everywhere else the engine says `fieldOfView`
  /// (`PerspectiveProjection.fovY`, `OffAxisProjection.symmetric`,
  /// `OrbitController.frameBounds`), and `Projection.verticalFieldOfView` is
  /// the same angle asked of any projection, null for one that has none.
  final double fieldOfView;

  /// Absent means the camera follows the viewport's own aspect ratio,
  /// glTF's own documented meaning for the key being missing — not the
  /// same as `1.0`, which is a camera that asks for a square frame and
  /// stays one.
  final double? aspectRatio;

  /// Distance to the near clip plane, in metres.
  final double znear;

  /// Absent means an infinite far plane, which the specification allows
  /// only for a perspective camera — an orthographic one requires both
  /// planes finite, which is why [ModelOrthographicCamera.zfar] is not
  /// nullable the way this one is.
  /// Distance to the far clip plane, in metres.
  final double? zfar;
}

/// `camera.orthographic` — a view volume's own half-extents, both planes
/// required.
final class ModelOrthographicCamera extends ModelCameraProjection {
  /// A view volume [xmag] by [ymag] half-extents, from [znear] to [zfar].
  const ModelOrthographicCamera({
    required this.xmag,
    required this.ymag,
    required this.znear,
    required this.zfar,
  });

  /// Half the view volume's width, in world units.
  final double xmag;

  /// Half the view volume's height.
  /// In metres.
  final double ymag;

  /// Distance to the near clip plane, in metres.
  final double znear;

  /// Distance to the far clip plane, in metres.
  final double zfar;
}

/// A camera decoded from glTF's own `cameras`, or held for a writer to
/// encode into it — `fmt-28`'s own row, the other half beside
/// [ModelLight].
final class ModelCamera {
  /// A camera projecting by [projection], named [name] when the file named
  /// it.
  const ModelCamera({
    required this.projection,
    this.name,
    this.extensionData = const <String, Object?>{},
  });

  /// How the camera projects: a [ModelPerspectiveCamera] or a
  /// [ModelOrthographicCamera].
  final ModelCameraProjection projection;

  /// The camera's `name` in the file; null when it has none.
  final String? name;

  /// glTF's own `extensions` object on this camera, by extension name;
  /// empty where it had none. Written back on the camera by a writer — see
  /// `ModelNode.extensionData`.
  final Map<String, Object?> extensionData;

  @override
  String toString() => 'ModelCamera(${name ?? 'unnamed'}, $projection)';
}
