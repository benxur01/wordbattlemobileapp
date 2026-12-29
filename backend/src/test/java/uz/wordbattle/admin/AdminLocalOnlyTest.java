package uz.wordbattle.admin;

import static org.assertj.core.api.Assertions.assertThat;

import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpRequest.BodyPublishers;
import java.net.http.HttpResponse;
import java.net.http.HttpResponse.BodyHandlers;
import java.util.Map;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.TestInstance;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.mock.web.MockHttpServletRequest;
import tools.jackson.databind.ObjectMapper;

/**
 * The panel kept to the machine it runs on, with a tunnel on that same machine
 * bringing in the rest of the world. Every request here is an administrator's,
 * and comes over the loopback, as a tunnel's do.
 */
@SpringBootTest(
        webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
        properties = {"wordbattle.admin.local-only=true", "server.request.header.forwarded.strategy=web-server"})
@TestInstance(TestInstance.Lifecycle.PER_CLASS)
class AdminLocalOnlyTest {

    private static final String METRICS = "/api/admin/metrics";

    @LocalServerPort
    private int port;

    @Autowired
    private ObjectMapper mapper;

    @Autowired
    private JdbcTemplate jdbc;

    @Autowired
    private PanelSession panel;

    private final HttpClient http = HttpClient.newHttpClient();
    private String token;

    private String admin() throws Exception {
        if (token != null) return token;
        var signedIn = mapper.readTree(http.send(
                        HttpRequest.newBuilder(URI.create("http://localhost:" + port + "/api/auth/dev"))
                                .header("Content-Type", "application/json")
                                .POST(BodyPublishers.ofString("{\"displayName\":\"Admin\"}"))
                                .build(),
                        BodyHandlers.ofString())
                .body());
        jdbc.update("update users set is_admin = true where id = ?", signedIn.path("user").path("id").asLong());
        return token = signedIn.get("token").asText();
    }

    private HttpResponse<String> ask(String host, String path, Map<String, String> headers) throws Exception {
        HttpRequest.Builder request = HttpRequest.newBuilder(URI.create("http://" + host + ":" + port + path));
        panel.of(admin()).toSingleValueMap().forEach(request::header);
        headers.forEach(request::header);
        return http.send(request.build(), BodyHandlers.ofString());
    }

    @Test
    void theMachineItselfIsLetIn() throws Exception {
        assertThat(ask("localhost", METRICS, Map.of()).statusCode()).isEqualTo(200);
        assertThat(ask("127.0.0.1", METRICS, Map.of("Origin", "http://localhost:5000")).statusCode()).isEqualTo(200);
    }

    @ParameterizedTest
    @ValueSource(
            strings = {
                "X-Forwarded-For: 203.0.113.7",
                // What the caller says of themselves can only make it worse.
                "X-Forwarded-For: 127.0.0.1",
                "X-Forwarded-For: ",
                "X-Forwarded-Proto: https",
                "x-forwarded-host: localhost",
                "Forwarded: for=127.0.0.1",
                "X-Real-IP: 127.0.0.1",
                "CF-Connecting-IP: 127.0.0.1",
                "Cf-Ray: 8f0-FRA",
                "CDN-Loop: cloudflare",
                "True-Client-IP: ::1",
                "Via: 1.1 localhost"
            })
    void whateverWasPassedOnIsNot(String header) throws Exception {
        String[] parts = header.split(": ?", 2);

        HttpResponse<String> refused = ask("localhost", METRICS, Map.of(parts[0], parts[1]));

        assertThat(refused.statusCode()).isEqualTo(403);
        assertThat(mapper.readTree(refused.body()).path("code").asText()).isEqualTo("admin_local_only");
    }

    /**
     * As a request reaches a server on Render, with a caller who claims to be on
     * the machine: Cloudflare's edge first, then a proxy with a private address.
     * Any one of it is enough, and the last two are there without a header.
     */
    @Test
    void norIsWhatComesThroughRender() throws Exception {
        for (String header : new String[] {
            "X-Forwarded-For", "X-Forwarded-Proto", "CF-Connecting-IP", "CF-Ray", "CF-Visitor", "CDN-Loop", "True-Client-IP"
        }) {
            assertThat(ask("localhost", METRICS, Map.of(header, "127.0.0.1")).statusCode()).as(header).isEqualTo(403);
        }
        assertThat(LocalRequests.looksLocal(request("127.0.0.1", "wordbattle.onrender.com"))).isFalse();
        assertThat(LocalRequests.looksLocal(request("10.226.14.3", "localhost"))).isFalse();
    }

    /** Spelled so that the filter does not know it for the panel, it is a path nobody is an admin on. */
    @Test
    void anotherSpellingOpensNothing() throws Exception {
        for (String path : new String[] {"/api/%61dmin/metrics", "/%61pi/admin/metrics", "/api/admi%6E/metrics"}) {
            assertThat(ask("localhost", path, Map.of("CF-Ray", "1")).statusCode()).as(path).isIn(400, 403);
        }
    }

    @Test
    void theRestOfTheApiIsForEverybody() throws Exception {
        assertThat(ask("localhost", "/api/users/me", Map.of("CF-Ray", "1")).statusCode()).isEqualTo(200);
    }

    @Test
    void norIsAnotherNameOrAnotherMachine() {
        assertThat(LocalRequests.looksLocal(request("127.0.0.1", "localhost"))).isTrue();
        assertThat(LocalRequests.looksLocal(request("::1", "localhost"))).isTrue();
        assertThat(LocalRequests.looksLocal(request("0:0:0:0:0:0:0:1", "[::1]"))).isTrue();
        // A site whose name was made to point here, open in the operator's own browser.
        assertThat(LocalRequests.looksLocal(request("127.0.0.1", "wordbattle.example"))).isFalse();
        assertThat(LocalRequests.looksLocal(request("192.168.1.7", "localhost"))).isFalse();
        assertThat(LocalRequests.looksLocal(request("localhost", "localhost"))).isFalse();
        assertThat(LocalRequests.looksLocal(request(null, "localhost"))).isFalse();
        // Not looked at by the valve at all, it is nobody's word that it is one.
        assertThat(LocalRequests.isLocal(request("127.0.0.1", "localhost"))).isFalse();
    }

    private static MockHttpServletRequest request(String peer, String host) {
        MockHttpServletRequest request = new MockHttpServletRequest("GET", METRICS);
        request.setRemoteAddr(peer);
        request.setServerName(host);
        return request;
    }
}
