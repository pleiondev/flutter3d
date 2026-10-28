/// A GLB on a product page, with a buy button under it.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';

void main() => runApp(const MaterialApp(home: BuyButton()));

/// The product page: the robot in a viewer filling the space above, framed
/// when it arrives and turning until a hand takes it, a label pinned to its
/// head, and a buy button below that answers with a snack bar. The viewer is
/// one widget in an ordinary column, laid out like any other.
class BuyButton extends StatelessWidget {
  /// Takes nothing: the model, the label and the button are fixed in [build].
  const BuyButton({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: <Widget>[
        Expanded(
          // Progress while it loads, a line if it will not, framed on
          // arrival; on a phone, `ar:` adds the system's AR button.
          child: ModelViewer3D(
            source: 'hub:78dc9583-8811-4f31-b9de-33c49f928f92@1',
            semanticsLabel: 'A small robot that waves',
            autoRotate: true,
            hotspots: <Hotspot3D>[
              Hotspot3D(
                point: Vector3(0.0, 4.4, 0.0),
                child: const Chip(label: Text('Waves hello')),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton.icon(
            onPressed: () => ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('In your cart'))),
            icon: const Icon(Icons.shopping_cart),
            label: const Text('Buy for 19 €'),
          ),
        ),
      ],
    ),
  );
}
