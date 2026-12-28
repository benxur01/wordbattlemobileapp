package uz.wordbattle.moderation;

import jakarta.persistence.*;
import java.time.Instant;

/** One rated duel in which one player answered at a {@link Pace} no person keeps: the figures, and never the words. */
@Entity
@Table(name = "pace_signs")
public class PaceSign {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(name = "user_id", nullable = false)
    private Long userId;

    /** Null for a 2v2 duel, which is {@link #teamMatchId}. */
    @Column(name = "match_id")
    private Long matchId;

    @Column(name = "team_match_id")
    private Long teamMatchId;

    @Column(name = "played_at", nullable = false)
    private Instant playedAt;

    @Column(name = "words", nullable = false)
    private int words;

    @Column(name = "fast_words", nullable = false)
    private int fastWords;

    @Column(name = "ms_per_letter", nullable = false)
    private int msPerLetter;

    @Column(name = "average_ms", nullable = false)
    private int averageMs;

    @Column(name = "spread_percent", nullable = false)
    private int spreadPercent;

    @Column(name = "fast", nullable = false)
    private boolean fast;

    @Column(name = "steady", nullable = false)
    private boolean steady;

    protected PaceSign() {}

    PaceSign(Long userId, Long matchId, Long teamMatchId, Instant playedAt, Pace pace) {
        this.userId = userId;
        this.matchId = matchId;
        this.teamMatchId = teamMatchId;
        this.playedAt = playedAt;
        this.words = pace.words();
        this.fastWords = pace.fastWords();
        this.msPerLetter = pace.msPerLetter();
        this.averageMs = pace.averageMs();
        this.spreadPercent = pace.spreadPercent();
        this.fast = pace.fast();
        this.steady = pace.steady();
    }

    public Long getUserId() { return userId; }
    public Long getMatchId() { return matchId; }
    public Long getTeamMatchId() { return teamMatchId; }
    public Instant getPlayedAt() { return playedAt; }
    public int getWords() { return words; }
    public int getFastWords() { return fastWords; }
    public int getMsPerLetter() { return msPerLetter; }
    public int getAverageMs() { return averageMs; }
    public int getSpreadPercent() { return spreadPercent; }
    public boolean isFast() { return fast; }
    public boolean isSteady() { return steady; }
}
