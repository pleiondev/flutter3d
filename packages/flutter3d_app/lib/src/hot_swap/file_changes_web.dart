/// Where the web hears that a file changed: nowhere.
library;

/// Nothing, in a browser: a page cannot watch the project's files. A tool
/// hands changed files over with `ext.flutter3d.assets.put`, or a hot
/// reload runs the swap.
Stream<Object?> fileChanges(String directory) => const Stream<Object?>.empty();
