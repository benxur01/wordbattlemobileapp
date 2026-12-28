package uz.wordbattle.moderation;

import jakarta.persistence.*;
import java.time.Instant;

/** That an administrator has looked at a player's {@link PaceSign}s, and when: one row per player, the last time. */
@Entity
@Table(name = "pace_reviews")
public class PaceReview {

    @Id
    @Column(name = "user_id")
    private Long userId;

    @Column(name = "reviewed_by", nullable = false)
    private Long reviewedBy;

    @Column(name = "reviewed_at", nullable = false)
    private Instant reviewedAt;

    protected PaceReview() {}

    PaceReview(Long userId, Long reviewedBy, Instant reviewedAt) {
        this.userId = userId;
        this.reviewedBy = reviewedBy;
        this.reviewedAt = reviewedAt;
    }

    public Instant getReviewedAt() { return reviewedAt; }
}
