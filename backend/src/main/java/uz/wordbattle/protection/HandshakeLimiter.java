package uz.wordbattle.protection;

import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import uz.wordbattle.config.AppProperties;

/**
 * How often a WebSocket may be opened. A connection costs far more than a
 * request: a player's whole state is put together for the first frame of it, and
 * whatever connection they had is closed. An app that has lost its own dials
 * again after 1, 2, 4, 8 and then every 15 seconds, which is well inside this.
 */
@Component
public class HandshakeLimiter {

    private static final int MAX_KEYS = 100_000;

    private final KeyedBuckets<Long> accounts;
    private final KeyedBuckets<String> addresses;

    public HandshakeLimiter(AppProperties props) {
        AppProperties.Protection.Handshakes limits = props.protection().handshakes();
        this.accounts = new KeyedBuckets<>(limits.perAccountPerMinute() / 60.0, limits.perAccountBurst(), MAX_KEYS);
        this.addresses = new KeyedBuckets<>(limits.perAddressPerMinute() / 60.0, limits.perAddressBurst(), MAX_KEYS);
    }

    public boolean allowAddress(String address) {
        return addresses.tryTake(address);
    }

    public boolean allowAccount(long userId) {
        return accounts.tryTake(userId);
    }

    @Scheduled(fixedDelay = 5 * 60 * 1000L)
    void forgetIdle() {
        accounts.sweep();
        addresses.sweep();
    }
}
