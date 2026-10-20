/// Every draw of one frame, written down as it was encoded — `P12`.
///
/// **Why a journal beside the counters, and why it is off.** `gfx-01n` gave
/// each pass its draw count, and the count says a pass drew forty things
/// without saying which forty. A tool asking "is the crate drawn at all, and
/// with which material" needs the list, and the list costs an allocation per
/// draw — exactly the cost the counters were designed to avoid. So the
/// journal exists for the one frame somebody asked about
/// (`Renderer.captureNextFrame(draws: true)`) and is null in every other one;
/// each site writes through `state.journal?.add(...)`, whose arguments Dart
/// does not evaluate when the journal is null, so an ordinary frame pays one
/// null check per draw and builds nothing.
///
/// **Not every draw is described.** The mesh encoder and the shadow casters
/// know a node and a material and record them; a full-screen triangle in a
/// post pass knows neither, and inventing a "mesh" for it would make the list
/// look more complete than it is. Those are counted per pass in
/// [DrawJournal.undetailed] instead — the pass's own draw count minus what it
/// described — so the total still adds up to what the pass reported.
library;

import 'dart:typed_data';

import '../../formats/format_exceptions.dart';
import 'capture_json.dart';

/// One draw, as the encoder saw it.
final class DrawRecord {
  /// A record of draw [index], encoded by the pass [pass].
  const DrawRecord({
    required this.index,
    required this.passIndex,
    required this.pass,
    required this.kind,
    required this.mesh,
    required this.material,
    required this.lighting,
    required this.vertices,
    required this.indices,
    required this.instances,
    required this.triangles,
    required this.state,
    required this.uniforms,
    this.node,
  });

  /// Position in the frame, across every pass.
  final int index;

  /// The graph node that encoded it, by position and by name.
  final int passIndex;

  /// The name of the graph node that encoded it.
  final String pass;

  /// `mesh` for the scene's own encoder, `shadow` for a caster.
  final String kind;

  /// The node's name — a mesh has none of its own — or null when unnamed.
  final String? mesh;

  /// The material's name, or null when it has none.
  final String? material;

  /// The lighting model's label: which pipeline drew it.
  final String lighting;

  /// Vertices the draw read, a count.
  final int vertices;

  /// Indices the draw read, a count; nought for a non-indexed draw.
  final int indices;

  /// Instances drawn, a count; one for an ordinary draw.
  final int instances;

  /// Triangles drawn, a count, across every instance.
  final int triangles;

  /// Pipeline state the draw was encoded with: cull, blend, depth, winding,
  /// and the variant flags that pick a pipeline.
  final Map<String, Object?> state;

  /// The values bound for this draw, by name — matrices column-major.
  final Map<String, List<double>> uniforms;

  /// The scene node that was drawn — not its name, which a level gives to
  /// a dozen torches — so [Renderer.pickPixel]'s answer can be found among
  /// the frame's draws. Null for a draw that is not one node's, such as a
  /// contributor's.
  final Object? node;

  /// The row a list shows.
  Map<String, Object?> toSummaryJson() => <String, Object?>{
    'index': index,
    'passIndex': passIndex,
    'pass': pass,
    'kind': kind,
    'mesh': mesh,
    'material': material,
    'vertices': vertices,
    'indices': indices,
    'instances': instances,
  };

  /// Everything.
  Map<String, Object?> toJson() => <String, Object?>{
    ...toSummaryJson(),
    'lighting': lighting,
    'triangles': triangles,
    'state': state,
    'uniforms': uniforms,
  };

  /// [uniforms] decoded by shape — `A5.23`: each one's type (`mat4`,
  /// `vec4`, `float[n]`, a guess from its length, which is all the journal
  /// keeps), its values, and a matrix's columns, with a NaN or an infinity
  /// written as the string `"NaN"`, `"Infinity"` or `"-Infinity"` so the
  /// whole map goes through `jsonEncode`.
  Map<String, Map<String, Object?>> get decodedUniforms =>
      <String, Map<String, Object?>>{
        for (final MapEntry(:key, :value) in uniforms.entries)
          key: decodeUniform(value),
      };

  /// What a capture file holds for this draw: [toJson] with the uniforms
  /// [decodedUniforms] and every number in [state] safe for `jsonEncode`.
  /// [node] is not written: it is an object of the running game.
  Map<String, Object?> toCaptureJson() => <String, Object?>{
    ...toSummaryJson(),
    'lighting': lighting,
    'triangles': triangles,
    'state': captureValue(state),
    'uniforms': decodedUniforms,
  };

  /// A draw read back from [toJson] or [toCaptureJson] — `A5.23`. Throws a
  /// [FrameCaptureFormatException] when [json] lacks what every draw has:
  /// its index, its pass and its kind.
  ///
  /// Uniforms are taken in either form, decoded or as bare lists. [node] is
  /// null: a draw from a file belongs to no running scene.
  static DrawRecord fromJson(Map<String, Object?> json) {
    final index = json['index'];
    final pass = json['pass'];
    final kind = json['kind'];
    if (index is! int || pass is! String || kind is! String) {
      throw const FrameCaptureFormatException(
        'a draw names its "index", its "pass" and its "kind"',
      );
    }
    int whole(String key) => switch (json[key]) {
      final int n => n,
      _ => 0,
    };
    String? text(String key) => switch (json[key]) {
      final String s => s,
      _ => null,
    };
    final state = json['state'];
    final uniforms = json['uniforms'];
    return DrawRecord(
      index: index,
      passIndex: whole('passIndex'),
      pass: pass,
      kind: kind,
      mesh: text('mesh'),
      material: text('material'),
      lighting: text('lighting') ?? '',
      vertices: whole('vertices'),
      indices: whole('indices'),
      instances: whole('instances'),
      triangles: whole('triangles'),
      state: Map<String, Object?>.unmodifiable(
        state is Map<String, Object?> ? state : const <String, Object?>{},
      ),
      uniforms: Map<String, List<double>>.unmodifiable(<String, List<double>>{
        if (uniforms is Map<String, Object?>)
          for (final MapEntry(:key, :value) in uniforms.entries)
            if (readUniform(value) case final List<double> read) key: read,
      }),
    );
  }
}

/// Collects [DrawRecord]s while one frame runs.
final class DrawJournal {
  DrawJournal._();

  final List<DrawRecord> _records = <DrawRecord>[];
  final Map<String, int> _undetailed = <String, int>{};

  int _passIndex = -1;
  String _pass = '';
  int _passStart = 0;

  /// Every draw recorded so far, in encoding order, as an unmodifiable copy.
  List<DrawRecord> get records => List<DrawRecord>.unmodifiable(_records);

  /// Draws a pass counted and did not describe, by pass name; passes that
  /// described every draw are absent.
  Map<String, int> get undetailed => Map<String, int>.unmodifiable(_undetailed);

  /// Writes one draw down. Call as `journal?.add(...)`, so nothing below is
  /// evaluated in a frame that is not being journaled.
  void add({
    required String kind,
    required String? mesh,
    required String? material,
    required String lighting,
    required int vertices,
    required int indices,
    required int instances,
    required Map<String, Object?> state,
    Map<String, Float32List> uniforms = const <String, Float32List>{},
    Object? node,
  }) {
    _records.add(
      DrawRecord(
        index: _records.length,
        passIndex: _passIndex,
        pass: _pass,
        kind: kind,
        mesh: mesh,
        material: material,
        lighting: lighting,
        vertices: vertices,
        indices: indices,
        instances: instances,
        triangles: (indices ~/ 3) * instances,
        state: Map<String, Object?>.unmodifiable(state),
        // Copied: the renderer refills its staging blocks for the next draw.
        uniforms: <String, List<double>>{
          for (final MapEntry(:key, :value) in uniforms.entries)
            key: List<double>.unmodifiable(value),
        },
        node: node,
      ),
    );
  }
}

/// A new [DrawJournal], for the renderer, which keeps one journal per renderer:
/// the package's own code makes one, and nothing outside it has a use for one
/// it did not get from there.
DrawJournal engineDrawJournal() => DrawJournal._();

/// How the renderer marks the passes in a [DrawJournal]: the package's
/// own, left out of `flutter3d_core.dart`.
extension DrawJournalInternals on DrawJournal {
  /// Called by the renderer before a graph node runs.
  void beginPass(int index, String name) {
    _passIndex = index;
    _pass = name;
    _passStart = _records.length;
  }

  /// Called by the renderer after the node, with the draws it counted.
  void endPass(int drawCalls) {
    final missing = drawCalls - (_records.length - _passStart);
    if (missing > 0) _undetailed[_pass] = missing;
  }
}
