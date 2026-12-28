package uz.wordbattle.moderation;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.BDDMockito.given;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.Duration;
import java.time.Instant;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;
import uz.wordbattle.admin.AdminUserService;
import uz.wordbattle.admin.PanelSession;
import uz.wordbattle.auth.GoogleAuthService;
import uz.wordbattle.auth.JwtService;
import uz.wordbattle.common.UzbekDates;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.tournament.TournamentRepository;
import uz.wordbattle.user.AccountDeletionService;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserRepository;

/**
 * The names everybody else has to read — a player's and a tournament's — at
 * every door they come in by, and what an admin can do about one that got
 * through. {@link OffensiveLanguageTest} is about which words those are.
 */
@SpringBootTest
@AutoConfigureMockMvc
@ExtendWith(OutputCaptureExtension.class)
class OffensiveNamesTest {

    private static final String REFUSED = "Taxallusda odobsiz yoki haqoratli so'z bor, boshqasini tanlang";

    @Autowired
    private PanelSession panel;

    @Autowired
    private MockMvc mvc;

    @Autowired
    private UserRepository users;

    @Autowired
    private TournamentRepository tournaments;

    @Autowired
    private AdminUserService admins;

    @Autowired
    private AccountDeletionService accounts;

    @Autowired
    private JwtService jwt;

    @Autowired
    private AppProperties props;

    @Autowired
    private JdbcTemplate jdbc;

    @Autowired
    private PlatformTransactionManager transactionManager;

    @MockitoBean
    private GoogleAuthService google;

    @Test
    void aNicknameNobodyShouldHaveToReadIsRefusedWhereverOneIsChosen(CapturedOutput output) throws Exception {
        long player = player("Yangi");
        for (String nickname : List.of("jalab_01", "su_ka", "p1zdets", "fuckyou")) {
            as(player, get("/api/users/nickname/check").param("value", nickname))
                    .andExpect(status().isOk())
                    .andExpect(jsonPath("$.available").value(false))
                    .andExpect(jsonPath("$.reason").value(REFUSED))
                    .andExpect(jsonPath("$.suggestions").isEmpty());
            claim(player, nickname)
                    .andExpect(status().isBadRequest())
                    .andExpect(jsonPath("$.code").value("nickname_invalid"))
                    .andExpect(jsonPath("$.message").value(REFUSED));
            mvc.perform(post("/api/auth/register")
                            .contentType(MediaType.APPLICATION_JSON)
                            .content("{\"nickname\":\"" + nickname + "\",\"email\":\"yangi@example.test\","
                                    + "\"password\":\"jasur07x\",\"acceptedTerms\":true}"))
                    .andExpect(status().isBadRequest())
                    .andExpect(jsonPath("$.code").value("nickname_invalid"));

            assertThat(users.findByNicknameIgnoreCase(nickname)).isEmpty();
            assertThat(output.getAll()).as("nobody reads it in the log either").doesNotContain(nickname);
        }
        assertThat(users.findById(player).orElseThrow().getNickname()).isNull();

        claim(player, "dildora_01").andExpect(status().isOk());
    }

    /** A name is not something to be turned away at the door for: it is left there. */
    @Test
    void aGoogleNameNobodyShouldHaveToReadIsLeftBehind(CapturedOutput output) throws Exception {
        given(google.verify("rude")).willReturn(new GoogleAuthService.GoogleUser("rude-name", null, "Suka Blyat"));
        given(google.verify("mail")).willReturn(new GoogleAuthService.GoogleUser("rude-mail", "jalab@example.test", null));
        given(google.verify("fine")).willReturn(new GoogleAuthService.GoogleUser("fine-name", null, "Dildora Anvarova"));

        for (String token : List.of("rude", "mail", "fine")) {
            mvc.perform(post("/api/auth/google")
                            .contentType(MediaType.APPLICATION_JSON)
                            .content("{\"idToken\":\"" + token + "\",\"acceptedTerms\":true}"))
                    .andExpect(status().isOk())
                    .andExpect(jsonPath("$.needsNickname").value(true));
        }

        assertThat(users.findByGoogleSubject("rude-name").orElseThrow().getDisplayName()).isEqualTo("player");
        assertThat(users.findByGoogleSubject("rude-mail").orElseThrow().getDisplayName()).isEqualTo("player");
        assertThat(users.findByGoogleSubject("fine-name").orElseThrow().getDisplayName()).isEqualTo("Dildora Anvarova");
        assertThat(output.getAll()).doesNotContainIgnoringCase("blyat").doesNotContain("jalab");
    }

    @Test
    void norMayATournamentBeCalledSuchAThing(CapturedOutput output) throws Exception {
        long organizer = player("Tashkilotchi");
        long admin = admin();
        long before = tournaments.count();

        for (String name : List.of("Jalablar turniri", "Кубок пиздеца", "F.U.C.K cup")) {
            as(organizer, post("/api/tournaments").content("{\"name\":\"" + name + "\",\"size\":4}"))
                    .andExpect(status().isBadRequest())
                    .andExpect(jsonPath("$.code").value("name_offensive"))
                    .andExpect(jsonPath("$.message")
                            .value("Turnir nomida odobsiz yoki haqoratli so'z bor, boshqa nom tanlang"));
            as(admin, post("/api/admin/tournaments").content("{\"name\":\"" + name + "\",\"size\":4}"))
                    .andExpect(status().isBadRequest())
                    .andExpect(jsonPath("$.code").value("name_offensive"));
            assertThat(output.getAll()).doesNotContain(name);
        }
        assertThat(tournaments.count()).isEqualTo(before);

        as(organizer, post("/api/tournaments").content("{\"name\":\"Mebel sexi kubogi\",\"size\":4}"))
                .andExpect(status().is2xxSuccessful());
    }

    /**
     * What the filter misses, an admin takes away — and a player who could put
     * it straight back would only have been asked to type it twice.
     */
    @Test
    void aNicknameAnAdminGaveStaysForThirtyDays() throws Exception {
        long admin = admin();
        long player = player("Qayta nomlangan");
        claim(player, "eski_nom").andExpect(status().isOk());

        admins.rename(admin, player, "yangi_nom");

        Instant lockedUntil = users.findById(player).orElseThrow().getNicknameLockedUntil();
        assertThat(lockedUntil)
                .isBetween(Instant.now().plus(Duration.ofDays(30)).minusSeconds(60), Instant.now().plus(Duration.ofDays(30)));
        for (String wanted : List.of("eski_nom", "boshqa_nom", "x")) {
            claim(player, wanted)
                    .andExpect(status().isForbidden())
                    .andExpect(jsonPath("$.code").value("nickname_locked"))
                    .andExpect(jsonPath("$.message").value("Taxallusingizni administrator almashtirgan, uni "
                            + UzbekDates.day(lockedUntil, props.timeZone()) + "dan keyin o'zgartira olasiz"));
        }
        assertThat(users.findById(player).orElseThrow().getNickname()).isEqualTo("yangi_nom");

        // The lock is on the player: an admin may think again, and it starts over.
        jdbc.update("update users set nickname_locked_until = ? where id = ?", java.sql.Timestamp.from(Instant.now().plusSeconds(60)), player);
        admins.rename(admin, player, "uchinchi_nom");
        assertThat(users.findById(player).orElseThrow().getNicknameLockedUntil())
                .isAfter(Instant.now().plus(Duration.ofDays(29)));

        // And it runs out by itself.
        jdbc.update("update users set nickname_locked_until = ? where id = ?", java.sql.Timestamp.from(Instant.now().minusSeconds(1)), player);
        claim(player, "ozim_tanladim").andExpect(status().isOk());
        assertThat(users.findById(player).orElseThrow().getNicknameLockedUntil()).isNull();
        claim(player, "yana_ozim").andExpect(status().isOk());
    }

    /** There was nothing to take away, so nothing is held back. */
    @Test
    void somebodyWhoHadNoNicknameYetStillChoosesTheirOwn() throws Exception {
        long player = player("Taxallussiz");

        admins.rename(admin(), player, "vaqtincha_nom");

        assertThat(users.findById(player).orElseThrow().getNicknameLockedUntil()).isNull();
        claim(player, "xohlagan_nom").andExpect(status().isOk());
    }

    @Test
    void theLockGoesWithTheAccount() throws Exception {
        long player = player("Ketuvchi");
        claim(player, "ketuvchi_nom").andExpect(status().isOk());
        admins.rename(admin(), player, "ketgan_nom");

        accounts.delete(player);

        assertThat(users.findById(player).orElseThrow().getNicknameLockedUntil()).isNull();
    }

    /** The panel is held to the same rule: a rename is not a way in for such a name. */
    @Test
    void anAdminCannotGiveOneEither() throws Exception {
        long admin = admin();
        long player = player("Panel");
        claim(player, "panel_nom").andExpect(status().isOk());

        as(admin, put("/api/admin/users/" + player + "/nickname").content("{\"nickname\":\"x_u_y\"}"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("nickname_invalid"));

        User untouched = users.findById(player).orElseThrow();
        assertThat(untouched.getNickname()).isEqualTo("panel_nom");
        assertThat(untouched.getNicknameLockedUntil()).as("nothing was replaced").isNull();
    }

    // --------------------------------------------------------------- helpers

    private ResultActions claim(long userId, String nickname) throws Exception {
        return as(userId, put("/api/users/me/nickname").content("{\"nickname\":\"" + nickname + "\"}"));
    }

    private ResultActions as(long userId, MockHttpServletRequestBuilder request) throws Exception {
        long generation = users.findById(userId).orElseThrow().getTokenGeneration();
        return mvc.perform(request
                .headers(panel.of(jwt.issue(userId, generation)))
                .contentType(MediaType.APPLICATION_JSON));
    }

    private long player(String name) {
        return users.save(User.withoutProvider(name)).getId();
    }

    private long admin() {
        long id = player("Admin");
        new TransactionTemplate(transactionManager)
                .executeWithoutResult(status -> assertThat(users.grantAdmin(id)).isEqualTo(1));
        return id;
    }
}
