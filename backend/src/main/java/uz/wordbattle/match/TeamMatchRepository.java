package uz.wordbattle.match;

import java.time.Instant;
import java.util.Collection;
import java.util.List;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface TeamMatchRepository extends JpaRepository<TeamMatchEntity, Long> {

    /**
     * {@code MatchRepository.findRatedDuelIds} between two teams, either of
     * which can have been on either side, its two members in either order. Nobody
     * is in a team twice, so two members who are both in a pair are that pair.
     */
    @Query("""
            select m.duelId from TeamMatchEntity m
            where m.rated = true
              and m.startedAt >= :since
              and m.finishedAt >= :since
              and ((m.teamAMemberOneId in :one and m.teamAMemberTwoId in :one
                    and m.teamBMemberOneId in :other and m.teamBMemberTwoId in :other)
                or (m.teamAMemberOneId in :other and m.teamAMemberTwoId in :other
                    and m.teamBMemberOneId in :one and m.teamBMemberTwoId in :one))
            """)
    List<String> findRatedDuelIds(
            @Param("one") Collection<Long> one,
            @Param("other") Collection<Long> other,
            @Param("since") Instant since);

    /** {@code MatchRepository.findRatedInvitedDuelIds} for the duels of two teams. */
    @Query("""
            select m.duelId from TeamMatchEntity m
            where m.amongFriends = true
              and m.rated = true
              and m.startedAt >= :since
              and m.finishedAt >= :since
              and (m.teamAMemberOneId = :userId or m.teamAMemberTwoId = :userId
                   or m.teamBMemberOneId = :userId or m.teamBMemberTwoId = :userId)
            """)
    List<String> findRatedAmongFriendsDuelIds(@Param("userId") Long userId, @Param("since") Instant since);

    /** {@code MatchRepository.findRatedPlayerTournamentDuelIds} for the duels of two teams. */
    @Query("""
            select m.duelId from TeamMatchEntity m
            where m.playerTournament = true
              and m.rated = true
              and m.startedAt >= :since
              and m.finishedAt >= :since
              and (m.teamAMemberOneId = :userId or m.teamAMemberTwoId = :userId
                   or m.teamBMemberOneId = :userId or m.teamBMemberTwoId = :userId)
            """)
    List<String> findRatedPlayerTournamentDuelIds(@Param("userId") Long userId, @Param("since") Instant since);
}
