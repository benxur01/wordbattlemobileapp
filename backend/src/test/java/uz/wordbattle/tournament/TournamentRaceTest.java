package uz.wordbattle.tournament;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.BDDMockito.given;
import static org.mockito.BDDMockito.willAnswer;
import static org.mockito.Mockito.mock;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;
import uz.wordbattle.common.ApiException;
import uz.wordbattle.match.DuelService;
import uz.wordbattle.user.UserService;
import uz.wordbattle.ws.SocketRegistry;

/**
 * What a bracket does when two of the people changing it overlap: two
 * semifinals settled in the same instant, two teammates answering one invite,
 * two players after the same last seat.
 *
 * <p>All of them used to go wrong in the same place. The bracket was guarded by
 * a lock in the server's own memory, let go when the method returned — and the
 * transaction committed after that. Whoever came second was let in to read the
 * rows as they stood before the first, and wrote them back whole. Raced for,
 * that window is microseconds wide; here the first one runs inside a
 * transaction the test holds open, which is the same window made as wide as it
 * needs to be.
 */
@SpringBootTest
@AutoConfigureMockMvc
class TournamentRaceTest {

    @Autowired
    private TournamentService tournaments;

    @Autowired
    private TournamentMatchRepository matchRepo;

    @Autowired
    private TournamentParticipantRepository participantRepo;

    @Autowired
    private DuelService duels;

    @Autowired
    private UserService users;

    @Autowired
    private SocketRegistry sockets;

    @Autowired
    private PlatformTransactionManager transactionManager;

    /** The second finalist used to be written over a final that did not know about the first one yet. */
    @Test
    void twoSemifinalsSettledTogetherBothReachTheFinal() throws Exception {
        long adminId = player("Race admin solo");
        TournamentEntity tournament = tournaments.create(adminId, "Ikki yarim final", 4);
        for (int i = 0; i < 4; i++) {
            long id = player("Race solo " + i);
            tournaments.invite(adminId, tournament.getId(), id);
            tournaments.accept(id, tournament.getId());
        }
        tournaments.start(adminId, tournament.getId());

        List<TournamentMatch> semifinals = matchesOf(tournament.getId(), 1);
        TournamentMatch left = semifinals.get(0);
        TournamentMatch right = semifinals.get(1);
        overlap(
                () -> tournaments.onDuelFinished(left.getId(), left.getPlayerOneUserId(), null),
                () -> tournaments.onDuelFinished(right.getId(), right.getPlayerTwoUserId(), null));

        TournamentMatch finalMatch = matchesOf(tournament.getId(), 2).get(0);
        assertThat(finalMatch.getPlayerOneUserId()).isEqualTo(left.getPlayerOneUserId());
        assertThat(finalMatch.getPlayerTwoUserId()).isEqualTo(right.getPlayerTwoUserId());
        assertThat(finalMatch.getStatus()).isEqualTo(TournamentMatch.Status.READY);
    }

    /** The same for 2v2, where it is a whole team of finalists that went missing. */
    @Test
    void twoTeamSemifinalsSettledTogetherBothReachTheFinal() throws Exception {
        long adminId = player("Race admin team");
        TournamentEntity tournament =
                tournaments.create(adminId, "Ikki jamoaviy yarim final", 4, TournamentEntity.Format.TEAM);
        for (int i = 0; i < 4; i++) {
            long primary = player("Race team primary " + i);
            long partner = player("Race team partner " + i);
            tournaments.inviteTeam(adminId, tournament.getId(), primary, partner);
            tournaments.accept(primary, tournament.getId());
            tournaments.accept(partner, tournament.getId());
        }
        tournaments.start(adminId, tournament.getId());

        List<TournamentMatch> semifinals = matchesOf(tournament.getId(), 1);
        TournamentMatch left = semifinals.get(0);
        TournamentMatch right = semifinals.get(1);
        overlap(
                () -> tournaments.onTeamDuelFinished(left.getId(), left.getPlayerOneUserId(), null),
                () -> tournaments.onTeamDuelFinished(right.getId(), right.getPlayerOneUserId(), null));

        TournamentMatch finalMatch = matchesOf(tournament.getId(), 2).get(0);
        assertThat(finalMatch.getPlayerOneUserId()).isEqualTo(left.getPlayerOneUserId());
        assertThat(finalMatch.getPlayerOnePartnerUserId()).isEqualTo(left.getPlayerOnePartnerUserId());
        assertThat(finalMatch.getPlayerTwoUserId()).isEqualTo(right.getPlayerOneUserId());
        assertThat(finalMatch.getPlayerTwoPartnerUserId()).isEqualTo(right.getPlayerOnePartnerUserId());
        assertThat(finalMatch.getStatus()).isEqualTo(TournamentMatch.Status.READY);
    }

    /** One row holds both answers, so the one written second used to put the first back to "not answered". */
    @Test
    void twoTeammatesAcceptingTogetherAreBothHeard() throws Exception {
        long adminId = player("Race admin seat");
        long primary = player("Race seat primary");
        long partner = player("Race seat partner");
        TournamentEntity tournament =
                tournaments.create(adminId, "Bir o'rin, ikki javob", 4, TournamentEntity.Format.TEAM);
        tournaments.inviteTeam(adminId, tournament.getId(), primary, partner);

        String refusal = overlap(
                () -> tournaments.accept(primary, tournament.getId()),
                () -> tournaments.accept(partner, tournament.getId()));

        assertThat(refusal).isNull();
        TournamentParticipant seat = participantRepo.findSeatOf(tournament.getId(), primary).orElseThrow();
        assertThat(seat.getStatus()).isEqualTo(TournamentParticipant.Status.ACCEPTED);
        assertThat(seat.getPartnerStatus()).isEqualTo(TournamentParticipant.Status.ACCEPTED);
    }

    @Test
    void theLastSeatGoesToOnlyOneOfTwoWhoAcceptForItTogether() throws Exception {
        long adminId = player("Race admin last seat");
        TournamentEntity tournament = tournaments.create(adminId, "Oxirgi o'rin", 4);
        List<Long> ids = new ArrayList<>();
        for (int i = 0; i < 5; i++) {
            ids.add(player("Race last seat " + i));
            tournaments.invite(adminId, tournament.getId(), ids.get(i));
        }
        for (int i = 0; i < 3; i++) tournaments.accept(ids.get(i), tournament.getId());

        String refusal = overlap(
                () -> tournaments.accept(ids.get(3), tournament.getId()),
                () -> tournaments.accept(ids.get(4), tournament.getId()));

        assertThat(refusal).isEqualTo("tournament_full");
        assertThat(acceptedCount(tournament.getId())).isEqualTo(4);
        // Five answers to four seats is a bracket nobody can ever start.
        tournaments.start(adminId, tournament.getId());
    }

    @Test
    void theLastOpenSeatGoesToOnlyOneOfTwoStrangersWhoJoinTogether() throws Exception {
        long organizerId = player("Race organizer");
        TournamentEntity tournament =
                tournaments.createByUser(organizerId, "Ochiq oxirgi o'rin", 4, TournamentEntity.Visibility.PUBLIC);
        for (int i = 0; i < 3; i++) tournaments.join(player("Race stranger " + i), tournament.getId());
        long first = player("Race stranger first");
        long second = player("Race stranger second");

        String refusal = overlap(
                () -> tournaments.join(first, tournament.getId()),
                () -> tournaments.join(second, tournament.getId()));

        // Taking the last seat starts the bracket, so what the slower of the
        // two finds is a tournament already under way.
        assertThat(refusal).isEqualTo("tournament_not_joinable");
        assertThat(acceptedCount(tournament.getId())).isEqualTo(4);
        assertThat(matchesOf(tournament.getId(), 1)).hasSize(2);
        assertThat(participantRepo.findSeatOf(tournament.getId(), second)).isEmpty();
    }

    /**
     * A player can give up in the moment the duel is announced, while the
     * announcement is still on its way to the others. The result used to arrive
     * before the duel had been written down as this match's, so the bracket
     * never heard of it — and then the match was marked as being played, by a
     * duel that was already over, for good.
     */
    @Test
    void aDuelThatEndsWhileItIsStillBeingAnnouncedStillMovesTheBracket() throws Exception {
        long adminId = player("Race admin quick");
        TournamentEntity tournament = tournaments.create(adminId, "Tez tugagan jang", 4);
        for (int i = 0; i < 4; i++) {
            long id = player("Race quick " + i);
            tournaments.invite(adminId, tournament.getId(), id);
            tournaments.accept(id, tournament.getId());
        }
        tournaments.start(adminId, tournament.getId());
        TournamentMatch match = matchesOf(tournament.getId(), 1).get(0);
        long quitter = match.getPlayerOneUserId();
        long winner = match.getPlayerTwoUserId();

        WebSocketSession socket = mock(WebSocketSession.class);
        given(socket.isOpen()).willReturn(true);
        willAnswer(call -> {
                    TextMessage frame = call.getArgument(0);
                    if (frame.getPayload().contains("\"match.found\"")) {
                        duels.forfeit(quitter);
                        // The server is still busy writing to this socket while
                        // the forfeit is being settled on another thread.
                        pause();
                    }
                    return null;
                })
                .given(socket)
                .sendMessage(any());
        sockets.register(quitter, socket);
        try {
            tournaments.startMatch(quitter, match.getId());
        } finally {
            sockets.unregister(quitter, socket);
        }

        TournamentMatch settled = awaitStatus(match.getId(), TournamentMatch.Status.DONE);
        assertThat(settled.getStatus()).isEqualTo(TournamentMatch.Status.DONE);
        assertThat(settled.getWinnerUserId()).isEqualTo(winner);
        assertThat(matchesOf(tournament.getId(), 2).get(0).getPlayerOneUserId()).isEqualTo(winner);
    }

    // --------------------------------------------------------------- helpers

    /**
     * Runs {@code first} and, before its transaction commits, {@code second} on
     * another thread — then holds the commit back long enough for the second
     * one to have read whatever it is going to read.
     *
     * @return the code the second one was refused with, or null when it went through.
     */
    private String overlap(Runnable first, Runnable second) throws Exception {
        ExecutorService other = Executors.newSingleThreadExecutor();
        try {
            AtomicReference<Future<?>> overtaking = new AtomicReference<>();
            new TransactionTemplate(transactionManager).executeWithoutResult(status -> {
                first.run();
                overtaking.set(other.submit(second));
                pause();
            });
            overtaking.get().get(10, TimeUnit.SECONDS);
            return null;
        } catch (ExecutionException e) {
            if (e.getCause() instanceof ApiException refusal) return refusal.code();
            throw e;
        } finally {
            other.shutdownNow();
        }
    }

    /** Long enough to lose a race in, short enough not to be mistaken for a lock nobody will ever let go of. */
    private static void pause() {
        try {
            Thread.sleep(500);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }

    private TournamentMatch awaitStatus(long matchId, TournamentMatch.Status wanted) throws Exception {
        long deadline = System.currentTimeMillis() + 5_000;
        TournamentMatch match = matchRepo.findById(matchId).orElseThrow();
        while (match.getStatus() != wanted && System.currentTimeMillis() < deadline) {
            Thread.sleep(50);
            match = matchRepo.findById(matchId).orElseThrow();
        }
        return match;
    }

    private int acceptedCount(long tournamentId) {
        return tournaments.summaryOf(tournaments.require(tournamentId)).acceptedCount();
    }

    private List<TournamentMatch> matchesOf(long tournamentId, int round) {
        return matchRepo.findByTournamentIdOrderByRoundAscSlotAsc(tournamentId).stream()
                .filter(m -> m.getRound() == round)
                .toList();
    }

    private long player(String name) {
        return users.createDevUser(name).getId();
    }
}
