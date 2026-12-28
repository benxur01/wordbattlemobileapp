package uz.wordbattle.match;

import java.time.Instant;
import java.util.List;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface MatchRepository extends JpaRepository<MatchEntity, Long> {

    @Query("""
            select m from MatchEntity m
            where m.playerOneId = :userId or m.playerTwoId = :userId
            order by m.finishedAt desc
            """)
    List<MatchEntity> findHistory(@Param("userId") Long userId, Pageable pageable);

    @Query("""
            select m from MatchEntity m
            where m.botOpponent = false
              and ((m.playerOneId = :userId and m.playerTwoId = :opponentId)
                or (m.playerOneId = :opponentId and m.playerTwoId = :userId))
            order by m.finishedAt desc
            """)
    List<MatchEntity> findHeadToHead(
            @Param("userId") Long userId, @Param("opponentId") Long opponentId, Pageable pageable);

    @Query("""
            select count(m) from MatchEntity m
            where m.botOpponent = false
              and ((m.playerOneId = :userId and m.playerTwoId = :opponentId)
                or (m.playerOneId = :opponentId and m.playerTwoId = :userId))
            """)
    long countHeadToHeadTotal(@Param("userId") Long userId, @Param("opponentId") Long opponentId);

    @Query("""
            select count(m) from MatchEntity m
            where m.botOpponent = false
              and m.winnerId = :winnerId
              and ((m.playerOneId = :userId and m.playerTwoId = :opponentId)
                or (m.playerOneId = :opponentId and m.playerTwoId = :userId))
            """)
    long countHeadToHeadWins(
            @Param("userId") Long userId,
            @Param("opponentId") Long opponentId,
            @Param("winnerId") Long winnerId);

    @Query("""
            select coalesce(max(m.chainLength), 0) from MatchEntity m
            where m.botOpponent = false
              and ((m.playerOneId = :userId and m.playerTwoId = :opponentId)
                or (m.playerOneId = :opponentId and m.playerTwoId = :userId))
            """)
    int findHeadToHeadMaxChain(@Param("userId") Long userId, @Param("opponentId") Long opponentId);

    /**
     * The duels between these two since {@code since} that moved their ratings,
     * as the ids they were played under — see {@link RatedDuels}. A duel ends
     * after it begins, so the second date changes nothing; it is what the index
     * on a player's matches is ordered by.
     */
    @Query("""
            select m.duelId from MatchEntity m
            where m.botOpponent = false
              and m.rated = true
              and m.startedAt >= :since
              and m.finishedAt >= :since
              and ((m.playerOneId = :oneId and m.playerTwoId = :otherId)
                or (m.playerOneId = :otherId and m.playerTwoId = :oneId))
            """)
    List<String> findRatedDuelIds(
            @Param("oneId") Long oneId, @Param("otherId") Long otherId, @Param("since") Instant since);

    /** The same for the duels one player was invited to or invited somebody to, whoever the other was. */
    @Query("""
            select m.duelId from MatchEntity m
            where m.invited = true
              and m.rated = true
              and m.startedAt >= :since
              and m.finishedAt >= :since
              and (m.playerOneId = :userId or m.playerTwoId = :userId)
            """)
    List<String> findRatedInvitedDuelIds(@Param("userId") Long userId, @Param("since") Instant since);

    /** And for the ones they played in tournaments that players had made. */
    @Query("""
            select m.duelId from MatchEntity m
            where m.playerTournament = true
              and m.rated = true
              and m.startedAt >= :since
              and m.finishedAt >= :since
              and (m.playerOneId = :userId or m.playerTwoId = :userId)
            """)
    List<String> findRatedPlayerTournamentDuelIds(@Param("userId") Long userId, @Param("since") Instant since);

    // ------------------------------------------------------------- admin panel

    /**
     * Every duel on the server, newest first. Bound to no account, unlike
     * {@link #findHistory} above — which is the whole difference, and the reason
     * it is a query of its own rather than that one with the filter relaxed.
     */
    @Query(value = "select m from MatchEntity m order by m.finishedAt desc",
            countQuery = "select count(m) from MatchEntity m")
    Page<MatchEntity> findAllForAdmin(Pageable pageable);

    @Query("select count(m) from MatchEntity m where m.finishedAt >= :since")
    long countFinishedSince(@Param("since") Instant since);

    long countByBotOpponentTrue();
}
