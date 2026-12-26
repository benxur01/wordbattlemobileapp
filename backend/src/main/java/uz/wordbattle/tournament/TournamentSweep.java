package uz.wordbattle.tournament;

import java.util.List;
import java.util.concurrent.atomic.AtomicBoolean;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import uz.wordbattle.user.AccountDeletionService;

/**
 * Keeps brackets moving when their players do not: whatever is waiting on
 * somebody who is not going to come is found here and settled by {@link
 * TournamentService#settleOverdue}, one bracket at a time.
 *
 * <p>Only finding is this class's. Which side goes on, and whether there is
 * still anything to decide once the bracket is locked, is the service's.
 */
@Component
public class TournamentSweep implements AccountDeletionService.SeatReleaser {

    private static final Logger log = LoggerFactory.getLogger(TournamentSweep.class);

    private final TournamentService tournaments;
    private final AtomicBoolean running = new AtomicBoolean();

    public TournamentSweep(TournamentService tournaments) {
        this.tournaments = tournaments;
    }

    /**
     * Every half a minute, and for the first time soon after the server has
     * started: a deadline can pass while it is down.
     *
     * <p>On a thread of its own. This one belongs to the scheduler, there is
     * only one of it, and the queue finds its pairs on it once a second — while
     * a bracket somebody is just starting can keep the sweep waiting for its
     * lock.
     */
    @Scheduled(initialDelay = 15 * 1000L, fixedDelay = 30 * 1000L)
    public void tick() {
        if (!running.compareAndSet(false, true)) return;
        Thread.ofVirtual().name("tournament-sweep").start(() -> {
            try {
                settleOverdueMatches();
            } catch (RuntimeException e) {
                log.error("Tournament sweep failed", e);
            } finally {
                running.set(false);
            }
        });
    }

    /** Decides every match whose time is up, or whose player is gone. */
    public void settleOverdueMatches() {
        settle(tournaments.bracketsToSettle());
    }

    /**
     * What {@link #releaseSeatsOf} does the moment an account goes, for the time
     * it could not: the server stopped in between, or the account went before
     * there was anything to give its seat up.
     */
    @Scheduled(initialDelay = 20 * 1000L, fixedDelay = 30 * 60 * 1000L)
    public void releaseDepartedSeats() {
        settle(tournaments.bracketsWithDepartedSeats());
    }

    /**
     * A player who has just been banned, or has just deleted their account, is
     * out of every bracket they were in, and one that was theirs to start is
     * called off. Nothing that goes wrong here is let
     * out: the account is already gone, and the sweeps above come back to
     * whatever is left.
     */
    @Override
    public void releaseSeatsOf(long userId) {
        try {
            settle(tournaments.activeBracketsOf(userId));
        } catch (RuntimeException e) {
            log.error("Seats of departed account {} were not released, the sweep will", userId, e);
        }
    }

    /** One bracket at a time, each in a transaction of its own: one that fails holds up none of the others. */
    private void settle(List<Long> tournamentIds) {
        for (long tournamentId : tournamentIds) {
            try {
                tournaments.settleOverdue(tournamentId);
            } catch (RuntimeException e) {
                log.error("Tournament {} could not be settled", tournamentId, e);
            }
        }
    }
}
