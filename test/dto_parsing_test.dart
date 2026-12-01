import 'package:flutter_test/flutter_test.dart';
import 'package:word_battle/api/models.dart';

/// The screens that never stopped loading.
///
/// `DateTime.parse` throws on anything it does not recognise, and the loaders
/// behind the profile, the history and the friends list catch `ApiException`
/// and nothing else. A date whose shape the server changed — the ordinary cost
/// of a rolling deploy, where two versions answer for as long as it takes to
/// roll — therefore left the `try` as a `FormatException`, matched no clause,
/// and escaped an `unawaited` future with nobody behind it to notice. The
/// screen kept its spinner: no banner, no retry, and no way off it but leaving
/// and coming back to the same failure.
///
/// Two things changed. The loaders grew the generic `catch` that `_bootstrap`
/// has always had, so a body that will not parse becomes a line on the screen
/// rather than a hang; and the dates below stopped throwing at all, because a
/// date is a label — one row saying "bugun" when it means last Tuesday is a far
/// smaller lie than a history screen that never arrives.
void main() {
  Map<String, dynamic> user() => {
        'id': 42,
        'nickname': 'aziz',
        'displayName': 'Aziz',
        'initial': 'A',
        'city': 'Toshkent',
        'rating': 1310,
        'streakDays': 4,
      };

  group('a point on the rating chart', () {
    test('a date the server sends properly is read exactly', () {
      final point = RatingPoint.fromJson({'at': '2026-08-09T12:30:00Z', 'rating': 1310});

      expect(point.at.toUtc(), DateTime.utc(2026, 8, 9, 12, 30));
      expect(point.rating, 1310);
    });

    test('a date it cannot read costs the point its label, not the screen', () {
      // Only the first and last points of the chart are ever labelled with a
      // day; the line itself is drawn from the ratings. So the rating is the
      // part worth keeping, and it is kept.
      final point = RatingPoint.fromJson({'at': '09.08.2026', 'rating': 1310});

      expect(point.rating, 1310);
      expect(point.at, isNotNull);
    });

    test('a point with no date at all still parses', () {
      expect(RatingPoint.fromJson({'rating': 1288}).rating, 1288);
    });

    test('a whole profile survives one bad point in its history', () {
      // The failure as it reached the player: one row of a rating history the
      // server had already sent and the app had already received, and the
      // entire profile screen sat on its spinner for it.
      final profile = ProfileDto.fromJson({
        'user': user(),
        'globalRank': 12,
        'battles': 40,
        'ratingHistory': [
          {'at': '2026-08-08T12:00:00Z', 'rating': 1300},
          {'at': 'not a date', 'rating': 1310},
        ],
      });

      expect(profile.ratingHistory, hasLength(2));
      expect(profile.ratingHistory.last.rating, 1310);
      expect(profile.globalRank, 12);
    });
  });

  group('a battle in the history list', () {
    Map<String, dynamic> match() => {
          'id': 7,
          'opponent': user(),
          'won': true,
          'rated': true,
          'delta': 18,
          'ratingAfter': 1328,
          'chainLength': 14,
          'endReason': 'timeout',
          'finishedAt': '2026-08-09T18:04:00Z',
        };

    test('a date the server sends properly is read exactly', () {
      expect(MatchSummaryDto.fromJson(match()).finishedAt.toUtc(), DateTime.utc(2026, 8, 9, 18, 4));
    });

    test('a date it cannot read leaves the rest of the row intact', () {
      final summary = MatchSummaryDto.fromJson(match()..['finishedAt'] = '2026-08-09 18:04 +05');

      expect(summary.id, 7);
      expect(summary.won, isTrue);
      expect(summary.delta, 18);
      expect(summary.chainLength, 14);
      expect(summary.opponent.label, 'aziz');
    });

    test('a missing date does not take the history down with it', () {
      expect(MatchSummaryDto.fromJson(match()..remove('finishedAt')).id, 7);
    });
  });

  group('a friend in the list', () {
    test('a last-seen the server sends properly is read exactly', () {
      final friend = FriendDto.fromJson({
        'user': user(),
        'online': false,
        'lastSeenAt': '2026-08-09T18:04:00Z',
      });

      expect(friend.lastSeenAt?.toUtc(), DateTime.utc(2026, 8, 9, 18, 4));
    });

    test('a last-seen it cannot read is treated as one that was not sent', () {
      // This field already had an answer for absence, and it is the right one
      // here too: the friend is simply shown as offline.
      final friend = FriendDto.fromJson({
        'user': user(),
        'online': false,
        'lastSeenAt': 'yesterday',
      });

      expect(friend.lastSeenAt, isNull);
      expect(friend.status, 'oflayn');
    });

    test('an online friend is unaffected either way', () {
      final friend = FriendDto.fromJson({'user': user(), 'online': true, 'lastSeenAt': 'yesterday'});

      expect(friend.status, 'onlayn · jangga tayyor');
    });

    test('a friend seen within the last minute or with clock drift says hozirgina', () {
      final justNow = FriendDto(
        user: UserDto.fromJson(user()),
        online: false,
        inBattle: false,
        lastSeenAt: DateTime.now().subtract(const Duration(seconds: 15)),
      );
      expect(justNow.status, 'hozirgina');

      final driftFuture = FriendDto(
        user: UserDto.fromJson(user()),
        online: false,
        inBattle: false,
        lastSeenAt: DateTime.now().add(const Duration(seconds: 30)),
      );
      expect(driftFuture.status, 'hozirgina');
    });
  });

  group('a row of the blocked list', () {
    test('the player and the day they were blocked are read exactly', () {
      final blocked = BlockedUserDto.fromJson({'user': user(), 'blockedAt': '2026-09-20T08:30:00Z'});

      expect(blocked.user.id, 42);
      expect(blocked.user.label, 'aziz');
      expect(blocked.blockedAt?.toUtc(), DateTime.utc(2026, 9, 20, 8, 30));
    });

    test('a date it cannot read costs the row its date and nothing else', () {
      final blocked = BlockedUserDto.fromJson({'user': user(), 'blockedAt': 'kecha'});

      expect(blocked.user.id, 42);
      expect(blocked.blockedAt, isNull);
    });
  });

  group('a report on the wire', () {
    test('every reason and every context goes by the name the server knows it by', () {
      expect(
        ReportReason.values.map((reason) => reason.wire).toList(),
        ['SPAM', 'ABUSE', 'CHEATING', 'INAPPROPRIATE_NAME', 'OTHER'],
      );
      expect(ReportContext.values.map((context) => context.name).toList(), ['chat', 'duel', 'profile']);
    });
  });

  group('practice check response', () {
    test('parses valid flag and optional rejection reason safely', () {
      final valid = PracticeCheckDto.fromJson({'word': 'river', 'valid': true});
      expect(valid.valid, isTrue);
      expect(valid.reason, isNull);

      final invalid = PracticeCheckDto.fromJson({
        'word': 'rzzzz',
        'valid': false,
        'reason': "Bu so'z ingliz lug'atida yo'q",
      });
      expect(invalid.valid, isFalse);
      expect(invalid.reason, "Bu so'z ingliz lug'atida yo'q");

      final defaults = PracticeCheckDto.fromJson({});
      expect(defaults.valid, isFalse);
      expect(defaults.reason, isNull);
    });
  });

  group('rare letter drill payload', () {
    test('parses complete X/Q drill payload and tolerates missing optional fields', () {
      final full = RareLetterDrillDto.fromJson({
        'letter': ' X ',
        'badge': 'NOYOB · X',
        'title': 'X harfi hujumi',
        'subtitle': 'Tez javob bering',
        'tip': 'xenon, xylem',
        'promptWord': 'matrix',
        'promptIpa': '/ˈmeɪtrɪks/',
        'promptMeaning': 'matritsa',
        'targetCount': 5,
        'hints': ['xray', 'xenon'],
      });

      expect(full.normalizedLetter, 'x');
      expect(full.upperLetter, 'X');
      expect(full.badge, 'NOYOB · X');
      expect(full.promptWord, 'matrix');
      expect(full.targetCount, 5);
      expect(full.hints, ['xray', 'xenon']);

      final minimal = RareLetterDrillDto.fromJson({});
      expect(minimal.normalizedLetter, 'x');
      expect(minimal.targetCount, 5);
      expect(minimal.hints, isEmpty);
    });
  });

  group('favorite word payload', () {
    test('parses FavoriteWordDto and round-trips safely with missing fields', () {
      final parsed = FavoriteWordDto.fromJson({
        'word': '  Horizon ',
        'ipa': '/həˈraɪzən/',
        'meaning': 'ufq — yer bilan osmon tutashgan chiziq',
        'savedAt': '2026-11-29T10:15:30Z',
      });

      expect(parsed.word, 'horizon');
      expect(parsed.ipa, '/həˈraɪzən/');
      expect(parsed.meaning, 'ufq — yer bilan osmon tutashgan chiziq');
      expect(parsed.savedAt?.toUtc(), DateTime.utc(2026, 11, 29, 10, 15, 30));

      final roundTripped = FavoriteWordDto.fromJson(parsed.toJson());
      expect(roundTripped.word, 'horizon');
      expect(roundTripped.savedAt?.toUtc(), parsed.savedAt?.toUtc());

      final minimal = FavoriteWordDto.fromJson({'word': 'apex', 'savedAt': 'not-a-date'});
      expect(minimal.word, 'apex');
      expect(minimal.ipa, '');
      expect(minimal.meaning, '');
      expect(minimal.savedAt, isNull);
    });
  });

  group('head-to-head payload', () {
    test('parses HeadToHeadDto scoreline, streaks, and recent matches safely', () {
      final parsed = HeadToHeadDto.fromJson({
        'opponent': {
          'id': 7,
          'nickname': 'aziza_m',
          'displayName': 'Aziza',
          'initial': 'A',
          'city': 'Toshkent',
          'rating': 1420,
          'streakDays': 4,
          'provisional': false,
        },
        'totalMatches': 5,
        'wins': 3,
        'losses': 2,
        'myStreak': 2,
        'opponentStreak': 0,
        'bestChain': 22,
        'recentMatches': [
          {
            'id': 11,
            'opponent': {'id': 7, 'nickname': 'aziza_m', 'initial': 'A', 'rating': 1420, 'streakDays': 4},
            'botOpponent': false,
            'won': true,
            'rated': true,
            'delta': 16,
            'ratingAfter': 1340,
            'chainLength': 22,
            'endReason': 'words_limit',
            'finishedAt': '2026-12-01T07:30:00Z',
          },
        ],
      });

      expect(parsed.opponent.id, 7);
      expect(parsed.opponent.label, 'aziza_m');
      expect(parsed.totalMatches, 5);
      expect(parsed.wins, 3);
      expect(parsed.losses, 2);
      expect(parsed.myStreak, 2);
      expect(parsed.opponentStreak, 0);
      expect(parsed.bestChain, 22);
      expect(parsed.recentMatches, hasLength(1));
      expect(parsed.recentMatches.single.won, isTrue);

      final empty = HeadToHeadDto.fromJson({
        'opponent': {'id': 8, 'initial': 'B', 'rating': 1200, 'streakDays': 0},
      });
      expect(empty.totalMatches, 0);
      expect(empty.recentMatches, isEmpty);
    });
  });
}
