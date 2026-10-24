/// Where a desktop or a phone hears that a file changed.
library;

import 'dart:io';

/// Every change under [directory], its files and the folders in it, for
/// `HotSwap.watch`: a debug build reading the project's `assets_src/` on
/// the machine that builds it.
///
/// **Empty where nothing can be watched**: a directory that is not there
/// (a phone, whose project is on another machine; there a tool hands
/// changed files over with `ext.flutter3d.assets.put`), or a platform
/// whose watcher refuses a whole tree, which is then watched one level
/// deep.
Stream<Object?> fileChanges(String directory) {
  final root = Directory(directory);
  if (!root.existsSync()) return const Stream<Object?>.empty();
  try {
    return root.watch(recursive: true);
  } on FileSystemException {
    return root.watch();
  }
}
