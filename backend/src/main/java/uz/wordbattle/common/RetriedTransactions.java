package uz.wordbattle.common;

import java.util.concurrent.ThreadLocalRandom;
import java.util.function.Supplier;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.dao.ConcurrencyFailureException;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Component;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;

/**
 * A transaction that is made again when the database turns it down for somebody
 * else's sake — a row changed underneath it, a lock it could not have, a
 * deadlock it was picked to lose. What {@code DuelService.recordResult} does for
 * a settlement, for the calls a player is waiting on.
 *
 * <p>The one refused is rolled back whole, so there is nothing to carry over:
 * {@code work} reads everything afresh, and must do nothing outside the
 * database. It has to be the outermost transaction, since only that can be
 * begun again.
 */
@Component
public class RetriedTransactions {

    private static final Logger log = LoggerFactory.getLogger(RetriedTransactions.class);

    /** As many as a settlement gets. Running out of them means something other than ordinary contention is wrong. */
    private static final int ATTEMPTS = 8;

    private final TransactionTemplate transactions;

    public RetriedTransactions(PlatformTransactionManager transactionManager) {
        this.transactions = new TransactionTemplate(transactionManager);
    }

    /**
     * @param what names the work in the log
     * @throws ApiException 503 {@code try_again} once the attempts have run out:
     *     nothing was changed and nothing is wrong with the request, which is
     *     more than a 500 would say.
     */
    public <T> T call(String what, Supplier<T> work) {
        for (int attempt = 1; attempt <= ATTEMPTS; attempt++) {
            try {
                return transactions.execute(status -> work.get());
            } catch (ConcurrencyFailureException e) {
                log.warn("{} lost a race in the database (attempt {} of {}): {}",
                        what, attempt, ATTEMPTS, e.getMessage());
                if (attempt < ATTEMPTS) pauseBeforeRetry(attempt);
            }
        }
        log.error("{} was given up after {} attempts", what, ATTEMPTS);
        throw new ApiException(
                HttpStatus.SERVICE_UNAVAILABLE, "try_again", "Server hozir band — birozdan keyin urinib ko'ring");
    }

    public void run(String what, Runnable work) {
        call(what, () -> {
            work.run();
            return null;
        });
    }

    /** Scattered and growing, so that two calls that collided do not do it again in the same instant. */
    private static void pauseBeforeRetry(int attempt) {
        try {
            Thread.sleep(attempt * (5L + ThreadLocalRandom.current().nextInt(20)));
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }
}
