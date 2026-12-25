import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets/primary_button.dart';
import '../widgets/spinner_ring.dart';
import '../widgets/wb_tiles.dart';

/// Shown while the saved session is restored, and again — with a message and a
/// retry — when the server cannot be reached.
class LoadingScreen extends StatelessWidget {
  const LoadingScreen({super.key, this.message, this.onRetry});

  final String? message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final failed = onRetry != null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 0, 26, 30),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          LetterPile.logo(),
          const SizedBox(height: 34),
          if (!failed)
            SpinnerRing(
              size: 34,
              trackColor: WBColors.border,
              activeColor: WBTone.green.fill,
              strokeWidth: 4,
            )
          else ...[
            Text(
              message ?? "Serverga ulanib bo'lmadi",
              textAlign: TextAlign.center,
              style: WBText.grotesk(size: 18, weight: FontWeight.w700, height: 1.4),
            ),
            const SizedBox(height: 22),
            WBButton(
              label: 'Qayta urinish',
              onTap: onRetry,
              tone: WBTone.green,
              width: null,
              padding: const EdgeInsets.symmetric(horizontal: 34),
            ),
          ],
        ],
      ),
    );
  }
}
