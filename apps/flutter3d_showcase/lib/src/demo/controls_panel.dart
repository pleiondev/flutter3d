/// The panel of sliders, switches and choices beside a viewport.
///
/// One widget for every page, so the panel looks like one panel and a page
/// only says what can be changed. A control changes a field of the demo and
/// calls [onChanged]; the demo reads the field the next frame.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The "Try it" panel: [controls], drawn in order as sliders, switches and
/// choice chips.
class ControlsPanel extends StatelessWidget {
  /// A panel drawing [controls] that calls [onChanged] after each change.
  const ControlsPanel({
    super.key,
    required this.controls,
    required this.onChanged,
  });

  /// The page's controls, as `ShowcaseDemo.controls` returned them.
  final List<DemoControl> controls;

  /// Called after a control has written its new value into the demo, so the
  /// stage rebuilds the panel with the values the demo now holds.
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        Text('Try it', style: text.titleSmall),
        const SizedBox(height: 8),
        for (final DemoControl control in controls)
          switch (control) {
            final SliderControl c => _slider(context, c),
            final ToggleControl c => SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(c.label),
              value: c.value(),
              onChanged: (bool v) {
                c.onChanged(v);
                onChanged();
              },
            ),
            final ChoiceControl c => _choice(context, c),
          },
      ],
    );
  }

  Widget _slider(BuildContext context, SliderControl c) {
    final double value = c.value().clamp(c.min, c.max);
    final String shown = c.format?.call(value) ?? value.toStringAsFixed(2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        // A wrap, not a row: at a large text size the value goes under the
        // label rather than past the panel's edge.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          children: <Widget>[
            Text(c.label),
            Text(shown, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
        Slider(
          value: value,
          min: c.min,
          max: c.max,
          divisions: c.divisions,
          onChanged: (double v) {
            c.onChanged(v);
            onChanged();
          },
        ),
      ],
    );
  }

  Widget _choice(BuildContext context, ChoiceControl c) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(c.label),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              for (var i = 0; i < c.options.length; i++)
                ChoiceChip(
                  label: Text(c.options[i]),
                  selected: c.index() == i,
                  onSelected: (bool _) {
                    c.onChanged(i);
                    onChanged();
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}
