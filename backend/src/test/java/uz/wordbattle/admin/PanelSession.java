package uz.wordbattle.admin;

import java.security.SecureRandom;
import java.time.Instant;
import org.springframework.http.HttpHeaders;
import org.springframework.stereotype.Component;
import uz.wordbattle.auth.AdminPasses;
import uz.wordbattle.auth.JwtService;
import uz.wordbattle.user.UserRepository;

/**
 * An administrator who has been through the second factor, for the tests that are
 * about what lies behind it. The panel's routes are as closed in them as they are
 * on the server, and are opened with a pass the server itself has made.
 *
 * <p>The authenticator it is for is put straight into the database, so that the
 * audit log of such a test holds what the test did. How one is really set up is
 * {@code AdminSecondFactorTest}'s.
 */
@Component
public class PanelSession {

    private final JwtService jwt;
    private final SealedSecrets sealed;
    private final AdminSecondFactorRepository factors;
    private final AdminPasses passes;
    private final UserRepository users;

    PanelSession(
            JwtService jwt,
            SealedSecrets sealed,
            AdminSecondFactorRepository factors,
            AdminPasses passes,
            UserRepository users) {
        this.jwt = jwt;
        this.sealed = sealed;
        this.factors = factors;
        this.passes = passes;
        this.users = users;
    }

    /**
     * What is sent by whoever is signed in with {@code session}: beside it, if they
     * are an administrator, a pass of the same account. A player has no way to one,
     * and neither has a session that is over.
     */
    public HttpHeaders of(String session) {
        HttpHeaders headers = new HttpHeaders();
        headers.setBearerAuth(session);
        jwt.userIdFrom(session)
                .filter(users::isAdmin)
                .ifPresent(userId -> headers.set(AdminAuthFilter.PASS_HEADER, passFor(userId)));
        return headers;
    }

    private String passFor(long userId) {
        if (factors.confirmedAt(userId).isEmpty()) {
            AdminSecondFactor factor = new AdminSecondFactor(userId);
            factor.propose(sealed.seal(userId, Totp.newSecret(new SecureRandom())), Instant.now());
            factor.confirm(0, Instant.now());
            factors.save(factor);
        }
        return passes.issue(userId, factors.confirmedAt(userId).orElseThrow().toEpochMilli()).token();
    }

    /** What an app that was given {@code secret} shows, {@code steps} of thirty seconds from now. */
    static String codeOf(String secret, long steps) {
        return Totp.codeAt(bytesOf(secret), Totp.stepAt(Instant.now()) + steps);
    }

    /** As an app reads what is typed into it. */
    static byte[] bytesOf(String secret) {
        String letters = secret.replace(" ", "");
        byte[] bytes = new byte[letters.length() * 5 / 8];
        long buffer = 0;
        int bits = 0;
        int length = 0;
        for (char letter : letters.toCharArray()) {
            buffer = buffer << 5 | "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".indexOf(letter);
            bits += 5;
            if (bits >= 8) {
                bits -= 8;
                bytes[length++] = (byte) (buffer >> bits);
            }
        }
        return bytes;
    }
}
