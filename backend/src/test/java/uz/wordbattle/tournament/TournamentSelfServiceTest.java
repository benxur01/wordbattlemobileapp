package uz.wordbattle.tournament;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.BDDMockito.given;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.mockito.ArgumentCaptor;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;
import uz.wordbattle.admin.AdminAuditLogRepository;
import uz.wordbattle.common.ApiException;
import uz.wordbattle.friend.FriendService;
import uz.wordbattle.ws.SocketRegistry;

/**
 * The friends-screen "Turnir tashkil qilish": an ordinary player runs the
 * whole thing an admin otherwise would — create, invite, start — restricted to
 * their own friends and never touching {@link AdminAuditLogRepository}, since
 * this is a player acting on their own tournament rather than an admin acting
 * on somebody else's account.
 */
@SpringBootTest
@AutoConfigureMockMvc
class TournamentSelfServiceTest {

    @Autowired
    private MockMvc mvc;

    @Autowired
    private ObjectMapper mapper;

    @Autowired
    private TournamentService tournaments;

    @Autowired
    private FriendService friends;

    @Autowired
    private AdminAuditLogRepository auditLog;

    @Autowired
    private SocketRegistry sockets;

    @Test
    void aPlayerCanOrganizeATournamentAmongFriendsAndStartItOnceEveryoneAccepts() throws Exception {
        long before = auditLog.count();

        long organizerId = createPlayer("selforg0");
        long[] friendIds = {createPlayer("selffr1"), createPlayer("selffr2"), createPlayer("selffr3"), createPlayer("selffr4")};
        for (long friendId : friendIds) befriend(organizerId, friendId);

        TournamentEntity tournament =
                tournaments.createByUser(organizerId, "Do'stlar turniri", 4, TournamentEntity.Visibility.PRIVATE);
        assertThat(tournament.getCreatedByAdminId()).isEqualTo(organizerId);
        assertThat(tournament.getVisibility()).isEqualTo(TournamentEntity.Visibility.PRIVATE);

        for (long friendId : friendIds) tournaments.inviteByUser(organizerId, tournament.getId(), friendId);
        for (long friendId : friendIds) tournaments.accept(friendId, tournament.getId());

        TournamentEntity started = tournaments.startByUser(organizerId, tournament.getId());
        assertThat(started.getStatus()).isEqualTo(TournamentEntity.Status.IN_PROGRESS);

        // Readable by those who play in it, same as an admin's tournament, and
        // names its organizer. For anybody else it is not there.
        assertThat(tournaments.detail(tournament.getId(), friendIds[3]).organizer().id()).isEqualTo(organizerId);
        String outsider = login("SelfOutsider");
        mvc.perform(get("/api/tournaments/" + tournament.getId()).header("Authorization", "Bearer " + outsider))
                .andExpect(status().isNotFound());

        // None of this touched the admin audit log.
        assertThat(auditLog.count()).isEqualTo(before);
    }

    @Test
    void invitingSomeoneWhoIsNotAFriendIsRefused() {
        long organizerId = createPlayer("selfnf0");
        long strangerId = createPlayer("selfnf1");
        TournamentEntity tournament =
                tournaments.createByUser(organizerId, "Yopiq davra", 4, TournamentEntity.Visibility.PRIVATE);

        assertThatThrownBy(() -> tournaments.inviteByUser(organizerId, tournament.getId(), strangerId))
                .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.code()).isEqualTo("not_friends"));
    }

    @Test
    void onlyTheOrganizerMayInviteOrStartTheirOwnTournament() {
        long organizerId = createPlayer("selfown0");
        long otherId = createPlayer("selfown1");
        long friendId = createPlayer("selfown2");
        befriend(otherId, friendId);
        TournamentEntity tournament =
                tournaments.createByUser(organizerId, "Boshqasiniki", 4, TournamentEntity.Visibility.PRIVATE);

        // It is private, so somebody with no part in it is not told that there is one.
        assertThatThrownBy(() -> tournaments.inviteByUser(otherId, tournament.getId(), friendId))
                .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.code()).isEqualTo("tournament_not_found"));
        assertThatThrownBy(() -> tournaments.startByUser(otherId, tournament.getId()))
                .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.code()).isEqualTo("tournament_not_found"));

        befriend(organizerId, otherId);
        tournaments.inviteByUser(organizerId, tournament.getId(), otherId);
        assertThatThrownBy(() -> tournaments.inviteByUser(otherId, tournament.getId(), friendId))
                .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.code()).isEqualTo("not_organizer"));
        assertThatThrownBy(() -> tournaments.startByUser(otherId, tournament.getId()))
                .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.code()).isEqualTo("not_organizer"));
    }

    /**
     * The organizer's own way out of a tournament nobody can finish — a
     * friend who never accepts, say. Nobody else's tournament may be touched
     * through the same call.
     */
    @Test
    void theOrganizerCanCancelTheirOwnTournamentButNobodyElsesCanBeCancelledThisWay() {
        long organizerId = createPlayer("selfcancel0");
        long strangerId = createPlayer("selfcancel1");
        TournamentEntity tournament =
                tournaments.createByUser(organizerId, "O'zimniki", 4, TournamentEntity.Visibility.PRIVATE);

        assertThatThrownBy(() -> tournaments.cancelByUser(strangerId, tournament.getId()))
                .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.code()).isEqualTo("tournament_not_found"));
        befriend(organizerId, strangerId);
        tournaments.inviteByUser(organizerId, tournament.getId(), strangerId);
        assertThatThrownBy(() -> tournaments.cancelByUser(strangerId, tournament.getId()))
                .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.code()).isEqualTo("not_organizer"));

        TournamentEntity cancelled = tournaments.cancelByUser(organizerId, tournament.getId());
        assertThat(cancelled.getStatus()).isEqualTo(TournamentEntity.Status.CANCELLED);
    }

    @Test
    void onlyTheOrganizerCanReadTheirTournamentParticipantList() throws Exception {
        String organizer = login("RosterOwner");
        long organizerId = userId(organizer);
        String outsider = login("RosterOutsider");
        TournamentEntity tournament = tournaments.createByUser(
                organizerId, "Yopiq ro'yxat", 4, TournamentEntity.Visibility.PRIVATE);

        mvc.perform(get("/api/tournaments/" + tournament.getId() + "/participants")
                        .header("Authorization", "Bearer " + outsider))
                .andExpect(status().isNotFound())
                .andExpect(jsonPath("$.code").value("tournament_not_found"));
        // Nor is it for somebody invited, who may see the tournament itself.
        long outsiderId = userId(outsider);
        befriend(organizerId, outsiderId);
        tournaments.inviteByUser(organizerId, tournament.getId(), outsiderId);
        mvc.perform(get("/api/tournaments/" + tournament.getId() + "/participants")
                        .header("Authorization", "Bearer " + outsider))
                .andExpect(status().isForbidden())
                .andExpect(jsonPath("$.code").value("not_organizer"));
        tournaments.removeByUser(organizerId, tournament.getId(), outsiderId);

        JsonNode rows = json(get("/api/tournaments/" + tournament.getId() + "/participants")
                .header("Authorization", "Bearer " + organizer));
        assertThat(rows.size()).isZero();
    }

    @Test
    void selfServiceCreationRefusesAnythingOtherThanAPowerOfTwoUpTo32() throws Exception {
        String player = login("SelfSizePlayer");
        mvc.perform(post("/api/tournaments")
                        .header("Authorization", "Bearer " + player)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"name\":\"Noto'g'ri\",\"size\":6}"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("invalid_size"));
    }

    @Test
    void selfServiceCreationRefusesAnInvalidVisibility() throws Exception {
        String player = login("SelfVisPlayer");
        mvc.perform(post("/api/tournaments")
                        .header("Authorization", "Bearer " + player)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"name\":\"Noto'g'ri\",\"size\":4,\"visibility\":\"nonsense\"}"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("invalid_visibility"));
    }

    @Test
    void selfServiceCreationDefaultsToPrivateButHonoursAnExplicitPublicRequest() throws Exception {
        String player = login("SelfVisDefault");

        JsonNode defaultCreated = json(post("/api/tournaments")
                .header("Authorization", "Bearer " + player)
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"name\":\"Standart\",\"size\":4}"));
        assertThat(defaultCreated.get("visibility").asText()).isEqualTo("private");

        JsonNode publicCreated = json(post("/api/tournaments")
                .header("Authorization", "Bearer " + player)
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"name\":\"Ommaviy\",\"size\":4,\"visibility\":\"public\"}"));
        assertThat(publicCreated.get("visibility").asText()).isEqualTo("public");
    }

    /**
     * The whole point of adding a {@code PUBLIC} choice to self-service create:
     * a stranger nobody invited can seat themselves through {@link
     * TournamentService#join}, the same way they could on a {@code GLOBAL}
     * tournament.
     */
    @Test
    void aStrangerCanJoinAPublicSelfServiceTournamentWithNoInviteAndOrganizerIsNotified() throws Exception {
        long organizerId = createPlayer("selfpub0");
        long strangerId = createPlayer("selfpub1");
        TournamentEntity tournament =
                tournaments.createByUser(organizerId, "Ommaviy turnir", 4, TournamentEntity.Visibility.PUBLIC);

        WebSocketSession socket = mock(WebSocketSession.class);
        given(socket.isOpen()).willReturn(true);
        sockets.register(organizerId, socket);
        try {
            tournaments.join(strangerId, tournament.getId());

            ArgumentCaptor<TextMessage> captor = ArgumentCaptor.forClass(TextMessage.class);
            verify(socket).sendMessage(captor.capture());
            JsonNode frame = mapper.readTree(captor.getValue().getPayload());
            assertThat(frame.get("type").asText()).isEqualTo("tournament.bracket_update");
            assertThat(frame.get("payload").get("tournamentId").asLong()).isEqualTo(tournament.getId());
        } finally {
            sockets.unregister(organizerId, socket);
        }

        assertThat(tournaments.participantViews(tournament.getId()))
                .anySatisfy(p -> {
                    assertThat(p.userId()).isEqualTo(strangerId);
                    assertThat(p.status()).isEqualTo("accepted");
                });
    }

    /**
     * The other way a public tournament fills: its organizer's own friends
     * accepting invites, which starts nothing. It is still open and has no seat
     * left, and a stranger let in then would be the fifth of four.
     */
    @Test
    void aPublicTournamentFilledByInvitesTakesNoMoreStrangers() throws Exception {
        long organizerId = createPlayer("selffull");
        TournamentEntity tournament =
                tournaments.createByUser(organizerId, "To'lgan ommaviy", 4, TournamentEntity.Visibility.PUBLIC);
        for (int i = 0; i < 4; i++) {
            long friendId = createPlayer("selffull" + i);
            befriend(organizerId, friendId);
            tournaments.inviteByUser(organizerId, tournament.getId(), friendId);
            tournaments.accept(friendId, tournament.getId());
        }

        String stranger = login("SelfFullStranger");
        mvc.perform(post("/api/tournaments/" + tournament.getId() + "/join")
                        .header("Authorization", "Bearer " + stranger))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.code").value("tournament_full"))
                .andExpect(jsonPath("$.message").value("Turnirda bo'sh joy qolmagan"));

        assertThat(tournaments.startByUser(organizerId, tournament.getId()).getStatus())
                .isEqualTo(TournamentEntity.Status.IN_PROGRESS);
    }

    @Test
    void anOrdinaryPlayerCanCreateInviteAndStartOverRestWithNoAdminRole() throws Exception {
        String organizer = login("RestOrganizer");
        long organizerId = userId(organizer);
        long friendId = createPlayer("restfriend0");
        befriend(organizerId, friendId);

        JsonNode created = json(post("/api/tournaments")
                .header("Authorization", "Bearer " + organizer)
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"name\":\"Rest turniri\",\"size\":4}"));
        long tournamentId = created.get("id").asLong();

        mvc.perform(post("/api/tournaments/" + tournamentId + "/invite")
                        .header("Authorization", "Bearer " + organizer)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"userId\":" + friendId + "}"))
                .andExpect(status().isOk());

        JsonNode participants = json(get("/api/tournaments/" + tournamentId + "/participants")
                .header("Authorization", "Bearer " + organizer));
        assertThat(participants).hasSize(1);
        assertThat(participants.get(0).get("status").asText()).isEqualTo("invited");
    }

    // --------------------------------------------------------------- helpers

    private void befriend(long a, long b) {
        friends.accept(b, friends.sendRequest(a, b).getId());
    }

    private long createPlayer(String nickname) {
        String token = login(nickname);
        claim(token, nickname);
        return userId(token);
    }

    private String login(String name) {
        try {
            String body = mvc.perform(post("/api/auth/dev")
                            .contentType(MediaType.APPLICATION_JSON)
                            .content("{\"displayName\":\"" + name + "\"}"))
                    .andExpect(status().isOk())
                    .andReturn()
                    .getResponse()
                    .getContentAsString();
            return mapper.readTree(body).get("token").asText();
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    private void claim(String token, String nickname) {
        try {
            mvc.perform(put("/api/users/me/nickname")
                            .header("Authorization", "Bearer " + token)
                            .contentType(MediaType.APPLICATION_JSON)
                            .content("{\"nickname\":\"" + nickname + "\"}"))
                    .andExpect(status().isOk());
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    private long userId(String token) {
        try {
            String body = mvc.perform(get("/api/users/me").header("Authorization", "Bearer " + token))
                    .andExpect(status().isOk())
                    .andReturn()
                    .getResponse()
                    .getContentAsString();
            return mapper.readTree(body).get("id").asLong();
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    private JsonNode json(org.springframework.test.web.servlet.RequestBuilder request) throws Exception {
        return mapper.readTree(mvc.perform(request)
                .andExpect(status().isOk())
                .andReturn()
                .getResponse()
                .getContentAsString());
    }
}
