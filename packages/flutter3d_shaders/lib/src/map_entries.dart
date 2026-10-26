/// Value equality for the maps the package's value classes hold.
///
/// `==` on two maps asks whether they are the same object, so a class that
/// compared its maps with it called two sets read from the same files
/// different. Not exported: the classes that hold maps use it, nothing else.
library;

/// Whether [a] and [b] hold the same keys, each with an equal value.
bool sameEntries<K, V>(Map<K, V> a, Map<K, V> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final MapEntry(:key, :value) in a.entries) {
    if (!b.containsKey(key) || b[key] != value) return false;
  }
  return true;
}

/// A hash of [map]'s entries that agrees with [sameEntries]: the order they
/// were added in does not count.
int entriesHash<K, V>(Map<K, V> map) => Object.hashAllUnordered(
  map.entries.map((entry) => Object.hash(entry.key, entry.value)),
);
