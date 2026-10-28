import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show DocumentFormatException;
import 'package:flutter3d_viewer_kit/flutter3d_viewer_kit.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'support.dart';

void main() {
  late Scene scene;
  late SceneNode model;
  late MeshNode housing;
  late MeshNode shaft;
  late CameraNode camera;
  late OrbitController orbit;
  late ElementTree tree;
  late ExplodedView exploded;

  setUp(() {
    scene = Scene();
    housing = cube('housing', size: 2);
    shaft = cube('shaft', x: 1.5);
    model = scene.add(assemblyOf('gearbox', <SceneNode>[housing, shaft]));
    camera = scene.add(CameraNode(name: 'camera'));
    orbit = OrbitController(camera, distance: 6, yaw: 0.3, pitch: 0.2);
    tree = ElementTree(model);
    exploded = ExplodedView(model);
  });

  test('a bookmark carries the camera, visibility, sections and explode', () {
    tree.hide(housing);
    exploded.factor = 0.5;
    final cut = ViewSections(
      planes: <SectionPlane>[
        SectionPlane(point: Vector3(0.2, 0, 0), normal: Vector3(-1, 0, 0)),
      ],
    );
    final saved = ViewBookmark.capture(
      name: 'from below, housing off',
      pose: orbit.pose,
      tree: tree,
      sections: cut,
      exploded: exploded,
    );

    // Somebody looks around and changes everything.
    orbit
      ..yaw = 2.0
      ..pitch = -0.4
      ..distance = 20
      ..apply();
    tree.showAll();
    exploded.factor = 0;

    final applied = saved.applyTo(orbit: orbit, tree: tree, exploded: exploded);
    expect(orbit.yaw, 0.3);
    expect(orbit.pitch, 0.2);
    expect(orbit.distance, 6);
    expect(housing.isVisible, isFalse);
    expect(shaft.isVisible, isTrue);
    expect(exploded.factor, 0.5);
    expect(applied.sections, cut);
    expect(applied.missing, isEmpty);
    expect(camera.readScenePosition().distanceTo(saved.eye), lessThan(1e-4));
  });

  test('a bookmark survives JSON exactly', () {
    final bookmark = ViewBookmark(
      name: 'section',
      target: Vector3(1, 2, 3),
      distance: 4.5,
      yaw: math.pi / 3,
      pitch: -0.25,
      hidden: const <String>{'a/b', 'c'},
      sections: ViewSections(
        planes: <SectionPlane>[
          SectionPlane(point: Vector3(0, 1, 0), normal: Vector3(0, 0, 2)),
        ],
        box: SectionBox(min: Vector3(1, 1, 1), max: Vector3(-1, -1, -1)),
      ),
      explode: 0.75,
    );
    final text = jsonEncode(
      BookmarkShelf(bookmarks: <ViewBookmark>[bookmark]).toJson(),
    );
    final back = BookmarkShelf.fromJson(
      (jsonDecode(text) as Map).cast<String, Object?>(),
    );
    expect(back.bookmarks.single, bookmark);
    // The box was sorted and the normal normalised on the way in.
    expect(back.bookmarks.single.sections.box!.min, Vector3.all(-1));
    expect(back.bookmarks.single.sections.planes.single.normal.z, 1);
  });

  // Mutation: drop `unknown` or `orbitUnknown` from `ViewBookmark.toJson`,
  // or the shelf's from `BookmarkShelf.fromJson`, and a 1.0 viewer erases
  // a 1.1 field on its first save.
  test('unknown keys are kept on the shelf, on a bookmark and in its orbit, '
      'and a newer shelf is refused', () {
    final json = <String, Object?>{
      'version': 1,
      'x.shelf': 1,
      'bookmarks': <Object?>[
        <String, Object?>{
          'name': 'v',
          'orbit': <String, Object?>{
            'target': <num>[0, 0, 0],
            'distance': 3,
            'yaw': 0,
            'pitch': 0,
            'x.roll': 0.5,
          },
          'annotation': 'from a later version',
        },
      ],
    };
    final shelf = BookmarkShelf.fromJson(json);
    expect(shelf.bookmarks.single.name, 'v');
    final written = shelf.toJson();
    expect(written['format'], 'f3d.viewBookmarks');
    expect(written['x.shelf'], 1);
    final bookmark = (written['bookmarks']! as List<Object?>).single! as Map;
    expect(bookmark['annotation'], 'from a later version');
    expect((bookmark['orbit']! as Map)['x.roll'], 0.5);
    expect(
      shelf.bookmarks.single.renamed('w').toJson()['annotation'],
      'from a later version',
    );
    expect(
      () => BookmarkShelf.fromJson(<String, Object?>{'version': 99}),
      throwsA(isA<DocumentFormatException>()),
    );
  });

  // Mutation: read the version or a field with a cast again, and these
  // throw an UnsupportedError or a TypeError out of a reader that promises
  // a DocumentFormatException.
  test('a shelf that is not one is refused with a sentence', () {
    Map<String, Object?> one(Map<String, Object?> orbit) => <String, Object?>{
      'bookmarks': <Object?>[
        <String, Object?>{
          'name': 'v',
          'orbit': <String, Object?>{
            'target': <num>[0, 0, 0],
            'distance': 3,
            'yaw': 0,
            'pitch': 0,
            ...orbit,
          },
        },
      ],
    };
    for (final bad in <Map<String, Object?>>[
      jsonDecode('{"version": 1e999}') as Map<String, Object?>,
      <String, Object?>{'format': 'f3d.level'},
      <String, Object?>{'bookmarks': 3},
      <String, Object?>{
        'bookmarks': <Object?>['v'],
      },
      one(<String, Object?>{'distance': 'far'}),
      one(<String, Object?>{
        'target': <num>[0, 0],
      }),
      <String, Object?>{
        'bookmarks': <Object?>[
          <String, Object?>{'name': 'no orbit'},
        ],
      },
    ]) {
      expect(
        () => BookmarkShelf.fromJson(bad),
        throwsA(isA<DocumentFormatException>()),
        reason: '$bad',
      );
    }
  });

  test('the version 1 fixture reads and writes back what it holds', () {
    final text = File(
      'test/fixtures/v1/first.bookmarks.json',
    ).readAsStringSync();
    final json = (jsonDecode(text) as Map).cast<String, Object?>();
    final shelf = BookmarkShelf.fromJson(json);
    expect(shelf.bookmarks.map((ViewBookmark b) => b.name), <String>[
      'front',
      'housing off',
    ]);
    expect(shelf.toJson()['bookmarks'], json['bookmarks']);
  });

  test('saving a name again replaces it in place', () {
    ViewBookmark at(String name, double yaw) => ViewBookmark(
      name: name,
      target: Vector3.zero(),
      distance: 1,
      yaw: yaw,
      pitch: 0,
    );
    final shelf = BookmarkShelf()
      ..save(at('front', 0))
      ..save(at('side', 1))
      ..save(at('front', 2));
    expect(shelf.bookmarks.map((b) => b.name), <String>['front', 'side']);
    expect(shelf.named('front')!.yaw, 2);
    expect(shelf.remove('side'), isTrue);
    expect(shelf.remove('side'), isFalse);
  });
  test('a bookmark is captured from a pose and gives one back', () {
    // Mutation: build the pose from the eye instead of the target, and an
    // orbit flown to it looks at another point.
    final pose = OrbitPose(
      target: Vector3(0.5, 1.0, -2.0),
      distance: 4.0,
      yaw: 1.1,
      pitch: -0.3,
    );
    final saved = ViewBookmark.capture(name: 'side', pose: pose);
    expect(saved.pose, pose);
    saved.applyTo(orbit: orbit);
    expect(orbit.pose, pose);
  });
}
