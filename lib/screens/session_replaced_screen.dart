import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets/primary_button.dart';
import '../widgets/wb_empty_state.dart';

/// Shown on the phone the player has left for another one. The account is
/// played on one device at a time, and this one waits to be told: going on here
/// takes it back.
class SessionReplacedScreen extends StatelessWidget {
  const SessionReplacedScreen({super.key, required this.onContinue, required this.onSignOut});

  final VoidCallback onContinue;

  /// Signs out of this phone alone.
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 0, 26, 30),
      child: Column(
        children: [
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: WBEmptyState(
                  icon: Icons.devices_rounded,
                  tone: WBTone.blue,
                  title: 'Hisobingiz boshqa qurilmada ochildi',
                  body: "O'yin bir vaqtda bitta qurilmada ishlaydi. Shu yerda davom etsangiz, "
                      "boshqa qurilmada to'xtaydi.",
                ),
              ),
            ),
          ),
          WBButton(label: 'Shu yerda davom etish', onTap: onContinue, tone: WBTone.green),
          const SizedBox(height: 10),
          WBButton.quiet(label: 'Shu qurilmadan chiqish', onTap: onSignOut, height: 52),
        ],
      ),
    );
  }
}
