package uz.wordbattle.migration;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.io.IOException;
import java.net.URI;
import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.TreeSet;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.resttestclient.TestRestTemplate;
import org.springframework.boot.resttestclient.autoconfigure.AutoConfigureTestRestTemplate;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.ApplicationContextInitializer;
import org.springframework.context.ConfigurableApplicationContext;
import org.springframework.core.env.StandardEnvironment;
import org.springframework.core.env.SystemEnvironmentPropertySource;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.ContextConfiguration;
import org.springframework.transaction.support.TransactionTemplate;
import org.yaml.snakeyaml.Yaml;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;
import uz.wordbattle.user.UserRepository;

/**
 * The server as render.yaml would have it, on a database that is to it what
 * Supabase is: a role that is no superuser, and beside it one that is shown
 * whatever lies in {@code public}. What render.yaml leaves to the owner is made
 * up here; everything else is read from the file, so that a variable misspelled
 * in it is found before Render finds it.
 */
@SpringBootTest(
        webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
        properties = "spring.config.location=file:src/main/resources/application.yml")
@AutoConfigureTestRestTemplate
@ActiveProfiles("prod")
@ContextConfiguration(initializers = RenderServerTest.Variables.class)
class RenderServerTest {

    private static final String DATABASE = "render_supabase";
    private static final String OWNER = "render_game";
    private static final String WEB = "render_anon";
    private static final String PASSWORD = "sinov-uchun-parol";

    static class Variables implements ApplicationContextInitializer<ConfigurableApplicationContext> {

        @Override
        public void initialize(ConfigurableApplicationContext context) {
            Map<String, Object> variables = new HashMap<>(shipped());
            Set<String> asked = new TreeSet<>();
            variables.forEach((key, value) -> {
                if (value == null) asked.add(key);
            });
            assertThat(asked)
                    .containsExactly(
                            "DB_PASSWORD", "DB_URL", "DB_USER", "JWT_SECRET", "LEGAL_CONTACT_EMAIL", "LEGAL_OPERATOR_NAME");
            makeDatabase();
            variables.putAll(Map.of(
                    "DB_URL", url(),
                    "DB_USER", OWNER,
                    "DB_PASSWORD", PASSWORD,
                    "JWT_SECRET", "r".repeat(48),
                    "LEGAL_CONTACT_EMAIL", "sinov@example.test",
                    "LEGAL_OPERATOR_NAME", "Sinov"));
            // Under this name Spring reads it as it does the real environment.
            context.getEnvironment()
                    .getPropertySources()
                    .addBefore(
                            StandardEnvironment.SYSTEM_ENVIRONMENT_PROPERTY_SOURCE_NAME,
                            new SystemEnvironmentPropertySource(
                                    "render-" + StandardEnvironment.SYSTEM_ENVIRONMENT_PROPERTY_SOURCE_NAME, variables));
        }

        @SuppressWarnings("unchecked")
        private static Map<String, Object> shipped() {
            try {
                Map<String, Object> file = new Yaml().load(Files.readString(Path.of("../render.yaml")));
                Map<String, Object> service = ((List<Map<String, Object>>) file.get("services")).getFirst();
                // Any other of these costs money, or cannot be taken back.
                assertThat(service)
                        .containsEntry("plan", "free")
                        .containsEntry("autoDeployTrigger", "off")
                        .containsEntry("region", "frankfurt");
                Map<String, Object> variables = new HashMap<>();
                for (Map<String, Object> entry : (List<Map<String, Object>>) service.get("envVars")) {
                    assertThat(entry.containsKey("value")).isNotEqualTo(Boolean.FALSE.equals(entry.get("sync")));
                    // Anything but text Render would refuse.
                    if (entry.containsKey("value")) assertThat(entry.get("value")).isInstanceOf(String.class);
                    variables.put((String) entry.get("key"), entry.get("value"));
                }
                return variables;
            } catch (IOException e) {
                throw new IllegalStateException(e);
            }
        }
    }

    private static String url() {
        return MigrationDatabase.jdbcUrl().replaceFirst("(jdbc:postgresql://[^/]+/).*", "$1" + DATABASE);
    }

    /** What Supabase's own set-up comes to, as far as it matters here. */
    private static void makeDatabase() {
        try {
            run(MigrationDatabase.jdbcUrl(), MigrationDatabase.username(), MigrationDatabase.password(),
                    "create role " + OWNER + " login password '" + PASSWORD + "'",
                    "create role " + WEB + " login password '" + PASSWORD + "'",
                    "create database " + DATABASE,
                    "grant create on database " + DATABASE + " to " + OWNER);
            run(url(), MigrationDatabase.username(), MigrationDatabase.password(),
                    "grant usage on schema public to " + WEB,
                    "grant all on schema public to " + OWNER,
                    "alter default privileges for role " + OWNER + " in schema public grant all on tables to " + WEB);
        } catch (SQLException e) {
            throw new IllegalStateException(e);
        }
    }

    private static void run(String url, String user, String password, String... statements) throws SQLException {
        try (Connection connection = DriverManager.getConnection(url, user, password);
                Statement statement = connection.createStatement()) {
            for (String sql : statements) statement.execute(sql);
        }
    }

    private static List<String> ask(String user, String sql) throws SQLException {
        try (Connection connection = DriverManager.getConnection(url(), user, PASSWORD);
                Statement statement = connection.createStatement();
                ResultSet row = statement.executeQuery(sql)) {
            List<String> answers = new ArrayList<>();
            while (row.next()) answers.add(row.getString(1));
            return answers;
        }
    }

    @Autowired
    private TestRestTemplate rest;

    @Autowired
    private ObjectMapper mapper;

    @Autowired
    private UserRepository users;

    @Autowired
    private TransactionTemplate transactions;

    @Test
    void everyTableIsInItsOwnSchema() throws Exception {
        String tables = "select table_name from information_schema.tables where table_schema = '%s'";

        assertThat(ask(OWNER, tables.formatted("wordbattle"))).contains("users", "flyway_schema_history").hasSize(23);
        assertThat(ask(OWNER, tables.formatted("public"))).isEmpty();
    }

    /** By way of Hibernate, and by the query that is written by hand and names no schema either. */
    @Test
    void theGameRunsInIt() throws Exception {
        long id = register("render_a").path("user").path("id").asLong();

        assertThat(ask(OWNER, "select nickname from wordbattle.users where id = " + id)).containsExactly("render_a");
        Optional<Long> locked = transactions.execute(status -> users.lockRow(id));
        assertThat(locked).contains(id);
    }

    /**
     * The role the publishable key signs in as. The table in {@code public} shows
     * that it is given everything there: without it this would prove nothing.
     */
    @Test
    void theWebCanReadNothing() throws Exception {
        run(url(), OWNER, PASSWORD, "create table public.shown (word text)", "insert into public.shown values ('ochiq')");
        try {
            assertThat(ask(WEB, "select word from public.shown")).containsExactly("ochiq");
        } finally {
            run(url(), OWNER, PASSWORD, "drop table public.shown");
        }

        List<String> tables =
                ask(OWNER, "select table_name from information_schema.tables where table_schema = 'wordbattle'");
        for (String table : tables) {
            assertThatThrownBy(() -> ask(WEB, "select * from wordbattle." + table))
                    .as(table)
                    .isInstanceOf(SQLException.class)
                    .hasMessageContaining("permission denied for schema wordbattle");
        }
        assertThat(ask(WEB, "select table_name from information_schema.tables where table_schema = 'wordbattle'"))
                .isEmpty();
        assertThat(ask(OWNER, "select relname from pg_class c join pg_namespace n on n.oid = c.relnamespace"
                        + " where nspname = 'wordbattle' and relkind = 'r' and has_table_privilege('" + WEB
                        + "', c.oid, 'select, insert, update, delete')"))
                .isEmpty();
    }

    /**
     * An address is Cloudflare's word for who called it, wherever in the header
     * that ends up, and never the caller's. Nor is it Cloudflare's own, or all
     * players would wait for each other.
     */
    @Test
    void anAllowanceIsThePlayersOwn() throws Exception {
        String cloudflare = ", 172.68.10.7, 10.226.14.3";
        for (int i = 0; i < 20; i++) {
            assertThat(tryToSignIn("198.51.100." + i + ", 203.0.113.7" + cloudflare)).isEqualTo(400);
        }
        assertThat(tryToSignIn("198.51.100.99, 203.0.113.7" + cloudflare)).isEqualTo(429);
        assertThat(tryToSignIn("127.0.0.1, 203.0.113.7" + cloudflare)).isEqualTo(429);
        assertThat(tryToSignIn("203.0.113.7, 162.158.1.1, 10.226.14.9")).isEqualTo(429);

        assertThat(tryToSignIn("203.0.113.8" + cloudflare)).isEqualTo(400);
    }

    private int tryToSignIn(String forwardedFor) {
        HttpHeaders headers = json();
        headers.set("X-Forwarded-For", forwardedFor);
        return send(HttpMethod.POST, "/api/auth/login", "{}", headers).getStatusCode().value();
    }

    @Test
    void itSaysOfItselfOnlyThatItIsUp() {
        assertThat(send(HttpMethod.GET, "/actuator/health/readiness", null, json()).getStatusCode().value()).isEqualTo(200);
        assertThat(send(HttpMethod.GET, "/actuator/health", null, json()).getBody())
                .contains("UP")
                .doesNotContain("PostgreSQL");
        assertThat(send(HttpMethod.GET, "/actuator/info", null, json()).getStatusCode().is2xxSuccessful()).isFalse();
    }

    @Test
    void itSaysThatThereIsNoMail() {
        assertThat(send(HttpMethod.POST, "/api/auth/password-reset/request", "{\"email\":\"a@example.test\"}", json())
                        .getBody())
                .contains("\"deliveryAvailable\":false");
    }

    private JsonNode register(String nickname) throws Exception {
        ResponseEntity<String> response = send(
                HttpMethod.POST,
                "/api/auth/register",
                mapper.writeValueAsString(Map.of(
                        "nickname", nickname, "email", nickname + "@example.test", "password", "sinov-parol-1",
                        "acceptedTerms", true)),
                json());
        assertThat(response.getStatusCode().value()).as(response.getBody()).isEqualTo(200);
        return mapper.readTree(response.getBody());
    }

    private static HttpHeaders json() {
        HttpHeaders headers = new HttpHeaders();
        headers.setContentType(MediaType.APPLICATION_JSON);
        return headers;
    }

    private ResponseEntity<String> send(HttpMethod method, String path, String body, HttpHeaders headers) {
        return rest.exchange(URI.create(rest.getRootUri() + path), method, new HttpEntity<>(body, headers), String.class);
    }
}
