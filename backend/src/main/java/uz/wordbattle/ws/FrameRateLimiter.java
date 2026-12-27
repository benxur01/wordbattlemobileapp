package uz.wordbattle.ws;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.protection.KeyedBuckets;

/**
 * A token bucket per connected player, so one client cannot drive the server
 * with frames as fast as it can write them.
 *
 * <p>Nothing on the socket is expensive on its own — but {@code queue.join}
 * touches the database and re-runs pairing, and {@code duel.submit} searches
 * the dictionary, so an unthrottled loop is a cheap way to make the game
 * unplayable for everybody else. The bucket refills continuously at the
 * configured rate and holds a burst, which is well clear of real play: a duel
 * turn is one frame every few seconds, plus a heartbeat every 25.
 */
@Component
public class FrameRateLimiter {

    private static final Logger log = LoggerFactory.getLogger(FrameRateLimiter.class);

    private static final int MAX_PLAYERS = 100_000;

    private final KeyedBuckets<Long> buckets;

    public FrameRateLimiter(AppProperties props) {
        double perSecond = Math.max(1, props.limits().socketFramesPerSecond());
        // Two lines per flood, not two per second: the opening one so an
        // operator sees it while it is happening, and the closing one for how
        // bad it was. The client is still told about every dropped frame — that
        // is a frame on its own socket, and it is what stops it retrying blind.
        this.buckets = new KeyedBuckets<>(
                perSecond,
                Math.max(perSecond, props.limits().socketFrameBurst()),
                MAX_PLAYERS,
                userId -> log.warn("Rate limit hit by user {}; further drops are counted rather than logged", userId),
                dropped -> log.warn("Rate limit on one user lifted after dropping {} frames", dropped));
    }

    /** True when this frame fits inside the player's allowance. */
    public boolean allow(long userId) {
        return buckets.tryTake(userId);
    }

    /**
     * Called when the socket closes. What the player has used up stays used up:
     * the allowance is theirs and not the connection's, or a client that has
     * spent it would only have to dial again to have another.
     *
     * <p>A flood that ends with the connection never gets the closing line
     * above, and a client that hammers the socket until it is dropped is exactly
     * the one worth having a count for.
     */
    public void disconnected(long userId) {
        long dropped = buckets.endEpisode(userId);
        if (dropped > 0) {
            log.warn("Rate limit on user {} ended by disconnect after dropping {} frames", userId, dropped);
        }
    }

    @Scheduled(fixedDelay = 5 * 60 * 1000L)
    void forgetIdlePlayers() {
        buckets.sweep();
    }
}
