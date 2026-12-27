package uz.wordbattle.auth;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doAnswer;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.client.TestRestTemplate;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.lang.NonNull;
import org.springframework.mail.SimpleMailMessage;
import org.springframework.mail.javamail.JavaMailSenderImpl;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.web.socket.CloseStatus;
import org.springframework.web.socket.WebSocketSession;
import org.springframework.web.socket.client.standard.StandardWebSocketClient;
import org.springframework.web.socket.handler.TextWebSocketHandler;

/**
 * What a token is not enough for. Whoever has a copy of one could move the
 * recovery email to an address of their own and reset the password with it, and
 * the account was theirs for good.
 */
@SpringBootTest(
        webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
        properties = {
            "spring.mail.host=smtp.example.test",
            "wordbattle.recovery.from=noreply@example.test",
            "wordbattle.auth.attempt-burst=1000"
        })
class PasswordChangeTest {

    private static final String PASSWORD = "eskiparol1";
    private static final String NEW_PASSWORD = "yangiparol2";

    @LocalServerPort
    private int port;

    @Autowired
    private ObjectMapper mapper;

    @MockitoBean
    private JavaMailSenderImpl mail;

    private final TestRestTemplate rest = new TestRestTemplate();
    private final List<SimpleMailMessage> letters = new CopyOnWriteArrayList<>();

    @BeforeEach
    void deliverEverything() {
        doAnswer(call -> letters.add(call.getArgument(0))).when(mail).send(any(SimpleMailMessage.class));
    }

    // ------------------------------------------------------ the recovery email

    @Test
    void theRecoveryEmailIsMovedWithThePasswordOnly() throws Exception {
        String token = register("almash_a");
        verify(token, "almash_a@example.test");

        refused(moveEmail(token, "ogri@example.test", null), 400, "password_required");
        refused(moveEmail(token, "ogri@example.test", ""), 400, "password_required");
        refused(moveEmail(token, "ogri@example.test", "taxmin-1"), 400, "wrong_password");
        assertThat(lettersTo("ogri@example.test")).isEmpty();

        assertThat(moveEmail(token, "yangi_a@example.test", PASSWORD).getStatusCode().value()).isEqualTo(200);
        assertThat(lettersTo("yangi_a@example.test")).hasSize(1);
    }

    /** One limit behind both doors, or the second would be the place to guess. */
    @Test
    void wrongOnesCountTowardsTheSameLimitAsAtTheSignIn() throws Exception {
        String token = register("almash_b");
        for (int i = 0; i < 5; i++) {
            refused(moveEmail(token, "ogri@example.test", "taxmin-" + i), 400, "wrong_password");
            refused(changePassword(token, "taxmin-" + i, NEW_PASSWORD), 400, "wrong_password");
        }

        refused(moveEmail(token, "ogri@example.test", PASSWORD), 429, "too_many_attempts");
        refused(changePassword(token, PASSWORD, NEW_PASSWORD), 429, "too_many_attempts");
        refused(login("almash_b", PASSWORD), 429, "too_many_attempts");
    }

    @Test
    void theAddressItWasMovedFromIsTold() throws Exception {
        String token = register("almash_c");
        verify(token, "almash_c@example.test");
        assertThat(lettersTo("almash_c@example.test")).hasSize(1);

        moveEmail(token, "yangi_c@example.test", PASSWORD);
        verify(token, "yangi_c@example.test");

        awaitLetters("almash_c@example.test", 2);
        SimpleMailMessage notice = lettersTo("almash_c@example.test").getLast();
        assertThat(notice.getText()).contains("almash_c").contains("almashtirildi").doesNotContain("yangi_c@");
        assertThat(lettersTo("yangi_c@example.test")).hasSize(1);
    }

    // ----------------------------------------------------------- the password

    @Test
    void aNewPasswordEndsEverySessionButTheOneItOpens() throws Exception {
        String token = register("almash_d");
        String elsewhere = body(login("almash_d", PASSWORD)).get("token").asText();
        CountDownLatch closed = new CountDownLatch(1);
        WebSocketSession socket = new StandardWebSocketClient()
                .execute(
                        new TextWebSocketHandler() {
                            @Override
                            public void afterConnectionClosed(
                                    @NonNull WebSocketSession session, @NonNull CloseStatus status) {
                                closed.countDown();
                            }
                        },
                        "ws://localhost:" + port + "/ws?token=" + elsewhere)
                .get(5, TimeUnit.SECONDS);

        ResponseEntity<String> changed = changePassword(token, PASSWORD, NEW_PASSWORD);

        assertThat(changed.getStatusCode().value()).isEqualTo(200);
        JsonNode answer = body(changed);
        assertThat(answer.path("user").path("nickname").asText()).isEqualTo("almash_d");
        assertThat(answer.path("needsNickname").asBoolean(true)).isFalse();
        String fresh = answer.path("token").asText();
        assertThat(me(fresh).getStatusCode().value()).isEqualTo(200);
        assertThat(me(token).getStatusCode().value()).isEqualTo(401);
        assertThat(me(elsewhere).getStatusCode().value()).isEqualTo(401);
        assertThat(closed.await(5, TimeUnit.SECONDS)).isTrue();
        assertThat(socket.isOpen()).isFalse();
        assertThatThrownBy(() -> new StandardWebSocketClient()
                        .execute(new TextWebSocketHandler(), "ws://localhost:" + port + "/ws?token=" + elsewhere)
                        .get(5, TimeUnit.SECONDS))
                .isInstanceOf(ExecutionException.class);

        assertThat(login("almash_d", NEW_PASSWORD).getStatusCode().value()).isEqualTo(200);
        assertThat(login("almash_d", PASSWORD).getStatusCode().value()).isEqualTo(401);
    }

    @Test
    void theNewOneIsHeldToTheRulesAndTheOldOneStaysMeanwhile() throws Exception {
        String token = register("almash_e1");

        refused(changePassword(token, null, NEW_PASSWORD), 400, "password_required");
        refused(changePassword(token, "taxmin-1", NEW_PASSWORD), 400, "wrong_password");
        refused(changePassword(token, PASSWORD, null), 400, "password_too_short");
        refused(changePassword(token, PASSWORD, "jasur07"), 400, "password_too_short");
        refused(changePassword(token, PASSWORD, "qwerty123"), 400, "password_too_common");
        refused(changePassword(token, PASSWORD, "Almash_e1"), 400, "password_is_nickname");

        assertThat(me(token).getStatusCode().value()).isEqualTo(200);
        assertThat(login("almash_e1", PASSWORD).getStatusCode().value()).isEqualTo(200);
        assertThat(changePassword(null, PASSWORD, NEW_PASSWORD).getStatusCode().value()).isEqualTo(401);
    }

    @Test
    void anAccountWithoutAPasswordHasNoneToChange() throws Exception {
        String token = body(exchange(HttpMethod.POST, "/api/auth/dev", Map.of("displayName", "Google"), null))
                .get("token")
                .asText();

        refused(changePassword(token, "nimadir-1", NEW_PASSWORD), 400, "no_password");
        refused(changePassword(token, null, NEW_PASSWORD), 400, "no_password");
    }

    /** Somebody guessing keeps the owner out for as long as they go on, and the owner's mailbox lets them back in. */
    @Test
    void aResetByEmailOpensTheAccountAgain() throws Exception {
        String token = register("almash_f");
        verify(token, "almash_f@example.test");
        for (int i = 0; i < 10; i++) refused(login("almash_f", "taxmin-" + i), 401, "invalid_credentials");
        refused(login("almash_f", PASSWORD), 429, "too_many_attempts");

        exchange(HttpMethod.POST, "/api/auth/password-reset/request", Map.of("email", "almash_f@example.test"), null);
        awaitLetters("almash_f@example.test", 2);
        String code = codeIn(lettersTo("almash_f@example.test").getLast());
        refused(completeReset("almash_f@example.test", code, "Almash_f"), 400, "password_too_simple");
        assertThat(completeReset("almash_f@example.test", code, NEW_PASSWORD).getStatusCode().value()).isEqualTo(204);

        assertThat(login("almash_f", NEW_PASSWORD).getStatusCode().value()).isEqualTo(200);
    }

    // --------------------------------------------------------------- helpers

    private String register(String nickname) throws Exception {
        ResponseEntity<String> response = exchange(
                HttpMethod.POST,
                "/api/auth/register",
                Map.of("nickname", nickname, "email", nickname + "@example.test", "password", PASSWORD,
                        "acceptedTerms", true),
                null);
        assertThat(response.getStatusCode().value()).isEqualTo(200);
        return body(response).get("token").asText();
    }

    private void verify(String token, String email) {
        String code = codeIn(lettersTo(email).getLast());
        assertThat(exchange(HttpMethod.POST, "/api/auth/recovery-email/verify", Map.of("code", code), token)
                        .getStatusCode()
                        .value())
                .isEqualTo(204);
    }

    private ResponseEntity<String> login(String nickname, String password) {
        return exchange(
                HttpMethod.POST, "/api/auth/login", Map.of("nickname", nickname, "password", password), null);
    }

    private ResponseEntity<String> completeReset(String email, String code, String password) {
        return exchange(
                HttpMethod.POST,
                "/api/auth/password-reset/complete",
                Map.of("email", email, "code", code, "newPassword", password),
                null);
    }

    private ResponseEntity<String> moveEmail(String token, String email, String password) {
        return exchange(
                HttpMethod.POST,
                "/api/auth/recovery-email/request",
                password == null ? Map.of("email", email) : Map.of("email", email, "currentPassword", password),
                token);
    }

    private ResponseEntity<String> changePassword(String token, String current, String next) {
        Map<String, String> body = new HashMap<>();
        body.put("currentPassword", current);
        body.put("newPassword", next);
        return exchange(HttpMethod.PUT, "/api/users/me/password", body, token);
    }

    private ResponseEntity<String> me(String token) {
        return exchange(HttpMethod.GET, "/api/users/me", null, token);
    }

    private ResponseEntity<String> exchange(HttpMethod method, String path, Object body, String token) {
        HttpHeaders headers = new HttpHeaders();
        headers.setContentType(MediaType.APPLICATION_JSON);
        if (token != null) headers.setBearerAuth(token);
        return rest.exchange(
                "http://localhost:" + port + path, method, new HttpEntity<>(body, headers), String.class);
    }

    private void refused(ResponseEntity<String> response, int status, String code) throws Exception {
        assertThat(body(response).path("code").asText()).isEqualTo(code);
        assertThat(response.getStatusCode().value()).isEqualTo(status);
    }

    private JsonNode body(ResponseEntity<String> response) throws Exception {
        return mapper.readTree(response.getBody());
    }

    private List<SimpleMailMessage> lettersTo(String email) {
        return letters.stream().filter(letter -> email.equals(letter.getTo()[0])).toList();
    }

    private void awaitLetters(String email, int count) throws InterruptedException {
        for (int i = 0; i < 500 && lettersTo(email).size() < count; i++) Thread.sleep(10);
        assertThat(lettersTo(email)).hasSize(count);
    }

    private static String codeIn(SimpleMailMessage letter) {
        Matcher matcher = Pattern.compile("(?<!\\d)\\d{8}(?!\\d)").matcher(letter.getText());
        assertThat(matcher.find()).isTrue();
        return matcher.group();
    }
}
