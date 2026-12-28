package uz.wordbattle.tournament;

import java.time.Instant;
import java.util.Collection;
import java.util.List;
import java.util.Optional;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface TournamentMatchRepository extends JpaRepository<TournamentMatch, Long> {

    List<TournamentMatch> findByTournamentIdOrderByRoundAscSlotAsc(Long tournamentId);

    Optional<TournamentMatch> findByTournamentIdAndRoundAndSlot(Long tournamentId, int round, int slot);

    /** Which bracket to lock before this match may be read — the id alone, so that asking does not load the match. */
    @Query("select m.tournamentId from TournamentMatch m where m.id = :id")
    Optional<Long> findTournamentIdOf(@Param("id") Long id);

    /**
     * A player's matches that are filled and waiting for somebody to start them
     * — sent again on reconnect, since a {@code tournament.match_ready} push is
     * only ever delivered while the socket is open. The two partner columns are
     * matched as well so a team's second member is told about their own match:
     * they are null throughout a {@code SOLO} bracket, so this returns exactly
     * the rows it always did for one.
     *
     * <p>Calling a tournament off leaves its matches as they were, so it is asked
     * about as well: its players were offered the match again on every reconnect,
     * and refused when they pressed start.
     */
    @Query("""
            select m from TournamentMatch m
            where m.status = uz.wordbattle.tournament.TournamentMatch.Status.READY
              and exists (select 1 from TournamentEntity t where t.id = m.tournamentId
                          and t.status = uz.wordbattle.tournament.TournamentEntity.Status.IN_PROGRESS)
              and (m.playerOneUserId = :userId or m.playerTwoUserId = :userId
                   or m.playerOnePartnerUserId = :userId or m.playerTwoPartnerUserId = :userId)
            """)
    List<TournamentMatch> findReadyFor(@Param("userId") Long userId);

    /**
     * Puts every match that says it is being played back to waiting, until a
     * deadline of its own — only ever right while no duel is running, see
     * {@link InterruptedMatchRecovery}. Who had come for it is left as it was.
     * A bracket that has been called off keeps its matches as they were: there
     * is nothing in it left to play.
     *
     * <p>A match that waits with no deadline at all is given this one as well.
     * There is none on a database the migrations were run on; one that Hibernate
     * keeps up to date itself, as the dev profile's does, has the ones that were
     * there before the column was.
     *
     * @param kinds the brackets this deadline is for: a Global one has its own.
     */
    @Modifying
    @Query("""
            update TournamentMatch m
            set m.status = uz.wordbattle.tournament.TournamentMatch.Status.READY,
                m.readyDeadline = :deadline
            where (m.status = uz.wordbattle.tournament.TournamentMatch.Status.LIVE
                   or (m.status = uz.wordbattle.tournament.TournamentMatch.Status.READY
                       and m.readyDeadline is null))
              and m.tournamentId in (
                  select t.id from TournamentEntity t
                  where t.status = uz.wordbattle.tournament.TournamentEntity.Status.IN_PROGRESS
                    and t.kind in :kinds)
            """)
    int returnInterruptedToReady(
            @Param("kinds") Collection<TournamentEntity.Kind> kinds, @Param("deadline") Instant deadline);

    /**
     * Brackets with a match in them that has to be decided without a duel: its
     * deadline has passed, or somebody in it no longer has an account to play it
     * from. Ids, and in one order, for the reason {@link
     * TournamentRepository#findOpenGlobalIds} answers in ids: each is looked at
     * again under its own lock before anything is done about it.
     */
    @Query("""
            select distinct m.tournamentId from TournamentMatch m, TournamentEntity t
            where t.id = m.tournamentId
              and t.status = uz.wordbattle.tournament.TournamentEntity.Status.IN_PROGRESS
              and m.status = uz.wordbattle.tournament.TournamentMatch.Status.READY
              and (m.readyDeadline <= :now
                   or exists (
                       select u.id from User u
                       where (u.id = m.playerOneUserId or u.id = m.playerOnePartnerUserId
                              or u.id = m.playerTwoUserId or u.id = m.playerTwoPartnerUserId)
                         and (u.deletedAt is not null or u.bannedAt is not null)))
            order by m.tournamentId
            """)
    List<Long> findTournamentsToSettle(@Param("now") Instant now);

    /**
     * This player's matches that were decided without a duel after {@code
     * since}: what they were not there to be told, sent when they come back.
     */
    @Query("""
            select m from TournamentMatch m
            where m.walkover = true and m.decidedAt > :since
              and (m.playerOneUserId = :userId or m.playerTwoUserId = :userId
                   or m.playerOnePartnerUserId = :userId or m.playerTwoPartnerUserId = :userId)
            order by m.decidedAt, m.id
            """)
    List<TournamentMatch> findWalkoversOf(@Param("userId") Long userId, @Param("since") Instant since);
}
