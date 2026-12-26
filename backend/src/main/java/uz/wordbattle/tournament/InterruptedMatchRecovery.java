package uz.wordbattle.tournament;

import java.time.Instant;
import java.util.EnumSet;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.SmartInitializingSingleton;
import org.springframework.stereotype.Component;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;
import uz.wordbattle.config.AppProperties;

/**
 * Gives back the tournament matches a restart interrupted.
 *
 * <p>The bracket is in the database and the duel was in the server's memory, so
 * a match being played when the server stopped comes back marked {@code LIVE}
 * with nothing behind it. Nothing would ever finish it and nobody would be
 * offered it again, and the whole bracket waits behind it. It goes back to
 * {@code READY} instead, and its players find it waiting when they reconnect —
 * see {@link TournamentService#sendPendingNoticesTo}. It has the whole of its
 * deadline ahead of it again, since the time spent on the lost duel was not
 * spent keeping anybody waiting; everybody who was in that duel has come for
 * this match, and that is kept.
 *
 * <p>Every such match, with no question asked about whose duel it was: this
 * server is meant to be a single instance — see the README — so while it is
 * still starting there is no duel anywhere. A second instance on the same
 * database would have its own matches handed back from under it here, and this
 * is one of the things that would have to change before there could be one.
 *
 * <p>While the beans are being built rather than in an {@code
 * ApplicationRunner}, which runs when the server is already answering: a match
 * started in between would be put back to waiting with its duel under way.
 */
@Component
public class InterruptedMatchRecovery implements SmartInitializingSingleton {

    private static final Logger log = LoggerFactory.getLogger(InterruptedMatchRecovery.class);

    private final TournamentMatchRepository matches;
    private final AppProperties props;
    private final TransactionTemplate transactions;

    public InterruptedMatchRecovery(
            TournamentMatchRepository matches, AppProperties props, PlatformTransactionManager transactionManager) {
        this.matches = matches;
        this.props = props;
        this.transactions = new TransactionTemplate(transactionManager);
    }

    @Override
    public void afterSingletonsInstantiated() {
        Instant now = Instant.now();
        EnumSet<TournamentEntity.Kind> global = EnumSet.of(TournamentEntity.Kind.GLOBAL);
        AppProperties.Tournament waits = props.tournament();
        int returned = transactions.execute(status ->
                matches.returnInterruptedToReady(global, now.plus(waits.global().matchDeadline()))
                        + matches.returnInterruptedToReady(
                                EnumSet.complementOf(global), now.plus(waits.matchDeadline())));
        if (returned > 0) log.info("Returned {} tournament match(es) interrupted by the restart to READY", returned);
    }
}
