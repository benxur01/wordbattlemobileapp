package uz.wordbattle.user;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.BDDMockito.given;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.util.List;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import uz.wordbattle.admin.PanelSession;
import uz.wordbattle.auth.GoogleAuthService;
import uz.wordbattle.friend.FriendService;
import uz.wordbattle.match.DuelService;
import uz.wordbattle.match.InviteService;
import uz.wordbattle.moderation.BlockService;
import uz.wordbattle.tournament.TournamentEntity;
import uz.wordbattle.tournament.TournamentService;
import uz.wordbattle.ws.OnlinePlayers;
import uz.wordbattle.ws.OnlinePlayers.Phone;
import uz.wordbattle.ws.SocketRegistry;

/**
 * What a player is shown of another: the name they chose here, and not the one
 * on their passport, which is what Google has.
 */
@SpringBootTest
@AutoConfigureMockMvc
class WhatOthersSeeTest {

    private static final String REAL_NAME = "Haqiqiy Ismova";

    @Autowired
    private PanelSession panel;

    @Autowired
    private MockMvc mvc;

    @Autowired
    private ObjectMapper mapper;

    @Autowired
    private JdbcTemplate jdbc;

    @Autowired
    private FriendService friends;

    @Autowired
    private DuelService duels;

    @Autowired
    private InviteService invites;

    @Autowired
    private BlockService blocks;

    @Autowired
    private TournamentService tournaments;

    @Autowired
    private SocketRegistry sockets;

    @MockitoBean
    private GoogleAuthService google;

    private OnlinePlayers online;

    @BeforeEach
    void goOnline() {
        online = new OnlinePlayers(sockets);
    }

    @AfterEach
    void goOffline() {
        online.disconnectAll();
    }

    private MockHttpServletResponse send(MockHttpServletRequestBuilder request, String token, String body)
            throws Exception {
        if (token != null) request.headers(panel.of(token));
        if (body != null) request.contentType(MediaType.APPLICATION_JSON).content(body);
        return mvc.perform(request).andReturn().getResponse();
    }

    private String read(String path, String token) throws Exception {
        MockHttpServletResponse response = send(get(path), token, null);
        assertThat(response.getStatus()).as(path).isEqualTo(200);
        return response.getContentAsString();
    }

    private JsonNode signIn(String name) throws Exception {
        return mapper.readTree(
                send(post("/api/auth/dev"), null, "{\"displayName\":\"" + name + "\"}").getContentAsString());
    }

    private void nickname(String token, String nickname) throws Exception {
        assertThat(send(put("/api/users/me/nickname"), token, "{\"nickname\":\"" + nickname + "\"}").getStatus())
                .isEqualTo(200);
    }

    @Test
    void nobodyReadsTheRealNameOfSomebodyWithANickname() throws Exception {
        JsonNode her = signIn(REAL_NAME);
        String herToken = her.get("token").asText();
        long herId = her.path("user").path("id").asLong();
        nickname(herToken, "taxallus_x1");
        JsonNode other = signIn("Boshqa");
        String token = other.get("token").asText();
        long otherId = other.path("user").path("id").asLong();
        nickname(token, "boshqa_x1");
        friends.sendRequest(herId, otherId);
        assertThat(read("/api/friends/requests", token)).contains("taxallus_x1").doesNotContain(REAL_NAME);
        friends.sendRequest(otherId, herId);

        Phone phone = online.connect(otherId);
        online.connect(herId);
        TournamentEntity tournament =
                tournaments.createByUser(herId, "Turnir", 4, TournamentEntity.Visibility.PUBLIC);
        tournaments.inviteByUser(herId, tournament.getId(), otherId);
        assertThat(duels.start(herId, otherId)).isNotNull();
        duels.forfeitAndAwaitSettlement(otherId);
        invites.send(herId, otherId);
        invites.cancelAllFor(herId);

        assertThat(phone.types()).contains("match.found", "invite.incoming", "tournament.invite", "duel.finished");
        for (String type : List.copyOf(phone.types())) {
            assertThat(phone.payloadsOf(type).toString()).as(type).doesNotContain(REAL_NAME);
        }
        for (String path : List.of(
                "/api/friends", "/api/users/" + herId + "/profile", "/api/users/search?q=taxallus_x", "/api/matches",
                "/api/leaderboard/global?limit=100", "/api/leaderboard/friends", "/api/tournaments/mine",
                "/api/friends/" + herId + "/head-to-head", "/api/tournaments/" + tournament.getId())) {
            assertThat(read(path, token)).as(path).contains("taxallus_x1").doesNotContain(REAL_NAME);
        }
        blocks.block(otherId, herId);
        assertThat(read("/api/users/me/blocks", token)).contains("taxallus_x1").doesNotContain(REAL_NAME);

        // She sees it herself, and so does whoever looks after the game.
        assertThat(read("/api/users/me", herToken)).contains(REAL_NAME);
        assertThat(read("/api/users/me/profile", herToken)).contains(REAL_NAME);
        jdbc.update("update users set is_admin = true where id = ?", otherId);
        assertThat(read("/api/admin/users/" + herId, token)).contains(REAL_NAME);
    }

    /** There has to be something to call them by until then. */
    @Test
    void untilThereIsANicknameTheNameStandsInForIt() throws Exception {
        long herId = signIn("Hali Taxallussiz").path("user").path("id").asLong();
        assertThat(read("/api/users/" + herId + "/profile", signIn("Kimdir").get("token").asText()))
                .contains("Hali Taxallussiz");
    }

    /** What stands before the @ is most of an address, and was shown to everybody. */
    @ParameterizedTest
    @CsvSource(
            value = {
                "malika.karimova@example.test | NULL                         | player",
                "malika.karimova@example.test | malika.karimova@example.test | player",
                "NULL                         | NULL                         | player",
                "malika.karimova@example.test | Malika                       | Malika"
            },
            delimiter = '|',
            nullValues = "NULL")
    void noNameIsMadeOutOfAnEmail(String email, String name, String shown) throws Exception {
        String subject = "name-" + email + name;
        given(google.verify("token")).willReturn(new GoogleAuthService.GoogleUser(subject, email, name));

        JsonNode signedIn = mapper.readTree(send(
                        post("/api/auth/google"), null, "{\"idToken\":\"token\",\"acceptedTerms\":true}")
                .getContentAsString());

        assertThat(signedIn.path("user").path("displayName").asText()).isEqualTo(shown);
    }

    @Test
    void whatIsWrittenForOthersToReadIsCleaned() throws Exception {
        JsonNode me = signIn("Yozuvchi");
        String token = me.get("token").asText();
        long id = me.path("user").path("id").asLong();

        assertThat(mapper.readTree(send(put("/api/users/me/city"), token, "{\"city\":\"Tosh\\u202e\\u0007kent\\n\"}")
                                .getContentAsString())
                        .path("city")
                        .asText())
                .isEqualTo("Toshkent");
        MockHttpServletResponse rude = send(put("/api/users/me/city"), token, "{\"city\":\"Jalab shahri\"}");
        assertThat(rude.getStatus()).isEqualTo(400);
        assertThat(mapper.readTree(rude.getContentAsString()).path("code").asText()).isEqualTo("city_offensive");
        assertThat(read("/api/users/me", token)).contains("Toshkent");
        assertThat(mapper.readTree(send(put("/api/users/me/city"), token, "{\"city\":\"\\u202e\"}")
                                .getContentAsString())
                        .path("city")
                        .asText(null))
                .isNull();

        assertThat(tournaments.createByUser(id, "\u202ERINRUT\u202C\nbiz", 4, TournamentEntity.Visibility.PRIVATE).getName())
                .isEqualTo("RINRUT biz");
        assertThat(mapper.readTree(send(post("/api/tournaments"), token, "{\"name\":\"\\u200b\\u202e\",\"size\":4}")
                                .getContentAsString())
                        .path("code")
                        .asText())
                .isEqualTo("name_required");

        JsonNode rival = signIn("O'quvchi");
        long rivalId = rival.path("user").path("id").asLong();
        Phone phone = online.connect(rivalId);
        Phone mine = online.connect(id);
        duels.start(id, rivalId);
        duels.sendChat(id, "sal\u202Eom\u0000\u0007");
        assertThat(phone.payloadOf("duel.chat").path("text").asText()).isEqualTo("salom");
        duels.sendChat(id, "\u202E\u200B");
        assertThat(mine.payloadOf("error").path("code").asText()).isEqualTo("empty_message");
        duels.forfeitAndAwaitSettlement(id);
    }
}
