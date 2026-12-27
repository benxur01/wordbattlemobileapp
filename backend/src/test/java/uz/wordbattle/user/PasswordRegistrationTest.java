package uz.wordbattle.user;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.Instant;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;

/**
 * What a password has to be to open an account, checked through the route the
 * app calls rather than against {@code UserService} directly — the rule is only
 * worth anything if the refusal reaches the phone as a code the sign-up screen
 * can show, and both of these are raised where the nickname rules are.
 */
@SpringBootTest
@AutoConfigureMockMvc
class PasswordRegistrationTest {

    @Autowired
    private MockMvc mvc;

    @Autowired
    private UserRepository users;

    @Autowired
    private JdbcTemplate jdbc;

    @Autowired
    private PasswordEncoder encoder;

    private ResultActions register(String nickname, String password) throws Exception {
        return register(nickname, password, ",\"acceptedTerms\":true");
    }

    private ResultActions register(String nickname, String password, String terms) throws Exception {
        return mvc.perform(post("/api/auth/register")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"nickname\":\"" + nickname + "\",\"email\":\"" + nickname
                        + "@example.test\",\"password\":\"" + password + "\"" + terms + "}"));
    }

    /**
     * The two the length rule let through on its own, and the reason it was not
     * a rule: both are long enough and both are near the top of every guessing
     * list there is.
     */
    @Test
    void refusesAPasswordWithNothingInItButOneKind() throws Exception {
        register("parol_a", "11111111")
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("password_too_simple"));

        register("parol_b", "aaaaaaaa")
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("password_too_simple"));
    }

    /** The older rule, still the first one asked. */
    @Test
    void refusesAPasswordShorterThanEight() throws Exception {
        for (String tooShort : List.of("ab12", "jasur07")) {
            register("parol_c", tooShort)
                    .andExpect(status().isBadRequest())
                    .andExpect(jsonPath("$.code").value("password_too_short"));
        }
    }

    @Test
    void refusesPasswordsThatExceedBcryptInputLimit() throws Exception {
        register("parol_e", "a".repeat(72) + "1")
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("validation_failed"));

        // 36 Cyrillic letters fit the DTO's character limit but exceed BCrypt's
        // 72-byte UTF-8 limit; the service must reject them before hashing.
        register("parol_f", "я".repeat(36) + "1")
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("password_too_long"));
    }

    @Test
    void acceptsALetterAndADigitAndSignsBackInWithIt() throws Exception {
        register("parol_d", "jasur07x").andExpect(status().isOk()).andExpect(jsonPath("$.token").isNotEmpty());

        mvc.perform(post("/api/auth/login")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"nickname\":\"parol_d\",\"password\":\"jasur07x\"}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.user.nickname").value("parol_d"));
    }

    /** Said, and not assumed: an app that never asked sends nothing, and that is not a yes. */
    @Test
    void opensNoAccountUntilTheTermsAreAccepted() throws Exception {
        for (String unsaid : List.of("", ",\"acceptedTerms\":false", ",\"acceptedTerms\":null")) {
            register("rozilik_a", "jasur07x", unsaid)
                    .andExpect(status().isBadRequest())
                    .andExpect(jsonPath("$.code").value("terms_required"))
                    .andExpect(jsonPath("$.message")
                            .value("Akkaunt ochish uchun foydalanish shartlari va maxfiylik siyosatiga"
                                    + " rozilik bering"));
        }
        assertThat(users.findByNicknameIgnoreCase("rozilik_a")).isEmpty();

        // Nothing was used up by asking: the name and the address are still theirs.
        Instant before = Instant.now();
        register("rozilik_a", "jasur07x").andExpect(status().isOk());
        assertThat(users.findByNicknameIgnoreCase("rozilik_a").orElseThrow().getTermsAcceptedAt())
                .isBetween(before.minusSeconds(1), Instant.now().plusSeconds(1));
    }

    /** The rules are for a password somebody is choosing. One chosen under older rules goes on opening its account. */
    @Test
    void aPasswordFromBeforeTheRulesStillWorks() throws Exception {
        register("parol_g", "jasur07x").andExpect(status().isOk());
        jdbc.update("update users set password_hash = ? where nickname = 'parol_g'", encoder.encode("abc123"));

        mvc.perform(post("/api/auth/login")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"nickname\":\"parol_g\",\"password\":\"abc123\"}"))
                .andExpect(status().isOk());
    }

    /** Accounts from before the question have no date, sign in as they always did, and are not given one by it. */
    @Test
    void anAccountFromBeforeTheQuestionSignsInAsEver() throws Exception {
        register("rozilik_b", "jasur07x").andExpect(status().isOk());
        long id = users.findByNicknameIgnoreCase("rozilik_b").orElseThrow().getId();
        jdbc.update("update users set terms_accepted_at = null where id = ?", id);

        mvc.perform(post("/api/auth/login")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"nickname\":\"rozilik_b\",\"password\":\"jasur07x\"}"))
                .andExpect(status().isOk());

        assertThat(users.findById(id).orElseThrow().getTermsAcceptedAt()).isNull();
    }
}
