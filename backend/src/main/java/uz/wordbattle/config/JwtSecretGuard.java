package uz.wordbattle.config;

import java.util.Set;
import org.springframework.core.env.Environment;
import org.springframework.core.env.Profiles;
import org.springframework.stereotype.Component;

/**
 * Refuses the signing secrets that are written down in this repository, which
 * is public, on any server they were not written down for.
 *
 * <p>{@code application-dev.yml} carries one so that a laptop starts with nothing
 * filled in, and it is a perfectly good one by every rule {@link
 * uz.wordbattle.auth.JwtService} has: long, random enough to look at, and nobody's
 * placeholder. Copied into {@code JWT_SECRET} it would start a server on which
 * anybody can sign themselves in as anybody.
 */
@Component
public class JwtSecretGuard {

    private static final String DEVELOPMENT_PROFILE = "dev";

    /** From application-dev.yml. */
    private static final String DEVELOPMENT_SECRET = "local-dev-secret-that-is-at-least-32-bytes-long-for-hs256!";

    /** From the tests, which run without a profile and are what tells them from a server. */
    private static final Set<String> TEST_SECRETS = Set.of(
            "test-secret-that-is-long-enough-for-hs256-signing!!",
            "a-real-secret-of-at-least-32-bytes-length",
            "test-signing-secret-with-more-than-32-characters");

    public JwtSecretGuard(Environment environment, AppProperties props) {
        verify(
                props.jwt().secret(),
                environment.acceptsProfiles(Profiles.of(DEVELOPMENT_PROFILE)),
                environment.acceptsProfiles(Profiles.of(DatabasePasswordGuard.PRODUCTION_PROFILE)));
    }

    static void verify(String secret, boolean development, boolean production) {
        if (secret == null) return;
        String configured = secret.trim();
        boolean published = (configured.equals(DEVELOPMENT_SECRET) && (production || !development))
                || (production && TEST_SECRETS.contains(configured));
        if (published) {
            throw new IllegalStateException(
                    "JWT_SECRET ochiq repozitoriyda yozilgan qiymat — uni bilgan odam istalgan akkauntga token yasay "
                            + "oladi. Yangisini bering:  openssl rand -base64 48");
        }
    }
}
