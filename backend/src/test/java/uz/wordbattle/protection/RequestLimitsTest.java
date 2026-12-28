package uz.wordbattle.protection;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.io.OutputStream;
import java.net.Socket;
import java.net.SocketTimeoutException;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.resttestclient.TestRestTemplate;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.ResponseEntity;
import org.springframework.web.socket.WebSocketHttpHeaders;
import org.springframework.web.socket.WebSocketSession;
import org.springframework.web.socket.client.standard.StandardWebSocketClient;
import org.springframework.web.socket.handler.TextWebSocketHandler;
import tools.jackson.databind.ObjectMapper;

/** The allowances of an account and of an address, over a real port and with small numbers in them. */
@SpringBootTest(
        webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
        properties = {
            "server.request.header.forwarded.strategy=web-server",
            "wordbattle.protection.requests.per-account-per-second=1",
            "wordbattle.protection.requests.per-account-burst=5",
            "wordbattle.protection.requests.per-address-per-second=1",
            "wordbattle.protection.requests.per-address-burst=30",
            "wordbattle.protection.handshakes.per-account-per-minute=1",
            "wordbattle.protection.handshakes.per-account-burst=3",
            "wordbattle.protection.sign-in.google-burst=4",
            "wordbattle.protection.sign-in.google-per-minute=1",
            "wordbattle.protection.handshakes.token-in-query=false",
            "wordbattle.protection.requests.body-timeout=PT1S"
        })
@ExtendWith(OutputCaptureExtension.class)
class RequestLimitsTest {

    @LocalServerPort
    private int port;

    @Autowired
    private ObjectMapper mapper;

    private final TestRestTemplate rest = new TestRestTemplate();

    @Test
    void anAccountHasOneAllowanceHoweverManyAddressesItComesFrom() throws Exception {
        String token = signIn("203.0.113.1");
        for (int i = 0; i < 5; i++) assertThat(me(token, "203.0.113." + (10 + i)).getStatusCode().value()).isEqualTo(200);

        ResponseEntity<String> refused = me(token, "203.0.113.20");

        assertThat(refused.getStatusCode().value()).isEqualTo(429);
        assertThat(mapper.readTree(refused.getBody()).path("code").asText()).isEqualTo("too_many_requests");
        assertThat(refused.getHeaders().getFirst("Retry-After")).isEqualTo("1");
        // Somebody else at the same address is not the one who used it up.
        assertThat(me(signIn("203.0.113.2"), "203.0.113.20").getStatusCode().value()).isEqualTo(200);
    }

    @Test
    void anAddressHasOneWhoeverAsks(CapturedOutput output) {
        List<Integer> answers = new ArrayList<>();
        for (int i = 0; i < 60; i++) answers.add(get("/privacy", null, "203.0.113.50").getStatusCode().value());

        assertThat(answers.subList(0, 30)).containsOnly(200);
        assertThat(answers).filteredOn(answer -> answer == 429).hasSizeGreaterThan(20);
        // From the first refusal to the last it is one line, and says nothing of whose it is.
        assertThat(output).containsOnlyOnce("Request limit reached by one address").doesNotContain("203.0.113.50");
    }

    @Test
    void googleSignInsHaveAnAllowanceOfTheirOwn() {
        for (int i = 0; i < 4; i++) {
            assertThat(post("/api/auth/google", Map.of("idToken", "x"), "203.0.113.60").getStatusCode().value())
                    .isEqualTo(401);
        }
        assertThat(post("/api/auth/google", Map.of("idToken", "x"), "203.0.113.60").getStatusCode().value())
                .isEqualTo(429);
        // And do not use up the one for passwords.
        assertThat(post("/api/auth/login", Map.of("nickname", "x", "password", "y"), "203.0.113.60")
                        .getStatusCode()
                        .value())
                .isEqualTo(401);
    }

    @Test
    void aSocketIsNotOpenedOverAndOver() throws Exception {
        String token = signIn("203.0.113.3");
        for (int i = 0; i < 3; i++) connect(token, "").close();

        assertThatThrownBy(() -> connect(token, "")).hasStackTraceContaining("429");
        connect(signIn("203.0.113.4"), "").close();
    }

    @Test
    void theTokenInTheAddressCanBeSwitchedOff() throws Exception {
        String token = signIn("203.0.113.5");

        assertThatThrownBy(() -> connect(null, "?token=" + token)).isInstanceOf(Exception.class);
        connect(token, "").close();
    }

    /** Every byte in time, and the whole of it never: a thread was kept for as long as the caller liked. */
    @Test
    void aBodyThatTricklesInIsNotWaitedForForEver() throws Exception {
        try (Socket socket = new Socket("127.0.0.1", port)) {
            socket.setSoTimeout(100);
            OutputStream out = socket.getOutputStream();
            out.write(("POST /api/auth/login HTTP/1.1\r\nHost: localhost\r\nX-Forwarded-For: 203.0.113.70\r\n"
                            + "Content-Type: application/json\r\nContent-Length: 30000\r\n\r\n")
                    .getBytes(StandardCharsets.US_ASCII));
            byte[] answer = new byte[12];
            for (int i = 0; i < 50 && answer[0] == 0; i++) {
                out.write(' ');
                try {
                    answer = socket.getInputStream().readNBytes(12);
                } catch (SocketTimeoutException e) {
                    // Nothing yet.
                }
            }
            assertThat(new String(answer, StandardCharsets.US_ASCII)).isEqualTo("HTTP/1.1 408");
        }
    }

    // --------------------------------------------------------------- helpers

    private WebSocketSession connect(String token, String query) throws Exception {
        WebSocketHttpHeaders headers = new WebSocketHttpHeaders();
        if (token != null) headers.setBearerAuth(token);
        return new StandardWebSocketClient()
                .execute(new TextWebSocketHandler(), headers, URI.create("ws://localhost:" + port + "/ws" + query))
                .get(5, TimeUnit.SECONDS);
    }

    private String signIn(String address) throws Exception {
        return mapper.readTree(post("/api/auth/dev", Map.of("displayName", "Cheklov"), address).getBody())
                .get("token")
                .asText();
    }

    private ResponseEntity<String> me(String token, String address) {
        return get("/api/users/me", token, address);
    }

    private ResponseEntity<String> get(String path, String token, String address) {
        return exchange(HttpMethod.GET, path, null, token, address);
    }

    private ResponseEntity<String> post(String path, Object body, String address) {
        return exchange(HttpMethod.POST, path, body, null, address);
    }

    /** As a proxy on this machine would pass it on. */
    private ResponseEntity<String> exchange(HttpMethod method, String path, Object body, String token, String address) {
        HttpHeaders headers = new HttpHeaders();
        headers.set("X-Forwarded-For", address);
        if (token != null) headers.setBearerAuth(token);
        return rest.exchange("http://localhost:" + port + path, method, new HttpEntity<>(body, headers), String.class);
    }
}
