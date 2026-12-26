import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../api/models.dart';

/// Offline-first persistence and pure dictionary helpers for bookmarked
/// favorite words (`SharedPreferences` + optimistic state updates).
class FavoriteWordsStore {
  static const String prefsKey = 'wb_favorite_words_v1';
  static const int maxCached = 200;

  /// Normalizes a candidate word into lowercase ASCII form, or null if invalid.
  static String? normalizeWord(String? raw) {
    if (raw == null) return null;
    final clean = raw.trim().toLowerCase();
    if (clean.length < 2 || clean.length > 32) return null;
    if (!RegExp(r'^[a-z]+$').hasMatch(clean)) return null;
    return clean;
  }

  static bool containsWord(List<FavoriteWordDto> items, String? rawWord) {
    final clean = normalizeWord(rawWord);
    if (clean == null) return false;
    return items.any((e) => e.word.trim().toLowerCase() == clean);
  }

  /// Inserts or promotes [entry] at the top of the bookmark list cleanly.
  static List<FavoriteWordDto> upsert(
    List<FavoriteWordDto> items,
    FavoriteWordDto entry,
  ) {
    final clean = normalizeWord(entry.word);
    if (clean == null) return items;
    final existingIdx = items.indexWhere((e) => e.word.trim().toLowerCase() == clean);
    final existing = existingIdx >= 0 ? items[existingIdx] : null;
    final merged = FavoriteWordDto(
      word: clean,
      ipa: entry.ipa.isNotEmpty ? entry.ipa : (existing?.ipa ?? ''),
      meaning: entry.meaning.isNotEmpty ? entry.meaning : (existing?.meaning ?? ''),
      savedAt: entry.savedAt ?? existing?.savedAt ?? DateTime.now().toUtc(),
    );
    final filtered = items.where((e) => e.word.trim().toLowerCase() != clean);
    return List<FavoriteWordDto>.unmodifiable([merged, ...filtered].take(maxCached));
  }

  /// Removes any entry matching [rawWord] from [items].
  static List<FavoriteWordDto> remove(List<FavoriteWordDto> items, String? rawWord) {
    final clean = normalizeWord(rawWord);
    if (clean == null) return items;
    return List<FavoriteWordDto>.unmodifiable(
      items.where((e) => e.word.trim().toLowerCase() != clean),
    );
  }

  /// Searches favorite words across word text, IPA, and Uzbek translation.
  static List<FavoriteWordDto> filter(List<FavoriteWordDto> items, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return items;
    return items
        .where(
          (e) =>
              e.word.toLowerCase().contains(q) ||
              e.meaning.toLowerCase().contains(q) ||
              e.ipa.toLowerCase().contains(q),
        )
        .toList();
  }

  static String encodeList(List<FavoriteWordDto> items) =>
      jsonEncode(items.map((e) => e.toJson()).toList());

  static List<FavoriteWordDto> decodeList(String? rawJson) {
    if (rawJson == null || rawJson.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! List) return const [];
      final out = <FavoriteWordDto>[];
      for (final raw in decoded) {
        if (raw is! Map) continue;
        final dto = FavoriteWordDto.fromJson(Map<String, dynamic>.from(raw));
        if (normalizeWord(dto.word) != null) {
          out.add(dto);
        }
      }
      return List<FavoriteWordDto>.unmodifiable(out);
    } catch (_) {
      return const [];
    }
  }

  static Future<List<FavoriteWordDto>> load({SharedPreferences? prefs}) async {
    try {
      final store = prefs ?? await SharedPreferences.getInstance();
      return decodeList(store.getString(prefsKey));
    } catch (_) {
      return const [];
    }
  }

  static Future<void> save(List<FavoriteWordDto> items, {SharedPreferences? prefs}) async {
    try {
      final store = prefs ?? await SharedPreferences.getInstance();
      await store.setString(prefsKey, encodeList(items));
    } catch (_) {
      // Cache persistence is best-effort and must not block interaction.
    }
  }

  /// Forgets the list, which belongs to the account that is signing out.
  static Future<void> clear({SharedPreferences? prefs}) async {
    try {
      final store = prefs ?? await SharedPreferences.getInstance();
      await store.remove(prefsKey);
    } catch (_) {
      // Best-effort, as saving is: it must not keep anybody signed in.
    }
  }
}
