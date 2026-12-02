import 'package:flutter_test/flutter_test.dart';
import 'package:word_battle/utils/quick_chat_catalog.dart';

void main() {
  group('QuickChatCatalog', () {
    test('returns 1v1 phrases without team-only lines and includes them for 2v2', () {
      final solo = QuickChatCatalog.forDuel(isTeam: false);
      final team = QuickChatCatalog.forDuel(isTeam: true);

      expect(solo.any((p) => p.teamOnly), isFalse);
      expect(team.any((p) => p.teamOnly), isTrue);
      expect(team.length, greaterThan(solo.length));

      for (final phrase in team) {
        expect(phrase.id, isNotEmpty);
        expect(phrase.emoji, isNotEmpty);
        expect(QuickChatCatalog.normalizeMessage(phrase.message), phrase.message);
      }
    });

    test('normalizeMessage rejects blank strings and messages exceeding 200 chars', () {
      expect(QuickChatCatalog.normalizeMessage(''), isNull);
      expect(QuickChatCatalog.normalizeMessage('   \n\t '), isNull);
      expect(QuickChatCatalog.normalizeMessage('  Omad!  '), 'Omad!');
      expect(QuickChatCatalog.normalizeMessage('a' * 200), 'a' * 200);
      expect(QuickChatCatalog.normalizeMessage('a' * 201), isNull);
    });
  });

  group('QuickChatCooldown', () {
    test('blocks rapid taps until cooldown expires and resets cleanly', () {
      final cooldown = QuickChatCooldown(duration: const Duration(milliseconds: 450));
      final t0 = DateTime(2026, 12, 2, 11, 0, 0);

      expect(cooldown.canSend(t0), isTrue);
      expect(cooldown.tryAcquire(t0), isTrue);
      expect(cooldown.canSend(t0.add(const Duration(milliseconds: 200))), isFalse);
      expect(
        cooldown.remaining(t0.add(const Duration(milliseconds: 200))),
        const Duration(milliseconds: 250),
      );
      expect(cooldown.tryAcquire(t0.add(const Duration(milliseconds: 449))), isFalse);
      expect(cooldown.tryAcquire(t0.add(const Duration(milliseconds: 450))), isTrue);

      cooldown.reset();
      expect(cooldown.remaining(t0.add(const Duration(milliseconds: 450))), Duration.zero);
    });
  });
}
