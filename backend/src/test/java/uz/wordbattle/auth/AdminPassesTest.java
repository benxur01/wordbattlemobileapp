package uz.wordbattle.auth;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.BDDMockito.given;
import static org.mockito.Mockito.mock;

import java.time.Duration;
import java.time.Instant;
import java.util.Base64;
import java.util.List;
import java.util.Optional;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.user.User;

class AdminPassesTest {

    private static final String SECRET = "a-real-secret-of-at-least-32-bytes-length";
    private static final Instant NOW = Instant.parse("2026-12-28T10:00:00Z");

    private final AtomicReference<Long> generation = new AtomicReference<>(3L);
    private final AdminPasses passes = passes(SECRET);

    private AppProperties props(String secret) {
        AppProperties props = mock(AppProperties.class);
        given(props.jwt()).willReturn(new AppProperties.Jwt(secret, Duration.ofDays(30), "wordbattle"));
        given(props.admin()).willReturn(
                new AppProperties.Admin("", false, true, "", Duration.ofHours(12), Duration.ofHours(1)));
        given(props.protection()).willReturn(new AppProperties.Protection(
                null, null,
                new AppProperties.Protection.SignIn(10, Duration.ofMinutes(15), Duration.ofDays(180), 200, 120, 300),
                null, null, null));
        return props;
    }

    private JwtService jwt(String secret) {
        return new JwtService(props(secret), userId -> Optional.ofNullable(generation.get()));
    }

    private AdminPasses passes(String secret) {
        return new AdminPasses(jwt(secret), props(secret), userId -> Optional.ofNullable(generation.get()));
    }

    private String pass() {
        return passes.issue(42, 7, NOW).token();
    }

    @Test
    void opensForTheAccountAndTheAuthenticatorItWasGivenFor() {
        String pass = pass();
        assertThat(passes.opens(pass, 42, 7, NOW)).isTrue();
        assertThat(passes.opens(pass, 43, 7, NOW)).as("somebody else's").isFalse();
        assertThat(passes.opens(pass, 42, 8, NOW)).as("of an app that was replaced").isFalse();
        assertThat(passes(SECRET + "!").opens(pass, 42, 7, NOW)).as("on another server").isFalse();
    }

    @Test
    void endsWithTheSessionsOfTheAccount() {
        String pass = pass();
        generation.set(4L);
        assertThat(passes.opens(pass, 42, 7, NOW)).isFalse();
        // Banned or deleted, the account has none.
        generation.set(null);
        assertThat(passes.opens(pass, 42, 7, NOW)).isFalse();
        assertThat(passes.opens(pass(), 42, 7, NOW)).as("nor is one given to it").isFalse();
    }

    @Test
    void lastsAnHourUnusedAndTwelveAtMost() {
        String unused = pass();
        assertThat(passes.opens(unused, 42, 7, NOW.plus(Duration.ofMinutes(60)))).isFalse();

        Instant later = NOW.plusSeconds(1);
        AdminPasses.Pass used = passes.issue(42, 7, later);
        assertThat(used.expiresAt()).isEqualTo(later.plus(Duration.ofHours(12)));
        for (int minutes = 0; minutes < 12 * 60; minutes += 59) {
            assertThat(passes.opens(used.token(), 42, 7, later.plus(Duration.ofMinutes(minutes)))).isTrue();
        }
        assertThat(passes.opens(used.token(), 42, 7, later.plus(Duration.ofHours(12)))).isFalse();
        // What was not good does not begin the hour again.
        assertThat(passes.opens(unused, 42, 7, NOW.plus(Duration.ofMinutes(61)))).isFalse();
    }

    @Test
    void isRefusedWithAnyBitOfItChanged() {
        byte[] signed = Base64.getUrlDecoder().decode(pass().substring("wba1.".length()));
        for (int i = 0; i < signed.length; i++) {
            byte[] changed = signed.clone();
            changed[i] ^= 1;
            String forged = "wba1." + Base64.getUrlEncoder().withoutPadding().encodeToString(changed);
            assertThat(passes.opens(forged, 42, 7, NOW)).as("byte %d", i).isFalse();
        }
        String pass = pass();
        for (String bad : List.of("", " ", "wba1.", pass + "A", pass.substring(1), pass.substring(0, pass.length() - 1),
                pass.replace("wba1.", "wbd1."), "wba1." + "!".repeat(86), "x".repeat(100_000))) {
            assertThat(passes.opens(bad, 42, 7, NOW)).isFalse();
        }
        assertThat(passes.opens(null, 42, 7, NOW)).isFalse();
    }

    /** Signed with one secret, and yet none of the three is any of the others. */
    @Test
    void neitherSessionNorDeviceTokenNorPassIsAnother() {
        User user = mock(User.class);
        given(user.getId()).willReturn(42L);
        given(user.getTokenGeneration()).willReturn(3L);
        JwtService jwt = jwt(SECRET);
        DeviceTokens devices = new DeviceTokens(jwt, props(SECRET), userId -> Optional.ofNullable(generation.get()));
        String session = jwt.issue(42L, 3);
        String device = devices.issue(user);
        String pass = pass();

        for (String other : List.of(session, device, "wba1." + device.substring("wbd1.".length()))) {
            assertThat(passes.opens(other, 42, 7, NOW)).isFalse();
        }
        for (String prefix : List.of("wba1.", "wbd1.")) {
            assertThat(devices.read(prefix + pass.substring("wba1.".length()))).isEmpty();
        }
        assertThat(jwt.userIdFrom(pass)).isEmpty();
        assertThat(jwt.userIdFrom(device)).isEmpty();
        assertThat(jwt.userIdFrom(session)).contains(42L);
        assertThat(jwt.keyFor("admin pass"))
                .isNotEqualTo(jwt.keyFor("device token"))
                .isNotEqualTo(jwt.keyFor("second factor secret"));
    }
}
