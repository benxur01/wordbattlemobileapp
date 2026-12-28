package uz.wordbattle.admin;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.BDDMockito.given;
import static org.mockito.Mockito.mock;

import java.time.Duration;
import java.util.Optional;
import org.junit.jupiter.api.Test;
import uz.wordbattle.auth.AdminPasses;
import uz.wordbattle.auth.DeviceTokens;
import uz.wordbattle.auth.JwtService;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.config.BuiltInDefaults;
import uz.wordbattle.config.SecurityConfig;

/**
 * What the server on Spring Boot 3.5 has handed out, or put in its database, is
 * still good: nobody is to be signed out, or locked out, by an update. All of it
 * was made by that server's own classes, with a secret that is for this test alone.
 */
class MadeByTheServerBeforeTest {

    private static final long PLAYER = 42;
    private static final Duration A_CENTURY = Duration.ofDays(36_500);

    private static final String SESSION =
            "eyJhbGciOiJIUzM4NCJ9.eyJzdWIiOiI0MiIsImdlbiI6MywiaXNzIjoid29yZGJhdHRsZSIsImlhdCI6MTc5ODQ2MzE4OSwiZXhwIjo0OTUyMDYzMTg5fQ.DB3KaEo5Ighz15IEHOAv6Xo8LDr4GTbTo6Eh4842448ONXNr-Gb_Hbh7-b8YTg4U";

    private static final String PHONE =
            "wbd1.AAAAAAAAACoAAAAAAAAAAwAAAABrMl7V7444HwBxchl1OI5Saj9kvFmVizLcinRQqdmb9R05znr-SAkTQeCzC6mX1F-txlGp";

    private static final String PASS =
            "wba1.AAAAAAAAACoAAAAAAAAAAwAAAYvP5WgAAAABorzCcpB6Pf8SUDsGyGR_Hi-7r5rwVXyVmMNRuk5JoMk5jONhcg";

    private static final String SEALED =
            "EuWDVcr7YHmRE9XO23VpkM58YDoDK6dfDLa8NE8kXcmqVkLk5otGsWfKOxnLdtSz";

    private static final String PASSWORD =
            "$2a$10$orSIpEEzjmOFQz47XZxTXuU7.zPIVKJLOyJRzcCg4Epn5WpChkgne";


    private final AppProperties props = mock(AppProperties.class);

    private JwtService jwt() {
        given(props.jwt()).willReturn(
                new AppProperties.Jwt("a-secret-for-this-test-and-nothing-else-0123456789", A_CENTURY, "wordbattle"));
        given(props.admin()).willReturn(new AppProperties.Admin("", false, true, "", A_CENTURY, A_CENTURY));
        AppProperties.Protection defaults = BuiltInDefaults.protection();
        given(props.protection()).willReturn(new AppProperties.Protection(
                defaults.requests(), defaults.handshakes(),
                new AppProperties.Protection.SignIn(10, Duration.ofMinutes(15), A_CENTURY, 200, 120, 300),
                defaults.mail(), defaults.play(), defaults.pace()));
        return new JwtService(props, userId -> Optional.of(3L));
    }

    @Test
    void aSession() {
        assertThat(jwt().userIdFrom(SESSION)).contains(PLAYER);
    }

    @Test
    void aPhone() {
        DeviceTokens devices = new DeviceTokens(jwt(), props, userId -> Optional.of(3L));

        assertThat(devices.read(PHONE)).map(DeviceTokens.Device::userId).contains(PLAYER);
    }

    @Test
    void aPassOfThePanel() {
        AdminPasses passes = new AdminPasses(jwt(), props, userId -> Optional.of(3L));

        assertThat(passes.opens(PASS, PLAYER, 1_700_000_000_000L)).isTrue();
    }

    @Test
    void theSecretOfAnAuthenticator() {
        assertThat(new SealedSecrets(jwt()).open(PLAYER, SEALED)).asString().isEqualTo("twenty bytes of it!!");
    }

    @Test
    void aPassword() {
        var encoder = new SecurityConfig(null, null, null, null, null, null, null, null).passwordEncoder();

        assertThat(encoder.matches("sinov-parol-1", PASSWORD)).isTrue();
        assertThat(encoder.matches("sinov-parol-2", PASSWORD)).isFalse();
    }
}
