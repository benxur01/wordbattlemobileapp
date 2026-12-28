package uz.wordbattle.auth;

import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.time.Duration;
import java.time.Instant;
import java.util.Base64;
import java.util.HexFormat;
import java.util.Optional;
import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;
import org.springframework.stereotype.Component;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.user.User;

/**
 * What a phone is given to show that its owner has signed in on it before: the
 * "device cookie" OWASP describes. {@link PasswordAttempts} counts the wrong
 * passwords of such a phone apart from everybody else's, so that a stranger who
 * fails on purpose does not keep the player out as well.
 *
 * <p>It opens nothing. The password is asked for all the same, and nothing but
 * the sign-in ever looks at one. It is signed with a key made for it alone — see
 * {@link JwtService#keyFor} — and is no JWT, so neither can be used as the other.
 *
 * <p>It is good for one account, for {@code device-token-lifetime}, and for as
 * long as the account is on the token generation it was made under: a new
 * password, a ban and a sign-out end it with the sessions. The phone that signs
 * out is handed another one for its own — see {@link AuthController#logout}.
 *
 * <p>What is wrong with one is told to nobody, and nothing of it is logged.
 */
@Component
public class DeviceTokens {

    /** A phone one account was signed in on. The id is random, and says nothing about the phone. */
    public record Device(long userId, String id) {}

    private static final String PREFIX = "wbd1.";
    private static final String ALGORITHM = "HmacSHA256";
    private static final int ID_BYTES = 16;
    private static final int SIGNATURE_BYTES = 32;
    private static final int PAYLOAD_BYTES = 3 * Long.BYTES + ID_BYTES;

    /** Of everything after the prefix. Anything of another length was not made here, and is not decoded. */
    private static final int ENCODED_LENGTH = (int) Math.ceil((PAYLOAD_BYTES + SIGNATURE_BYTES) * 8 / 6.0);

    private final SecureRandom random = new SecureRandom();
    private final SecretKeySpec key;
    private final Duration lifetime;
    private final TokenGenerations generations;

    public DeviceTokens(JwtService jwt, AppProperties props, TokenGenerations generations) {
        this.key = new SecretKeySpec(jwt.keyFor("device token"), ALGORITHM);
        this.lifetime = props.protection().signIn().deviceTokenLifetime();
        this.generations = generations;
    }

    /** For whoever has just proven that the account is theirs. {@code user} is the row as it is now. */
    public String issue(User user) {
        byte[] id = new byte[ID_BYTES];
        random.nextBytes(id);
        return sign(user.getId(), user.getTokenGeneration(), id);
    }

    /**
     * The same device again, once the account has moved on to another generation.
     * It keeps its id and with it whatever it has already guessed wrong, so that
     * a stolen token cannot be renewed into a fresh allowance.
     */
    public Optional<String> renew(Device device) {
        return generations.currentFor(device.userId())
                .map(generation -> sign(device.userId(), generation, HexFormat.of().parseHex(device.id())));
    }

    /** Empty for one that is missing, tampered with, too old, or of a generation that is over. */
    public Optional<Device> read(String token) {
        if (token == null || token.length() != PREFIX.length() + ENCODED_LENGTH || !token.startsWith(PREFIX)) {
            return Optional.empty();
        }
        byte[] signed;
        try {
            signed = Base64.getUrlDecoder().decode(token.substring(PREFIX.length()));
        } catch (IllegalArgumentException e) {
            return Optional.empty();
        }
        ByteBuffer content = ByteBuffer.wrap(signed);
        byte[] payload = new byte[PAYLOAD_BYTES];
        byte[] signature = new byte[SIGNATURE_BYTES];
        content.get(payload).get(signature);
        if (!MessageDigest.isEqual(signature, signatureOf(payload))) return Optional.empty();

        ByteBuffer fields = ByteBuffer.wrap(payload);
        long userId = fields.getLong();
        long generation = fields.getLong();
        Instant issuedAt = Instant.ofEpochSecond(fields.getLong());
        byte[] id = new byte[ID_BYTES];
        fields.get(id);
        if (!Instant.now().isBefore(issuedAt.plus(lifetime))) return Optional.empty();
        return generations.currentFor(userId)
                .filter(current -> current == generation)
                .map(current -> new Device(userId, HexFormat.of().formatHex(id)));
    }

    private String sign(long userId, long generation, byte[] id) {
        byte[] payload = ByteBuffer.allocate(PAYLOAD_BYTES)
                .putLong(userId)
                .putLong(generation)
                .putLong(Instant.now().getEpochSecond())
                .put(id)
                .array();
        byte[] signed = ByteBuffer.allocate(PAYLOAD_BYTES + SIGNATURE_BYTES)
                .put(payload)
                .put(signatureOf(payload))
                .array();
        return PREFIX + Base64.getUrlEncoder().withoutPadding().encodeToString(signed);
    }

    private byte[] signatureOf(byte[] payload) {
        return hmac(key, payload);
    }

    static byte[] hmac(SecretKeySpec key, byte[] content) {
        try {
            Mac mac = Mac.getInstance(ALGORITHM);
            mac.init(key);
            return mac.doFinal(content);
        } catch (GeneralSecurityException e) {
            // Every Java there is comes with it.
            throw new IllegalStateException(e);
        }
    }

    /** A key of its own for {@code purpose}, which tells nothing about {@code secret} or any other. */
    static byte[] derive(byte[] secret, String purpose) {
        return hmac(new SecretKeySpec(secret, ALGORITHM), ("wordbattle: " + purpose).getBytes(StandardCharsets.UTF_8));
    }
}
