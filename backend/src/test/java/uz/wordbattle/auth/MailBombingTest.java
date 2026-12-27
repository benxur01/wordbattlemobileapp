package uz.wordbattle.auth;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doAnswer;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.client.TestRestTemplate;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.mail.SimpleMailMessage;
import org.springframework.mail.javamail.JavaMailSenderImpl;
import org.springframework.test.context.bean.override.mockito.MockitoBean;

/** Filling a stranger's mailbox from here, and asking whose address has an account by the way. */
@SpringBootTest(
        webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
        properties = {
            "spring.mail.host=smtp.example.test",
            "wordbattle.recovery.from=noreply@example.test",
            "wordbattle.auth.attempt-burst=1000"
        })
class MailBombingTest {

    private static final String PASSWORD = "eskiparol1";

    @LocalServerPort
    private int port;

    @Autowired
    private ObjectMapper mapper;

    @Autowired
    private JdbcTemplate jdbc;

    @MockitoBean
    private JavaMailSenderImpl mail;

    private final TestRestTemplate rest = new TestRestTemplate();
    private final List<String> letters = new CopyOnWriteArrayList<>();

    @BeforeEach
    void deliverEverything() {
        doAnswer(call -> letters.add(((SimpleMailMessage) call.getArgument(0)).getTo()[0]))
                .when(mail)
                .send(any(SimpleMailMessage.class));
    }

    /** A new account for every letter, and a new spelling of the address: the mailbox is the same. */
    @Test
    void oneMailboxGetsThreeAnHourHoweverManyAccountsAsk() throws Exception {
        String token = null;
        for (int i = 0; i < 6; i++) {
            String spelling = i % 2 == 0 ? "ji.nni+" + i + "@gmail.com" : "jinni+" + i + "@googlemail.com";
            ResponseEntity<String> registered = post(
                    "/api/auth/register",
                    Map.of("nickname", "bomba_x" + i, "email", spelling, "password", PASSWORD, "acceptedTerms", true),
                    null);
            // The account is opened all the same, and says that no letter went.
            assertThat(registered.getStatusCode().value()).isEqualTo(200);
            JsonNode body = mapper.readTree(registered.getBody());
            assertThat(body.path("recoveryEmailSent").asBoolean()).as("letter %d", i).isEqualTo(i < 3);
            token = body.get("token").asText();
        }
        assertThat(letters).hasSize(3);

        ResponseEntity<String> refused = post(
                "/api/auth/recovery-email/request",
                Map.of("email", "jinni@gmail.com", "currentPassword", PASSWORD),
                token);
        assertThat(refused.getStatusCode().value()).isEqualTo(429);
        assertThat(mapper.readTree(refused.getBody()).path("code").asText()).isEqualTo("recovery_code_limit");
        assertThat(post(
                                "/api/auth/recovery-email/request",
                                Map.of("email", "boshqa@gmail.com", "currentPassword", PASSWORD),
                                token)
                        .getStatusCode()
                        .value())
                .isEqualTo(200);
    }

    /** With a mail server that takes its time, the address with an account behind it took as long to answer. */
    @Test
    void theAnswerDoesNotWaitForTheLetter() throws Exception {
        post(
                "/api/auth/register",
                Map.of("nickname", "bomba_y", "email", "bor@example.test", "password", PASSWORD, "acceptedTerms", true),
                null);
        jdbc.update("update users set recovery_email = 'bor@example.test', recovery_email_verified_at = now(),"
                + " pending_recovery_email = null where nickname = 'bomba_y'");
        CountDownLatch answered = new CountDownLatch(1);
        CountDownLatch sent = new CountDownLatch(1);
        doAnswer(call -> {
                    if (answered.await(10, TimeUnit.SECONDS)) sent.countDown();
                    return null;
                })
                .when(mail)
                .send(any(SimpleMailMessage.class));

        ResponseEntity<String> known = post("/api/auth/password-reset/request", Map.of("email", "bor@example.test"), null);
        answered.countDown();
        ResponseEntity<String> unknown =
                post("/api/auth/password-reset/request", Map.of("email", "yoq@example.test"), null);

        assertThat(sent.await(5, TimeUnit.SECONDS)).as("sent, and only after the answer").isTrue();
        assertThat(known.getStatusCode()).isEqualTo(unknown.getStatusCode());
        assertThat(known.getBody()).isEqualTo(unknown.getBody());
    }

    private ResponseEntity<String> post(String path, Object body, String token) {
        HttpHeaders headers = new HttpHeaders();
        if (token != null) headers.setBearerAuth(token);
        return rest.exchange(
                "http://localhost:" + port + path, HttpMethod.POST, new HttpEntity<>(body, headers), String.class);
    }
}
