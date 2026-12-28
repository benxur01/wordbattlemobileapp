package uz.wordbattle.migration;

import static org.assertj.core.api.Assertions.assertThat;

import java.net.URI;
import java.sql.Connection;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.Map;
import javax.sql.DataSource;
import org.apache.catalina.util.ServerInfo;
import org.apache.coyote.http11.AbstractHttp11Protocol;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.resttestclient.TestRestTemplate;
import org.springframework.boot.resttestclient.autoconfigure.AutoConfigureTestRestTemplate;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.tomcat.TomcatWebServer;
import org.springframework.boot.web.server.servlet.context.ServletWebServerApplicationContext;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;
import uz.wordbattle.admin.PanelSession;
import uz.wordbattle.match.DuelService;
import uz.wordbattle.match.DuelSession;

/**
 * The server as it ships: its own application.yml, which nothing else in the
 * suite starts one with, and the PostgreSQL it runs on. What is in that file for
 * Tomcat and the log is otherwise read for the first time by a deploy, and so
 * are the queries written in the database's own language.
 */
@SpringBootTest(
        webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
        properties = "spring.config.location=file:src/main/resources/application.yml")
@AutoConfigureTestRestTemplate
class ShippedServerTest {

    @DynamicPropertySource
    static void useMigratedPostgres(DynamicPropertyRegistry registry) {
        registry.add("spring.datasource.url", MigrationDatabase::jdbcUrl);
        registry.add("spring.datasource.username", MigrationDatabase::username);
        registry.add("spring.datasource.password", MigrationDatabase::password);
        registry.add("wordbattle.jwt.secret", () -> "k".repeat(48));
    }

    @Autowired
    private ServletWebServerApplicationContext context;

    @Autowired
    private TestRestTemplate rest;

    @Autowired
    private ObjectMapper mapper;

    @Autowired
    private DuelService duels;

    @Autowired
    private DataSource dataSource;

    @Autowired
    private PanelSession panel;

    /**
     * What the parent brings, written down because both once came with published
     * vulnerabilities and had to be overridden in the pom. Goes up with the parent.
     */
    @Test
    void runsOnTheLibrariesThatWerePicked() throws SQLException {
        assertThat(ServerInfo.getServerNumber()).startsWith("11.0.30");
        try (Connection connection = dataSource.getConnection()) {
            assertThat(connection.getMetaData().getDriverVersion()).startsWith("42.7.15");
        }
    }

    @Test
    void tomcatIsHeldToWhatTheFileSays() {
        AbstractHttp11Protocol<?> http = (AbstractHttp11Protocol<?>)
                ((TomcatWebServer) context.getWebServer()).getTomcat().getConnector().getProtocolHandler();

        assertThat(http.getConnectionTimeout()).isEqualTo(10_000);
        assertThat(http.getKeepAliveTimeout()).isEqualTo(60_000);
        assertThat(http.getMaxSwallowSize()).isEqualTo(256 * 1024);
        assertThat(http.getMaxHttpRequestHeaderSize()).isEqualTo(8 * 1024);
        assertThat(http.getMaxConnections()).isEqualTo(8192);
    }

    @Test
    void theDatabaseIsNotAskedWhatItWouldRefuse() throws Exception {
        String token = register("prod_a").get("token").asText();

        assertThat(send(HttpMethod.PUT, "/api/users/me/city", "{\"city\":\"a\\u0000b\"}", token)
                        .getStatusCode()
                        .value())
                .isEqualTo(400);
        assertThat(send(HttpMethod.GET, "/api/users/search?q=%00", null, token).getStatusCode().value())
                .isEqualTo(400);
        assertThat(send(HttpMethod.GET, "/api/tournaments?page=2147483647&size=100", null, token)
                        .getStatusCode()
                        .value())
                .isEqualTo(200);
        // Nor is there a dev login on it.
        assertThat(send(HttpMethod.POST, "/api/auth/dev", "{\"displayName\":\"a\"}", null).getStatusCode().value())
                .isEqualTo(401);
    }

    @Test
    void theLimitsAreCountedByPostgresAsWell() throws Exception {
        JsonNode one = register("prod_b");
        JsonNode two = register("prod_c");
        String token = one.get("token").asText();
        for (int i = 0; i < 3; i++) {
            assertThat(send(HttpMethod.POST, "/api/tournaments", "{\"name\":\"Turnir\",\"size\":4}", token)
                            .getStatusCode()
                            .value())
                    .isEqualTo(200);
        }
        assertThat(send(HttpMethod.POST, "/api/tournaments", "{\"name\":\"Turnir\",\"size\":4}", token)
                        .getStatusCode()
                        .value())
                .isEqualTo(409);

        long oneId = one.path("user").path("id").asLong();
        for (int i = 0; i < 4; i++) {
            DuelSession duel = duels.startInvited(oneId, two.path("user").path("id").asLong());
            assertThat(duel.rated()).as("duel %d", i).isEqualTo(i < 3);
            duels.forfeitAndAwaitSettlement(oneId);
        }
    }

    /** The panel as it ships: closed to a session alone, and opened by a code the database remembers. */
    @Test
    void thePanelWantsItsSecondFactor() throws Exception {
        JsonNode registered = register("prod_d");
        String token = registered.get("token").asText();
        long id = registered.path("user").path("id").asLong();
        try (Connection connection = dataSource.getConnection();
                Statement statement = connection.createStatement()) {
            statement.execute("update users set is_admin = true where id = " + id);
        }
        String root = "/api/admin/second-factor";
        ResponseEntity<String> alone = send(HttpMethod.GET, "/api/admin/metrics", null, token);
        assertThat(alone.getStatusCode().value()).isEqualTo(403);
        assertThat(alone.getBody()).contains("second_factor_required");

        assertThat(send(HttpMethod.POST, root + "/set-up", "{}", token).getStatusCode().value()).isEqualTo(200);
        assertThat(send(HttpMethod.POST, root + "/confirm", "{\"code\":\"abcdef\"}", token).getBody())
                .contains("wrong_code");

        HttpHeaders headers = panel.of(token);
        for (int i = 0; i < 2; i++) {
            assertThat(rest.exchange(
                                    URI.create(rest.getRootUri() + "/api/admin/metrics"),
                                    HttpMethod.GET,
                                    new HttpEntity<>(headers),
                                    String.class)
                            .getStatusCode()
                            .value())
                    .isEqualTo(200);
        }
    }

    private JsonNode register(String nickname) throws Exception {
        ResponseEntity<String> response = send(
                HttpMethod.POST,
                "/api/auth/register",
                mapper.writeValueAsString(Map.of(
                        "nickname", nickname, "email", nickname + "@example.test", "password", "sinov-parol-1",
                        "acceptedTerms", true)),
                null);
        assertThat(response.getStatusCode().value()).as(response.getBody()).isEqualTo(200);
        return mapper.readTree(response.getBody());
    }

    private ResponseEntity<String> send(HttpMethod method, String path, String body, String token) {
        HttpHeaders headers = new HttpHeaders();
        headers.setContentType(MediaType.APPLICATION_JSON);
        if (token != null) headers.setBearerAuth(token);
        return rest.exchange(
                URI.create(rest.getRootUri() + path), method, new HttpEntity<>(body, headers), String.class);
    }
}
