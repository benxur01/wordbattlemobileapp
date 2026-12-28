package uz.wordbattle.admin;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.BDDMockito.given;
import static org.mockito.Mockito.mock;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpRequest.BodyPublishers;
import java.net.http.HttpResponse;
import java.net.http.HttpResponse.BodyHandlers;
import java.sql.Timestamp;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Base64;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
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
import org.springframework.transaction.PlatformTransactionManager;
import uz.wordbattle.auth.AdminPasses;
import uz.wordbattle.auth.JwtService;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.user.AccountDeletionService;
import uz.wordbattle.user.UserRepository;
import uz.wordbattle.user.UserService;

/**
 * The second factor from the outside, over HTTP: where a request comes from is
 * half of it. The codes are made as an authenticator app makes them, out of the
 * secret that was shown.
 *
 * <p>A code is good once, and three of them are good at any moment. So a test
 * uses the one of now, and then the next: either is still good if the thirty
 * seconds are over in between. For one more it makes the server forget.
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@ExtendWith(OutputCaptureExtension.class)
class AdminSecondFactorTest {

    private static final String PASSWORD = "sinov-parol-1";

    @LocalServerPort
    private int port;

    @Autowired
    private ObjectMapper mapper;

    @Autowired
    private JdbcTemplate jdbc;

    @Autowired
    private UserRepository users;

    @Autowired
    private UserService accounts;

    @Autowired
    private JwtService jwt;

    @Autowired
    private AdminSecondFactorRepository factors;

    @Autowired
    private AdminRecoveryCodeRepository recoveryCodes;

    @Autowired
    private SealedSecrets sealed;

    @Autowired
    private AdminPasses passes;

    @Autowired
    private AdminAuditService audit;

    @Autowired
    private AdminSecondFactors secondFactors;

    @Autowired
    private AccountDeletionService deletion;

    @Autowired
    private AppProperties props;

    @Autowired
    private PlatformTransactionManager transactionManager;

    private final HttpClient http = HttpClient.newHttpClient();
    private String session;
    private long id;
    private String nickname;

    /** The secret of the app, once {@link #setUp} has run, and what came with it. */
    private String secret;

    private String pass;
    private List<String> spare;

    @BeforeEach
    void anAdministratorSignsIn() {
        nickname = "sf_" + Long.toString(System.nanoTime(), 36);
        id = accounts.registerWithPassword(nickname, PASSWORD, true).getId();
        session = jwt.issue(id, 0);
        jdbc.update("update users set is_admin = true where id = ?", id);
    }

    // ------------------------------------------------------------- setting up

    @Test
    void isSetUpWithAFirstCodeAndOpensThePanel() throws Exception {
        assertThat(state().get("ready").asBoolean()).isFalse();
        assertThat(state().get("here").asBoolean()).isTrue();
        refused(panel(null), 403, "second_factor_required");
        refused(post("/pass", "123456"), 409, "second_factor_not_set_up");
        refused(post("/confirm", "123456"), 409, "second_factor_no_set_up");

        JsonNode shown = ok(post("/set-up", null));
        String typedIn = shown.get("secret").asText();
        assertThat(typedIn).matches("([A-Z2-7]{4} ){7}[A-Z2-7]{4}");
        assertThat(shown.get("link").asText())
                .startsWith("otpauth://totp/Word%20Battle:" + nickname + "?secret=" + typedIn.replace(" ", "") + "&");

        // Shown is not set up.
        assertThat(state().get("ready").asBoolean()).isFalse();
        refused(post("/pass", PanelSession.codeOf(typedIn, 0)), 409, "second_factor_not_set_up");
        refused(post("/confirm", wrong(typedIn)), 400, "wrong_code");
        assertThat(state().get("ready").asBoolean()).isFalse();

        JsonNode confirmed = ok(post("/confirm", PanelSession.codeOf(typedIn, 0)));
        assertThat(confirmed.get("recoveryCodes")).hasSize(8);
        assertThat(panel(confirmed.get("pass").asText()).statusCode()).isEqualTo(200);
        assertThat(state().get("ready").asBoolean()).isTrue();
        assertThat(state().get("recoveryCodesLeft").asInt()).isEqualTo(8);
        assertThat(log()).containsExactly("second_factor_set_up: null");
        // The panel still wants it, and the game never does.
        refused(panel(null), 403, "second_factor_required");
        assertThat(send("GET", "/api/users/me", null, signedIn()).statusCode()).isEqualTo(200);
    }

    /** Whoever has the password alone is somewhere else, or comes through whatever stands before the server. */
    @ParameterizedTest
    @ValueSource(strings = {"CF-Ray: 8f0-FRA", "X-Forwarded-For: 127.0.0.1", "Forwarded: for=127.0.0.1", "Via: 1.1 caddy"})
    void isNotSetUpFromElsewhere(String header) throws Exception {
        String[] parts = header.split(": ", 2);
        Map<String, String> passedOn = Map.of("Authorization", "Bearer " + session, parts[0], parts[1]);
        String root = "/api/admin/second-factor";

        assertThat(ok(send("GET", root, null, passedOn)).get("here").asBoolean()).isFalse();
        refused(send("POST", root + "/set-up", Map.of(), passedOn), 403, "second_factor_local_only");
        assertThat(factors.findById(id)).isEmpty();

        // Nor finished there, once begun here.
        String shown = ok(post("/set-up", null)).get("secret").asText();
        refused(
                send("POST", root + "/confirm", Map.of("code", PanelSession.codeOf(shown, 0)), passedOn),
                403,
                "second_factor_local_only");
        assertThat(state().get("ready").asBoolean()).isFalse();

        // The code itself is typed in from anywhere.
        setUp();
        assertThat(ok(send("POST", root + "/pass", Map.of("code", PanelSession.codeOf(secret, 1)), passedOn)).get("pass"))
                .isNotNull();
    }

    @Test
    void aSecretNobodyConfirmedInTimeIsNoGood() throws Exception {
        String shown = ok(post("/set-up", null)).get("secret").asText();
        jdbc.update("update admin_second_factors set pending_at = ? where user_id = ?",
                Timestamp.from(Instant.now().minus(Duration.ofMinutes(16))), id);
        refused(post("/confirm", PanelSession.codeOf(shown, 0)), 409, "second_factor_no_set_up");
    }

    @Test
    void isNotReplacedWithoutACodeOfTheOneThatIsThere() throws Exception {
        setUp();
        refused(post("/set-up", null), 400, "second_factor_code_required");
        refused(post("/set-up", " "), 400, "second_factor_code_required");
        refused(post("/set-up", wrong(secret)), 400, "wrong_code");
        assertThat(factors.findById(id).orElseThrow().getPendingSecret()).isNull();

        String second = ok(post("/set-up", PanelSession.codeOf(secret, 1))).get("secret").asText();
        assertThat(second).isNotEqualTo(secret);
        // The old one is in use until the new one has shown a code.
        assertThat(panel(pass).statusCode()).isEqualTo(200);
        forgetUsedCodes();
        assertThat(post("/pass", PanelSession.codeOf(secret, 0)).statusCode()).isEqualTo(200);

        JsonNode replaced = ok(post("/confirm", PanelSession.codeOf(second, 0)));
        refused(panel(pass), 403, "second_factor_required");
        assertThat(panel(replaced.get("pass").asText()).statusCode()).isEqualTo(200);
        forgetUsedCodes();
        refused(post("/pass", PanelSession.codeOf(secret, 0)), 400, "wrong_code");
        refused(post("/pass", spare.get(0)), 400, "wrong_code");
        assertThat(log()).contains("second_factor_set_up: avvalgi ilova o'rniga");
    }

    @Test
    void aRecoveryCodeReplacesItAsWell() throws Exception {
        setUp();
        String second = ok(post("/set-up", spare.get(0))).get("secret").asText();
        assertThat(ok(post("/confirm", PanelSession.codeOf(second, 0))).get("recoveryCodes")).hasSize(8);
    }

    // ------------------------------------------------------------------ codes

    @Test
    void aCodeIsGoodOnceAndAfterARestartAsWell() throws Exception {
        setUp();
        String next = PanelSession.codeOf(secret, 1);
        assertThat(ok(post("/pass", next.substring(0, 3) + " " + next.substring(3))).get("pass").asText()).isNotEmpty();
        refused(post("/pass", next), 400, "code_used");

        AdminSecondFactors restarted =
                new AdminSecondFactors(factors, recoveryCodes, sealed, passes, users, audit, transactionManager);
        assertThatThrownBy(() -> restarted.pass(id, next))
                .hasMessageContaining("ishlatib bo'lingan");
    }

    @Test
    void sentTwiceAtOnceItIsTakenOnce() throws Exception {
        setUp();
        String next = PanelSession.codeOf(secret, 1);
        List<Integer> answers = new ArrayList<>();
        try (ExecutorService both = Executors.newFixedThreadPool(4)) {
            Callable<Integer> one = () -> post("/pass", next).statusCode();
            for (var answer : both.invokeAll(List.of(one, one, one, one))) answers.add(answer.get());
        }
        assertThat(answers).containsExactlyInAnyOrder(200, 400, 400, 400);
    }

    @Test
    void wrongOnesRunOutForTheAccountAndNobodyElse() throws Exception {
        setUp();
        for (int i = 0; i < 5; i++) refused(post("/pass", wrong(secret)), 400, "wrong_code");
        // A right one is no longer looked at either, nor a recovery code, nor the other ways to try one.
        refused(post("/pass", PanelSession.codeOf(secret, 1)), 429, "too_many_attempts");
        refused(post("/pass", spare.get(0)), 429, "too_many_attempts");
        refused(post("/set-up", PanelSession.codeOf(secret, 1)), 429, "too_many_attempts");
        assertThat(log()).contains("second_factor_wrong_codes: 5 marta noto'g'ri kod kiritildi");

        // The panel that is open stays open, and the sign-in is what it was.
        assertThat(panel(pass).statusCode()).isEqualTo(200);
        assertThat(signIn().statusCode()).isEqualTo(200);

        anAdministratorSignsIn();
        setUp();
        assertThat(post("/pass", PanelSession.codeOf(secret, 1)).statusCode()).isEqualTo(200);
    }

    // --------------------------------------------------------- recovery codes

    @Test
    void aRecoveryCodeOpensThePanelOnce() throws Exception {
        setUp();
        String typed = spare.get(3).replace("-", " ").toLowerCase();
        assertThat(panel(ok(post("/pass", typed)).get("pass").asText()).statusCode()).isEqualTo(200);
        assertThat(state().get("recoveryCodesLeft").asInt()).isEqualTo(7);
        refused(post("/pass", spare.get(3)), 400, "wrong_code");
        assertThat(post("/pass", spare.get(4)).statusCode()).isEqualTo(200);
        assertThat(log())
                .contains("second_factor_recovery_used: yana 7 ta qoldi", "second_factor_recovery_used: yana 6 ta qoldi");

        // Nobody else's.
        String mine = spare.get(5);
        anAdministratorSignsIn();
        setUp();
        refused(post("/pass", mine), 400, "wrong_code");
    }

    @Test
    void theyAreRenewedForACodeFromTheAppAndAPass() throws Exception {
        setUp();
        String route = "/api/admin/second-factor/recovery-codes";
        Map<String, String> opened = Map.of("Authorization", "Bearer " + session, "X-Admin-Pass", pass);
        refused(post("/recovery-codes", PanelSession.codeOf(secret, 1)), 403, "second_factor_required");
        refused(send("POST", route, Map.of("code", spare.get(0)), opened), 400, "wrong_code");

        JsonNode renewed = ok(send("POST", route, Map.of("code", PanelSession.codeOf(secret, 1)), opened));

        assertThat(renewed.get("recoveryCodes")).hasSize(8);
        refused(post("/pass", spare.get(0)), 400, "wrong_code");
        assertThat(post("/pass", renewed.get("recoveryCodes").get(0).asText()).statusCode()).isEqualTo(200);
        assertThat(log()).contains("second_factor_codes_renewed: null");
    }

    // ------------------------------------------------------------ what ends it

    @Test
    void aPassIsNobodyElses() throws Exception {
        setUp();
        String mine = pass;
        anAdministratorSignsIn();
        setUp();
        refused(panel(mine), 403, "second_factor_required");
        refused(panel(session), 403, "second_factor_required");
        refused(panel(ok(signIn()).get("deviceToken").asText()), 403, "second_factor_required");
        assertThat(send("GET", "/api/users/me", null, Map.of("Authorization", "Bearer " + pass)).statusCode())
                .isEqualTo(401);
    }

    @Test
    void anotherPasswordEndsIt() throws Exception {
        setUp();
        session = ok(send(
                        "PUT",
                        "/api/users/me/password",
                        Map.of("currentPassword", PASSWORD, "newPassword", "boshqa-parol-2"),
                        signedIn()))
                .get("token")
                .asText();
        refused(panel(pass), 403, "second_factor_required");
        // The app is the same one.
        assertThat(panel(ok(post("/pass", PanelSession.codeOf(secret, 1))).get("pass").asText()).statusCode())
                .isEqualTo(200);
    }

    @Test
    void soDoesSigningOut() throws Exception {
        setUp();
        assertThat(send("POST", "/api/auth/logout", Map.of(), signedIn()).statusCode()).isEqualTo(204);
        assertThat(panel(pass).statusCode()).isEqualTo(401);
        session = ok(signIn()).get("token").asText();
        refused(panel(pass), 403, "second_factor_required");
    }

    @Test
    void soDoLosingTheRoleAndABan() throws Exception {
        setUp();
        jdbc.update("update users set is_admin = false where id = ?", id);
        refused(panel(pass), 403, "forbidden");
        refused(post("/pass", PanelSession.codeOf(secret, 1)), 403, "forbidden");
        jdbc.update("update users set is_admin = true, banned_at = current_timestamp where id = ?", id);
        assertThat(panel(pass).statusCode()).isEqualTo(401);
    }

    @Test
    void deletingTheAccountTakesItAlong() throws Exception {
        setUp();
        deletion.delete(id);
        assertThat(factors.findById(id)).isEmpty();
        assertThat(recoveryCodes.countByUserId(id)).isZero();
    }

    // ----------------------------------------------------- what is kept of it

    @Test
    void theDatabaseAndTheLogDoNotTellIt(CapturedOutput output) throws Exception {
        setUp();
        String again = ok(post("/set-up", PanelSession.codeOf(secret, 1))).get("secret").asText();
        refused(post("/confirm", wrong(again)), 400, "wrong_code");

        String rows = jdbc.queryForList("select * from admin_second_factors where user_id = ?", id)
                + " " + jdbc.queryForList("select * from admin_recovery_codes where user_id = ?", id)
                + " " + jdbc.queryForList("select * from admin_audit_log where admin_user_id = ?", id);
        for (String text : List.of(rows, output.getAll())) {
            for (String shown : List.of(secret, again)) {
                byte[] bytes = PanelSession.bytesOf(shown);
                assertThat(text)
                        .doesNotContain(shown)
                        .doesNotContain(shown.replace(" ", ""))
                        .doesNotContain(Base64.getEncoder().withoutPadding().encodeToString(bytes))
                        .doesNotContain(HexFormat.of().formatHex(bytes));
            }
            for (String code : spare) {
                assertThat(text).doesNotContain(code).doesNotContain(code.replace("-", ""));
            }
            assertThat(text).doesNotContain(pass);
        }
        // Sealed twice, it does not look the same twice.
        byte[] bytes = PanelSession.bytesOf(secret);
        assertThat(sealed.seal(id, bytes)).isNotEqualTo(sealed.seal(id, bytes));
        assertThat(sealed.open(id, sealed.seal(id, bytes))).isEqualTo(bytes);
    }

    /** Another {@code JWT_SECRET}: the app's codes can no longer be checked, and the recovery codes still work. */
    @Test
    void withAnotherSecretOnTheServerARecoveryCodeIsTheWayIn() throws Exception {
        setUp();
        AppProperties changed = mock(AppProperties.class);
        given(changed.jwt()).willReturn(new AppProperties.Jwt("another-secret-of-at-least-32-bytes!", Duration.ofDays(1), "x"));
        SealedSecrets other = new SealedSecrets(new JwtService(changed, userId -> Optional.empty()));
        AdminSecondFactors restarted =
                new AdminSecondFactors(factors, recoveryCodes, other, passes, users, audit, transactionManager);

        for (int i = 0; i < 7; i++) {
            assertThatThrownBy(() -> restarted.pass(id, PanelSession.codeOf(secret, 1)))
                    .hasMessageContaining("JWT_SECRET")
                    .hasNoCause();
        }
        assertThat(restarted.begin(id, spare.get(0)).secret()).isNotBlank();
        // Another account's row does not open either.
        String mine = factors.findById(id).orElseThrow().getSecret();
        assertThatThrownBy(() -> sealed.open(id + 1, mine)).hasMessageContaining("JWT_SECRET");
    }

    // --------------------------------------------------- when all of it is lost

    @Test
    void theVariableTakesItAwayOnceAndNotTheOneThatComesAfter(CapturedOutput output) throws Exception {
        setUp();
        start("" + id);
        refused(panel(pass), 403, "second_factor_required");
        assertThat(state().get("ready").asBoolean()).isFalse();
        assertThat(state().get("recoveryCodesLeft").asInt()).isZero();
        assertThat(log()).contains("second_factor_removed: ADMIN_SECOND_FACTOR_RESET_USER_ID orqali");
        assertThat(output).contains("Admin " + id + ": ikki bosqichli kirish va zaxira kodlar o'chirildi");

        // Left set, through every restart from now on.
        setUp();
        start("" + id);
        start(" " + id + " ");
        assertThat(panel(pass).statusCode()).isEqualTo(200);
        assertThat(output).contains("o'z ishini avval bajargan");

        // Taken out, it can be used again.
        start("");
        assertThat(panel(pass).statusCode()).isEqualTo(200);
        start("" + id);
        refused(panel(pass), 403, "second_factor_required");
    }

    /** Set in advance, before there was anything to remove, it has done its work as well. */
    @Test
    void theVariableDoesNotWaitForOneToBeSetUp() throws Exception {
        start("" + id);
        setUp();
        start("" + id);
        assertThat(panel(pass).statusCode()).isEqualTo(200);
    }

    @Test
    void aVariableThatNamesNobodyChangesNothing(CapturedOutput output) throws Exception {
        setUp();
        start("999999999");
        start("ABCD-EFGH");
        assertThat(panel(pass).statusCode()).isEqualTo(200);
        assertThat(output).contains("raqam emas").contains("999999999 bunday foydalanuvchi yo'q").doesNotContain("ABCD-EFGH");
    }

    @Test
    void aServerWithoutOneSaysSo(CapturedOutput output) {
        start("");
        assertThat(output).doesNotContain("ADMIN_SECOND_FACTOR=false");
        start(new AppProperties.Admin("", false, false, "", Duration.ofHours(12), Duration.ofHours(1)));
        assertThat(output).contains("ADMIN_SECOND_FACTOR=false");
    }

    // ---------------------------------------------------------------- helpers

    private void setUp() throws Exception {
        secret = ok(post("/set-up", null)).get("secret").asText();
        JsonNode confirmed = ok(post("/confirm", PanelSession.codeOf(secret, 0)));
        pass = confirmed.get("pass").asText();
        spare = new ArrayList<>();
        confirmed.get("recoveryCodes").forEach(code -> spare.add(code.asText()));
        assertThat(spare).allMatch(code -> code.matches("([A-Z2-7]{4}-){3}[A-Z2-7]{4}")).doesNotHaveDuplicates();
    }

    /** Six digits that are none of those the app shows around now. */
    private static String wrong(String secret) {
        List<String> good = new ArrayList<>();
        for (int steps = -3; steps <= 3; steps++) good.add(PanelSession.codeOf(secret, steps));
        for (int i = 0; ; i++) {
            String code = "%06d".formatted(i);
            if (!good.contains(code)) return code;
        }
    }

    private void forgetUsedCodes() {
        jdbc.update("update admin_second_factors set last_step = 0 where user_id = ?", id);
    }

    /** What the server does with {@code ADMIN_SECOND_FACTOR_RESET_USER_ID} as it comes up. */
    private void start(String resetUserId) {
        start(new AppProperties.Admin("", false, true, resetUserId, Duration.ofHours(12), Duration.ofHours(1)));
    }

    private void start(AppProperties.Admin admin) {
        AppProperties configured = mock(AppProperties.class);
        given(configured.admin()).willReturn(admin);
        new AdminSecondFactorReset(secondFactors, configured).run(null);
    }

    private List<String> log() {
        return jdbc.queryForList(
                "select action || ': ' || coalesce(detail, 'null') from admin_audit_log where admin_user_id = ? order by id",
                String.class,
                id);
    }

    private JsonNode state() throws Exception {
        return ok(send("GET", "/api/admin/second-factor", null, signedIn()));
    }

    private HttpResponse<String> panel(String withPass) throws Exception {
        return send("GET", "/api/admin/metrics", null, withPass == null
                ? signedIn()
                : Map.of("Authorization", "Bearer " + session, "X-Admin-Pass", withPass));
    }

    private HttpResponse<String> post(String route, String code) throws Exception {
        return send(
                "POST", "/api/admin/second-factor" + route, code == null ? Map.of() : Map.of("code", code), signedIn());
    }

    private HttpResponse<String> signIn() throws Exception {
        return send("POST", "/api/auth/login", Map.of("nickname", nickname, "password", PASSWORD), Map.of());
    }

    private Map<String, String> signedIn() {
        return Map.of("Authorization", "Bearer " + session);
    }

    private HttpResponse<String> send(String method, String path, Object body, Map<String, String> headers)
            throws Exception {
        HttpRequest.Builder request = HttpRequest.newBuilder(URI.create("http://localhost:" + port + path))
                .header("Content-Type", "application/json")
                .method(method, body == null
                        ? BodyPublishers.noBody()
                        : BodyPublishers.ofString(mapper.writeValueAsString(body)));
        headers.forEach(request::header);
        return http.send(request.build(), BodyHandlers.ofString());
    }

    private JsonNode ok(HttpResponse<String> response) throws Exception {
        assertThat(response.statusCode()).as(response.body()).isEqualTo(200);
        return mapper.readTree(response.body());
    }

    private void refused(HttpResponse<String> response, int status, String code) throws Exception {
        assertThat(response.statusCode()).as(response.body()).isEqualTo(status);
        assertThat(mapper.readTree(response.body()).path("code").asText()).isEqualTo(code);
    }
}
