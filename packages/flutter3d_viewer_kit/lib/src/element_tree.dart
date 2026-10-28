import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show Registration;

/// One row of an [ElementTree]: a node, where it sits, and how to find it
/// again.
final class ViewerElement {
  ViewerElement._(this.node, this.path, this.depth, this.parent);

  /// The scene node this row stands for.
  final SceneNode node;

  /// The node's address under the tree's root, as `ElementTree.pathOf`
  /// spells it: what a bookmark keeps instead of the node.
  final String path;

  /// How many levels below the root: zero for the root's own children.
  final int depth;

  /// The row above, or null for a child of the root.
  final ViewerElement? parent;

  final List<ViewerElement> _children = <ViewerElement>[];

  /// The rows below, in the scene's own order.
  List<ViewerElement> get children =>
      List<ViewerElement>.unmodifiable(_children);

  /// The label a tree view shows: the node's name, or its kind and position
  /// when it has none.
  String get label =>
      node.name ?? '${node.runtimeType} ${path.split('/').last}';

  /// Whether the node itself is switched on. A shown node under a hidden one
  /// is still not drawn; [isDrawn] says whether it is.
  bool get isShown => node.isVisible;

  /// Whether the node is drawn: it and everything above it are shown.
  bool get isDrawn => node.isVisibleInHierarchy;

  @override
  String toString() => 'ViewerElement($path)';
}

/// The parts of a model as a tree a person can show, hide and isolate.
///
/// **Over the scene graph, not beside it.** Hiding a part is
/// `SceneNode.isVisible`, which the renderer, the raycaster and the shadow
/// pass already honour; this class keeps no visibility of its own that could
/// disagree with what is drawn. What it adds is the three verbs a viewer's
/// tree has and the scene graph does not — [hide], [show] and [isolate] — and
/// a way to name a node that survives reloading the model: [pathOf], which a
/// bookmark keeps in place of the node.
///
/// **A path is names, not indices, where the names allow.** A part is found
/// again by its name under its parent's name, so a bookmark taken on one
/// export of an assembly still applies to the next export where a part was
/// added. Where two siblings share a name the second is `name[1]`, and an
/// unnamed node is `#index`: there is nothing better to go on.
///
/// The tree is read once, when it is built. A model whose hierarchy changes
/// afterwards calls [refresh].
final class ElementTree {
  /// The tree under [root]; the root itself is not a row, its children are
  /// the top rows.
  ElementTree(this.root) {
    refresh();
  }

  /// The node whose descendants are the rows.
  final SceneNode root;

  final List<ViewerElement> _top = <ViewerElement>[];
  final List<ViewerElement> _all = <ViewerElement>[];
  final Map<SceneNode, ViewerElement> _byNode =
      Map<SceneNode, ViewerElement>.identity();
  final Map<String, ViewerElement> _byPath = <String, ViewerElement>{};
  final List<void Function()> _listeners = <void Function()>[];
  Set<SceneNode>? _isolated;

  /// The rows directly under [root].
  List<ViewerElement> get top => List<ViewerElement>.unmodifiable(_top);

  /// Every row, depth first, in the order a tree view lists them.
  List<ViewerElement> get elements => List<ViewerElement>.unmodifiable(_all);

  /// The row for [node], or null when it is not under [root].
  ViewerElement? elementOf(SceneNode node) => _byNode[node];

  /// The row at [path], or null when the model has no such part.
  ViewerElement? find(String path) => _byPath[path];

  /// The address of [node] under [root]; throws when it is not under it.
  String pathOf(SceneNode node) =>
      (_byNode[node] ??
              (throw ArgumentError.value(
                node,
                'node',
                'is not under the root',
              )))
          .path;

  /// Reads the hierarchy again, after parts were added or removed.
  void refresh() {
    _top.clear();
    _all.clear();
    _byNode.clear();
    _byPath.clear();
    _read(root, null, '', 0, _top);
    _notify();
  }

  void _read(
    SceneNode node,
    ViewerElement? parent,
    String prefix,
    int depth,
    List<ViewerElement> into,
  ) {
    final seen = <String, int>{};
    final children = node.children;
    for (var index = 0; index < children.length; index++) {
      final child = children[index];
      final name = child.name;
      final String segment;
      if (name == null || name.isEmpty) {
        segment = '#$index';
      } else {
        final count = seen[name] ?? 0;
        seen[name] = count + 1;
        segment = count == 0 ? _escape(name) : '${_escape(name)}[$count]';
      }
      final path = prefix.isEmpty ? segment : '$prefix/$segment';
      final element = ViewerElement._(child, path, depth, parent);
      into.add(element);
      _all.add(element);
      _byNode[child] = element;
      _byPath[path] = element;
      _read(child, element, path, depth + 1, element._children);
    }
  }

  /// Hides [node] and so everything under it.
  void hide(SceneNode node) => _set(node, false);

  /// Shows [node], and every node above it so that it is drawn.
  ///
  /// **Showing a part shows its way up.** A person who ticks a bolt inside a
  /// hidden engine means "let me see the bolt"; ticking it and seeing nothing
  /// because the engine is still off is a checkbox that lies.
  void show(SceneNode node) {
    _requireRow(node);
    for (
      SceneNode? at = node;
      at != null && !identical(at, root);
      at = at.parent
    ) {
      at.isVisible = true;
    }
    _notify();
  }

  /// Shows [node] when it is hidden and hides it when it is shown.
  void toggle(SceneNode node) => node.isVisible ? hide(node) : show(node);

  /// Hides everything except [nodes], what is under them and the way up to
  /// them.
  ///
  /// The kept nodes and their subtrees are shown whole, as isolating an
  /// assembly means seeing all of it; their ancestors are shown, and every
  /// sibling on the way up is hidden. [isIsolating] is true until [showAll].
  void isolate(Iterable<SceneNode> nodes) {
    final keep = Set<SceneNode>.identity()..addAll(nodes);
    if (keep.isEmpty) {
      throw ArgumentError.value(
        nodes,
        'nodes',
        'isolating nothing hides the model',
      );
    }
    keep.forEach(_requireRow);
    final above = Set<SceneNode>.identity();
    for (final node in keep) {
      for (
        var at = node.parent;
        at != null && !identical(at, root);
        at = at.parent
      ) {
        above.add(at);
      }
    }
    void walk(SceneNode node) {
      for (final child in node.children) {
        if (keep.contains(child)) {
          child.traverse((n) => n.isVisible = true);
        } else if (above.contains(child)) {
          child.isVisible = true;
          walk(child);
        } else {
          child.isVisible = false;
        }
      }
    }

    walk(root);
    _isolated = keep;
    _notify();
  }

  /// Whether [isolate] is in force.
  bool get isIsolating => _isolated != null;

  /// The nodes [isolate] kept, or an empty set when nothing is isolated.
  Set<SceneNode> get isolated =>
      Set<SceneNode>.unmodifiable(_isolated ?? const <SceneNode>{});

  /// Shows every row and ends an isolation.
  void showAll() {
    for (final element in _all) {
      element.node.isVisible = true;
    }
    _isolated = null;
    _notify();
  }

  /// The paths of the rows that are switched off, which is all a bookmark
  /// needs to put the visibility back.
  Set<String> get hiddenPaths => <String>{
    for (final element in _all)
      if (!element.node.isVisible) element.path,
  };

  /// Shows every row except those at [paths], which are hidden.
  ///
  /// A path the model no longer has is skipped and returned, so a viewer can
  /// say a bookmark mentions a part that is gone rather than failing to apply
  /// it at all.
  Set<String> applyHidden(Iterable<String> paths) {
    final hidden = paths.toSet();
    for (final element in _all) {
      element.node.isVisible = !hidden.contains(element.path);
    }
    _isolated = null;
    _notify();
    return hidden.difference(_byPath.keys.toSet());
  }

  /// Calls [listener] whenever visibility or the hierarchy changes through
  /// this tree, until the [Registration] answered is cancelled.
  ///
  /// **A subscription answers what ends it**, as every subscription of the
  /// engine does: a listener added twice is two registrations, each
  /// cancelled on its own, and nothing has to keep the closure to stop it.
  Registration listen(void Function() listener) {
    // A wrapper of its own, so the same closure listening twice is two
    // entries and a cancel removes exactly the one it made.
    void heard() => listener();
    _listeners.add(heard);
    return Registration(() => _listeners.remove(heard));
  }

  void _set(SceneNode node, bool visible) {
    _requireRow(node);
    node.isVisible = visible;
    _notify();
  }

  void _requireRow(SceneNode node) {
    if (!_byNode.containsKey(node)) {
      throw ArgumentError.value(node, 'node', 'is not under the root');
    }
  }

  void _notify() {
    for (final listener in List<void Function()>.of(_listeners)) {
      listener();
    }
  }
}

/// A name with the two characters a path is built from escaped, so a part
/// called `M8/bolt[2]` does not read as three levels.
String _escape(String name) => name
    .replaceAll('%', '%25')
    .replaceAll('/', '%2F')
    .replaceAll('[', '%5B')
    .replaceAll('#', '%23');
