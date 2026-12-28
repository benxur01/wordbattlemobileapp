package uz.wordbattle.tournament;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.catchThrowableOfType;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.persistence.EntityManagerFactory;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.function.LongFunction;
import org.hibernate.SessionFactory;
import org.hibernate.stat.Statistics;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.mock.web.MockHttpServletResponse;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;
import uz.wordbattle.auth.JwtService;
import uz.wordbattle.common.ApiException;
import uz.wordbattle.friend.FriendService;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserRepository;

/**
 * A private tournament is its own people's business. Ids are handed out one
 * after another, so whoever is not one of them has to be told exactly what they
 * would be told of an id nobody has been given yet: any difference, on any
 * route, is a way to count through them.
 */
@SpringBootTest
@AutoConfigureMockMvc
class PrivateTournamentTest {

    private static final long MISSING = 987_654_321L;

    @Autowired
    private MockMvc mvc;

    @Autowired
    private ObjectMapper mapper;

    @Autowired
    private TournamentService tournaments;

    @Autowired
    private TournamentMatchRepository matches;

    @Autowired
    private FriendService friends;

    @Autowired
    private UserRepository users;

    @Autowired
    private JwtService jwt;

    @Autowired
    private PlatformTransactionManager transactionManager;

    @Autowired
    private EntityManagerFactory entityManagers;

    private long organizer;
    private long admin;
    private long stranger;

    @BeforeEach
    void somebodyOfEveryKind() {
        organizer = player("Yopiq tashkilotchi");
        stranger = player("Yopiq begona");
        admin = player("Yopiq admin");
        new TransactionTemplate(transactionManager).executeWithoutResult(status -> users.grantAdmin(admin));
    }

    @Test
    void aPrivateOneIsShownToItsOwnPeopleBeforeItStartsAndAfter() throws Exception {
        TournamentEntity tournament = privateOne();
        List<Long> seated = fill(tournament);
        long invited = invite(tournament, "Yopiq javobsiz");
        long declined = invite(tournament, "Yopiq rad etgan");
        tournaments.decline(declined, tournament.getId());
        long removed = invite(tournament, "Yopiq chiqarilgan");
        tournaments.removeByUser(organizer, tournament.getId(), removed);

        for (String state : List.of("open", "in_progress")) {
            if (state.equals("in_progress")) tournaments.startByUser(organizer, tournament.getId());
            for (long viewer : List.of(organizer, seated.get(0), seated.get(3), invited, admin)) {
                JsonNode detail = mapper.readTree(answer(get(detail(tournament.getId())), viewer).body());
                assertThat(detail.path("name").asText()).as(state).isEqualTo("Yopiq davra");
                assertThat(detail.path("status").asText()).isEqualTo(state);
            }
            for (long viewer : List.of(stranger, declined, removed)) {
                assertThat(answer(get(detail(tournament.getId())), viewer))
                        .as(state)
                        .isEqualTo(answer(get(detail(MISSING)), viewer));
            }
        }
        assertThat(answer(get(detail(MISSING)), stranger).status()).isEqualTo(404);
        assertThat(answer(get(detail(MISSING)), stranger).body()).contains("tournament_not_found");
    }

    @Test
    void anAdministratorsIsNoDifferent() throws Exception {
        TournamentEntity tournament = tournaments.create(admin, "Admin davrasi", 4);
        long invited = player("Admin mehmoni");
        tournaments.invite(admin, tournament.getId(), invited);

        assertThat(answer(get(detail(tournament.getId())), invited).body()).contains("Admin davrasi");
        assertThat(answer(get(detail(tournament.getId())), stranger)).isEqualTo(answer(get(detail(MISSING)), stranger));
    }

    /** Each of the two for themselves: a partner is as much in it as the member the seat is kept under. */
    @Test
    void bothHalvesOfATeamSeeIt() throws Exception {
        TournamentEntity tournament = tournaments.createByUser(
                organizer, "Yopiq juftlar", 4, TournamentEntity.Visibility.PRIVATE, TournamentEntity.Format.TEAM);
        long primary = friend("Juft bir");
        long partner = friend("Juft ikki");
        tournaments.inviteTeamByUser(organizer, tournament.getId(), primary, partner);

        assertThat(answer(get(detail(tournament.getId())), primary).status()).isEqualTo(200);
        assertThat(answer(get(detail(tournament.getId())), partner).status()).isEqualTo(200);

        tournaments.decline(partner, tournament.getId());
        assertThat(answer(get(detail(tournament.getId())), primary).status()).isEqualTo(200);
        assertThat(answer(get(detail(tournament.getId())), partner).status()).isEqualTo(404);
    }

    /** Whatever they ask of it, and not only to look. */
    @Test
    void onEveryRouteAStrangerIsToldThereIsNoSuchTournament() throws Exception {
        TournamentEntity open = privateOne();
        fill(open);
        TournamentEntity started = privateOne();
        fill(started);
        tournaments.startByUser(organizer, started.getId());
        long acquaintance = player("Begonaning do'sti");
        friends.accept(acquaintance, friends.sendRequest(stranger, acquaintance).getId());
        String one = "{\"userId\":" + acquaintance + "}";
        String two = "{\"userId\":" + acquaintance + ",\"partnerUserId\":" + stranger + "}";

        Map<String, LongFunction<MockHttpServletRequestBuilder>> routes = new LinkedHashMap<>();
        routes.put("detail", id -> get(detail(id)));
        routes.put("participants", id -> get(detail(id) + "/participants"));
        for (String action : List.of("accept", "decline", "join", "start", "cancel")) {
            routes.put(action, id -> post(detail(id) + "/" + action));
        }
        for (String action : List.of("invite", "remove")) routes.put(action, id -> json(post(detail(id) + "/" + action), one));
        routes.put("invite-team", id -> json(post(detail(id) + "/invite-team"), two));

        Statistics statistics = entityManagers.unwrap(SessionFactory.class).getStatistics();
        statistics.setStatisticsEnabled(true);
        try {
            for (Map.Entry<String, LongFunction<MockHttpServletRequestBuilder>> route : routes.entrySet()) {
                Answer nothingThere = answer(route.getValue().apply(MISSING), stranger);
                long asked = statementsOf(statistics, route.getValue().apply(MISSING));
                assertThat(nothingThere.status()).as(route.getKey()).isEqualTo(404);
                for (TournamentEntity hidden : List.of(open, started)) {
                    assertThat(answer(route.getValue().apply(hidden.getId()), stranger))
                            .as(route.getKey())
                            .isEqualTo(nothingThere);
                    // The time it takes says as much as the words do, and is
                    // spent asking the database.
                    assertThat(statementsOf(statistics, route.getValue().apply(hidden.getId())))
                            .as("questions behind %s", route.getKey())
                            .isEqualTo(asked);
                }
            }
        } finally {
            statistics.setStatisticsEnabled(false);
        }
        assertThat(tournaments.require(open.getId()).getStatus()).isEqualTo(TournamentEntity.Status.OPEN);
    }

    /** Matches are numbered one after another too, and are asked for over the socket. */
    @Test
    void norIsTheirMatchThereForAStranger() {
        TournamentEntity tournament = privateOne();
        fill(tournament);
        tournaments.startByUser(organizer, tournament.getId());
        long matchId = matches.findByTournamentIdOrderByRoundAscSlotAsc(tournament.getId()).get(0).getId();

        ApiException missing = refusalOf(stranger, MISSING);
        ApiException hidden = refusalOf(stranger, matchId);
        assertThat(hidden.code()).isEqualTo(missing.code()).isEqualTo("match_not_found");
        assertThat(hidden).hasMessage(missing.getMessage());
        assertThat(hidden.status()).isEqualTo(missing.status());
        // Its organizer, who is not playing, may know that it is there.
        assertThat(refusalOf(organizer, matchId).code()).isEqualTo("not_your_match");
    }

    @Test
    void theListsNameItToNobodyElse() throws Exception {
        TournamentEntity hidden = privateOne();
        List<Long> seated = fill(hidden);
        long invited = invite(hidden, "Ro'yxat javobsiz");
        long declined = invite(hidden, "Ro'yxat rad etgan");
        tournaments.decline(declined, hidden.getId());
        TournamentEntity shown =
                tournaments.createByUser(organizer, "Ochiq davra", 4, TournamentEntity.Visibility.PUBLIC);
        fill(shown);
        tournaments.startByUser(organizer, hidden.getId());
        tournaments.startByUser(organizer, shown.getId());

        for (String list : List.of("/api/tournaments?size=100", "/api/tournaments/active")) {
            for (long viewer : List.of(organizer, seated.get(0), invited, admin)) {
                assertThat(idsIn(list, viewer)).as(list).contains(hidden.getId(), shown.getId());
            }
            for (long viewer : List.of(stranger, declined)) {
                assertThat(idsIn(list, viewer)).as(list).contains(shown.getId()).doesNotContain(hidden.getId());
            }
        }

        // Over, it is still theirs alone.
        tournaments.cancelByUser(organizer, hidden.getId());
        assertThat(idsIn("/api/tournaments?size=100", stranger)).doesNotContain(hidden.getId());
        assertThat(idsIn("/api/tournaments?size=100", seated.get(0))).contains(hidden.getId());
        tournaments.cancelByUser(organizer, shown.getId());
    }

    /** A Global one is stored as private, which only says that nobody lets themselves in. */
    @Test
    void publicAndGlobalOnesAreEverybodysAsTheyWere() throws Exception {
        TournamentEntity open =
                tournaments.createByUser(organizer, "Hammaniki", 4, TournamentEntity.Visibility.PUBLIC);
        TournamentEntity global = tournaments.createGlobalTournament(4, 0);

        for (long id : List.of(open.getId(), global.getId())) {
            assertThat(answer(get(detail(id)), stranger).status()).isEqualTo(200);
            assertThat(answer(get(detail(id) + "/participants"), stranger).status()).isEqualTo(403);
            assertThat(answer(post(detail(id) + "/cancel"), stranger).body()).contains("not_organizer");
        }
        assertThat(answer(post(detail(global.getId()) + "/join"), stranger).body()).contains("tournament_not_joinable");
        tournaments.cancel(admin, global.getId());
    }

    // --------------------------------------------------------------- helpers

    /** Everything a caller can tell one answer from another by, which when it was given is not. */
    private record Answer(int status, String body, List<String> headers) {}

    private Answer answer(MockHttpServletRequestBuilder request, long callerId) throws Exception {
        MockHttpServletResponse response = mvc.perform(request.header("Authorization", bearer(callerId)))
                .andReturn()
                .getResponse();
        List<String> headers = response.getHeaderNames().stream()
                .sorted()
                .map(name -> name + ": " + response.getHeaders(name))
                .toList();
        String body = response.getContentAsString().replaceAll(",\"timestamp\":\"[^\"]*\"", "");
        return new Answer(response.getStatus(), body, headers);
    }

    private long statementsOf(Statistics statistics, MockHttpServletRequestBuilder request) throws Exception {
        String token = bearer(stranger);
        statistics.clear();
        mvc.perform(request.header("Authorization", token)).andReturn();
        return statistics.getPrepareStatementCount();
    }

    private List<Long> idsIn(String list, long viewer) throws Exception {
        List<Long> ids = new ArrayList<>();
        for (JsonNode row : mapper.readTree(answer(get(list), viewer).body())) ids.add(row.path("id").asLong());
        return ids;
    }

    private ApiException refusalOf(long callerId, long matchId) {
        return catchThrowableOfType(ApiException.class, () -> tournaments.startMatch(callerId, matchId));
    }

    private static String detail(long id) {
        return "/api/tournaments/" + id;
    }

    private static MockHttpServletRequestBuilder json(MockHttpServletRequestBuilder request, String body) {
        return request.contentType(MediaType.APPLICATION_JSON).content(body);
    }

    private TournamentEntity privateOne() {
        return tournaments.createByUser(organizer, "Yopiq davra", 4, TournamentEntity.Visibility.PRIVATE);
    }

    /** Four friends of the organizer's, all of whom have said yes. */
    private List<Long> fill(TournamentEntity tournament) {
        List<Long> seated = new ArrayList<>();
        for (int i = 0; i < 4; i++) {
            long guest = invite(tournament, "Yopiq mehmon " + i);
            tournaments.accept(guest, tournament.getId());
            seated.add(guest);
        }
        return seated;
    }

    private long invite(TournamentEntity tournament, String name) {
        long guest = friend(name);
        tournaments.inviteByUser(organizer, tournament.getId(), guest);
        return guest;
    }

    private long friend(String name) {
        long friend = player(name);
        friends.accept(friend, friends.sendRequest(organizer, friend).getId());
        return friend;
    }

    private long player(String name) {
        return users.save(User.withoutProvider(name)).getId();
    }

    private String bearer(long userId) {
        return "Bearer " + jwt.issue(userId, users.findById(userId).orElseThrow().getTokenGeneration());
    }
}
