package uz.wordbattle.protection;

import static org.assertj.core.api.Assertions.assertThat;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.io.ByteArrayInputStream;
import java.io.InputStream;
import java.net.Socket;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpRequest.BodyPublisher;
import java.net.http.HttpRequest.BodyPublishers;
import java.net.http.HttpResponse;
import java.net.http.HttpResponse.BodyHandlers;
import java.nio.charset.Charset;
import java.nio.charset.StandardCharsets;
import java.util.List;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.jdbc.core.JdbcTemplate;

/**
 * Requests no app sends, against a real port: too long, too deep, or with
 * something in them no database takes. Whatever they are, the answer is the
 * caller's mistake and never the server's — a 500 is a page of the log, and
 * these can be sent all day.
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@ExtendWith(OutputCaptureExtension.class)
class HostileRequestsTest {

    private static final int LIMIT = 32 * 1024;

    @LocalServerPort
    private int port;

    @Autowired
    private ObjectMapper mapper;

    @Autowired
    private JdbcTemplate jdbc;

    private final HttpClient http = HttpClient.newHttpClient();
    private String token;

    @BeforeEach
    void signIn() throws Exception {
        token = json(send("POST", "/api/auth/dev", json("{\"displayName\":\"Hujumchi\"}"), null)).get("token").asText();
    }

    // ------------------------------------------------------------- how much

    @ParameterizedTest
    @ValueSource(strings = {"/api/auth/google", "/api/auth/dev", "/api/auth/login", "/api/friends/requests"})
    void aBodyThatIsTooLongIsRefused(String path) throws Exception {
        HttpResponse<String> refused = send("POST", path, BodyPublishers.ofString(padded(LIMIT + 1)), token);

        assertThat(refused.statusCode()).isEqualTo(413);
        assertThat(json(refused).get("code").asText()).isEqualTo("payload_too_large");
    }

    /** One that is as long as it may be is only wrong in what it says. */
    @Test
    void aBodyWithinTheLimitIsRead() throws Exception {
        assertThat(send("POST", "/api/auth/dev", BodyPublishers.ofString(padded(LIMIT)), null).statusCode())
                .isEqualTo(200);
    }

    /** With no length given there is nothing to refuse beforehand: it is counted on its way in. */
    @Test
    void aBodyInChunksIsCounted() throws Exception {
        for (String path : List.of("/api/auth/google", "/api/auth/dev", "/api/auth/login")) {
            HttpResponse<String> refused = send("POST", path, chunked(padded(LIMIT + 1)), null);
            assertThat(refused.statusCode()).as(path).isEqualTo(413);
            assertThat(json(refused).get("code").asText()).isEqualTo("payload_too_large");
        }
        assertThat(send("POST", "/api/auth/dev", chunked("{\"displayName\":\"Bo'laklab\"}"), null).statusCode())
                .isEqualTo(200);
    }

    /** The answer comes to the header, before a byte of the twenty megabytes it promises. */
    @Test
    void nothingOfARefusedBodyIsWaitedFor() throws Exception {
        try (Socket socket = new Socket("127.0.0.1", port)) {
            socket.setSoTimeout(5000);
            socket.getOutputStream()
                    .write(("POST /api/auth/google HTTP/1.1\r\nHost: localhost\r\n"
                                    + "Content-Type: application/json\r\nContent-Length: 20971520\r\n\r\n")
                            .getBytes(StandardCharsets.US_ASCII));
            InputStream in = socket.getInputStream();
            assertThat(new String(in.readNBytes(12), StandardCharsets.US_ASCII)).isEqualTo("HTTP/1.1 413");
        }
    }

    @Test
    void jsonMayNotBeEndlesslyDeepOrLong() throws Exception {
        String deep = "{\"displayName\":\"a\",\"x\":" + "[".repeat(200) + "]".repeat(200) + "}";
        assertRefused(send("POST", "/api/auth/dev", json(deep), null));
        String longText = "{\"displayName\":\"" + "a".repeat(20_000) + "\"}";
        assertRefused(send("POST", "/api/auth/dev", json(longText), null));
        String longNumber = "{\"userId\":" + "9".repeat(2000) + "}";
        assertRefused(send("POST", "/api/friends/requests", json(longNumber), token));
    }

    // -------------------------------------------------------------- what in it

    /**
     * PostgreSQL has no zero character in any text, and answered each of these
     * with an exception: a 500, and thirty-five kilobytes in the log.
     */
    @Test
    void aZeroCharacterIsRefusedWhereverItIs(CapturedOutput output) throws Exception {
        assertRefused(send("PUT", "/api/users/me/city", json("{\"city\":\"Tosh\\u0000kent\"}"), token));
        assertRefused(send("PUT", "/api/users/me/city", json("{\"ci\\u0000ty\":\"Toshkent\"}"), token));
        assertRefused(send("PUT", "/api/users/me/city", json("{\"city\":\"a\",\"b\":{\"c\":[\"\\u0000\"]}}"), token));
        assertRefused(send("POST", "/api/tournaments", json("{\"name\":\"a\\u0000b\",\"size\":4}"), token));
        assertRefused(send("POST", "/api/auth/login", json("{\"nickname\":\"a\\u0000b\",\"password\":\"c\"}"), null));
        assertRefused(send("POST", "/api/auth/dev", json("{\"displayName\":\"a\\u0000b\"}"), null));

        assertRefused(send("GET", "/api/users/search?q=a%00b", null, token));
        assertRefused(send("GET", "/api/users/nickname/check?value=%00", null, token));
        assertRefused(send("GET", "/api/users/search?q%00=a", null, token));
        assertRefused(send("DELETE", "/api/users/me/favorites/a%00b", null, token));

        HttpRequest form = HttpRequest.newBuilder(uri("/api/users/me/city"))
                .header("Authorization", "Bearer " + token)
                .header("Content-Type", "application/x-www-form-urlencoded")
                .PUT(BodyPublishers.ofString("city=a%00b"))
                .build();
        assertThat(http.send(form, BodyHandlers.ofString()).statusCode()).isEqualTo(415);

        assertThat(output).doesNotContain("Unhandled exception");
        assertThat(jdbc.queryForObject("select count(*) from users where display_name like 'a%b'", Long.class)).isZero();
    }

    /** In another charset the same escape is other bytes, and a check that read them as UTF-8 saw none. */
    @Test
    void norIsItLetThroughInAnotherCharset() throws Exception {
        String body = "{\"city\":\"a\\u0000b\"}";
        for (String charset : List.of("UTF-16BE", "UTF-32LE", "IBM1047")) {
            HttpRequest request = HttpRequest.newBuilder(uri("/api/users/me/city"))
                    .header("Authorization", "Bearer " + token)
                    .header("Content-Type", "application/json;charset=" + charset)
                    .PUT(BodyPublishers.ofByteArray(body.getBytes(Charset.forName(charset))))
                    .build();
            assertThat(http.send(request, BodyHandlers.ofString()).statusCode()).as(charset).isIn(400, 415);
        }
        assertThat(json(send("GET", "/api/users/me", null, token)).path("city").asText(null)).isNull();
    }

    @Test
    void halfACharacterIsNoTextEither() throws Exception {
        assertRefused(send("PUT", "/api/users/me/city", json("{\"city\":\"a\\ud83d\"}"), token));
        assertRefused(send("PUT", "/api/users/me/city", json("{\"city\":\"\\ude00a\"}"), token));

        HttpResponse<String> whole =
                send("PUT", "/api/users/me/city", json("{\"city\":\"\\ud83d\\ude00\"}"), token);
        assertThat(whole.statusCode()).isEqualTo(200);
        assertThat(json(whole).get("city").asText()).isEqualTo("😀");
    }

    /** The letter on the avatar was the first of Java's halves of it, which no answer could be written with. */
    @Test
    void aNameThatBeginsWithAnEmojiCanBeShown() throws Exception {
        HttpResponse<String> signedIn =
                send("POST", "/api/auth/dev", json("{\"displayName\":\"😀 Aziza\"}"), null);

        assertThat(signedIn.statusCode()).isEqualTo(200);
        assertThat(json(signedIn).path("user").path("initial").asText()).isEqualTo("😀");
    }

    // ------------------------------------------------------------ numbers and letters

    @ParameterizedTest
    @ValueSource(
            strings = {
                "/api/tournaments?page=2147483647&size=100",
                "/api/tournaments?page=-2147483648&size=-1",
                "/api/users/search?q=a&limit=2147483647",
                "/api/matches?limit=-2147483648",
                "/api/leaderboard/global?limit=2147483647",
                "/api/practice/hints?letter=a&limit=-1&minLength=2147483647",
                "/api/practice/drills?offset=2147483647",
                "/api/practice/check?word=xenon&requiredLetter=%01"
            })
    void aNumberOutOfRangeIsBroughtIntoIt(String path) throws Exception {
        assertThat(send("GET", path, null, token).statusCode()).isEqualTo(200);
    }

    @ParameterizedTest
    @ValueSource(
            strings = {
                "/api/practice/hints?letter=%01",
                "/api/practice/drills/%01",
                "/api/tournaments?page=99999999999",
                "/api/matches/99999999999999999999"
            })
    void whatMakesNoSenseIsTheCallersMistake(String path) throws Exception {
        assertRefused(send("GET", path, null, token));
    }

    // --------------------------------------------------------------- helpers

    private void assertRefused(HttpResponse<String> response) throws Exception {
        assertThat(response.statusCode()).as("%s → %s", response.uri(), response.body()).isEqualTo(400);
    }

    private static String padded(int length) {
        String start = "{\"displayName\":\"Uzun\"";
        return start + " ".repeat(length - start.length() - 1) + "}";
    }

    private static BodyPublisher json(String body) {
        return BodyPublishers.ofString(body);
    }

    private static BodyPublisher chunked(String body) {
        return BodyPublishers.ofInputStream(() -> new ByteArrayInputStream(body.getBytes(StandardCharsets.UTF_8)));
    }

    private JsonNode json(HttpResponse<String> response) throws Exception {
        return mapper.readTree(response.body());
    }

    private URI uri(String path) {
        return URI.create("http://localhost:" + port + path);
    }

    private HttpResponse<String> send(String method, String path, BodyPublisher body, String token) throws Exception {
        HttpRequest.Builder request = HttpRequest.newBuilder(uri(path))
                .version(HttpClient.Version.HTTP_1_1)
                .method(method, body == null ? BodyPublishers.noBody() : body);
        if (body != null) request.header("Content-Type", "application/json");
        if (token != null) request.header("Authorization", "Bearer " + token);
        return http.send(request.build(), BodyHandlers.ofString());
    }
}
