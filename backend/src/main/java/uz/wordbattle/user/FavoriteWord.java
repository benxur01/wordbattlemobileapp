package uz.wordbattle.user;

import jakarta.persistence.*;
import java.io.Serializable;
import java.time.Instant;
import java.util.Objects;

/**
 * A word bookmarked by a player into their personal vocabulary dictionary.
 */
@Entity
@Table(name = "user_favorite_words")
@IdClass(FavoriteWord.Key.class)
public class FavoriteWord {

    public static class Key implements Serializable {
        private Long userId;
        private String word;

        public Key() {}

        public Key(Long userId, String word) {
            this.userId = userId;
            this.word = word;
        }

        @Override
        public boolean equals(Object o) {
            if (this == o) return true;
            if (!(o instanceof Key key)) return false;
            return Objects.equals(userId, key.userId) && Objects.equals(word, key.word);
        }

        @Override
        public int hashCode() {
            return Objects.hash(userId, word);
        }
    }

    @Id
    @Column(name = "user_id")
    private Long userId;

    @Id
    @Column(name = "word", length = 32)
    private String word;

    @Column(name = "ipa", nullable = false, length = 64)
    private String ipa = "";

    @Column(name = "meaning", nullable = false, length = 255)
    private String meaning = "";

    @Column(name = "saved_at", nullable = false)
    private Instant savedAt = Instant.now();

    protected FavoriteWord() {}

    public FavoriteWord(Long userId, String word, String ipa, String meaning, Instant savedAt) {
        this.userId = userId;
        this.word = word;
        this.ipa = ipa == null ? "" : ipa;
        this.meaning = meaning == null ? "" : meaning;
        this.savedAt = savedAt == null ? Instant.now() : savedAt;
    }

    public Long getUserId() { return userId; }
    public String getWord() { return word; }
    public String getIpa() { return ipa; }
    public String getMeaning() { return meaning; }
    public Instant getSavedAt() { return savedAt; }

    public void updateNotes(String ipa, String meaning) {
        if (ipa != null && !ipa.isBlank()) {
            this.ipa = ipa;
        }
        if (meaning != null && !meaning.isBlank()) {
            this.meaning = meaning;
        }
    }
}
