package uz.wordbattle.auth;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.BDDMockito.given;
import static org.mockito.Mockito.mock;

import java.time.Duration;
import java.util.Base64;
import java.util.List;
import java.util.Optional;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.user.User;

class DeviceTokensTest {

    private static final String SECRET = "a-real-secret-of-at-least-32-bytes-length";

    private final AtomicReference<Long> generation = new AtomicReference<>(3L);

    private JwtService jwt(String secret) {
        AppProperties props = mock(AppProperties.class);
        given(props.jwt()).willReturn(new AppProperties.Jwt(secret, Duration.ofDays(30), "wordbattle"));
        return new JwtService(props, userId -> Optional.ofNullable(generation.get()));
    }

    private DeviceTokens tokens(String secret, Duration lifetime) {
        AppProperties props = mock(AppProperties.class);
        given(props.protection()).willReturn(new AppProperties.Protection(
                null, null,
                new AppProperties.Protection.SignIn(10, Duration.ofMinutes(15), lifetime, 200, 120, 300),
                null, null, null));
        return new DeviceTokens(jwt(secret), props, userId -> Optional.ofNullable(generation.get()));
    }

    private DeviceTokens tokens() {
        return tokens(SECRET, Duration.ofDays(180));
    }

    private User account(long id) {
        User user = mock(User.class);
        given(user.getId()).willReturn(id);
        given(user.getTokenGeneration()).willReturn(3L);
        return user;
    }

    @Test
    void namesTheAccountAndADeviceOfItsOwn() {
        DeviceTokens.Device one = tokens().read(tokens().issue(account(42))).orElseThrow();
        DeviceTokens.Device two = tokens().read(tokens().issue(account(42))).orElseThrow();

        assertThat(one.userId()).isEqualTo(42);
        assertThat(two.userId()).isEqualTo(42);
        assertThat(one.id()).hasSize(32).isNotEqualTo(two.id());
    }

    @Test
    void isRefusedWithAnyBitOfItChanged() {
        String token = tokens().issue(account(42));
        byte[] signed = Base64.getUrlDecoder().decode(token.substring("wbd1.".length()));
        for (int i = 0; i < signed.length; i++) {
            byte[] changed = signed.clone();
            changed[i] ^= 1;
            String forged = "wbd1." + Base64.getUrlEncoder().withoutPadding().encodeToString(changed);
            assertThat(tokens().read(forged)).as("byte %d", i).isEmpty();
        }
    }

    @Test
    void isRefusedWhenItIsNoneAtAll() {
        String token = tokens().issue(account(42));
        for (String bad : List.of("", " ", "wbd1.", token + "A", token.substring(1), token.substring(0, token.length() - 1),
                token.replace("wbd1.", "wbd2."), "wbd1." + "!".repeat(96), "x".repeat(100_000))) {
            assertThat(tokens().read(bad)).isEmpty();
        }
        assertThat(tokens().read(null)).isEmpty();
    }

    @Test
    void isRefusedOnceItIsTooOldOrSignedWithAnotherSecret() {
        String token = tokens().issue(account(42));

        assertThat(tokens(SECRET, Duration.ZERO).read(token)).isEmpty();
        assertThat(tokens("another-secret-of-at-least-32-bytes-length", Duration.ofDays(180)).read(token)).isEmpty();
        assertThat(tokens().read(token)).isPresent();
    }

    @Test
    void endsWithTheGenerationItWasMadeUnderAndWithTheAccount() {
        String token = tokens().issue(account(42));
        generation.set(4L);
        assertThat(tokens().read(token)).isEmpty();
        generation.set(null);
        assertThat(tokens().read(token)).isEmpty();
    }

    /** A fresh id would be a fresh allowance to guess with. */
    @Test
    void isRenewedForTheSameDevice() {
        DeviceTokens.Device device = tokens().read(tokens().issue(account(42))).orElseThrow();
        generation.set(4L);

        String renewed = tokens().renew(device).orElseThrow();

        assertThat(tokens().read(renewed)).contains(device);
        generation.set(null);
        assertThat(tokens().renew(device)).isEmpty();
    }

    @Test
    void isNoSessionAndNoSessionIsOne() {
        JwtService jwt = jwt(SECRET);
        String session = jwt.issue(42L, 3);
        String device = tokens().issue(account(42));

        assertThat(jwt.userIdFrom(session)).contains(42L);
        assertThat(jwt.userIdFrom(device)).isEmpty();
        assertThat(jwt.userIdFrom(device.substring("wbd1.".length()))).isEmpty();
        assertThat(tokens().read(session)).isEmpty();
        assertThat(jwt.keyFor("device token")).isNotEqualTo(SECRET.getBytes());
    }
}
