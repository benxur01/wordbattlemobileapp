import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:word_battle/api/models.dart';
import 'package:word_battle/utils/favorite_words_store.dart';

void main() {
  group('FavoriteWordsStore', () {
    test('normalizes, upserts cleanly without duplicates, and preserves notes', () {
      var list = <FavoriteWordDto>[];

      list = FavoriteWordsStore.upsert(
        list,
        const FavoriteWordDto(word: '  Harbour ', ipa: '/ˈhɑːbə/', meaning: 'bandargoh'),
      );
      expect(list.map((e) => e.word), ['harbour']);
      expect(FavoriteWordsStore.containsWord(list, 'HARBOUR'), isTrue);

      list = FavoriteWordsStore.upsert(
        list,
        const FavoriteWordDto(word: 'xenon', ipa: '/ˈzenɒn/', meaning: 'ksenon'),
      );
      expect(list.map((e) => e.word), ['xenon', 'harbour']);

      // Re-upserting with blank notes keeps existing IPA and meaning intact.
      list = FavoriteWordsStore.upsert(list, const FavoriteWordDto(word: 'harbour'));
      expect(list.first.word, 'harbour');
      expect(list.first.ipa, '/ˈhɑːbə/');
      expect(list.first.meaning, 'bandargoh');

      list = FavoriteWordsStore.remove(list, '  XENON ');
      expect(list.map((e) => e.word), ['harbour']);
      expect(FavoriteWordsStore.containsWord(list, 'xenon'), isFalse);
    });

    test('filters across word text, ipa, and Uzbek meaning', () {
      const items = [
        FavoriteWordDto(word: 'harbour', ipa: '/ˈhɑːbə/', meaning: 'bandargoh'),
        FavoriteWordDto(word: 'quartz', ipa: '/kwɔːts/', meaning: 'kvars minerali'),
      ];

      expect(FavoriteWordsStore.filter(items, ''), hasLength(2));
      expect(FavoriteWordsStore.filter(items, 'bandar').map((e) => e.word), ['harbour']);
      expect(FavoriteWordsStore.filter(items, 'QUART').map((e) => e.word), ['quartz']);
      expect(FavoriteWordsStore.filter(items, 'kwɔ').map((e) => e.word), ['quartz']);
    });

    test('persists and restores from SharedPreferences and ignores malformed JSON', () async {
      SharedPreferences.setMockInitialValues({});
      const seed = [
        FavoriteWordDto(word: 'lantern', ipa: '/ˈlæntən/', meaning: 'fonar'),
        FavoriteWordDto(word: 'apex', meaning: "cho'qqi"),
      ];

      await FavoriteWordsStore.save(seed);
      final restored = await FavoriteWordsStore.load();
      expect(restored.map((e) => e.word), ['lantern', 'apex']);
      expect(restored.first.ipa, '/ˈlæntən/');

      expect(FavoriteWordsStore.decodeList('{corrupt'), isEmpty);
      expect(FavoriteWordsStore.decodeList('[{"word":"123"}]'), isEmpty);
    });
  });
}
