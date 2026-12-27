package uz.wordbattle.auth;

import java.util.Locale;
import java.util.function.Supplier;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import uz.wordbattle.common.ApiException;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.protection.KeyedBuckets;
import uz.wordbattle.user.NicknamePolicy;

/**
 * How many wrong passwords one account may be tried with, and how many wrong
 * codes one email, from wherever they come.
 *
 * <p>{@link AuthRateLimiter} counts by address, which is all there is to go by
 * for a caller nobody knows — and a caller with a thousand addresses had a
 * thousand allowances, all of them for the same account. This one counts by what
 * is being guessed at.
 *
 * <p>An attempt is taken out of the allowance before it is judged and put back
 * unless it was wrong: judged first, a hundred sent together would all have been
 * let in before the first of them had failed. Whether the account exists is not
 * looked at, and is told by nothing here either.
 *
 * <p>What it costs is that somebody can keep a player from signing in for as long
 * as they go on failing at it. Whoever is signed in already stays so, and a
 * password reset by email opens the way again: see {@link #forgive}.
 */
@Component
public class PasswordAttempts {

    private static final Logger log = LoggerFactory.getLogger(PasswordAttempts.class);
    private static final int MAX_KEYS = 100_000;

    /** Longer than any nickname there is. One that is even longer belongs to nobody, and need not be remembered whole. */
    private static final int KEPT_OF_A_NAME = 32;

    private final KeyedBuckets<String> failures;

    public PasswordAttempts(AppProperties props) {
        AppProperties.Protection.SignIn limits = props.protection().signIn();
        double perSecond = limits.failuresPerAccount() / Math.max(1.0, limits.failureWindow().toSeconds());
        this.failures = new KeyedBuckets<>(
                perSecond,
                limits.failuresPerAccount(),
                MAX_KEYS,
                key -> log.warn("Too many wrong passwords or codes for one account; further attempts are counted"),
                refused -> log.warn("Attempts on one account are let through again after refusing {}", refused));
    }

    /**
     * @param failure the code of the refusal that says the guess was wrong, and
     *     the only one that is held against the account
     */
    public <T> T onNickname(String nickname, String failure, Supplier<T> attempt) {
        return counted(nicknameKey(nickname), failure, attempt);
    }

    public <T> T onEmail(String email, String failure, Supplier<T> attempt) {
        String address = email == null ? "" : email.trim().toLowerCase(Locale.ROOT);
        return counted("email:" + address, failure, attempt);
    }

    /** For whoever has proven in another way that the account is theirs. */
    public void forgive(String nickname) {
        failures.forget(nicknameKey(nickname));
    }

    private static String nicknameKey(String nickname) {
        String name = NicknamePolicy.normalise(nickname);
        return "name:" + (name.length() <= KEPT_OF_A_NAME ? name : name.substring(0, KEPT_OF_A_NAME));
    }

    private <T> T counted(String key, String failure, Supplier<T> attempt) {
        if (!failures.tryTake(key)) {
            throw ApiException.tooMany("too_many_attempts", "Juda ko'p urinish — biroz kuting");
        }
        boolean wrong = false;
        try {
            return attempt.get();
        } catch (ApiException e) {
            wrong = e.code().equals(failure);
            throw e;
        } finally {
            if (!wrong) failures.giveBack(key);
        }
    }

    @Scheduled(fixedDelay = 5 * 60 * 1000L)
    void forgetIdle() {
        failures.sweep();
    }
}
