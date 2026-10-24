/// The coplanar-overlap check `flutter3d convert` runs on every model it
/// reads — `A5`: two surfaces in one plane fight in depth on every
/// backend, and the build is the place to say so, before the shimmer is a
/// bug report about a product page.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart'
    show CoplanarOverlap, CoplanarOverlapFinder, CoplanarSurface;
import 'package:flutter3d_core/formats.dart';
import 'package:vector_math/vector_math.dart';

/// How far apart two planes may be, as a share of the model's diagonal,
/// and still be one plane to the check: an exact copy, or a face lifted by
/// a rounding error. A sticker lifted on purpose by a tenth of a millimetre
/// on a thirty-centimetre bottle is three times this.
const double coplanarShare = 1e-5;

/// Every pair of [document]'s surfaces that lie in one plane over an area,
/// the largest first, each placed by its own transform.
List<CoplanarOverlap> coplanarOverlaps(ModelDocument document) {
  final surfaces = <CoplanarSurface>[];
  final lo = Vector3.all(double.infinity);
  final hi = Vector3.all(double.negativeInfinity);
  for (final (index, surface) in document.surfaces.indexed) {
    final mesh = surface.mesh;
    final stride = mesh.layout.floatsPerVertex;
    final positions = Float32List(mesh.vertexCount * 3);
    final p = Vector3.zero();
    for (var v = 0; v < mesh.vertexCount; v++) {
      p.setValues(
        mesh.vertices[v * stride],
        mesh.vertices[v * stride + 1],
        mesh.vertices[v * stride + 2],
      );
      surface.transform.transform3(p);
      Vector3.min(lo, p, lo);
      Vector3.max(hi, p, hi);
      positions
        ..[v * 3] = p.x
        ..[v * 3 + 1] = p.y
        ..[v * 3 + 2] = p.z;
    }
    final material = switch (surface.materialIndex) {
      final int i when i >= 0 && i < document.materials.length =>
        document.materials[i],
      _ => null,
    };
    surfaces.add(
      CoplanarSurface(
        label: surface.name ?? surface.meshName ?? 'surface $index',
        positions: positions,
        indices: mesh.indices,
        doubleSided: material?.doubleSided ?? false,
        owner: index,
      ),
    );
  }
  if (surfaces.length < 2) return const <CoplanarOverlap>[];
  final diagonal = (hi - lo).length;
  return CoplanarOverlapFinder(
    distance: math.max(diagonal * coplanarShare, 1e-9),
    minArea: math.max(diagonal * diagonal * 1e-12, 1e-14),
  ).find(surfaces);
}

/// The warning `flutter3d convert` writes for [overlap].
String coplanarWarning(CoplanarOverlap overlap) =>
    'coplanar: "${overlap.a.label}" and "${overlap.b.label}" lie in one '
    'plane over ${overlap.area.toStringAsPrecision(3)} square units '
    '(${overlap.pairs} triangle pairs) near '
    '(${overlap.at.x.toStringAsFixed(3)}, ${overlap.at.y.toStringAsFixed(3)}, '
    '${overlap.at.z.toStringAsFixed(3)}); they will fight in depth — lift '
    'one off the other or give its material a depth layer';
