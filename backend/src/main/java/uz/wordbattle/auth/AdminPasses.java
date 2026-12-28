package uz.wordbattle.auth;

import java.nio.ByteBuffer;
import java.security.MessageDigest;
import java.time.Duration;
import java.time.Instant;
import java.util.Base64;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import javax.crypto.spec.SecretKeySpec;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import uz.wordbattle.config.AppProperties;

/**
 * What the panel is given for a right code, and sends with every request next to
 * the session: a session says who somebody is, and this that they had the
 * authenticator a short while ago.
 *
 * <p>Neither is worth anything without the other. It is signed with a key made
 * for it alone, as a {@link DeviceTokens device token} is with its own, so none
 * of the three can be used as another.
 *
 * <p>It is good for one account, for the authenticator the code was of, and for
 * the account's present token generation: a new password, a ban and a sign-out
 * end it with the sessions. And for {@code pass-lifetime}, but no longer than
 * {@code pass-idle} after the panel last used it. When that was is remembered
 * here and not written down, so a restart ends the ones older than that.
 */
@Component
public class AdminPasses {

    public record Pass(String token, Instant expiresAt) {}

    private static final String PREFIX = "wba1.";
    private static final int SIGNATURE_BYTES = 32;
    private static final int PAYLOAD_BYTES = 4 * Long.BYTES;
    private static final int ENCODED_LENGTH = (int) Math.ceil((PAYLOAD_BYTES + SIGNATURE_BYTES) * 8 / 6.0);

    private final SecretKeySpec key;
    private final Duration lifetime;
    private final Duration idle;
    private final TokenGenerations generations;

    /** Only passes that were good are in it, so there are as many as there were right codes. */
    private final Map<String, Instant> lastUsed = new ConcurrentHashMap<>();

    public AdminPasses(JwtService jwt, AppProperties props, TokenGenerations generations) {
        this.key = new SecretKeySpec(jwt.keyFor("admin pass"), "HmacSHA256");
        this.lifetime = props.admin().passLifetime();
        this.idle = props.admin().passIdle();
        this.generations = generations;
    }

    /** @param authenticator which of those the account has had, see {@link #opens} */
    public Pass issue(long userId, long authenticator) {
        return issue(userId, authenticator, Instant.now());
    }

    Pass issue(long userId, long authenticator, Instant now) {
        // Of an account that has none, it is a pass that opens nothing.
        long generation = generations.currentFor(userId).orElse(-1L);
        byte[] payload = ByteBuffer.allocate(PAYLOAD_BYTES)
                .putLong(userId)
                .putLong(generation)
                .putLong(authenticator)
                .putLong(now.toEpochMilli())
                .array();
        byte[] signed = ByteBuffer.allocate(PAYLOAD_BYTES + SIGNATURE_BYTES)
                .put(payload)
                .put(DeviceTokens.hmac(key, payload))
                .array();
        return new Pass(PREFIX + Base64.getUrlEncoder().withoutPadding().encodeToString(signed), now.plus(lifetime));
    }

    /** Whether it is this account's, given for a code of this very authenticator, and still good. Counts as a use. */
    public boolean opens(String token, long userId, long authenticator) {
        return opens(token, userId, authenticator, Instant.now());
    }

    boolean opens(String token, long userId, long authenticator, Instant now) {
        if (token == null || token.length() != PREFIX.length() + ENCODED_LENGTH || !token.startsWith(PREFIX)) {
            return false;
        }
        byte[] signed;
        try {
            signed = Base64.getUrlDecoder().decode(token.substring(PREFIX.length()));
        } catch (IllegalArgumentException e) {
            return false;
        }
        byte[] payload = new byte[PAYLOAD_BYTES];
        byte[] signature = new byte[SIGNATURE_BYTES];
        ByteBuffer.wrap(signed).get(payload).get(signature);
        if (!MessageDigest.isEqual(signature, DeviceTokens.hmac(key, payload))) return false;

        ByteBuffer fields = ByteBuffer.wrap(payload);
        if (fields.getLong() != userId) return false;
        long generation = fields.getLong();
        if (generations.currentFor(userId).filter(current -> current == generation).isEmpty()) return false;
        if (fields.getLong() != authenticator) return false;
        Instant issuedAt = Instant.ofEpochMilli(fields.getLong());
        if (!now.isBefore(issuedAt.plus(lifetime))) return false;
        if (!now.isBefore(lastUsed.getOrDefault(token, issuedAt).plus(idle))) return false;
        lastUsed.put(token, now);
        return true;
    }

    /** One forgotten goes by when it was issued, which is longer ago still. */
    @Scheduled(fixedDelay = 10 * 60 * 1000L)
    void forgetIdle() {
        Instant now = Instant.now();
        lastUsed.values().removeIf(used -> !now.isBefore(used.plus(idle)));
    }
}
