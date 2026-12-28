package uz.wordbattle.ws;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.BDDMockito.willAnswer;

import com.fasterxml.jackson.annotation.JsonInclude;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.bean.override.mockito.MockitoSpyBean;
import org.springframework.web.socket.CloseStatus;
import org.springframework.web.socket.TextMessage;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;
import tools.jackson.databind.json.JsonMapper;
import uz.wordbattle.auth.JwtService;
import uz.wordbattle.friend.FriendService;
import uz.wordbattle.match.DuelService;
import uz.wordbattle.match.DuelSession;
import uz.wordbattle.match.MatchResultService;
import uz.wordbattle.match.MatchmakingService;
import uz.wordbattle.match.TeamDuelService;
import uz.wordbattle.match.TeamDuelSession;
import uz.wordbattle.match.TeamMatchmakingService;
import uz.wordbattle.match.TeamService;
import uz.wordbattle.tournament.TournamentEntity;
import uz.wordbattle.tournament.TournamentMatch;
import uz.wordbattle.tournament.TournamentMatchRepository;
import uz.wordbattle.tournament.TournamentRepository;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserRepository;
import uz.wordbattle.user.UserService;
import uz.wordbattle.ws.OnlinePlayers.Phone;

/**
 * What a connection opens with: the server's word on what the player is in the
 * middle of, for an app that may still be showing them something else.
 *
 * <p>The phones here are stand-ins, but they go through the same handler a real
 * one does, so the frames and their order are the real ones.
 */
@SpringBootTest
class HelloStateTest {

    @Autowired
    private GameSocketHandler handler;

    @Autowired
    private SocketRegistry sockets;

    @Autowired
    private DuelService duels;

    @Autowired
    private TeamDuelService teamDuels;

    @Autowired
    private TeamService teams;

    @Autowired
    private MatchmakingService matchmaking;

    @Autowired
    private TeamMatchmakingService teamMatchmaking;

    @Autowired
    private UserRepository users;

    @Autowired
    private UserService accounts;

    @Autowired
    private TournamentRepository tournaments;

    @Autowired
    private TournamentMatchRepository matches;

    @Autowired
    private JwtService jwt;

    @MockitoSpyBean
    private MatchResultService results;

    @MockitoSpyBean
    private FriendService friends;

    private final CountDownLatch letTheSettlementGo = new CountDownLatch(1);

    private OnlinePlayers online;
    private long me;
    private long rival;

    @BeforeEach
    void players() {
        online = new OnlinePlayers(sockets);
        me = player("Men");
        rival = player("Raqib");
    }

    @AfterEach
    void tearDown() {
        letTheSettlementGo.countDown();
        for (long id : List.of(me, rival)) {
            matchmaking.leave(id);
            duels.forfeitAndAwaitSettlement(id);
            teamDuels.forfeitAndAwaitSettlement(id);
            teams.disbandFor(id, "cancelled");
        }
        online.disconnectAll();
    }

    /** The answer after a restart, when the board and the team on the screen are the app's alone. */
    @Test
    void whoeverIsInNothingIsToldSoInSoManyWords() throws Exception {
        JsonNode state = dial(me).payloadOf("hello").path("state");

        for (String field : List.of("duelId", "teamDuelId", "team", "queue")) {
            assertThat(state.has(field)).as(field).isTrue();
            assertThat(state.get(field).isNull()).as(field).isTrue();
        }
        assertThat(state.path("missedResult").isBoolean()).isTrue();
        assertThat(state.path("missedResult").asBoolean()).isFalse();
    }

    /** Beside the rules that were always there: how many duels with one opponent move the rating in a day. */
    @Test
    void theRulesSayHowManyDuelsWithOneOpponentAreRated() throws Exception {
        JsonNode rules = dial(me).payloadOf("hello").path("rules");

        assertThat(rules.path("ratedDuelsPerPairPerDay").asInt()).isEqualTo(3);
        assertThat(rules.path("turnSeconds").isInt()).isTrue();
        assertThat(rules.path("minWordLength").isInt()).isTrue();
        assertThat(rules.path("wordsToWin").isInt()).isTrue();
        assertThat(rules.path("inviteTimeoutSeconds").isInt()).isTrue();
    }

    /**
     * The server leaves nulls out of everything it writes, and an app cannot
     * tell a field that was left out from a server too old to have it.
     */
    @Test
    void whatIsNotThereIsWrittenEvenWhereNullsAreLeftOut() throws Exception {
        ObjectMapper asInProduction = JsonMapper.builder()
                .changeDefaultPropertyInclusion(nulls -> nulls.withValueInclusion(JsonInclude.Include.NON_NULL))
                .build();

        String nothing = asInProduction.writeValueAsString(new LiveState(null, null, null, null, false));
        assertThat(nothing)
                .isEqualTo("{\"duelId\":null,\"teamDuelId\":null,\"team\":null,\"queue\":null,\"missedResult\":false}");

        String team = asInProduction.writeValueAsString(new LiveState.Team(7, List.of(), LiveState.FORMED, null));
        assertThat(team).isEqualTo("{\"teamId\":7,\"members\":[],\"state\":\"formed\",\"queuedSince\":null}");
    }

    @Test
    void aDuelThatIsStillOnIsNamedAndItsBoardFollows() throws Exception {
        dial(me);
        dial(rival);
        DuelSession duel = duels.start(me, rival);

        Phone back = dial(me);

        JsonNode state = back.payloadOf("hello").path("state");
        assertThat(state.path("duelId").asText()).isEqualTo(duel.id());
        assertThat(state.path("missedResult").asBoolean()).isFalse();
        assertThat(back.types()).startsWith("hello").endsWith("duel.update");
        assertThat(back.payloadOf("duel.update").path("duelId").asText()).isEqualTo(duel.id());
    }

    @Test
    void aSearchThatIsStillOnIsNamedWithTheTimeItBegan() throws Exception {
        dial(me);
        matchmaking.join(me);
        Instant since = matchmaking.queuedSince(me).orElseThrow();

        assertThat(dial(me).payloadOf("hello").path("state").path("queue").path("since").asText())
                .isEqualTo(since.toString());

        // And a duel ends it, whatever the queue has got round to noticing.
        duels.start(me, rival);
        assertThat(dial(me).payloadOf("hello").path("state").path("queue").isNull()).isTrue();
    }

    @Test
    void aTeamIsNamedWithBothItsMembersAndWhatItIsDoing() throws Exception {
        long mate = player("Sherik");
        long other = player("Boshqa");
        for (long id : List.of(me, mate, rival, other)) dial(id);
        TeamService.Team team = teams.form(mate, me);
        try {
            JsonNode formed = dial(me).payloadOf("hello").path("state").path("team");
            assertThat(formed.path("teamId").asLong()).isEqualTo(team.id());
            assertThat(formed.path("state").asText()).isEqualTo("formed");
            assertThat(formed.path("queuedSince").isNull()).isTrue();
            assertThat(formed.path("members")).extracting(member -> member.path("id").asLong())
                    .containsExactly(mate, me);
            assertThat(formed.path("members").get(0).path("displayName").asText()).isEqualTo("Sherik");

            teamMatchmaking.join(me);
            JsonNode queued = dial(me).payloadOf("hello").path("state").path("team");
            assertThat(queued.path("state").asText()).isEqualTo("queued");
            assertThat(queued.path("queuedSince").asText())
                    .isEqualTo(teamMatchmaking.queuedSince(team.id()).orElseThrow().toString());

            TeamDuelSession duel = teamDuels.start(mate, me, rival, other);
            Phone playing = dial(me);
            JsonNode state = playing.payloadOf("hello").path("state");
            assertThat(state.path("team").path("state").asText()).isEqualTo("playing");
            assertThat(state.path("team").path("queuedSince").isNull()).isTrue();
            assertThat(state.path("teamDuelId").asText()).isEqualTo(duel.id());
            assertThat(state.path("duelId").isNull()).isTrue();
            assertThat(playing.types()).startsWith("hello").endsWith("team_duel.update");
        } finally {
            teamDuels.forfeitAndAwaitSettlement(me);
        }
    }

    /** The team went when the connection did. Nobody was there to be told, which is how the app came to keep it. */
    @Test
    void aTeamThatDidNotOutliveTheConnectionIsNotThereAnyMore() throws Exception {
        long mate = player("Sherik");
        Phone gone = dial(me);
        dial(mate);
        teams.form(me, mate);

        handler.afterConnectionClosed(gone.session, CloseStatus.NO_CLOSE_FRAME);

        assertThat(dial(me).payloadOf("hello").path("state").path("team").isNull()).isTrue();
    }

    /** The phone was back before the server had finished with the socket it lost, and had been told of the team. */
    @Test
    void aTeamThatIsBrokenUpBehindTheHelloIsTakenBack() throws Exception {
        long mate = player("Sherik");
        dial(mate);
        TeamService.Team team = teams.form(me, mate);
        Phone back = dial(me);
        assertThat(back.payloadOf("hello").path("state").path("team").path("teamId").asLong()).isEqualTo(team.id());

        teams.cancelAllFor(me);

        assertThat(back.payloadOf("team.disbanded").path("teamId").asLong()).isEqualTo(team.id());
    }

    @Test
    void aResultThatWasMissedIsAnnouncedAndFollowsOnce() throws Exception {
        Phone gone = dial(me);
        dial(rival);
        DuelSession duel = duels.start(me, rival);
        handler.afterConnectionClosed(gone.session, CloseStatus.NO_CLOSE_FRAME);
        duels.forfeitAndAwaitSettlement(rival);

        Phone back = dial(me);

        JsonNode state = back.payloadOf("hello").path("state");
        assertThat(state.path("duelId").isNull()).isTrue();
        assertThat(state.path("missedResult").asBoolean()).isTrue();
        assertThat(back.types()).startsWith("hello").endsWith("duel.finished");
        assertThat(back.payloadOf("duel.finished").path("duelId").asText()).isEqualTo(duel.id());

        Phone again = dial(me);
        assertThat(again.payloadOf("hello").path("state").path("missedResult").asBoolean()).isFalse();
        assertThat(again.types()).doesNotContain("duel.finished");
    }

    /**
     * The duel is over and its result is still being written down. Told that
     * there is neither a duel nor a result, the app would clear the board away a
     * moment before the result it belongs to arrives.
     */
    @Test
    void aResultThatIsStillBeingWrittenDownIsAnnouncedToo() throws Exception {
        CountDownLatch settling = new CountDownLatch(1);
        willAnswer(invocation -> {
            settling.countDown();
            letTheSettlementGo.await(10, TimeUnit.SECONDS);
            return invocation.callRealMethod();
        }).given(results).record(any(), anyLong(), any());
        Phone gone = dial(me);
        dial(rival);
        DuelSession duel = duels.start(me, rival);
        handler.afterConnectionClosed(gone.session, CloseStatus.NO_CLOSE_FRAME);
        duels.forfeit(rival);
        assertThat(settling.await(5, TimeUnit.SECONDS)).isTrue();

        Phone back = dial(me);

        JsonNode state = back.payloadOf("hello").path("state");
        assertThat(state.path("duelId").isNull()).isTrue();
        assertThat(state.path("missedResult").asBoolean()).isTrue();
        assertThat(back.types()).doesNotContain("duel.finished");

        letTheSettlementGo.countDown();
        assertThat(back.awaitPayloadOf("duel.finished").path("duelId").asText()).isEqualTo(duel.id());
    }

    /**
     * A duel that ends while its player is being greeted. The result used to be
     * able to overtake the greeting, and an app told afterwards that it is in
     * that duel would go back to a board nothing will ever move again.
     */
    @Test
    void nothingOvertakesTheHello() throws Exception {
        dial(me);
        dial(rival);
        DuelSession duel = duels.start(me, rival);
        AtomicReference<List<String>> heardMeanwhile = new AtomicReference<>();
        willAnswer(invocation -> {
            // As late in the greeting as a test can get at: the duel is over,
            // settled and reported before the summary is put together.
            duels.forfeitAndAwaitSettlement(rival);
            sockets.sendError(me, "meanwhile", "...");
            heardMeanwhile.set(List.copyOf(online.connect(me).types()));
            return invocation.callRealMethod();
        }).given(friends).pendingRequestCount(me);

        Phone back = dial(me);

        assertThat(heardMeanwhile.get()).as("before the hello").isEmpty();
        assertThat(back.types()).containsExactly("hello", "duel.finished", "error");
        JsonNode state = back.payloadOf("hello").path("state");
        assertThat(state.path("duelId").isNull()).isTrue();
        assertThat(state.path("missedResult").asBoolean()).isTrue();
        assertThat(back.payloadOf("duel.finished").path("duelId").asText()).isEqualTo(duel.id());
    }

    /** The other device is on its way out, and closing its board there must not cost the player the duel here. */
    @Test
    void aDeviceThatHasBeenReplacedNoLongerSpeaksForThePlayer() throws Exception {
        Phone old = dial(me);
        dial(rival);
        DuelSession duel = duels.start(me, rival);
        Phone current = dial(me);

        handler.handleMessage(old.session, frame("duel.forfeit"));
        assertThat(duel.finished()).isFalse();
        assertThat(duels.isPlaying(me)).isTrue();

        handler.handleMessage(current.session, frame("duel.forfeit"));
        assertThat(duel.finished()).isTrue();
    }

    // ------------------------------------------ what was decided in their absence

    /**
     * A phone that has dropped out of the network counts as connected until a
     * write to it fails, and everything it is sent until then reaches nobody.
     */
    @Test
    void whatWasSentToAPhoneThatHadGoneSilentIsToldAgain() throws Exception {
        Phone silent = dial(me);
        long matchId = lostWithoutADuel(me);
        handler.afterConnectionClosed(silent.session, CloseStatus.NO_CLOSE_FRAME);

        Phone back = dial(me);

        assertThat(back.payloadOf("tournament.match_walkover").path("match").path("tournamentMatchId").asLong())
                .isEqualTo(matchId);
        assertThat(back.types()).startsWith("hello");
    }

    @Test
    void whatAPhoneWasThereToHearIsNotRepeated() throws Exception {
        Phone phone = dial(me);
        lostWithoutADuel(me);
        handler.handleMessage(phone.session, frame("ping"));
        handler.afterConnectionClosed(phone.session, CloseStatus.NO_CLOSE_FRAME);

        assertThat(dial(me).types()).doesNotContain("tournament.match_walkover");
    }

    /** Whoever has to sign in again before they can be told anything has missed no less than the others. */
    @Test
    void signingInIsNotHavingBeenTold() throws Exception {
        String nickname = "qaytdim" + System.nanoTime() % 1_000_000;
        long byPassword = accounts.registerWithPassword(nickname, "parolim-123", true).getId();
        String subject = "google-" + System.nanoTime();
        long byGoogle = accounts.findOrCreateByGoogleSubject(subject, "Qaytgan", true).getId();
        for (long id : List.of(byPassword, byGoogle)) {
            handler.afterConnectionClosed(dial(id).session, CloseStatus.NORMAL);
            lostWithoutADuel(id);
        }

        accounts.authenticateWithPassword(nickname, "parolim-123");
        accounts.findOrCreateByGoogleSubject(subject, "Qaytgan", false);

        for (long id : List.of(byPassword, byGoogle)) {
            assertThat(dial(id).types()).contains("tournament.match_walkover");
        }
    }

    /** A match this player was meant to play and that somebody else has just been given instead. */
    private long lostWithoutADuel(long loser) {
        TournamentEntity tournament = tournaments.save(new TournamentEntity("Kelmagan jang", 4, rival));
        TournamentMatch match = new TournamentMatch(tournament.getId(), 1, 0);
        match.setPlayerOneUserId(rival);
        match.setPlayerTwoUserId(loser);
        match.decideWithoutPlay(rival, Instant.now());
        return matches.save(match).getId();
    }

    private TextMessage frame(String type) throws Exception {
        return new TextMessage(new ObjectMapper().writeValueAsString(Map.of("type", type, "payload", Map.of())));
    }

    private Phone dial(long userId) throws Exception {
        User user = users.findById(userId).orElseThrow();
        return online.dial(userId, jwt.issue(userId, user.getTokenGeneration()), handler);
    }

    private long player(String displayName) {
        return users.save(User.withoutProvider(displayName)).getId();
    }
}
