// Sculpting and painting the ground: a stroke is one step of undo, a ray
// finds the ground under the pointer, and the splat map keeps its weights
// whole.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_editor_core/flutter3d_editor_core.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// A flat field of 33 by 33 samples a metre apart, at height [height], with
/// one brush on it so a selection has something to hold.
Editing _open({double height = 0.0, List<double>? heights}) {
  final samples = Float32List(33 * 33)..fillRange(0, 33 * 33, height);
  if (heights != null) samples.setAll(0, heights);
  final document = <String, Object?>{
    'version': 1,
    'name': 'hills',
    'materials': <String, Object?>{
      'stone': <String, Object?>{
        'baseColor': <double>[0.5, 0.5, 0.5, 1.0],
      },
    },
    'brushes': <Object?>[
      <String, Object?>{
        'at': <double>[1.5, 0.5, 1.5],
        'size': <double>[1.0, 1.0, 1.0],
        'material': 'stone',
      },
    ],
    'heightfield': Heightfield(
      columns: 33,
      rows: 33,
      cellSize: 1.0,
      heights: samples,
    ).toJson(),
  };
  return Editing.parse(jsonEncode(document), path: 'hills.json');
}

void main() {
  group('the brush', () {
    test('is whole in the middle, nothing past its edge, smooth between', () {
      const brush = TerrainBrush(radius: 4.0, falloff: 0.5);
      expect(brush.weightAt(0.0), 1.0);
      expect(brush.weightAt(2.0), 1.0);
      expect(brush.weightAt(3.0), closeTo(0.5, 1e-12));
      expect(brush.weightAt(4.0), 0.0);
      expect(brush.weightAt(9.0), 0.0);
      expect(const TerrainBrush(falloff: 0.0).weightAt(3.99), 1.0);
    });

    test('the tools are an open set that keeps its wire names', () {
      expect(TerrainTool.values.map((TerrainTool t) => t.name), <String>[
        'raise',
        'lower',
        'smooth',
        'flatten',
        'paint',
      ]);
      for (final tool in TerrainTool.values) {
        expect(tool, isNot(isA<Enum>()));
        expect(TerrainTool.byName(tool.name), same(tool));
        expect(tool.toString(), 'TerrainTool.${tool.name}');
      }
      expect(TerrainTool.paint.sculpts, isFalse);
      expect(TerrainTool.byName('erode'), isNull);
    });
  });

  group('a stroke', () {
    test('raises a hill under the brush and leaves the rest', () {
      final editing = _open();
      final stroke = TerrainStroke.begin(
        editing,
        TerrainTool.raise,
        const TerrainBrush(radius: 3.0, strength: 0.5),
      )!;
      expect(stroke.dab(16.0, 16.0), isTrue);
      stroke.dab(16.0, 16.0);
      // The working copy shows it at once; the document not yet.
      expect(stroke.field.heightAt(16.0, 16.0), closeTo(1.0, 1e-6));
      expect(editing.level.heightfield!.heightAt(16.0, 16.0), 0.0);

      expect(stroke.finish(), isTrue);
      final ground = editing.level.heightfield!;
      expect(ground.heightAt(16.0, 16.0), closeTo(1.0, 1e-6));
      expect(ground.heightAt(2.0, 2.0), 0.0, reason: 'outside the brush');
      expect(ground.heightAt(19.5, 16.0), 0.0, reason: 'past its radius');
    });

    test(
      'is one step of undo, named for its tool, and keeps the selection',
      () {
        final editing = _open()..select(Piece.brush, 0);
        final stroke = TerrainStroke.begin(
          editing,
          TerrainTool.lower,
          const TerrainBrush(strength: 0.2),
        )!;
        for (var i = 0; i < 20; i++) {
          stroke.dab(10.0 + i * 0.5, 10.0);
        }
        expect(stroke.finish(), isTrue);
        expect(editing.history.undoSays, 'lower terrain');
        expect(editing.isDirty, isTrue);
        expect(editing.brush, isNotNull, reason: 'the selection survives');
        expect(editing.level.heightfield!.heightAt(12.0, 10.0), lessThan(0.0));

        // Mutation: remember the document per dab — twenty steps, and one
        // undo would take away a twentieth of the stroke.
        editing.undo();
        expect(editing.level.heightfield!.heightAt(12.0, 10.0), 0.0);
        expect(editing.canUndo, isFalse);
        editing.redo();
        expect(editing.level.heightfield!.heightAt(12.0, 10.0), lessThan(0.0));
      },
    );

    // Mutation: build the stroke's field from its parts again, or drop
    // `unknown` from `Heightfield.toJson`, and a 1.1 key inside the ground
    // is gone after the first sculpt or paint.
    test('and a paint keep what a later minor wrote inside the ground', () {
      final editing = _open();
      final later = <String, Object?>{
        'x.later': <String, Object?>{'n': 1},
      };
      editing.level = withHeightfield(
        editing.level,
        Heightfield.fromJson(<String, Object?>{
          ...?editing.level.heightfield?.toJson(),
          ...later,
        }),
      );
      final stroke = TerrainStroke.begin(
        editing,
        TerrainTool.raise,
        const TerrainBrush(radius: 3.0, strength: 0.5),
      )!..dab(16.0, 16.0);
      expect(stroke.finish(), isTrue);
      expect(
        editing.level.toJson()['heightfield'],
        containsPair('x.later', later['x.later']),
      );

      final paint = TerrainPaintStroke.begin(
        editing,
        2,
        const TerrainBrush(radius: 3.0),
      )!..dab(16.0, 16.0);
      expect(paint.finish(), isTrue);
      final written = editing.level.toJson()['heightfield']! as Map;
      expect(written['splatMap'], isNotNull);
      expect(written['x.later'], later['x.later']);
    });

    test('that changed nothing leaves nothing to undo', () {
      final editing = _open();
      final stroke = TerrainStroke.begin(
        editing,
        TerrainTool.smooth,
        const TerrainBrush(),
      )!;
      expect(stroke.dab(16.0, 16.0), isFalse, reason: 'flat stays flat');
      expect(stroke.dab(500.0, 500.0), isFalse, reason: 'off the field');
      expect(stroke.finish(), isFalse);
      expect(editing.canUndo, isFalse);
    });

    test('flattens toward where it began and smooths a spike away', () {
      final heights = Float32List(33 * 33);
      heights[16 * 33 + 16] = 4.0;
      for (var c = 0; c < 33; c++) {
        heights[20 * 33 + c] = 2.0;
      }
      final editing = _open(heights: heights);

      final smooth = TerrainStroke.begin(
        editing,
        TerrainTool.smooth,
        const TerrainBrush(radius: 2.0, strength: 1.0, falloff: 0.0),
      )!..dab(16.0, 16.0);
      expect(smooth.field.sample(16, 16), lessThan(1.0));
      expect(smooth.field.sample(15, 16), greaterThan(0.0));
      expect(smooth.finish(), isTrue);

      // Begun at height 2 on the ridge, dragged onto the low ground.
      final flatten = TerrainStroke.begin(
        editing,
        TerrainTool.flatten,
        const TerrainBrush(radius: 1.5, strength: 1.0, falloff: 0.0),
      )!;
      flatten
        ..dab(5.0, 20.0)
        ..dab(5.0, 26.0);
      expect(flatten.field.sample(5, 26), closeTo(2.0, 1e-6));
      expect(flatten.finish(), isTrue);
      expect(editing.history.undoSays, 'flatten terrain');
    });

    test('is refused where there is no ground, and for the paint tool', () {
      final editing = Editing(level: Level(), path: 'empty.json');
      expect(
        TerrainStroke.begin(editing, TerrainTool.raise, const TerrainBrush()),
        isNull,
      );
      expect(
        TerrainStroke.begin(_open(), TerrainTool.paint, const TerrainBrush()),
        isNull,
      );
    });

    test('does not write over a document that moved under it', () {
      final editing = _open();
      final stroke = TerrainStroke.begin(
        editing,
        TerrainTool.raise,
        const TerrainBrush(),
      )!..dab(16.0, 16.0);
      editing.level = withHeightfield(editing.level, editing.level.heightfield);
      expect(stroke.finish(), isFalse);
      expect(editing.level.heightfield!.heightAt(16.0, 16.0), 0.0);
    });
  });

  group('the ground under a ray', () {
    test('a plan\'s ray from a kilometre up lands on the hill', () {
      final editing = _open(height: 3.0);
      final ground = editing.level.heightfield!;
      final hit = TerrainPicking.hit(
        ground,
        Vector3(10.25, 1000.0, 7.5),
        Vector3(0.0, -1.0, 0.0),
      )!;
      expect(hit.x, closeTo(10.25, 1e-6));
      expect(hit.z, closeTo(7.5, 1e-6));
      expect(hit.y, closeTo(3.0, 1e-3));
    });

    test('a slanting ray meets a slope where the slope is', () {
      // A ramp rising a metre a metre along +X.
      final heights = Float32List(33 * 33);
      for (var r = 0; r < 33; r++) {
        for (var c = 0; c < 33; c++) {
          heights[r * 33 + c] = c.toDouble();
        }
      }
      final ground = _open(heights: heights).level.heightfield!;
      final from = Vector3(0.0, 20.0, 16.0);
      final along = Vector3(1.0, -1.0, 0.0)..normalize();
      final hit = TerrainPicking.hit(ground, from, along)!;
      // y = 20 - x meets y = x at x = 10.
      expect(hit.x, closeTo(10.0, 1e-3));
      expect(hit.y, closeTo(10.0, 1e-3));
      expect(
        TerrainPicking.hit(ground, from, Vector3(-1.0, 0.0, 0.0)),
        isNull,
        reason: 'away from the field',
      );
    });
  });

  group('the splat map', () {
    test('starts as layer nought everywhere and paints the layer asked', () {
      final ground = _open().level.heightfield!;
      final mask = TerrainLayerMask(33, 33);
      expect(mask.weight(0, 16, 16), 1.0);
      expect(
        mask.paint(
          ground,
          16.0,
          16.0,
          2,
          const TerrainBrush(radius: 2.0, strength: 1.0),
        ),
        isTrue,
      );
      expect(mask.weight(2, 16, 16), 1.0);
      expect(mask.weight(0, 16, 16), 0.0);
      expect(mask.weight(2, 2, 2), 0.0, reason: 'away from the brush');
      // Texel 16 is the field's middle: green in the picture.
      expect(
        mask.rgba.sublist((16 * 33 + 16) * 4, (16 * 33 + 16) * 4 + 4),
        <int>[0, 255, 0, 255],
      );
    });

    test('never lets a texel weigh more than the whole', () {
      final ground = _open().level.heightfield!;
      final mask = TerrainLayerMask(17, 17);
      const brush = TerrainBrush(radius: 3.0, strength: 0.37);
      for (var i = 0; i < 12; i++) {
        mask.paint(ground, 16.0, 16.0, 1 + i % 3, brush);
      }
      for (var y = 0; y < 17; y++) {
        for (var x = 0; x < 17; x++) {
          final sum = <double>[
            for (var l = 0; l < 4; l++) mask.weight(l, x, y),
          ].reduce((double a, double b) => a + b);
          expect(sum, closeTo(1.0, 1.5 / 255.0), reason: 'texel $x, $y');
        }
      }
      // Painting layer nought takes the other three away again.
      mask.paint(
        ground,
        16.0,
        16.0,
        0,
        const TerrainBrush(radius: 40.0, strength: 1.0),
      );
      expect(mask.weight(0, 8, 8), 1.0);
    });

    test('maps the field corner to corner, whatever its own size', () {
      final ground = _open().level.heightfield!;
      final mask = TerrainLayerMask(5, 5);
      const brush = TerrainBrush(radius: 0.5, strength: 1.0, falloff: 0.0);
      mask.paint(ground, 32.0, 32.0, 3, brush);
      expect(mask.weight(3, 4, 4), 1.0, reason: 'the far corner');
      mask.paint(ground, 0.0, 32.0, 1, brush);
      expect(mask.weight(1, 0, 4), 1.0, reason: 'x nought, z the far edge');
      expect(mask.weight(1, 4, 0), 0.0);
    });

    test('goes to a PNG and back unchanged, beside the level', () {
      final ground = _open().level.heightfield!;
      final mask = TerrainLayerMask(9, 7)
        ..paint(ground, 8.0, 8.0, 1, const TerrainBrush(radius: 6.0));
      final back = TerrainLayerMask.fromPng(mask.toPng());
      expect(back.width, 9);
      expect(back.height, 7);
      expect(back.rgba, mask.rgba);
      expect(
        TerrainLayerMask.pathBeside('levels/hills.json'),
        'levels/hills.layers.png',
      );
      expect(TerrainLayerMask.pathBeside('a.b/hills'), 'a.b/hills.layers.png');
      expect(
        () => TerrainLayerMask(2, 2, rgba: Uint8List(3)),
        throwsArgumentError,
      );
    });

    test('is found where the ground names it, or beside the level', () {
      expect(
        TerrainLayerMask.nameBeside('levels/hills.json'),
        'hills.layers.png',
      );
      expect(
        TerrainLayerMask.pathFor('levels/hills.json', null),
        'levels/hills.layers.png',
      );
      final named = Heightfield(
        columns: 2,
        rows: 2,
        cellSize: 1.0,
        heights: Float32List(4),
        splatMap: 'ground/paint.png',
      );
      expect(
        TerrainLayerMask.pathFor('levels/hills.json', named),
        'levels/ground/paint.png',
      );
      expect(TerrainLayerMask.pathFor('hills.json', named), 'ground/paint.png');
    });
  });

  group('a stroke of paint', () {
    test('is one step of undo and redo, the splat map with it', () {
      // Mutation: drop `terrainLayers` from the history's steps. The undo
      // then takes the ground's new name away and leaves the paint on it.
      final editing = _open()..select(Piece.brush, 0);
      const brush = TerrainBrush(radius: 2.0, strength: 1.0);
      final stroke = TerrainPaintStroke.begin(editing, 2, brush)!;
      for (var i = 0; i < 10; i++) {
        stroke.dab(10.0 + i, 16.0);
      }
      // The copy shows it at once; the document not yet.
      expect(stroke.mask.weight(2, 12, 16), 1.0);
      expect(editing.terrainLayers, isNull);

      expect(stroke.finish(), isTrue);
      expect(editing.history.undoSays, 'paint terrain layer 2');
      expect(editing.isDirty, isTrue);
      expect(editing.brush, isNotNull, reason: 'the selection survives');
      final painted = editing.terrainLayers!;
      expect(painted.weight(2, 12, 16), 1.0);
      expect(editing.level.heightfield!.splatMap, 'hills.layers.png');

      editing.undo();
      expect(editing.terrainLayers, isNull);
      expect(editing.level.heightfield!.splatMap, isNull);
      expect(editing.canUndo, isFalse, reason: 'ten dabs, one step');
      editing.redo();
      expect(editing.terrainLayers, same(painted));
      expect(editing.level.heightfield!.splatMap, 'hills.layers.png');
    });

    test('paints a copy, so the map an undo returns to stays as it was', () {
      final editing = _open();
      const brush = TerrainBrush(radius: 2.0, strength: 1.0);
      (TerrainPaintStroke.begin(editing, 1, brush)!..dab(8.0, 8.0)).finish();
      final first = editing.terrainLayers!;
      final before = Uint8List.fromList(first.rgba);
      final second = TerrainPaintStroke.begin(editing, 3, brush)!
        ..dab(8.0, 8.0);
      expect(second.finish(), isTrue);
      expect(first.rgba, before, reason: 'the first map was not painted on');
      expect(editing.terrainLayers!.weight(3, 8, 8), 1.0);
      editing.undo();
      expect(editing.terrainLayers, same(first));
      expect(editing.terrainLayers!.weight(1, 8, 8), 1.0);
    });

    test('and a sculpt between keep their own undo, in order', () {
      final editing = _open();
      const brush = TerrainBrush(radius: 2.0, strength: 1.0);
      (TerrainPaintStroke.begin(editing, 1, brush)!..dab(8.0, 8.0)).finish();
      final painted = editing.terrainLayers;
      (TerrainStroke.begin(
        editing,
        TerrainTool.raise,
        brush,
      )!..dab(8.0, 8.0)).finish();
      expect(editing.level.heightfield!.splatMap, 'hills.layers.png');
      editing.undo();
      expect(editing.terrainLayers, same(painted), reason: 'only the sculpt');
      expect(editing.level.heightfield!.heightAt(8.0, 8.0), 0.0);
      editing.undo();
      expect(editing.terrainLayers, isNull);
    });

    test('that changed nothing, or found the map moved, leaves nothing', () {
      final editing = _open();
      final idle = TerrainPaintStroke.begin(
        editing,
        0,
        const TerrainBrush(strength: 1.0),
      )!;
      expect(idle.dab(16.0, 16.0), isFalse, reason: 'nought is all there is');
      expect(idle.finish(), isFalse);

      final moved = TerrainPaintStroke.begin(
        editing,
        1,
        const TerrainBrush(strength: 1.0),
      )!..dab(16.0, 16.0);
      editing.terrainLayers = TerrainLayerMask(3, 3);
      expect(moved.finish(), isFalse);
      expect(editing.canUndo, isFalse);
      expect(
        TerrainPaintStroke.begin(
          Editing(level: Level(), path: 'empty.json'),
          1,
          const TerrainBrush(),
        ),
        isNull,
      );
    });
  });
}
