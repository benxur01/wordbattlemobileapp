import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets/primary_button.dart';
import '../widgets/spinner_ring.dart';
import '../widgets/wb_tiles.dart';

/// Shown while the saved session is restored, for as long as that takes when the
/// server has to wake up first — [waking] — and again, with a message and a
/// retry, when it cannot be reached.
class LoadingScreen extends StatelessWidget {
  const LoadingScreen({super.key, this.waking = false, this.message, this.onRetry});

  final bool waking;
  final String? message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final failed = onRetry != null;

    return Center(
      // For large letters on a small phone.
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(26, 0, 26, 30),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            LetterPile.logo(),
            const SizedBox(height: 34),
            if (!failed) ...[
              SpinnerRing(
                size: 34,
                trackColor: WBColors.border,
                activeColor: WBTone.green.fill,
                strokeWidth: 4,
              ),
              if (waking) ...[
                const SizedBox(height: 26),
                Text(
                  "Server uyg'onmoqda",
                  textAlign: TextAlign.center,
                  style: WBText.grotesk(size: 18, weight: FontWeight.w700, height: 1.4),
                ),
                const SizedBox(height: 8),
                Text(
                  "Bu bir necha daqiqa olishi mumkin. Tayyor bo'lishi bilan o'yin o'zi ochiladi.",
                  textAlign: TextAlign.center,
                  style: WBText.grotesk(size: 15, weight: FontWeight.w600, color: WBColors.grey, height: 1.45),
                ),
              ],
            ] else ...[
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
      ),
    );
  }
}
