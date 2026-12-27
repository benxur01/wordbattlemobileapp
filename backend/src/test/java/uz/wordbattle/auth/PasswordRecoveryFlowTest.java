package uz.wordbattle.auth;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doAnswer;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.boot.test.web.client.TestRestTemplate;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.lang.NonNull;
import org.springframework.mail.MailSendException;
import org.springframework.mail.SimpleMailMessage;
import org.springframework.mail.javamail.JavaMailSenderImpl;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.web.socket.CloseStatus;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;
import org.springframework.web.socket.client.standard.StandardWebSocketClient;
import org.springframework.web.socket.handler.TextWebSocketHandler;

/**
 * Recovery end to end, over the routes the app calls and with real transactions
 * underneath — which is where everything here went wrong. {@link
 * AuthRecoveryServiceTest} holds the service to its rules one call at a time and
 * cannot see any of it: a mock has no transaction to poison, no connection to
 * hold and no row to lose.
 *
 * <p>Mail is the one thing replaced. {@link #letters} is what would have been
 * delivered, in order.
 */
@SpringBootTest(
        webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
        properties = {
            "spring.mail.host=smtp.example.test",
            "wordbattle.recovery.from=noreply@example.test",
            // Every request here comes from one address, and these tests are
            // about the limits behind the one on that address.
            "wordbattle.auth.attempt-burst=1000"
        })
@ExtendWith(OutputCaptureExtension.class)
class PasswordRecoveryFlowTest {

    private static final String PASSWORD = "eskiparol1";

    /** One a sender could plausibly be told, address and all. */
    private static final String REFUSAL = "550 5.1.1 <%s>: Recipient address rejected";

    @LocalServerPort
    private int port;

    @Autowired
    private ObjectMapper mapper;

    @Autowired
    private AuthRecoveryCodeRepository codes;

    @MockitoBean
    private JavaMailSenderImpl mail;

    private final TestRestTemplate rest = new TestRestTemplate();
    private final List<SimpleMailMessage> letters = new CopyOnWriteArrayList<>();
    private final List<Client> clients = new ArrayList<>();

    private class Client extends TextWebSocketHandler {
        private final BlockingQueue<JsonNode> frames = new LinkedBlockingQueue<>();
        private final CountDownLatch closed = new CountDownLatch(1);
        private final WebSocketSession session;

        Client(String token) throws Exception {
            session = new StandardWebSocketClient()
                    .execute(this, "ws://localhost:" + port + "/ws?token=" + token)
                    .get(5, TimeUnit.SECONDS);
            clients.add(this);
        }

        @Override
        protected void handleTextMessage(@NonNull WebSocketSession session, @NonNull TextMessage message)
                throws Exception {
            frames.add(mapper.readTree(message.getPayload()));
        }

        @Override
        public void afterConnectionClosed(@NonNull WebSocketSession session, @NonNull CloseStatus status) {
            closed.countDown();
        }

        void awaitHello() throws Exception {
            JsonNode frame = frames.poll(5, TimeUnit.SECONDS);
            assertThat(frame).isNotNull();
            assertThat(frame.path("type").asText()).isEqualTo("hello");
        }
    }

    @BeforeEach
    void deliverEverything() {
        doAnswer(call -> letters.add(call.getArgument(0))).when(mail).send(any(SimpleMailMessage.class));
    }

    @AfterEach
    void tearDown() throws Exception {
        for (Client client : clients) if (client.session.isOpen()) client.session.close();
        clients.clear();
    }

    // ------------------------------------------------- a weak new password

    /**
     * The password was judged inside a second transactional method, whose
     * exception condemned the transaction the reset was holding: the player who
     * typed a weak password was told the server had broken, and could not know
     * that a better one would have gone through.
     */
    @Test
    void aWeakNewPasswordIsRefusedAsOneAndTheCodeStillWorks() throws Exception {
        String email = accountWithVerifiedEmail("tiklash_a");
        String code = requestResetCode(email);

        ResponseEntity<String> refused = completeReset(email, code, "aaaaaaaa");
        assertThat(refused.getStatusCode()).isEqualTo(HttpStatus.BAD_REQUEST);
        assertThat(codeOf(refused)).isEqualTo("password_too_simple");

        assertThat(completeReset(email, code, "yangiparol2").getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);
        assertThat(login("tiklash_a", "yangiparol2").getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(login("tiklash_a", PASSWORD).getStatusCode()).isEqualTo(HttpStatus.UNAUTHORIZED);
    }

    /**
     * Judged before the address is looked up, so the refusal cannot be used to
     * ask whether it belongs to anybody. The two bodies differ in their
     * timestamp and nothing else.
     */
    @Test
    void theRefusalSaysNothingAboutTheAddress() throws Exception {
        String known = accountWithVerifiedEmail("tiklash_b");
        requestResetCode(known);

        for (String weak : List.of("ab12", "aaaaaaaa", "я".repeat(36) + "1")) {
            ResponseEntity<String> forKnown = completeReset(known, "00000000", weak);
            ResponseEntity<String> forUnknown = completeReset("hech-kim@example.test", "00000000", weak);

            assertThat(forKnown.getStatusCode()).as(weak).isEqualTo(HttpStatus.BAD_REQUEST);
            assertThat(forUnknown.getStatusCode()).as(weak).isEqualTo(HttpStatus.BAD_REQUEST);
            assertThat(codeOf(forKnown)).startsWith("password_too_").isEqualTo(codeOf(forUnknown));
            assertThat(messageOf(forKnown)).isEqualTo(messageOf(forUnknown));
        }
    }

    // --------------------------------------------- wrong codes and the cooldown

    /**
     * Five wrong codes used to delete the row, and the cooldown is measured from
     * that row: typing five wrong codes bought another letter to the same
     * address at once, for as long as anybody cared to keep going.
     */
    @Test
    void wrongCodesDoNotBuyAnotherResetLetter() throws Exception {
        String email = accountWithVerifiedEmail("tiklash_d");
        String code = requestResetCode(email);
        int delivered = letters.size();

        for (int i = 0; i < 5; i++) {
            assertThat(codeOf(completeReset(email, wrong(code), "yangiparol2"))).isEqualTo("invalid_recovery_code");
        }
        // Answered as ever, and nothing sent.
        ResponseEntity<String> again = post("/api/auth/password-reset/request", Map.of("email", email), null);
        assertThat(again.getStatusCode()).isEqualTo(HttpStatus.OK);
        Thread.sleep(300);
        assertThat(letters).hasSize(delivered);

        // The code itself is spent all the same, right as it is.
        assertThat(codeOf(completeReset(email, code, "yangiparol2"))).isEqualTo("invalid_recovery_code");
        assertThat(login("tiklash_d", PASSWORD).getStatusCode()).isEqualTo(HttpStatus.OK);
    }

    /** The same rows behind the signed-in half, where the wait is said out loud. */
    @Test
    void wrongCodesDoNotBuyAnotherVerificationLetter() throws Exception {
        String token = register("tiklash_e", "tiklash_e@example.test");
        String code = codeIn(letters.getLast());
        int delivered = letters.size();

        for (int i = 0; i < 5; i++) {
            assertThat(codeOf(post("/api/auth/recovery-email/verify", Map.of("code", wrong(code)), token)))
                    .isEqualTo("invalid_recovery_code");
        }

        ResponseEntity<String> again =
                post("/api/auth/recovery-email/request",
                        Map.of("email", "tiklash_e@example.test", "currentPassword", PASSWORD), token);
        assertThat(again.getStatusCode()).isEqualTo(HttpStatus.TOO_MANY_REQUESTS);
        assertThat(codeOf(again)).isEqualTo("recovery_code_wait");
        assertThat(letters).hasSize(delivered);

        JsonNode status = mapper.readTree(
                exchange(HttpMethod.GET, "/api/auth/recovery-email/status", null, token).getBody());
        assertThat(status.path("verificationResendAfterSeconds").asInt()).isBetween(1, 60);
    }

    // ---------------------------------------------------- sending the letter

    /**
     * A mail server has fifteen seconds of timeouts to spend, and a transaction
     * holds a database connection for as long as it is open: with the sending
     * inside it, a mail server that stopped answering took the whole pool with
     * it. The code has to be there already as well — a letter that arrives
     * before its code is committed is a letter about nothing.
     */
    @Test
    void lettersLeaveAfterTheCodeIsCommitted() throws Exception {
        List<Boolean> insideTransaction = new CopyOnWriteArrayList<>();
        List<Long> codesOnRecord = new CopyOnWriteArrayList<>();
        doAnswer(call -> {
                    insideTransaction.add(TransactionSynchronizationManager.isActualTransactionActive());
                    SimpleMailMessage letter = call.getArgument(0);
                    codesOnRecord.add(codes.findAll().stream()
                            .filter(row -> row.getEmail().equals(letter.getTo()[0]))
                            .count());
                    return letters.add(letter);
                })
                .when(mail)
                .send(any(SimpleMailMessage.class));

        // Registration, whose first letter belongs to an account created in the
        // same breath, then a reset, then a change of address.
        String email = accountWithVerifiedEmail("tiklash_f");
        requestResetCode(email);
        String token = mapper.readTree(login("tiklash_f", PASSWORD).getBody()).get("token").asText();
        assertThat(post("/api/auth/recovery-email/request",
                                Map.of("email", "boshqa_f@example.test", "currentPassword", PASSWORD), token)
                        .getBody())
                .contains("true");

        assertThat(insideTransaction).containsExactly(false, false, false);
        assertThat(codesOnRecord).containsExactly(1L, 1L, 1L);
    }

    /**
     * What a failed sending has always meant, kept: the account is made, the
     * response says no letter went, and nobody waits out a minute for one that
     * never left. What it no longer means is the player's address in the log,
     * which is what an SMTP refusal quotes back.
     */
    @Test
    void aLetterThatCannotBeSentLeavesNoCooldownAndNoAddressInTheLog(CapturedOutput output) throws Exception {
        String email = "tiklash_g@example.test";
        doAnswer(call -> {
                    throw new MailSendException(REFUSAL.formatted(email));
                })
                .when(mail)
                .send(any(SimpleMailMessage.class));

        ResponseEntity<String> registered = post(
                "/api/auth/register",
                Map.of("nickname", "tiklash_g", "email", email,
                        "password", PASSWORD, "acceptedTerms", true),
                null);
        assertThat(registered.getStatusCode()).isEqualTo(HttpStatus.OK);
        JsonNode body = mapper.readTree(registered.getBody());
        assertThat(body.path("recoveryEmailSent").asBoolean()).isFalse();
        assertThat(output.getAll()).contains("Could not send a recovery email").doesNotContain(email);

        deliverEverything();
        ResponseEntity<String> again =
                post("/api/auth/recovery-email/request",
                        Map.of("email", email, "currentPassword", PASSWORD), body.path("token").asText());
        assertThat(again.getStatusCode()).isEqualTo(HttpStatus.OK);
        assertThat(mapper.readTree(again.getBody()).path("sent").asBoolean()).isTrue();
        assertThat(letters).hasSize(1);
    }

    /**
     * Sending moved out of the transaction that makes the account; the address
     * check did not. An address somebody else has verified still takes the new
     * account back with it, nickname and all.
     */
    @Test
    void anAddressAlreadyTakenLeavesNoAccountBehind() throws Exception {
        String taken = accountWithVerifiedEmail("tiklash_h");
        int delivered = letters.size();

        ResponseEntity<String> refused = post(
                "/api/auth/register",
                Map.of("nickname", "tiklash_i", "email", taken,
                        "password", PASSWORD, "acceptedTerms", true),
                null);
        assertThat(refused.getStatusCode()).isEqualTo(HttpStatus.CONFLICT);
        assertThat(codeOf(refused)).isEqualTo("recovery_email_used");
        assertThat(letters).hasSize(delivered);

        assertThat(login("tiklash_i", PASSWORD).getStatusCode()).isEqualTo(HttpStatus.UNAUTHORIZED);
        register("tiklash_i", "tiklash_i@example.test");
    }

    // ------------------------------------------------------ what a reset ends

    /**
     * Somebody else has the account and the player takes it back. The new
     * password kills every token at once, but a token is only ever looked at
     * while a socket is being opened: the one already open went on playing,
     * chatting and accepting invites as the player for as long as it stayed up.
     */
    @Test
    void aResetClosesTheSocketThatIsAlreadyOpen() throws Exception {
        String email = accountWithVerifiedEmail("tiklash_j");
        String token = mapper.readTree(login("tiklash_j", PASSWORD).getBody()).get("token").asText();
        Client intruder = new Client(token);
        intruder.awaitHello();

        String code = requestResetCode(email);
        assertThat(intruder.session.isOpen()).as("a request alone ends nothing").isTrue();
        assertThat(completeReset(email, code, "yangiparol2").getStatusCode()).isEqualTo(HttpStatus.NO_CONTENT);

        assertThat(intruder.closed.await(5, TimeUnit.SECONDS)).as("closed by the server").isTrue();
        assertThatThrownBy(() -> new Client(token)).isInstanceOf(ExecutionException.class);
    }

    // --------------------------------------------------------------- helpers

    /** Registers, reads the code out of the letter and verifies the address with it. */
    private String accountWithVerifiedEmail(String nickname) throws Exception {
        String email = nickname + "@example.test";
        String token = register(nickname, email);
        assertThat(post("/api/auth/recovery-email/verify", Map.of("code", codeIn(letters.getLast())), token)
                        .getStatusCode())
                .isEqualTo(HttpStatus.NO_CONTENT);
        return email;
    }

    private String register(String nickname, String email) throws Exception {
        ResponseEntity<String> response = post(
                "/api/auth/register",
                Map.of("nickname", nickname, "email", email,
                        "password", PASSWORD, "acceptedTerms", true),
                null);
        assertThat(response.getStatusCode()).isEqualTo(HttpStatus.OK);
        JsonNode body = mapper.readTree(response.getBody());
        assertThat(body.path("recoveryEmailSent").asBoolean()).isTrue();
        return body.get("token").asText();
    }

    private String requestResetCode(String email) {
        int before = letters.size();
        assertThat(post("/api/auth/password-reset/request", Map.of("email", email), null)
                        .getStatusCode())
                .isEqualTo(HttpStatus.OK);
        // Written and sent after the answer, which must not tell by the time it
        // takes whether there was anything to write.
        long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(5);
        while (letters.size() == before && System.nanoTime() < deadline) Thread.onSpinWait();
        assertThat(letters).hasSize(before + 1);
        return codeIn(letters.getLast());
    }

    private ResponseEntity<String> completeReset(String email, String code, String password) {
        return post(
                "/api/auth/password-reset/complete",
                Map.of("email", email, "code", code, "newPassword", password),
                null);
    }

    private ResponseEntity<String> login(String nickname, String password) {
        return post("/api/auth/login", Map.of("nickname", nickname, "password", password), null);
    }

    private ResponseEntity<String> post(String path, Map<String, ?> body, String token) {
        return exchange(HttpMethod.POST, path, body, token);
    }

    private ResponseEntity<String> exchange(HttpMethod method, String path, Object body, String token) {
        HttpHeaders headers = new HttpHeaders();
        headers.setContentType(MediaType.APPLICATION_JSON);
        if (token != null) headers.setBearerAuth(token);
        return rest.exchange(
                "http://localhost:" + port + path, method, new HttpEntity<>(body, headers), String.class);
    }

    private String codeOf(ResponseEntity<String> response) throws Exception {
        return mapper.readTree(response.getBody()).path("code").asText();
    }

    private String messageOf(ResponseEntity<String> response) throws Exception {
        return mapper.readTree(response.getBody()).path("message").asText();
    }

    private static String wrong(String code) {
        return code.startsWith("1") ? "2" + code.substring(1) : "1" + code.substring(1);
    }

    private static String codeIn(SimpleMailMessage letter) {
        Matcher matcher = Pattern.compile("(?<!\\d)\\d{8}(?!\\d)").matcher(letter.getText());
        assertThat(matcher.find()).isTrue();
        return matcher.group();
    }
}
