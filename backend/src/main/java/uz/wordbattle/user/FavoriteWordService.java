package uz.wordbattle.user;

import java.time.Instant;
import java.util.List;
import java.util.regex.Pattern;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import uz.wordbattle.common.ApiException;

/**
 * Manages personal favorite word bookmarks stored in each player's dictionary.
 */
@Service
public class FavoriteWordService {

    public static final int MAX_FAVORITES = 200;
    private static final Pattern WORD_PATTERN = Pattern.compile("^[a-z]{2,32}$");

    public record FavoriteWordDto(String word, String ipa, String meaning, Instant savedAt) {
        static FavoriteWordDto of(FavoriteWord entity) {
            return new FavoriteWordDto(
                    entity.getWord(),
                    entity.getIpa(),
                    entity.getMeaning(),
                    entity.getSavedAt());
        }
    }

    private final FavoriteWordRepository favorites;

    public FavoriteWordService(FavoriteWordRepository favorites) {
        this.favorites = favorites;
    }

    @Transactional(readOnly = true)
    public List<FavoriteWordDto> list(Long userId) {
        return favorites.findByUserIdOrderBySavedAtDesc(userId).stream()
                .map(FavoriteWordDto::of)
                .toList();
    }

    @Transactional
    public FavoriteWordDto bookmark(Long userId, String rawWord, String rawIpa, String rawMeaning) {
        String word = normalizeWord(rawWord);
        String ipa = sanitize(rawIpa, 64);
        String meaning = sanitize(rawMeaning, 255);

        FavoriteWord.Key key = new FavoriteWord.Key(userId, word);
        var existing = favorites.findById(key);
        if (existing.isPresent()) {
            FavoriteWord entity = existing.get();
            entity.updateNotes(ipa, meaning);
            return FavoriteWordDto.of(favorites.save(entity));
        }

        if (favorites.countByUserId(userId) >= MAX_FAVORITES) {
            throw ApiException.badRequest(
                    "favorite_limit_reached",
                    "Sevimli so'zlar limiti (" + MAX_FAVORITES + ") to'ldi");
        }

        FavoriteWord saved = favorites.save(new FavoriteWord(userId, word, ipa, meaning, Instant.now()));
        return FavoriteWordDto.of(saved);
    }

    @Transactional
    public void remove(Long userId, String rawWord) {
        String word = normalizeWord(rawWord);
        favorites.deleteByUserIdAndWord(userId, word);
    }

    public static String normalizeWord(String raw) {
        String clean = raw == null ? "" : raw.trim().toLowerCase();
        if (!WORD_PATTERN.matcher(clean).matches()) {
            throw ApiException.badRequest(
                    "favorite_word_invalid",
                    "Faqat 2-32 ta ingliz harfidan iborat so'z saqlanishi mumkin");
        }
        return clean;
    }

    private static String sanitize(String raw, int maxLen) {
        if (raw == null) return "";
        String trimmed = raw.trim();
        return trimmed.length() <= maxLen ? trimmed : trimmed.substring(0, maxLen);
    }
}
