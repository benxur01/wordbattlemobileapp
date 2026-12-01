import 'package:flutter_test/flutter_test.dart';
import 'package:word_battle/api/models.dart';
import 'package:word_battle/utils/head_to_head_helper.dart';
import 'package:word_battle/utils/match_format.dart';

void main() {
  group('MatchFormat', () {
    test('maps known end reasons and falls back for unknown codes', () {
      expect(MatchFormat.endReason('words_limit'), "So'z chegarasi");
      expect(MatchFormat.endReason('timeout'), 'Vaqt tugadi');
      expect(MatchFormat.endReason('forfeit'), 'Taslim');
      expect(MatchFormat.endReason('no_moves'), "So'z topolmadi");
      expect(MatchFormat.endReason('custom_future'), 'Jang tugadi');
    });

    test('formats today, yesterday, current year, and past years in local dates', () {
      final now = DateTime(2026, 12, 1, 14, 0);
      expect(MatchFormat.dateLabel(DateTime(2026, 12, 1, 8, 0), now: now), 'bugun');
      expect(MatchFormat.dateLabel(DateTime(2026, 11, 30, 22, 0), now: now), 'kecha');
      expect(MatchFormat.dateLabel(DateTime(2026, 11, 15, 12, 0), now: now), '15 noyabr');
      expect(MatchFormat.dateLabel(DateTime(2025, 1, 5, 12, 0), now: now), '5 yanvar 2025');
    });
  });

  group('HeadToHeadHelper.computeBalance', () {
    test('returns centered 0-0 empty state when no duels exist', () {
      final balance = HeadToHeadHelper.computeBalance(wins: 0, losses: 0, opponentLabel: 'Aziza');
      expect(balance.isEmpty, isTrue);
      expect(balance.visualLeftRatio, 0.5);
      expect(balance.leftPercent, 0);
      expect(balance.rightPercent, 0);
      expect(balance.headline, "Hali o'zaro jang o'tkazilmagan");
    });

    test('clamps visual pull ratio while keeping exact percentages summing to 100', () {
      final dominant = HeadToHeadHelper.computeBalance(wins: 19, losses: 1, opponentLabel: 'Diyor');
      expect(dominant.isEmpty, isFalse);
      expect(dominant.isTied, isFalse);
      expect(dominant.leftPercent, 95);
      expect(dominant.rightPercent, 5);
      expect(dominant.visualLeftRatio, closeTo(0.86, 0.001));
      expect(dominant.headline, "Siz +18 g'alaba oldindasiz");

      final sweep = HeadToHeadHelper.computeBalance(wins: 0, losses: 4, opponentLabel: 'Diyor');
      expect(sweep.visualLeftRatio, 0.0);
      expect(sweep.leftPercent, 0);
      expect(sweep.rightPercent, 100);
      expect(sweep.headline, "Diyor +4 g'alaba oldinda");
    });

    test('detects tied scoreline and formats active streaks', () {
      final tied = HeadToHeadHelper.computeBalance(wins: 3, losses: 3, opponentLabel: 'Aziza');
      expect(tied.isTied, isTrue);
      expect(tied.leftPercent, 50);
      expect(tied.rightPercent, 50);
      expect(tied.visualLeftRatio, 0.5);
      expect(tied.headline, 'Teng kuchlar kurashi · 3:3');

      const opponent = UserDto(
        id: 7,
        nickname: 'aziza_m',
        displayName: 'Aziza',
        initial: 'A',
        city: null,
        rating: 1320,
        streakDays: 2,
      );
      expect(
        HeadToHeadHelper.streakLabel(const HeadToHeadDto(
          opponent: opponent,
          totalMatches: 6,
          wins: 4,
          losses: 2,
          myStreak: 3,
          opponentStreak: 0,
          bestChain: 18,
          recentMatches: [],
        )),
        "Sizda 3 ketma-ket g'alaba",
      );
      expect(
        HeadToHeadHelper.streakLabel(const HeadToHeadDto(
          opponent: opponent,
          totalMatches: 6,
          wins: 2,
          losses: 4,
          myStreak: 0,
          opponentStreak: 2,
          bestChain: 18,
          recentMatches: [],
        )),
        'aziza_m: 2 seriya',
      );
    });
  });
}
