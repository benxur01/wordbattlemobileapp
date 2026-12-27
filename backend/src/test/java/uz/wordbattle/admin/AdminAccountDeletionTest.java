package uz.wordbattle.admin;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.Mockito.clearInvocations;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.test.context.bean.override.mockito.MockitoSpyBean;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.transaction.support.TransactionTemplate;
import uz.wordbattle.common.ApiException;
import uz.wordbattle.user.AccountDeletionService;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserRepository;

/**
 * An account deleted by an administrator, for somebody who asked by email: who
 * may do it, to whom, what the log is left saying, and what the panel shows to
 * tell a real request from somebody else's.
 *
 * <p>What the deletion takes with it is {@code AccountDeletionTest}'s, which
 * runs the same assertions over this way in and the player's own.
 */
@SpringBootTest
@AutoConfigureMockMvc
class AdminAccountDeletionTest {

    private static final String REASON = "xat orqali so'rov";

    @Autowired
    private MockMvc mvc;

    @Autowired
    private ObjectMapper mapper;

    @Autowired
    private UserRepository users;

    @Autowired
    private AdminAuditLogRepository auditLog;

    @Autowired
    private AdminUserService adminUsers;

    @Autowired
    private TransactionTemplate transactions;

    /** Spied to see that a refusal leaves the player where they were. */
    @MockitoSpyBean
    private AccountDeletionService.SessionEnder sessionEnder;

    @Test
    void onlyAnAdministratorMayDeleteSomebodyElse() throws Exception {
        long targetId = userId(login("Nishon"));

        mvc.perform(delete("/api/admin/users/" + targetId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body(REASON)))
                .andExpect(status().isUnauthorized());
        deletion(login("Oddiy"), targetId, REASON)
                .andExpect(status().isForbidden())
                .andExpect(jsonPath("$.code").value("forbidden"));

        // An administrator who has been banned holds a token that opens nothing.
        String banned = adminLogin("Sobiq", "sobiq_admin");
        long bannedId = userId(banned);
        transactions.executeWithoutResult(status -> users.ban(bannedId, Instant.now()));
        deletion(banned, targetId, REASON).andExpect(status().isUnauthorized());

        assertThat(users.findById(targetId).orElseThrow().isDeleted()).isFalse();
        assertThat(deletionsOf(targetId)).isEmpty();
    }

    /**
     * The row says who, whom, when and why, and not one word of who it was: a
     * log that kept the name would undo the deletion it records.
     */
    @Test
    void theLogNamesTheAdministratorAndNothingOfWhoWasDeleted() throws Exception {
        String admin = adminLogin("Nodira", "nodira_admin");
        String leaving = login("Gulnoza Karimova");
        claim(leaving, "gulnoza_k");
        long leavingId = userId(leaving);
        User account = users.findById(leavingId).orElseThrow();
        account.setRecoveryEmail("g.karimova@example.test", Instant.now());
        users.save(account);

        deletion(admin, leavingId, "  " + REASON + "  ").andExpect(status().isNoContent());

        assertThat(deletionsOf(leavingId)).singleElement().satisfies(entry -> {
            assertThat(entry.getAdminUserId()).isEqualTo(userIdOf(admin));
            assertThat(entry.getDetail()).isEqualTo(REASON);
            assertThat(entry.getCreatedAt()).isNotNull();
        });
        JsonNode newest = json("/api/admin/audit-log", admin).get("items").get(0);
        assertThat(newest.get("action").asText()).isEqualTo("user_delete");
        assertThat(newest.get("target").asText()).isEqualTo("#" + leavingId);
        assertThat(newest.toString().toLowerCase()).doesNotContain("gulnoza", "karimova", "example.test");
    }

    /** The reason is free text, and the one place the name could still get in by. */
    @Test
    void aReasonThatSaysWhoItWasIsRefusedBeforeAnythingHappens() throws Exception {
        String admin = adminLogin("Farrux", "farrux_admin");
        String staying = login("Malika Yusupova");
        claim(staying, "malika_y");
        long stayingId = userId(staying);

        for (String reason : new String[] {
            "malika_y so'radi", "MALIKA_Y", "Malika Yusupova yozdi", "yusupovaning xati", "kimdir@example.test dan xat"
        }) {
            deletion(admin, stayingId, reason)
                    .andExpect(status().isBadRequest())
                    .andExpect(jsonPath("$.code").value("reason_names_account"));
        }
        for (String missing : new String[] {"{}", "{\"reason\":\"   \"}", body("a".repeat(256))}) {
            mvc.perform(delete("/api/admin/users/" + stayingId)
                            .header("Authorization", "Bearer " + admin)
                            .contentType(MediaType.APPLICATION_JSON)
                            .content(missing))
                    .andExpect(status().isBadRequest())
                    .andExpect(jsonPath("$.code").value("validation_failed"));
        }
        mvc.perform(delete("/api/admin/users/" + stayingId).header("Authorization", "Bearer " + admin))
                .andExpect(status().isBadRequest());

        verify(sessionEnder, never()).endSessionOf(stayingId);
        assertThat(users.findById(stayingId).orElseThrow().getNickname()).isEqualTo("malika_y");
        assertThat(deletionsOf(stayingId)).isEmpty();
    }

    @Test
    void whatCannotBeDeletedThisWayIsRefusedByNameAndLeftAlone() throws Exception {
        String admin = adminLogin("Rustam", "rustam_admin");
        long adminId = userId(admin);
        long otherAdminId = userId(adminLogin("Lola", "lola_admin"));
        long bannedAdminId = userId(adminLogin("Temur", "temur_admin"));
        transactions.executeWithoutResult(status -> users.ban(bannedAdminId, Instant.now()));
        long goneId = userId(login("Ketgan"));
        deletion(admin, goneId, REASON).andExpect(status().isNoContent());
        clearInvocations(sessionEnder);

        refused(admin, 999_999_999L, 404, "user_not_found");
        refused(admin, -1L, 400, "bot_account");
        refused(admin, goneId, 409, "already_deleted");
        refused(admin, adminId, 400, "cannot_delete_self");
        refused(admin, otherAdminId, 400, "cannot_delete_admin");
        refused(admin, bannedAdminId, 400, "cannot_delete_admin");

        verify(sessionEnder, never()).endSessionOf(anyLong());
        for (long id : new long[] {adminId, otherAdminId, bannedAdminId}) {
            assertThat(users.findById(id).orElseThrow().isDeleted()).isFalse();
            assertThat(deletionsOf(id)).isEmpty();
        }
        assertThat(deletionsOf(goneId)).hasSize(1);
    }

    /** Players who are banned cannot sign in to delete anything, so this is their only way. */
    @Test
    void aBannedPlayerCanBeDeleted() throws Exception {
        String admin = adminLogin("Jamshid", "jamshid_admin");
        long bannedId = userId(login("Bloklangan"));
        adminUsers.ban(userId(admin), bannedId, "spam");

        deletion(admin, bannedId, REASON).andExpect(status().isNoContent());

        assertThat(users.findById(bannedId).orElseThrow().isDeleted()).isTrue();
    }

    /** A button pressed twice, or two administrators answering the same letter. */
    @Test
    void twoDeletionsAtOnceAreOneDeletionAndOneLineInTheLog() throws Exception {
        long firstAdmin = userId(adminLogin("Aziz", "aziz_admin"));
        long secondAdmin = userId(adminLogin("Barno", "barno_admin"));
        for (int round = 0; round < 5; round++) {
            long targetId = userId(login("Ikkilangan"));
            CountDownLatch ready = new CountDownLatch(2);
            CountDownLatch go = new CountDownLatch(1);
            ExecutorService pool = Executors.newFixedThreadPool(2);
            List<String> answers = new ArrayList<>();
            try {
                List<Future<String>> both = new ArrayList<>();
                for (long adminId : new long[] {firstAdmin, secondAdmin}) {
                    both.add(pool.submit(() -> {
                        ready.countDown();
                        go.await(5, TimeUnit.SECONDS);
                        try {
                            adminUsers.delete(adminId, targetId, REASON);
                            return "deleted";
                        } catch (ApiException refused) {
                            return refused.code();
                        }
                    }));
                }
                ready.await(5, TimeUnit.SECONDS);
                go.countDown();
                for (Future<String> answer : both) answers.add(answer.get(20, TimeUnit.SECONDS));
            } finally {
                pool.shutdownNow();
            }

            assertThat(answers).containsExactlyInAnyOrder("deleted", "already_deleted");
            assertThat(users.findById(targetId).orElseThrow().isDeleted()).isTrue();
            assertThat(deletionsOf(targetId)).hasSize(1);
        }
    }

    // ---------------------------------------------------------------- the detail

    /** What a letter is checked against, and shown nowhere it is not needed. */
    @Test
    void theVerifiedEmailIsInTheDetailAloneAndForAdministratorsAlone() throws Exception {
        String admin = adminLogin("Zuhra", "zuhra_admin");
        String player = register("saida_parol", "saida@example.test");
        long playerId = userId(player);

        // Typed in at registration and proven by nobody: it could be anyone's.
        JsonNode unverified = json("/api/admin/users/" + playerId, admin);
        assertThat(unverified.get("recoveryEmail").isNull()).isTrue();
        assertThat(unverified.toString()).doesNotContain("saida@example.test");
        assertThat(unverified.get("passwordSignIn").asBoolean()).isTrue();
        assertThat(unverified.get("googleSignIn").asBoolean()).isFalse();

        User account = users.findById(playerId).orElseThrow();
        account.setRecoveryEmail("saida@example.test", Instant.now());
        users.save(account);

        assertThat(json("/api/admin/users/" + playerId, admin).get("recoveryEmail").asText())
                .isEqualTo("saida@example.test");
        assertThat(json("/api/admin/users?q=saida_parol", admin).toString())
                .contains("saida_parol")
                .doesNotContain("saida@example.test")
                .doesNotContain("ecoveryEmail");
        mvc.perform(get("/api/admin/users/" + playerId).header("Authorization", "Bearer " + login("Qiziquvchan")))
                .andExpect(status().isForbidden());
        assertThat(json("/api/users/" + playerId + "/profile", login("Boshqa")).toString())
                .doesNotContain("saida@example.test");
    }

    @Test
    void aGoogleAccountIsMarkedAsOneWithoutItsIdentity() throws Exception {
        String admin = adminLogin("Hamid", "hamid_admin");
        User google = users.save(User.withGoogle("google-subject-1077", "Iroda", Instant.now()));

        JsonNode detail = json("/api/admin/users/" + google.getId(), admin);
        assertThat(detail.get("googleSignIn").asBoolean()).isTrue();
        assertThat(detail.get("passwordSignIn").asBoolean()).isFalse();
        assertThat(detail.toString()).doesNotContain("google-subject-1077");

        deletion(admin, google.getId(), REASON).andExpect(status().isNoContent());
        assertThat(json("/api/admin/users/" + google.getId(), admin).get("googleSignIn").asBoolean()).isFalse();
    }

    // ------------------------------------------------------------------- helpers

    private void refused(String admin, long targetId, int status, String code) throws Exception {
        deletion(admin, targetId, REASON)
                .andExpect(status().is(status))
                .andExpect(jsonPath("$.code").value(code))
                .andExpect(jsonPath("$.message").isNotEmpty());
    }

    private ResultActions deletion(String token, long targetId, String reason) throws Exception {
        return mvc.perform(delete("/api/admin/users/" + targetId)
                .header("Authorization", "Bearer " + token)
                .contentType(MediaType.APPLICATION_JSON)
                .content(body(reason)));
    }

    private static String body(String reason) {
        return "{\"reason\":\"" + reason + "\"}";
    }

    private List<AdminAuditLog> deletionsOf(long targetId) {
        return auditLog.findAll().stream()
                .filter(entry -> AdminAuditService.DELETE.equals(entry.getAction())
                        && Long.valueOf(targetId).equals(entry.getTargetUserId()))
                .toList();
    }

    private String login(String name) throws Exception {
        return tokenFrom("/api/auth/dev", "{\"displayName\":\"" + name + "\"}");
    }

    private String register(String nickname, String email) throws Exception {
        return tokenFrom(
                "/api/auth/register",
                "{\"nickname\":\"" + nickname + "\",\"email\":\"" + email
                        + "\",\"password\":\"jasur07x\",\"acceptedTerms\":true}");
    }

    private String tokenFrom(String path, String request) throws Exception {
        String answer = mvc.perform(post(path).contentType(MediaType.APPLICATION_JSON).content(request))
                .andExpect(status().isOk())
                .andReturn()
                .getResponse()
                .getContentAsString();
        return mapper.readTree(answer).get("token").asText();
    }

    private String adminLogin(String name, String nickname) throws Exception {
        String token = login(name);
        long id = userId(token);
        claim(token, nickname);
        transactions.executeWithoutResult(status -> assertThat(users.grantAdmin(id)).isEqualTo(1));
        return token;
    }

    private void claim(String token, String nickname) throws Exception {
        mvc.perform(put("/api/users/me/nickname")
                        .header("Authorization", "Bearer " + token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"nickname\":\"" + nickname + "\"}"))
                .andExpect(status().isOk());
    }

    private long userId(String token) throws Exception {
        return json("/api/users/me", token).get("id").asLong();
    }

    private long userIdOf(String token) {
        try {
            return userId(token);
        } catch (Exception e) {
            throw new AssertionError(e);
        }
    }

    private JsonNode json(String path, String token) throws Exception {
        return mapper.readTree(mvc.perform(get(path).header("Authorization", "Bearer " + token))
                .andExpect(status().isOk())
                .andReturn()
                .getResponse()
                .getContentAsString());
    }
}
