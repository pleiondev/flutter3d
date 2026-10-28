import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_viewer_kit/flutter3d_viewer_kit.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late Scene scene;
  late SceneNode engine;
  late MeshNode block;
  late MeshNode bolt;
  late MeshNode wheel;
  late ElementTree tree;

  setUp(() {
    scene = Scene();
    block = cube('block');
    bolt = cube('bolt', x: 1);
    wheel = cube('wheel', x: 3);
    engine = assemblyOf('engine', <SceneNode>[block, bolt, cube('bolt', x: 2)]);
    final car = scene.add(assemblyOf('car', <SceneNode>[engine, wheel]));
    tree = ElementTree(car);
  });

  test('rows are depth first with paths of names', () {
    expect(tree.elements.map((e) => e.path), <String>[
      'engine',
      'engine/block',
      'engine/bolt',
      'engine/bolt[1]',
      'wheel',
    ]);
    expect(tree.elementOf(bolt)!.depth, 1);
    expect(tree.find('engine/bolt[1]')!.node.readPosition().x, 2);
  });

  test('a name with a slash is one level', () {
    final root = assemblyOf('r', <SceneNode>[cube('M8/bolt[2]'), SceneNode()]);
    final paths = ElementTree(root).elements.map((e) => e.path).toList();
    expect(paths, <String>['M8%2Fbolt%5B2]', '#1']);
  });

  test('hide hides the subtree, show shows the way up', () {
    tree.hide(engine);
    expect(tree.elementOf(bolt)!.isDrawn, isFalse);
    expect(tree.elementOf(bolt)!.isShown, isTrue);

    tree.show(bolt);
    // Mutation: show only the node itself and the bolt stays undrawn.
    expect(tree.elementOf(bolt)!.isDrawn, isTrue);
    expect(engine.isVisible, isTrue);
  });

  test('isolate hides every sibling on the way up and nothing below', () {
    block.isVisible = false;
    tree.isolate(<SceneNode>[engine]);
    expect(wheel.isVisible, isFalse);
    // The isolated subtree is shown whole.
    expect(block.isVisible, isTrue);
    expect(tree.isIsolating, isTrue);

    tree.isolate(<SceneNode>[bolt]);
    expect(block.isVisible, isFalse);
    expect(engine.isVisible, isTrue);
    expect(bolt.isVisibleInHierarchy, isTrue);
    expect(wheel.isVisible, isFalse);

    tree.showAll();
    expect(tree.isIsolating, isFalse);
    expect(tree.hiddenPaths, isEmpty);
  });

  test('hidden paths round-trip and report parts that are gone', () {
    tree.hide(wheel);
    tree.hide(bolt);
    final saved = tree.hiddenPaths;
    expect(saved, <String>{'wheel', 'engine/bolt'});

    tree.showAll();
    final missing = tree.applyHidden(<String>{...saved, 'engine/turbo'});
    expect(wheel.isVisible, isFalse);
    expect(bolt.isVisible, isFalse);
    expect(block.isVisible, isTrue);
    expect(missing, <String>{'engine/turbo'});
  });

  test('listeners hear every change until their registration ends', () {
    // Mutation: have a cancel take out every entry of its closure, and
    // cancelling one of two registrations of one closure silences both.
    var heard = 0;
    void count() => heard++;
    final first = tree.listen(count);
    tree.listen(count);
    tree
      ..hide(wheel)
      ..show(wheel)
      ..isolate(<SceneNode>[bolt])
      ..showAll();
    expect(heard, 8);
    first.cancel();
    tree.hide(wheel);
    expect(heard, 9, reason: 'the second registration still listens');
  });

  test('a listening is a Registration: cancelled, it hears nothing more, '
      'and another made with the same function still hears', () {
    // Mutation: remove by the function rather than by the entry, and
    // cancelling the first listening silences the second.
    var heard = 0;
    void count() => heard++;
    final first = tree.listen(count);
    tree.listen(count);
    tree.hide(wheel);
    expect(heard, 2);
    first.cancel();
    tree.show(wheel);
    expect(heard, 3);
  });

  test('a node outside the root is refused', () {
    expect(() => tree.hide(cube('stray')), throwsArgumentError);
    expect(() => tree.isolate(const <SceneNode>[]), throwsArgumentError);
  });
}
