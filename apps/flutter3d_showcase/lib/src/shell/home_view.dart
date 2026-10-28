/// The first page: what this is, what the newest release brought, and every
/// capability by category.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d_showcase/src/catalog/catalog.dart';
import 'package:flutter3d_showcase/src/catalog/feature.dart';
import 'package:flutter3d_showcase/src/catalog/release.dart';
import 'package:flutter3d_showcase/src/catalog/routes.dart';
import 'package:flutter3d_showcase/src/shell/chips.dart';

/// The home page: what the showcase is, a chip that narrows it to what the
/// newest release brought or changed, and each category's pages as buttons.
class HomeView extends StatefulWidget {
  /// A home view that hands the page a button opens to [onOpen].
  const HomeView({super.key, required this.onOpen});

  /// Called with the address of the page a button opens.
  final void Function(ShowcaseAddress address) onOpen;

  @override
  State<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends State<HomeView> {
  /// Whether only the pages [currentRelease] brought or changed are listed.
  bool _onlyNew = false;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final List<Feature> touched = touchedIn(currentRelease, kCatalog);
    final Set<String> shown = <String>{
      for (final Feature f in _onlyNew ? touched : kCatalog) f.id,
    };
    return ListView(
      padding: const EdgeInsets.all(24),
      children: <Widget>[
        Text(
          'The engine, one capability at a time',
          style: text.headlineMedium,
        ),
        const SizedBox(height: 8),
        Text(
          'Every page is one thing the engine does. It runs live, on this '
          'device, and says which version of the engine it appeared in. The '
          'Step by step tab builds it from nothing and the Source tab is the '
          'file that is running.',
          style: text.bodyLarge,
        ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: FilterChip(
            avatar: const Icon(Icons.new_releases_outlined, size: 18),
            label: Text(
              'New in ${shortRelease(currentRelease)}  ·  '
              '${touched.length} pages',
            ),
            tooltip:
                'The pages $currentRelease brought, and the ones it changed',
            selected: _onlyNew,
            onSelected: (bool on) => setState(() => _onlyNew = on),
          ),
        ),
        const SizedBox(height: 24),
        for (final Category category in Category.values)
          if (featuresOf(
            category,
          ).any((Feature f) => shown.contains(f.id))) ...<Widget>[
            Text(category.title, style: text.titleLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final Feature feature in featuresOf(category))
                  if (shown.contains(feature.id))
                    ActionChip(
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          // Flexible, so a long title at a large text size
                          // wraps inside the chip instead of pushing the
                          // badge off its edge.
                          Flexible(
                            child: Text(
                              '${feature.title}  ·  ${feature.since}',
                            ),
                          ),
                          if (touched.contains(feature)) ...<Widget>[
                            const SizedBox(width: 6),
                            ReleaseBadge(feature, release: currentRelease),
                          ],
                        ],
                      ),
                      onPressed: () => widget.onOpen(PageAddress(feature.id)),
                    ),
              ],
            ),
            const SizedBox(height: 20),
          ],
      ],
    );
  }
}
