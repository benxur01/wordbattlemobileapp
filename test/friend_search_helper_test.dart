import 'package:flutter_test/flutter_test.dart';
import 'package:word_battle/utils/friend_search_helper.dart';

void main() {
  group('FriendSearchHelper.normalizeQuery', () {
    test('trims surrounding spaces and strips leading @ prefixes', () {
      expect(FriendSearchHelper.normalizeQuery('  diyor_k  '), 'diyor_k');
      expect(FriendSearchHelper.normalizeQuery('@malika_x'), 'malika_x');
      expect(FriendSearchHelper.normalizeQuery('  @@sardor.eng '), 'sardor.eng');
    });

    test('returns empty string for blank or @-only input', () {
      expect(FriendSearchHelper.normalizeQuery(''), '');
      expect(FriendSearchHelper.normalizeQuery('   \t\n '), '');
      expect(FriendSearchHelper.normalizeQuery('@'), '');
      expect(FriendSearchHelper.normalizeQuery(' @@  '), '');
    });
  });

  group('FriendSearchHelper clearable vs active checks', () {
    test('hasClearableText stays true for whitespace while hasActiveQuery requires content', () {
      expect(FriendSearchHelper.hasClearableText(''), isFalse);
      expect(FriendSearchHelper.hasClearableText('   '), isTrue);
      expect(FriendSearchHelper.hasActiveQuery('   '), isFalse);
      expect(FriendSearchHelper.hasActiveQuery('@'), isFalse);
      expect(FriendSearchHelper.hasActiveQuery('@ali'), isTrue);
    });
  });

  group('FriendSearchHelper.resolvePhase', () {
    test('returns idle when query normalizes to empty regardless of flags', () {
      expect(
        FriendSearchHelper.resolvePhase(
          query: '   ',
          loading: true,
          error: 'boom',
          resultsCount: 3,
        ),
        FriendSearchPhase.idle,
      );
      expect(
        FriendSearchHelper.resolvePhase(
          query: '@',
          loading: false,
          resultsCount: 0,
        ),
        FriendSearchPhase.idle,
      );
    });

    test('prioritizes loading, then error, then empty, then results', () {
      expect(
        FriendSearchHelper.resolvePhase(
          query: 'ali',
          loading: true,
          error: 'old error',
          resultsCount: 2,
        ),
        FriendSearchPhase.loading,
      );
      expect(
        FriendSearchHelper.resolvePhase(
          query: 'ali',
          loading: false,
          error: 'Tarmoq xatosi',
          resultsCount: 2,
        ),
        FriendSearchPhase.error,
      );
      expect(
        FriendSearchHelper.resolvePhase(
          query: 'ali',
          loading: false,
          error: '   ',
          resultsCount: 0,
        ),
        FriendSearchPhase.empty,
      );
      expect(
        FriendSearchHelper.resolvePhase(
          query: 'ali',
          loading: false,
          resultsCount: 4,
        ),
        FriendSearchPhase.results,
      );
    });
  });

  group('FriendSearchHelper.formatEmptyQueryLabel', () {
    test('normalizes whitespace and truncates long nicknames safely', () {
      expect(FriendSearchHelper.formatEmptyQueryLabel('  @ali   valiyev  '), 'ali valiyev');
      expect(
        FriendSearchHelper.formatEmptyQueryLabel('very_long_nickname_over_24_chars', maxChars: 16),
        'very_long_nickn…',
      );
      expect(FriendSearchHelper.formatEmptyQueryLabel('   '), '');
    });
  });
}
