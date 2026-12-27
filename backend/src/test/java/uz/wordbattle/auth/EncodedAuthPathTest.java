package uz.wordbattle.auth;

import static org.assertj.core.api.Assertions.assertThat;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.util.Map;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.test.util.ReflectionTestUtils;
import uz.wordbattle.config.AppProperties;

/**
 * Percent-encoding a letter of a guarded path, against the real server: Tomcat,
 * Spring Security's firewall and the dispatcher all get a say in what such a
 * request turns into, and a mock request passes through none of them.
 *
 * <p>Before the limiter read the path the way the dispatcher does, {@code
 * /api/auth/log%69n} was {@code /api/auth/login} to the controller and an
 * unknown path to the limiter — as many password guesses as anyone cared to
 * send, from one address.
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class EncodedAuthPathTest {

    private static final String LOGIN = "/api/auth/login";

    @LocalServerPort
    private int port;

    @Autowired
    private AuthRateLimiter limiter;

    @Autowired
    private AppProperties props;

    @Autowired
    private ObjectMapper mapper;

    private final HttpClient http = HttpClient.newHttpClient();

    /**
     * The other classes on this context sign in from the same address, so an
     * empty bucket must neither reach this one nor be left behind by it.
     */
    @BeforeEach
    @AfterEach
    void forgetEveryAddress() {
        Object guesses = ReflectionTestUtils.getField(limiter, "guesses");
        ((Map<?, ?>) ReflectionTestUtils.getField(guesses, "buckets")).clear();
    }

    @ParameterizedTest
    @CsvSource({
        "/api/auth/login,                   /api/auth/log%69n",
        "/api/auth/register,                /api/auth/%72egister",
        "/api/auth/password-reset/request,  /api/auth/password%2Dreset/request",
        "/api/auth/password-reset/complete, /api/auth/password-reset/%63omplete"
    })
    void anEncodedSpellingIsRoutedAndCounted(String plain, String encoded) throws Exception {
        // The same answer from both, and not a 404: one route, two spellings.
        HttpResponse<String> expected = post(plain);
        HttpResponse<String> routed = post(encoded);
        assertThat(routed.statusCode()).isEqualTo(expected.statusCode()).isIn(200, 400);

        spendTheAllowance();

        HttpResponse<String> refused = post(encoded);
        assertThat(refused.statusCode()).isEqualTo(429);
        JsonNode body = mapper.readTree(refused.body());
        assertThat(body.get("code").asText()).isEqualTo("too_many_attempts");
    }

    /** Plain sign-ins until one is refused; an empty body is turned away before any password is hashed. */
    private void spendTheAllowance() throws Exception {
        for (int i = 0; i <= props.auth().attemptBurst() + 5; i++) {
            if (post(LOGIN).statusCode() == 429) return;
        }
        throw new AssertionError("the plain path was never limited");
    }

    /** {@code URI.create} sends the path exactly as written, escapes and all. */
    private HttpResponse<String> post(String path) throws Exception {
        HttpRequest request = HttpRequest.newBuilder(URI.create("http://localhost:" + port + path))
                .header("Content-Type", "application/json")
                .POST(HttpRequest.BodyPublishers.ofString("{}"))
                .build();
        return http.send(request, HttpResponse.BodyHandlers.ofString());
    }
}
