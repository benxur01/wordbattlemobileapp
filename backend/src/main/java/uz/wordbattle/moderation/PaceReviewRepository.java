package uz.wordbattle.moderation;

import java.time.Instant;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface PaceReviewRepository extends JpaRepository<PaceReview, Long> {

    @Modifying
    @Query("delete from PaceReview r where r.userId = :userId")
    void deleteByUserId(@Param("userId") Long userId);

    /** By then every duel it was about has gone as well. */
    @Modifying
    @Query("delete from PaceReview r where r.reviewedAt < :before")
    int deleteOlderThan(@Param("before") Instant before);
}
