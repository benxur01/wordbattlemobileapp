package uz.wordbattle.auth;

import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import java.util.List;
import java.util.stream.Stream;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.http.server.PathContainer;
import org.springframework.lang.NonNull;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;
import org.springframework.web.util.ServletRequestPathUtils;
import org.springframework.web.util.pattern.PathPattern;
import org.springframework.web.util.pattern.PathPatternParser;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.protection.ClientAddress;
import uz.wordbattle.protection.KeyedBuckets;
import uz.wordbattle.protection.Refusals;

/**
 * A token bucket per client address in front of password and email-code routes,
 * so a caller can neither guess at an account nor invent them as fast as it can
 * send requests.
 *
 * <p>{@link uz.wordbattle.ws.FrameRateLimiter} does the same for the socket and
 * keys on the player, which is what every other ceiling in this game can do —
 * behind a socket there is a token and a user id. Login, registration and
 * password-reset routes have no signed-in identity to rate-limit by, so they
 * use the caller's address instead. This prevents scripted password guessing,
 * account creation and code guessing from turning into unlimited work.
 *
 * <p>{@code /google} and {@code /dev} have an allowance of their own, and a much
 * wider one. Nothing can be guessed at there — a token is Google's or it is not —
 * but each is read and checked, so they may not be sent without end either; and
 * a whole class can be signing in with Google from one address in one minute.
 *
 * <p>The signed-in recovery-email routes are separately limited per account by
 * their resend cooldown, and {@code /logout} should remain available to a player
 * who is already leaving. What is guessed at from many addresses at once is
 * {@link PasswordAttempts}' to stop.
 */
@Component
public class AuthRateLimiter extends OncePerRequestFilter {

    private static final Logger log = LoggerFactory.getLogger(AuthRateLimiter.class);

    /** More than ever knock in the time it takes one to be forgiven. */
    private static final int MAX_ADDRESSES = 100_000;

    /** Anonymous credential and code routes guarded, spelled exactly as mapped. */
    private static final List<PathPattern> GUARDED = routes(
            "/api/auth/login",
            "/api/auth/register",
            "/api/auth/password-reset/request",
            "/api/auth/password-reset/complete");

    /** Those that check somebody else's word for who the caller is, or nobody's. */
    private static final List<PathPattern> PROVIDERS = routes("/api/auth/google", "/api/auth/dev");

    private final KeyedBuckets<String> guesses;
    private final KeyedBuckets<String> providerSignIns;
    private final ObjectMapper mapper;

    public AuthRateLimiter(AppProperties props, ObjectMapper mapper) {
        this.mapper = mapper;
        this.guesses = bucketsOf(
                Math.max(1, props.auth().attemptsPerMinute()), Math.max(1, props.auth().attemptBurst()));
        AppProperties.Protection.SignIn signIn = props.protection().signIn();
        this.providerSignIns = bucketsOf(signIn.googlePerMinute(), signIn.googleBurst());
    }

    /**
     * Neither line names the address. The privacy policy says it is used in
     * memory and nowhere else, and a log is kept.
     */
    private static KeyedBuckets<String> bucketsOf(int perMinute, int burst) {
        return new KeyedBuckets<>(
                perMinute / 60.0,
                burst,
                MAX_ADDRESSES,
                address -> log.warn(
                        "Auth rate limit reached by one address; further refusals are counted rather than logged"),
                refused -> log.warn("Auth rate limit on one address lifted after refusing {} attempt(s)", refused));
    }

    private static List<PathPattern> routes(String... paths) {
        return Stream.of(paths).map(PathPatternParser.defaultInstance::parse).toList();
    }

    @Override
    protected void doFilterInternal(
            @NonNull HttpServletRequest request,
            @NonNull HttpServletResponse response,
            @NonNull FilterChain chain)
            throws ServletException, IOException {

        KeyedBuckets<String> allowance = allowanceFor(request);
        if (allowance == null || allowance.tryTake(ClientAddress.of(request))) {
            chain.doFilter(request, response);
            return;
        }
        Refusals.write(
                response,
                mapper,
                HttpStatus.TOO_MANY_REQUESTS,
                "too_many_attempts",
                "Juda ko'p urinish — biroz kuting");
    }

    /**
     * Forgets the addresses that have stopped knocking. The socket's limiter
     * has a player to keep a bucket for; this one's keys are chosen by whoever
     * calls, so an address that tries once and never returns would be remembered
     * until there was no room for more. Only full buckets go, which is what makes
     * dropping them free.
     */
    @Scheduled(fixedDelay = 5 * 60 * 1000L)
    public void forgetIdleAddresses() {
        guesses.sweep();
        providerSignIns.sweep();
    }

    /**
     * Exactly the mapped paths and nothing around them. Whole paths rather
     * than a prefix, because the prefix here is {@code /api/auth} and the rest
     * of what lives under it is deliberately not throttled here.
     *
     * <p>Matched with the parser and the patterns the dispatcher itself routes
     * by, and never against the raw request line. The two differ in every
     * character a caller chooses to escape: {@code /api/auth/log%69n} is decoded
     * on its way to the login method, so comparing it as it was written left the
     * route open under another spelling, with no limit on it at all.
     */
    private KeyedBuckets<String> allowanceFor(HttpServletRequest request) {
        PathContainer path = ServletRequestPathUtils.parse(request).pathWithinApplication();
        if (GUARDED.stream().anyMatch(route -> route.matches(path))) return guesses;
        if (PROVIDERS.stream().anyMatch(route -> route.matches(path))) return providerSignIns;
        return null;
    }
}
