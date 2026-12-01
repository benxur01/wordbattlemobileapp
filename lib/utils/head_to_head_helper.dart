import 'dart:math' as math;

import '../api/models.dart';

/// Calculated tug-of-war proportions and Uzbek summary copy for a head-to-head
/// rivalry between the signed-in player (left) and an opponent (right).
class HeadToHeadBalance {
  const HeadToHeadBalance({
    required this.wins,
    required this.losses,
    required this.visualLeftRatio,
    required this.leftPercent,
    required this.rightPercent,
    required this.isEmpty,
    required this.isTied,
    required this.headline,
  });

  final int wins;
  final int losses;

  /// Visual pull position (`0.0..1.0`) for the center knot in the tug-of-war bar.
  final double visualLeftRatio;
  final int leftPercent;
  final int rightPercent;
  final bool isEmpty;
  final bool isTied;
  final String headline;

  double get visualRightRatio => 1.0 - visualLeftRatio;
}

/// Pure calculations for friend head-to-head stats and tug-of-war ratio bars.
class HeadToHeadHelper {
  HeadToHeadHelper._();

  static HeadToHeadBalance computeBalance({
    required int wins,
    required int losses,
    String opponentLabel = 'Raqib',
  }) {
    final safeWins = math.max(0, wins);
    final safeLosses = math.max(0, losses);
    final decided = safeWins + safeLosses;

    if (decided == 0) {
      return const HeadToHeadBalance(
        wins: 0,
        losses: 0,
        visualLeftRatio: 0.5,
        leftPercent: 0,
        rightPercent: 0,
        isEmpty: true,
        isTied: false,
        headline: "Hali o'zaro jang o'tkazilmagan",
      );
    }

    final rawLeft = safeWins / decided;
    final leftPct = (rawLeft * 100).round().clamp(0, 100);
    final rightPct = 100 - leftPct;

    // Keep both ends visible when each player has at least one win.
    final double visualRatio;
    if (safeWins == 0) {
      visualRatio = 0.0;
    } else if (safeLosses == 0) {
      visualRatio = 1.0;
    } else {
      visualRatio = rawLeft.clamp(0.14, 0.86);
    }

    final tied = safeWins == safeLosses;
    final String headline;
    if (tied) {
      headline = 'Teng kuchlar kurashi · $safeWins:$safeLosses';
    } else if (safeWins > safeLosses) {
      final lead = safeWins - safeLosses;
      headline = "Siz +$lead g'alaba oldindasiz";
    } else {
      final lead = safeLosses - safeWins;
      headline = "$opponentLabel +$lead g'alaba oldinda";
    }

    return HeadToHeadBalance(
      wins: safeWins,
      losses: safeLosses,
      visualLeftRatio: visualRatio,
      leftPercent: leftPct,
      rightPercent: rightPct,
      isEmpty: false,
      isTied: tied,
      headline: headline,
    );
  }

  static String streakLabel(HeadToHeadDto stats) {
    if (stats.myStreak > 0) {
      return "Sizda ${stats.myStreak} ketma-ket g'alaba";
    }
    if (stats.opponentStreak > 0) {
      return "${stats.opponent.label}: ${stats.opponentStreak} seriya";
    }
    return "Faol seriya yo'q";
  }
}
