/// Where somebody left the panels, kept for their next launch.
///
///     flutter test test/layout_memory_test.dart
library;

import 'package:flutter3d_app/flutter3d_app.dart' show Storage;
import 'package:flutter3d_editor/src/layout_memory.dart';
import 'package:flutter3d_editor_core/flutter3d_editor_core.dart';
import 'package:flutter3d_editor_widgets/flutter3d_editor_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Documents in a map, which is what [Storage] is an interface for.
final class _Documents extends Storage {
  final Map<String, String> documents = <String, String>{};

  @override
  Future<String?> read(String name) async => documents[name];

  @override
  Future<void> write(String name, String contents) async {
    documents[name] = contents;
  }

  @override
  Future<void> remove(String name) async => documents.remove(name);
}

void main() {
  test('a layout written is the layout read on the next launch', () async {
    // Mutation: have `write` store `const DockArrangement().toJson()`. The
    // bottom strip comes back at its default height and the left side open.
    final storage = _Documents();
    await LayoutMemory(storage: storage).write(
      const DockArrangement()
          .withSize(DockSide.bottom, 330)
          .withCollapsed(DockSide.left, folded: true),
    );

    final read = await LayoutMemory(storage: storage).read();

    expect(read.sizeOf(DockSide.bottom), 330);
    expect(read.isCollapsed(DockSide.left), isTrue);
  });

  test('a first launch, or a file that lost a brace, is the default', () async {
    // Mutation: drop the `on FormatException` catch. The broken file throws
    // and the editor would not open over a convenience file.
    final storage = _Documents();
    expect((await LayoutMemory(storage: storage).read()).collapsed, isEmpty);

    storage.documents['layout.json'] = '{"sizes": {';
    expect((await LayoutMemory(storage: storage).read()).collapsed, isEmpty);
  });

  test('the split picture is kept beside the panels', () async {
    // Mutation: have `writeViewports` write nothing. The editor then opens
    // as one pane every launch, the plan and its cut forgotten.
    final storage = _Documents();
    final memory = LayoutMemory(storage: storage);
    await memory.write(const DockArrangement().withSize(DockSide.bottom, 300));
    final split = EditorViewports(layout: ViewportLayout.sideBySide);
    split.panes[1]
      ..cut = 1.25
      ..span = 60.0;
    await memory.writeViewports(split);

    final read = await LayoutMemory(storage: storage).readViewports();
    expect(read.layout, ViewportLayout.sideBySide);
    expect(read.panes[1].angle, ViewAngle.top);
    expect(read.panes[1].cut, 1.25);
    expect(read.panes[1].span, 60.0);
    // The panels' own file is untouched by it.
    expect((await memory.read()).sizeOf(DockSide.bottom), 300);

    storage.documents['viewports.json'] = '{"layout": ';
    expect((await memory.readViewports()).layout, ViewportLayout.single);
    storage.documents.remove('viewports.json');
    expect((await memory.readViewports()).layout, ViewportLayout.single);
  });
}
