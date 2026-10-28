/// Which release the showcase is about, and which pages it brought or changed.
///
/// **Read from the catalog, not written down.** The newest version any page
/// names, by when it arrived or by a later change, is the release; a page
/// added under the next one moves the "new" chip with it, and nobody has to
/// remember a constant. No Flutter import, so the site's generator can ask
/// the same questions.
library;

import 'package:flutter3d_showcase/src/catalog/catalog.dart';
import 'package:flutter3d_showcase/src/catalog/feature.dart';

/// The release the showcase is about: the newest version its catalog names.
final String currentRelease = latestRelease(kCatalog);

/// The newest version any of [features] names, by [Feature.since] or by one
/// of its [Feature.changes].
String latestRelease(List<Feature> features) =>
    <String>[
      for (final Feature f in features) ...<String>[
        f.since,
        for (final Change c in f.changes) c.version,
      ],
    ].fold(
      '0.0.0',
      (String newest, String v) => compareVersions(v, newest) > 0 ? v : newest,
    );

/// Whether [feature] arrived in [release].
bool isNewIn(Feature feature, String release) => feature.since == release;

/// Whether [feature] arrived earlier and [release] changed what it shows.
bool isUpdatedIn(Feature feature, String release) =>
    !isNewIn(feature, release) &&
    feature.changes.any((Change c) => c.version == release);

/// The pages [release] brought or changed, in catalog order.
List<Feature> touchedIn(String release, List<Feature> features) => <Feature>[
  for (final Feature f in features)
    if (isNewIn(f, release) || isUpdatedIn(f, release)) f,
];

/// [release] as a person says it: `rc.3` for `1.0.0-rc.3`, the version
/// itself for a release with no pre-release part.
String shortRelease(String release) {
  final int dash = release.indexOf('-');
  return dash < 0 ? release : release.substring(dash + 1);
}
