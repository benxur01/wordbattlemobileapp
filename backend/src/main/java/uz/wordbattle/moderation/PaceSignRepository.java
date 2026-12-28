package uz.wordbattle.moderation;

import java.time.Instant;
import java.util.List;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface PaceSignRepository extends JpaRepository<PaceSign, Long> {

    /**
     * Who has at least {@code least} of them since then that no administrator has
     * looked at yet, whoever played one last first.
     */
    @Query("""
            select s.userId from PaceSign s
            left join PaceReview r on r.userId = s.userId
            where s.playedAt >= :since and (r.reviewedAt is null or s.playedAt > r.reviewedAt)
            group by s.userId
            having count(s) >= :least
            order by max(s.playedAt) desc
            """)
    List<Long> findPlayersWithAtLeast(@Param("least") long least, @Param("since") Instant since, Pageable pageable);

    List<PaceSign> findByUserIdAndPlayedAtAfterOrderByPlayedAtDesc(Long userId, Instant after);

    /**
     * How many rated duels there were since then in which this player answered with
     * enough words to be judged by, 1v1 and 2v2.
     */
    @Query("""
            select count(m) from MatchEntity m
            where m.rated = true and m.botOpponent = false and m.finishedAt > :after
              and (m.playerOneId = :userId or m.playerTwoId = :userId)
              and (select count(w) from MatchWord w where w.matchId = m.id and w.userId = :userId) >= :words
            """)
    long countJudgedDuels(@Param("userId") Long userId, @Param("after") Instant after, @Param("words") long words);

    @Query("""
            select count(m) from TeamMatchEntity m
            where m.rated = true and m.finishedAt > :after
              and (m.teamAMemberOneId = :userId or m.teamAMemberTwoId = :userId
                   or m.teamBMemberOneId = :userId or m.teamBMemberTwoId = :userId)
              and (select count(w) from TeamMatchWord w where w.teamMatchId = m.id and w.userId = :userId) >= :words
            """)
    long countJudgedTeamDuels(@Param("userId") Long userId, @Param("after") Instant after, @Param("words") long words);

    @Modifying
    @Query("delete from PaceSign s where s.userId = :userId")
    void deleteByUserId(@Param("userId") Long userId);

    /**
     * What has been kept for long enough, and whatever a duel that was still being
     * settled has left behind for an account that is gone.
     */
    @Modifying
    @Query("""
            delete from PaceSign s where s.playedAt < :before
              or s.userId in (select u.id from User u where u.deletedAt is not null)
            """)
    int deleteOlderThan(@Param("before") Instant before);
}
