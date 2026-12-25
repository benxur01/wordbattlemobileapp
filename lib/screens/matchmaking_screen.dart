import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../api/models.dart';
import '../theme.dart';
import '../widgets/primary_button.dart';
import '../widgets/waiting_parts.dart';
import '../widgets/wb_tiles.dart';

class MatchmakingScreen extends StatelessWidget {
  const MatchmakingScreen({super.key, required this.user, required this.matchClock, required this.onCancel});

  final UserDto? user;
  final ValueListenable<Duration> matchClock;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return WaitingLayout(
      tone: WBTone.green,
      picture: SearchRadar(
        tone: WBTone.green,
        child: WBAvatar(initial: user?.initial ?? '?', tone: WBTone.blue, size: 100, circle: true),
      ),
      title: 'Raqib qidirilmoqda',
      body: "Sizga yaqin reytingdagi o'yinchilar orasidan",
      clock: matchClock,
      clockLabel: "O'TDI",
      actions: [WBButton.quiet(label: 'Bekor qilish', onTap: onCancel, height: 58)],
    );
  }
}
