package uz.wordbattle.tournament;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;
import uz.wordbattle.admin.PanelSession;
import uz.wordbattle.auth.JwtService;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserRepository;

/** An invite that does not say who is invited is the caller's mistake, and is answered as one. */
@SpringBootTest
@AutoConfigureMockMvc
class TournamentInviteRequestTest {

    @Autowired
    private PanelSession panel;

    @Autowired
    private MockMvc mvc;

    @Autowired
    private TournamentService tournaments;

    @Autowired
    private UserRepository users;

    @Autowired
    private JwtService jwt;

    @Autowired
    private PlatformTransactionManager transactionManager;

    @Test
    void anOrganizersInviteHasToNameSomebody() throws Exception {
        long organizerId = player("Kimni admin");
        long tournamentId = tournaments.createByUser(
                        organizerId, "Kimni", 4, TournamentEntity.Visibility.PRIVATE)
                .getId();
        String route = "/api/tournaments/" + tournamentId;

        refused(organizerId, route + "/invite", "{}", "userId");
        refused(organizerId, route + "/invite", "{\"userId\":null}", "userId");
        refused(organizerId, route + "/invite-team", "{\"userId\":" + organizerId + "}", "partnerUserId");
        refused(organizerId, route + "/invite-team", "{\"partnerUserId\":" + organizerId + "}", "userId");
    }

    @Test
    void soDoesAnAdmins() throws Exception {
        long adminId = player("Kimni bosh admin");
        new TransactionTemplate(transactionManager).executeWithoutResult(status -> users.grantAdmin(adminId));
        String route = "/api/admin/tournaments/" + tournaments.create(adminId, "Kimni admin", 4).getId();

        refused(adminId, route + "/invite", "{}", "userId");
        refused(adminId, route + "/invite-team", "{\"userId\":" + adminId + "}", "partnerUserId");
        refused(adminId, route + "/invite-team", "{\"partnerUserId\":" + adminId + "}", "userId");
    }

    private void refused(long callerId, String route, String body, String field) throws Exception {
        mvc.perform(post(route)
                        .headers(panel.of(
                                jwt.issue(callerId, users.findById(callerId).orElseThrow().getTokenGeneration())))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("validation_failed"))
                .andExpect(jsonPath("$.message").value(field + ": Foydalanuvchi ko'rsatilmagan"));
    }

    private long player(String name) {
        return users.save(User.withoutProvider(name)).getId();
    }
}
