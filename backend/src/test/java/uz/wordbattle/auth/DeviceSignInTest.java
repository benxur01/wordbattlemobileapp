package uz.wordbattle.auth;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doAnswer;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.mail.SimpleMailMessage;
import org.springframework.mail.javamail.JavaMailSenderImpl;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders;

/**
 * Somebody failing at a player's password on purpose, for as long as they like,
 * and the player signing in all the same: on a phone that has been signed in to
 * the account before. Every request comes from an address of its own.
 */
@SpringBootTest(
        properties = {
            "spring.mail.host=smtp.example.test",
            "wordbattle.recovery.from=noreply@example.test"
        })
@AutoConfigureMockMvc
@ExtendWith(OutputCaptureExtension.class)
class DeviceSignInTest {

    private static final String PASSWORD = "haqiqiy-parol-1";
    private static final String NEW_PASSWORD = "yangi-parol-2";

    @Autowired
    private MockMvc mvc;

    @Autowired
    private ObjectMapper mapper;

    @Autowired
    private JdbcTemplate jdbc;

    @MockitoBean
    private JavaMailSenderImpl mail;

    private static final AtomicInteger addresses = new AtomicInteger();

    private final List<SimpleMailMessage> letters = new CopyOnWriteArrayList<>();

    @BeforeEach
    void deliverEverything() {
        doAnswer(call -> letters.add(call.getArgument(0))).when(mail).send(any(SimpleMailMessage.class));
    }

    // ------------------------------------------------------------ the sign-in

    @Test
    void aStrangersFailuresDoNotKeepTheOwnerOut() throws Exception {
        String device = deviceOf(register("egasi_a"));

        lockOut("egasi_a");

        assertThat(login("egasi_a", PASSWORD, null).getStatus()).as("an app that sends nothing").isEqualTo(429);
        MockHttpServletResponse signedIn = login(" EGASI_A ", PASSWORD, device);
        assertThat(signedIn.getStatus()).isEqualTo(200);
        // It is what the next sign-in is made with.
        assertThat(login("egasi_a", PASSWORD, deviceOf(body(signedIn))).getStatus()).isEqualTo(200);
        assertThat(login("egasi_a", PASSWORD, null).getStatus()).as("and forgives the stranger nothing").isEqualTo(429);
    }

    @Test
    void theOwnersOwnMistakesAreNotTheStrangers() throws Exception {
        String device = deviceOf(register("egasi_b"));
        for (int i = 0; i < 10; i++) {
            assertThat(login("egasi_b", "xato-parol-" + i, device).getStatus()).isEqualTo(401);
        }

        assertThat(login("egasi_b", PASSWORD, null).getStatus()).isEqualTo(200);
    }

    @Test
    void aStolenOneIsNoMoreThanAnotherTenGuesses() throws Exception {
        String stolen = deviceOf(register("egasi_c"));
        for (int i = 0; i < 10; i++) {
            assertThat(login("egasi_c", "taxmin-" + i, stolen).getStatus()).isEqualTo(401);
        }

        MockHttpServletResponse refused = login("egasi_c", PASSWORD, stolen);
        assertThat(refused.getStatus()).isEqualTo(429);
        assertThat(body(refused).path("code").asText()).isEqualTo("too_many_attempts");
        // Nor do they go on out of what is there for everybody.
        for (int i = 0; i < 10; i++) {
            assertThat(login("egasi_c", "taxmin-" + i, stolen).getStatus()).isEqualTo(429);
        }
        assertThat(login("egasi_c", PASSWORD, null).getStatus()).isEqualTo(200);
    }

    @Test
    void itOpensNothingByItself() throws Exception {
        JsonNode account = register("egasi_d");
        String device = deviceOf(account);

        assertThat(login("egasi_d", "xato-parol-1", device).getStatus()).isEqualTo(401);
        assertThat(send(HttpMethod.GET, "/api/users/me", null, device).getStatus()).isEqualTo(401);
        // And a session is no device: it is counted with everybody else.
        lockOut("egasi_d");
        assertThat(login("egasi_d", PASSWORD, account.path("token").asText()).getStatus()).isEqualTo(429);
    }

    @Test
    void aBadOneIsAnsweredLikeNone() throws Exception {
        JsonNode owner = register("egasi_e");
        String device = deviceOf(owner);
        String foreign = deviceOf(register("egasi_f"));
        // Well made, and from now on of a generation that is over.
        send(HttpMethod.POST, "/api/auth/logout", null, owner.path("token").asText());
        char last = device.charAt(device.length() - 1);
        String tampered = device.substring(0, device.length() - 1) + (last == 'A' ? 'B' : 'A');

        List<String> bad = new ArrayList<>(List.of("", "wbd1.nimadir", foreign, tampered, device, "x".repeat(5000)));
        for (String token : bad) {
            assertSame(login("egasi_e", "xato-parol-1", token), login("umuman_yoq", "xato-parol-1", null), 401);
        }
        // They have all been spending the same allowance: six of its ten are gone.
        for (int i = 0; i < 4; i++) assertThat(login("egasi_e", "xato-parol-1", null).getStatus()).isEqualTo(401);
        for (int i = 0; i < 4; i++) login("umuman_yoq", "xato-parol-1", null);
        for (String token : bad) {
            assertSame(login("egasi_e", PASSWORD, token), login("umuman_yoq", PASSWORD, null), 429);
        }
        // The other account has lost nothing by its token having been tried here.
        assertThat(login("egasi_f", PASSWORD, foreign).getStatus()).isEqualTo(200);
    }

    // -------------------------------------------------------- when it ends

    @Test
    void aNewPasswordEndsTheOldOnesAndHandsOutAnother() throws Exception {
        JsonNode account = register("egasi_g");
        String elsewhere = deviceOf(body(login("egasi_g", PASSWORD, null)));

        MockHttpServletResponse changed = send(
                HttpMethod.PUT,
                "/api/users/me/password",
                Map.of("currentPassword", PASSWORD, "newPassword", NEW_PASSWORD),
                account.path("token").asText());
        assertThat(changed.getStatus()).isEqualTo(200);
        lockOut("egasi_g");

        assertThat(login("egasi_g", NEW_PASSWORD, deviceOf(account)).getStatus()).isEqualTo(429);
        assertThat(login("egasi_g", NEW_PASSWORD, elsewhere).getStatus()).isEqualTo(429);
        assertThat(login("egasi_g", NEW_PASSWORD, deviceOf(body(changed))).getStatus()).isEqualTo(200);
    }

    @Test
    void soDoesAResetByEmailForAnAppThatAsksToBeRemembered() throws Exception {
        JsonNode account = register("egasi_h");
        send(HttpMethod.POST, "/api/auth/recovery-email/verify",
                Map.of("code", lastCode("egasi_h@example.test", 1)), account.path("token").asText());
        send(HttpMethod.POST, "/api/auth/password-reset/request", Map.of("email", "egasi_h@example.test"), null);

        MockHttpServletResponse reset = send(HttpMethod.POST, "/api/auth/password-reset/complete",
                Map.of("email", "egasi_h@example.test", "code", lastCode("egasi_h@example.test", 2),
                        "newPassword", NEW_PASSWORD, "rememberDevice", true), null);

        assertThat(reset.getStatus()).isEqualTo(200);
        assertThat(body(reset).path("nickname").asText()).isEqualTo("egasi_h");
        assertThat(body(reset).path("userId").asLong()).isEqualTo(account.path("user").path("id").asLong());
        lockOut("egasi_h");
        assertThat(login("egasi_h", NEW_PASSWORD, deviceOf(account)).getStatus()).isEqualTo(429);
        assertThat(login("egasi_h", NEW_PASSWORD, deviceOf(body(reset))).getStatus()).isEqualTo(200);
    }

    /** Every session goes with it, and the device tokens as well, but the one of the phone that asked is made anew. */
    @Test
    void signingOutKeepsThePhoneItWasDoneOnAndNoOther() throws Exception {
        JsonNode account = register("egasi_i");
        String here = deviceOf(account);
        String lost = deviceOf(body(login("egasi_i", PASSWORD, null)));
        for (int i = 0; i < 4; i++) login("egasi_i", "xato-parol-1", here);

        MockHttpServletResponse out = send(
                HttpMethod.POST, "/api/auth/logout", Map.of("deviceToken", here), account.path("token").asText());

        assertThat(out.getStatus()).isEqualTo(200);
        String next = deviceOf(body(out));
        lockOut("egasi_i");
        assertThat(login("egasi_i", PASSWORD, here).getStatus()).isEqualTo(429);
        assertThat(login("egasi_i", PASSWORD, lost).getStatus()).isEqualTo(429);
        assertThat(login("egasi_i", PASSWORD, next).getStatus()).isEqualTo(200);
        // It is the same phone, and still owes what it owed.
        for (int i = 0; i < 6; i++) assertThat(login("egasi_i", "xato-parol-1", next).getStatus()).isEqualTo(401);
        assertThat(login("egasi_i", PASSWORD, next).getStatus()).isEqualTo(429);
    }

    @Test
    void signingOutHandsNothingToAnybodyElse() throws Exception {
        JsonNode account = register("egasi_j");
        String foreign = deviceOf(register("egasi_k"));

        assertThat(send(HttpMethod.POST, "/api/auth/logout", Map.of("deviceToken", deviceOf(account)), null).getStatus())
                .as("nobody is signed in")
                .isEqualTo(204);
        assertThat(send(HttpMethod.POST, "/api/auth/logout", Map.of("deviceToken", foreign),
                        account.path("token").asText()).getStatus())
                .isEqualTo(204);
        assertThat(send(HttpMethod.POST, "/api/auth/logout", null, null).getStatus()).isEqualTo(204);
    }

    @Test
    void aBanEndsItAndSoDoesDeletingTheAccount() throws Exception {
        JsonNode banned = register("egasi_l");
        jdbc.update("update users set banned_at = now() where nickname = 'egasi_l'");
        JsonNode deleted = register("egasi_m");
        send(HttpMethod.DELETE, "/api/users/me", null, deleted.path("token").asText());
        for (String name : List.of("egasi_l", "egasi_m")) lockOut(name);

        assertThat(login("egasi_l", PASSWORD, deviceOf(banned)).getStatus()).isEqualTo(429);
        assertThat(login("egasi_m", PASSWORD, deviceOf(deleted)).getStatus()).isEqualTo(429);
    }

    // ------------------------------------------------- whoever is signed in

    /** The password is asked for again before it is changed, and a stranger could use that up from outside as well. */
    @Test
    void aStrangersFailuresDoNotStopWhoeverIsSignedIn() throws Exception {
        String session = register("egasi_n").path("token").asText();
        lockOut("egasi_n");

        MockHttpServletResponse changed = send(
                HttpMethod.PUT,
                "/api/users/me/password",
                Map.of("currentPassword", PASSWORD, "newPassword", NEW_PASSWORD),
                session);

        assertThat(changed.getStatus()).isEqualTo(200);
    }

    @Test
    void nothingOfItIsLogged(CapturedOutput output) throws Exception {
        String device = deviceOf(register("egasi_o"));
        for (int i = 0; i < 12; i++) login("egasi_o", "xato-parol-1", device);

        assertThat(output.getAll()).doesNotContain(device).doesNotContain(device.substring(5, 45));
    }

    // --------------------------------------------------------------- helpers

    /** A stranger at work: as many wrong passwords as it takes. */
    private void lockOut(String nickname) throws Exception {
        for (int i = 0; i < 10; i++) login(nickname, "begona-" + i, null);
        assertThat(login(nickname, "begona-11", null).getStatus()).isEqualTo(429);
    }

    private void assertSame(MockHttpServletResponse one, MockHttpServletResponse other, int status) throws Exception {
        assertThat(one.getStatus()).isEqualTo(status);
        assertThat(other.getStatus()).isEqualTo(status);
        assertThat(withoutTheTime(one)).isEqualTo(withoutTheTime(other));
        assertThat(one.getHeaderNames()).isEqualTo(other.getHeaderNames());
    }

    private JsonNode withoutTheTime(MockHttpServletResponse response) throws Exception {
        return ((ObjectNode) body(response)).without("timestamp");
    }

    private JsonNode register(String nickname) throws Exception {
        MockHttpServletResponse response = send(
                HttpMethod.POST,
                "/api/auth/register",
                Map.of("nickname", nickname, "email", nickname + "@example.test", "password", PASSWORD,
                        "acceptedTerms", true),
                null);
        assertThat(response.getStatus()).isEqualTo(200);
        return body(response);
    }

    private MockHttpServletResponse login(String nickname, String password, String device) throws Exception {
        Map<String, String> body = new HashMap<>(Map.of("nickname", nickname, "password", password));
        if (device != null) body.put("deviceToken", device);
        return send(HttpMethod.POST, "/api/auth/login", body, null);
    }

    private MockHttpServletResponse send(HttpMethod method, String path, Map<String, ?> body, String token)
            throws Exception {
        int n = addresses.incrementAndGet();
        MockHttpServletRequestBuilder request = MockMvcRequestBuilders.request(method, path).with(it -> {
            it.setRemoteAddr("203.0." + n / 250 + "." + (n % 250 + 1));
            return it;
        });
        if (body != null) {
            request.contentType(MediaType.APPLICATION_JSON).content(mapper.writeValueAsString(body));
        }
        if (token != null) request.header("Authorization", "Bearer " + token);
        return mvc.perform(request).andReturn().getResponse();
    }

    private JsonNode body(MockHttpServletResponse response) throws Exception {
        return mapper.readTree(response.getContentAsString());
    }

    private static String deviceOf(JsonNode answer) {
        assertThat(answer.path("deviceToken").asText()).startsWith("wbd1.");
        return answer.path("deviceToken").asText();
    }

    private String lastCode(String email, int count) throws InterruptedException {
        List<SimpleMailMessage> sent = List.of();
        for (int i = 0; i < 500 && sent.size() < count; i++) {
            sent = letters.stream().filter(letter -> email.equals(letter.getTo()[0])).toList();
            if (sent.size() < count) Thread.sleep(10);
        }
        assertThat(sent).hasSize(count);
        Matcher matcher = Pattern.compile("(?<!\\d)\\d{8}(?!\\d)").matcher(sent.getLast().getText());
        assertThat(matcher.find()).isTrue();
        return matcher.group();
    }
}
