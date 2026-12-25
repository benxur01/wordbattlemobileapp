import 'package:flutter/material.dart';

import '../theme.dart';
import 'wb_tiles.dart';

/// What a list says while there is nothing in it: a coloured tile, a line that
/// names the situation, and one that says how it stops being empty.
class WBEmptyState extends StatelessWidget {
  const WBEmptyState({super.key, required this.icon, required this.tone, required this.title, this.body});

  final IconData icon;
  final WBTone tone;
  final String title;
  final String? body;

  @override
  Widget build(BuildContext context) {
    final body = this.body;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Transform.rotate(angle: -.07, child: WBIconTile(icon: icon, tone: tone, size: 84)),
          const SizedBox(height: 22),
          Text(
            title,
            textAlign: TextAlign.center,
            style: WBText.grotesk(size: 20, weight: FontWeight.w700, height: 1.25),
          ),
          if (body != null) ...[
            const SizedBox(height: 8),
            Text(
              body,
              textAlign: TextAlign.center,
              style: WBText.grotesk(size: 14.5, height: 1.5, color: WBColors.textA(.68)),
            ),
          ],
        ],
      ),
    );
  }
}
