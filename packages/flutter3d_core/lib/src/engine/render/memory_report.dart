/// What the renderer holds on the device, by category — `A5.24`.
///
/// **An account, not a measurement.** No backend says how much memory a
/// texture or a buffer actually takes: a driver pads rows, aligns levels,
/// keeps tiles and compresses behind the API's back. What this counts is
/// what the data itself needs — `TextureHandle.estimatedBytes`,
/// `GeometryBuffer.lengthInBytes` — which is the floor every backend sits on
/// and the number a budget is set against. Where even that is unknown, as
/// for a compiled pipeline, the entry counts objects and leaves the bytes
/// null rather than inventing them.
library;

/// What an entry of a [MemoryReport] is.
///
/// **A final class with const instances rather than an enum**, so a
/// category added later — a compute buffer, a texture array — breaks no
/// switch anybody has written over these.
final class MemoryCategory {
  const MemoryCategory._(this.name);

  /// The name a report's JSON uses.
  final String name;

  /// Images the materials, the environment and the engine's own stand-ins
  /// sample: what a level loaded.
  static const MemoryCategory textures = MemoryCategory._('textures');

  /// Buffers that are not a mesh's own vertices and indices on the device:
  /// the CPU copies of meshes kept for picking and physics.
  static const MemoryCategory buffers = MemoryCategory._('buffers');

  /// What the renderer draws into: the frame's targets, the shadow atlases,
  /// histories, probe and reflection captures, and the pool of transient
  /// targets, lent and free.
  static const MemoryCategory renderTargets = MemoryCategory._('renderTargets');

  /// The vertices and indices of every mesh the scene draws.
  static const MemoryCategory meshes = MemoryCategory._('meshes');

  /// Shader stages: the fragment stages the materials draw with and the
  /// vertex stages they brought. Counted, not weighed: no backend says what
  /// a stage costs.
  static const MemoryCategory shaders = MemoryCategory._('shaders');

  /// What the renderer and its device keep to reuse rather than make again,
  /// since 1.0.0-rc.4: the pipelines linked from the stages, the sampler
  /// variants with `RenderSettings.anisotropy` applied, a field pass's
  /// kernels, and what the backend publishes as `DeviceCaches` — its
  /// samplers, bind groups, linked programs and staging buffers. Counted,
  /// and weighed only where the backend knows the bytes.
  ///
  /// A line here that climbs while the scene stays the same is a cache
  /// without a ceiling.
  static const MemoryCategory caches = MemoryCategory._('caches');

  /// The value called [name], or null for a name this version does not
  /// know, which is what a file written by a later version can carry.
  static MemoryCategory? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// All of them, in the order a report lists them.
  static const List<MemoryCategory> values = <MemoryCategory>[
    textures,
    buffers,
    renderTargets,
    meshes,
    shaders,
    caches,
  ];

  @override
  String toString() => 'MemoryCategory.$name';
}

/// One line of a [MemoryReport].
final class MemoryEntry {
  /// A line of [count] objects of [category] called [label], holding [bytes]
  /// when something can say.
  const MemoryEntry({
    required this.category,
    required this.label,
    required this.count,
    this.bytes,
  });

  /// Which part of the engine holds the objects.
  final MemoryCategory category;

  /// What it is, in words a reader recognises: `hdrColor`, `shadow atlas`,
  /// a material's name.
  final String label;

  /// How many objects the line stands for.
  final int count;

  /// What they hold, or null when nothing can say — see the library
  /// comment.
  final int? bytes;

  /// Returns the line as a JSON map: its category's name, label, count and
  /// bytes, null when unknown.
  Map<String, Object?> toJson() => <String, Object?>{
    'category': category.name,
    'label': label,
    'count': count,
    'bytes': bytes,
  };

  @override
  String toString() =>
      'MemoryEntry(${category.name}, $label, $count, ${bytes ?? '?'} B)';
}

/// What the renderer holds on the device, line by line and by category —
/// `Renderer.memoryReport`.
///
/// **Each object once.** A texture a material samples and the renderer also
/// keeps is counted under the first category that claims it, in the order
/// [MemoryCategory] lists them, and a mesh two nodes share is one line.
final class MemoryReport {
  /// A report of [entries] and [counters], each copied and unmodifiable.
  MemoryReport(
    List<MemoryEntry> entries, {
    Map<String, int> counters = const <String, int>{},
  }) : entries = List<MemoryEntry>.unmodifiable(entries),
       counters = Map<String, int>.unmodifiable(counters);

  /// Every line, each object counted once.
  final List<MemoryEntry> entries;

  /// What the renderer's bounded caches let go, by name — counts of objects
  /// no longer held, so they sit beside the lines rather than among them.
  /// What the caches hold now is [MemoryCategory.caches].
  ///
  /// `Renderer.memoryReport` writes:
  ///
  ///  * **`anisotropicSamplersReleased`**, those its
  ///    `anisotropicSamplerLimit` or a change of level gave back;
  ///  * **`captureImagesOverBudget`**, the images every frame capture so far
  ///    kept as a thumbnail for its budget — see `FrameCapture`.
  ///
  /// A count that keeps climbing is a ceiling set too low for the content.
  /// Empty on a report built by hand.
  final Map<String, int> counters;

  /// What [category] holds, in bytes, counting only the lines that know.
  int bytesOf(MemoryCategory category) => entries
      .where((MemoryEntry e) => e.category == category)
      .fold(0, (int sum, MemoryEntry e) => sum + (e.bytes ?? 0));

  /// How many objects [category] holds.
  int countOf(MemoryCategory category) => entries
      .where((MemoryEntry e) => e.category == category)
      .fold(0, (int sum, MemoryEntry e) => sum + e.count);

  /// Every category's bytes together.
  int get totalBytes =>
      entries.fold(0, (int sum, MemoryEntry e) => sum + (e.bytes ?? 0));

  /// The categories with their totals, then every line, largest first
  /// within each.
  Map<String, Object?> toJson() => <String, Object?>{
    'totalBytes': totalBytes,
    'categories': <String, Object?>{
      for (final category in MemoryCategory.values)
        category.name: <String, Object?>{
          'bytes': bytesOf(category),
          'count': countOf(category),
        },
    },
    'entries': <Map<String, Object?>>[
      for (final category in MemoryCategory.values)
        ...(entries.where((MemoryEntry e) => e.category == category).toList()
              ..sort(
                (MemoryEntry a, MemoryEntry b) =>
                    (b.bytes ?? -1).compareTo(a.bytes ?? -1),
              ))
            .map((MemoryEntry e) => e.toJson()),
    ],
    if (counters.isNotEmpty) 'counters': counters,
  };

  @override
  String toString() =>
      'MemoryReport(${entries.length} entries, $totalBytes bytes)';
}
