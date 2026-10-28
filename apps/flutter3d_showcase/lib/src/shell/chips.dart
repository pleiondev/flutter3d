/// The small marks in a page's header: the version it appeared in, and what
/// this device makes of it.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart' show BackendId, GraphicsDevice;
import 'package:flutter3d_showcase/src/catalog/feature.dart';
import 'package:flutter3d_showcase/src/catalog/release.dart';
import 'package:flutter3d_showcase/src/demo/device_holder.dart';
import 'package:flutter3d_showcase/src/demo/quality.dart';

/// "since 0.5.0", coloured by the minor version so a run of pages reads as a
/// timeline. The tooltip is the line of the CHANGELOG the tag was read from.
class VersionChip extends StatelessWidget {
  /// A chip for [feature]'s version.
  const VersionChip(this.feature, {super.key});

  /// The page whose `since` the chip shows.
  final Feature feature;

  @override
  Widget build(BuildContext context) {
    final int minor = int.tryParse(feature.since.split('.')[1]) ?? 0;
    final Color color = HSLColor.fromAHSL(
      1,
      (minor * 47.0) % 360,
      0.55,
      Theme.of(context).brightness == Brightness.dark ? 0.62 : 0.38,
    ).toColor();
    final String label = feature.approximate
        ? 'since ${feature.since} or earlier'
        : 'since ${feature.since}';
    return Tooltip(
      message: '${feature.evidenceFile}: ${feature.evidence}',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          border: Border.all(color: color),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// "new in rc.3" or "updated in rc.3": a page the release brought, or one it
/// changed, read off the page's `since` and `changes`. Nothing for any other.
class ReleaseBadge extends StatelessWidget {
  /// A badge for [feature] against [release], the showcase's newest.
  const ReleaseBadge(this.feature, {super.key, required this.release});

  /// The page the badge is about.
  final Feature feature;

  /// The release the badge says "new" or "updated" in.
  final String release;

  @override
  Widget build(BuildContext context) {
    final bool fresh = isNewIn(feature, release);
    if (!fresh && !isUpdatedIn(feature, release)) {
      return const SizedBox.shrink();
    }
    final ColorScheme colors = Theme.of(context).colorScheme;
    final String word = fresh ? 'new' : 'updated';
    final Change? change = fresh
        ? null
        : feature.changes.lastWhere((Change c) => c.version == release);
    return Tooltip(
      message: change?.note ?? '${feature.evidenceFile}: ${feature.evidence}',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: fresh ? colors.primaryContainer : colors.secondaryContainer,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          '$word in ${shortRelease(release)}',
          style: TextStyle(
            color: fresh
                ? colors.onPrimaryContainer
                : colors.onSecondaryContainer,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// The backend the pages are drawn with, and a menu of the others where the
/// platform registers more than one.
///
/// **Ids, never guesses.** The chip says the open device's own
/// `backendName`, and the menu lists the ids the platform's registry would
/// try; picking one opens it by its id, and one that will not start says why
/// and leaves the old device drawing.
class BackendChip extends StatelessWidget {
  /// A chip for the device [holder] lends.
  const BackendChip({super.key, required this.holder});

  /// Where the device comes from and where a switch goes.
  final DeviceHolder holder;

  Future<void> _switch(BuildContext context, BackendId id) async {
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(
      context,
    );
    try {
      await holder.switchTo(id);
    } on Object catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text('$id did not start: $e')));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: holder,
    builder: (BuildContext context, Widget? _) => FutureBuilder<GraphicsDevice>(
      future: holder.device,
      builder: (BuildContext context, AsyncSnapshot<GraphicsDevice> open) {
        final GraphicsDevice? device = open.data;
        final Widget chip = Chip(
          avatar: const Icon(Icons.memory, size: 16),
          label: Text(
            device == null ? 'opening…' : device.backendName,
            style: const TextStyle(fontSize: 12),
          ),
          visualDensity: VisualDensity.compact,
        );
        if (device == null || holder.offered.length < 2) return chip;
        return PopupMenuButton<BackendId>(
          tooltip: 'Draw the pages with another backend',
          onSelected: (BackendId id) => _switch(context, id),
          itemBuilder: (BuildContext context) => <PopupMenuEntry<BackendId>>[
            for (final BackendId id in holder.offered)
              CheckedPopupMenuItem<BackendId>(
                value: id,
                checked: id == device.backendId,
                child: Text('$id'),
              ),
          ],
          child: chip,
        );
      },
    ),
  );
}

/// Low, Medium and High: how much of what a page asks for the host lets
/// through, the same on every page.
class QualityChip extends StatelessWidget {
  /// A choice writing into [holder]'s quality.
  const QualityChip({super.key, required this.holder});

  /// Where the preset is kept.
  final DeviceHolder holder;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<QualityPreset>(
    valueListenable: holder.quality,
    builder: (BuildContext context, QualityPreset preset, Widget? _) =>
        SegmentedButton<QualityPreset>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: <ButtonSegment<QualityPreset>>[
            for (final QualityPreset p in QualityPreset.values)
              ButtonSegment<QualityPreset>(value: p, label: Text(p.label)),
          ],
          selected: <QualityPreset>{preset},
          onSelectionChanged: (Set<QualityPreset> picked) =>
              holder.quality.value = picked.single,
        ),
  );
}

/// A line that says what this device cannot do for the page, or nothing.
class BackendNotice extends StatelessWidget {
  /// A notice listing [lines], or nothing when it is empty.
  const BackendNotice({super.key, required this.lines});

  /// One sentence for each thing this device declined, as the stage collected
  /// them from the last frame.
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    if (lines.isEmpty) return const SizedBox.shrink();
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: colors.tertiaryContainer,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(Icons.info_outline, size: 18, color: colors.onTertiaryContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              lines.join(' '),
              style: TextStyle(color: colors.onTertiaryContainer),
            ),
          ),
        ],
      ),
    );
  }
}
