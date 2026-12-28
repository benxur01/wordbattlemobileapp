package uz.wordbattle.match;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyBoolean;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.BDDMockito.given;
import static org.mockito.BDDMockito.willAnswer;
import static org.mockito.BDDMockito.willThrow;
import static org.mockito.Mockito.spy;

import com.fasterxml.jackson.databind.JsonNode;
import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.LocalTime;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.dao.CannotAcquireLockException;
import org.springframework.data.domain.PageRequest;
import org.springframework.test.context.bean.override.mockito.MockitoSpyBean;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.friend.FriendService;
import uz.wordbattle.match.MatchEntity.EndReason;
import uz.wordbattle.rating.RatingHistory;
import uz.wordbattle.rating.RatingHistoryRepository;
import uz.wordbattle.tournament.TournamentEntity;
import uz.wordbattle.tournament.TournamentMatch;
import uz.wordbattle.tournament.TournamentMatchRepository;
import uz.wordbattle.tournament.TournamentService;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserRepository;
import uz.wordbattle.ws.OnlinePlayers;
import uz.wordbattle.ws.OnlinePlayers.Phone;
import uz.wordbattle.ws.SocketRegistry;

/**
 * Two people can play each other all day, and it is worth rating points three
 * times: what counts, what the players are told about it, and what cannot be
 * done to get a fourth.
 */
@SpringBootTest
class RatedDuelLimitTest {

    private static final ZoneId TASHKENT = ZoneId.of("Asia/Tashkent");

    @Autowired
    private DuelService duels;

    @Autowired
    private TeamDuelService teamDuels;

    @Autowired
    private MatchmakingService matchmaking;

    @Autowired
    private InviteService invites;

    @Autowired
    private TournamentService tournaments;

    @Autowired
    private TournamentMatchRepository tournamentMatches;

    @Autowired
    private FriendService friends;

    @Autowired
    private UserRepository users;

    @Autowired
    private MatchRepository matches;

    @Autowired
    private TeamMatchRepository teamMatches;

    @Autowired
    private RatingHistoryRepository ratingHistory;

    @Autowired
    private SocketRegistry sockets;

    @Autowired
    private AppProperties props;

    @MockitoSpyBean
    private MatchResultService results;

    @MockitoSpyBean
    private TeamMatchResultService teamResults;

    private final CountDownLatch letTheSettlementsGo = new CountDownLatch(1);
    private final List<Long> players = new ArrayList<>();
    private OnlinePlayers online;

    @BeforeEach
    void goOnline() {
        online = new OnlinePlayers(sockets);
    }

    @AfterEach
    void leaveNobodyFighting() {
        letTheSettlementsGo.countDown();
        for (long player : players) {
            matchmaking.leave(player);
            duels.forfeitAndAwaitSettlement(player);
            teamDuels.forfeitAndAwaitSettlement(player);
        }
        online.disconnectAll();
    }

    @Test
    void theFourthDuelOfTheDayIsPlayedForEverythingButTheRating() {
        long one = player("Kunlik bir");
        long two = player("Kunlik ikki");
        Phone phone = online.connect(one);
        // Whoever starts it: it is the same pair either way round.
        assertThat(playAndLose(one, two).rated()).isTrue();
        assertThat(playAndLose(two, one).rated()).isTrue();
        assertThat(playAndLose(one, two).rated()).isTrue();
        assertThat(phone.payloadOf("match.found").path("rated").asBoolean()).isTrue();
        assertThat(phone.payloadOf("duel.finished").path("rated").asBoolean()).isTrue();
        User before = user(one);
        User rivalBefore = user(two);

        DuelSession fourth = duels.start(one, two);

        // Told as it begins, again to an app that has to catch up, and at the end.
        assertThat(fourth.rated()).isFalse();
        assertThat(phone.payloadOf("match.found").path("rated").asBoolean()).isFalse();
        duels.sendState(fourth, one);
        assertThat(phone.payloadOf("duel.update").path("rated").asBoolean()).isFalse();
        duels.forfeitAndAwaitSettlement(two);
        JsonNode result = phone.payloadOf("duel.finished");
        assertThat(result.path("duelId").asText()).isEqualTo(fourth.id());
        assertThat(result.path("result").asText()).isEqualTo("win");
        assertThat(result.path("rated").asBoolean()).isFalse();
        assertThat(result.path("delta").asInt()).isZero();
        assertThat(result.path("ratingAfter").asInt()).isEqualTo(result.path("ratingBefore").asInt());

        User after = user(one);
        assertThat(after.getRating()).isEqualTo(before.getRating());
        assertThat(after.getRatingDeviation()).isEqualTo(before.getRatingDeviation());
        assertThat(after.getRatingPeriodAt()).isEqualTo(before.getRatingPeriodAt());
        assertThat(user(two).getRating()).isEqualTo(rivalBefore.getRating());
        assertThat(ratingPointsOf(one)).isEqualTo(3);
        assertThat(ratingPointsOf(two)).isEqualTo(3);
        // Everything else about it is a duel like any other.
        assertThat(after.getBattles()).isEqualTo(before.getBattles() + 1).isEqualTo(4);
        assertThat(after.getWins()).isEqualTo(before.getWins() + 1);
        assertThat(user(two).getBattles()).isEqualTo(4);
        List<MatchEntity> history = matches.findHistory(one, PageRequest.of(0, 10));
        assertThat(history).hasSize(4);
        assertThat(history).extracting(MatchEntity::isRated).containsExactly(false, true, true, true);
        MatchController.MatchSummary card = MatchController.summarise(history.get(0), one, Map.of());
        assertThat(card.rated()).isFalse();
        assertThat(card.botOpponent()).isFalse();
        assertThat(card.delta()).isZero();
        assertThat(card.won()).isTrue();
    }

    @Test
    void somebodyElseIsAnotherPairAndTheBotIsNone() {
        long one = player("Juft bir");
        long two = player("Juft ikki");
        for (int i = 0; i < 3; i++) playAndLose(one, two);
        assertThat(playAndLose(one, two).rated()).isFalse();

        assertThat(playAndLose(one, player("Juft uch")).rated()).isTrue();
        assertThat(playAndLose(player("Juft to'rt"), two).rated()).isTrue();

        DuelSession practice = duels.startAgainstBot(one);
        assertThat(practice.rated()).isFalse();
        duels.forfeitAndAwaitSettlement(one);
        assertThat(matches.findHistory(one, PageRequest.of(0, 1)).get(0).isRated()).isFalse();
    }

    /** The queue, a challenge and a tournament are three ways in, and there is one limit behind all of them. */
    @Test
    void itHoldsWhicheverWayTheTwoOfThemMeet() {
        long one = player("Yo'l bir");
        long two = player("Yo'l ikki");
        friends.accept(two, friends.sendRequest(one, two).getId());
        Phone phoneOne = online.connect(one);
        Phone phoneTwo = online.connect(two);
        for (int i = 0; i < 3; i++) playAndLose(one, two);
        // Three losses in a row put them further apart than a search opens with.
        setRating(one, 1200);
        setRating(two, 1200);

        phoneOne.forget();
        matchmaking.join(one);
        matchmaking.join(two);
        assertThat(duels.isPlaying(one)).as("the queue still pairs them").isTrue();
        assertThat(phoneOne.payloadOf("match.found").path("rated").asBoolean()).isFalse();
        duels.forfeitAndAwaitSettlement(one);

        phoneOne.forget();
        invites.send(one, two);
        invites.accept(two, phoneTwo.payloadOf("invite.incoming").path("inviteId").asText());
        assertThat(phoneOne.payloadOf("match.found").path("rated").asBoolean()).isFalse();
        duels.forfeitAndAwaitSettlement(one);

        // A bracket is settled by who won, and moves on whatever it was worth.
        TournamentEntity tournament = tournaments.create(one, "Yo'l turniri", 4);
        for (long entrant : List.of(one, two, player("Yo'l uch"), player("Yo'l to'rt"))) {
            tournaments.invite(one, tournament.getId(), entrant);
            tournaments.accept(entrant, tournament.getId());
        }
        setRating(one, 2000);
        setRating(two, 100);
        tournaments.start(one, tournament.getId());
        TournamentMatch match = tournamentMatches.findReadyFor(one).get(0);
        assertThat(match.hasPlayer(two)).isTrue();
        phoneOne.forget();
        tournaments.startMatch(one, match.getId());
        assertThat(phoneOne.payloadOf("match.found").path("rated").asBoolean()).isFalse();
        duels.forfeitAndAwaitSettlement(one);

        TournamentMatch played = tournamentMatches.findById(match.getId()).orElseThrow();
        assertThat(played.getStatus()).isEqualTo(TournamentMatch.Status.DONE);
        assertThat(played.getWinnerUserId()).isEqualTo(two);
        assertThat(played.isWalkover()).isFalse();
        assertThat(ratingPointsOf(one)).isEqualTo(3);
    }

    /**
     * Duels that end one after another faster than they can be written down. A
     * limit that asked the database alone would find none of them there.
     */
    @Test
    void aDuelThatIsStillBeingWrittenDownCountsAlready() throws Exception {
        long one = player("Tez bir");
        long two = player("Tez ikki");
        willAnswer(invocation -> {
            letTheSettlementsGo.await(10, TimeUnit.SECONDS);
            return invocation.callRealMethod();
        }).given(results).record(any(), anyLong(), any());

        List<Boolean> rated = new ArrayList<>();
        for (int i = 0; i < 4; i++) {
            DuelSession duel = duels.start(one, two);
            assertThat(duel).as("duel %d", i).isNotNull();
            rated.add(duel.rated());
            duels.forfeit(one);
        }
        assertThat(matches.findHistory(one, PageRequest.of(0, 10))).isEmpty();
        assertThat(rated).containsExactly(true, true, true, false);

        letTheSettlementsGo.countDown();
        awaitBattles(one, 4);
        assertThat(ratingPointsOf(one)).isEqualTo(3);
        assertThat(ratingPointsOf(two)).isEqualTo(3);
    }

    /** The same two, from four threads at a time: each duel starts while the ones before it are still settling. */
    @Test
    void manyAtOnceDoNotMakeAFourth() throws Exception {
        long one = player("Poyga bir");
        long two = player("Poyga ikki");
        AtomicInteger played = new AtomicInteger();
        AtomicInteger rated = new AtomicInteger();
        ExecutorService threads = Executors.newFixedThreadPool(4);
        try {
            List<Future<?>> starters = new ArrayList<>();
            for (int i = 0; i < 4; i++) {
                boolean turned = i % 2 == 0;
                starters.add(threads.submit(() -> {
                    while (played.get() < 16) {
                        DuelSession duel = turned ? duels.start(one, two) : duels.start(two, one);
                        // The two of them are still in another thread's.
                        if (duel == null) continue;
                        played.incrementAndGet();
                        if (duel.rated()) rated.incrementAndGet();
                        duels.forfeitAndAwaitSettlement(turned ? one : two);
                    }
                }));
            }
            for (Future<?> starter : starters) starter.get(30, TimeUnit.SECONDS);
        } finally {
            threads.shutdownNow();
        }

        assertThat(rated).hasValue(3);
        List<MatchEntity> history = matches.findHistory(one, PageRequest.of(0, 100));
        assertThat(history).hasSize(played.get());
        assertThat(history.stream().filter(MatchEntity::isRated)).hasSize(3);
        assertThat(ratingPointsOf(one)).isEqualTo(3);
        assertThat(ratingPointsOf(two)).isEqualTo(3);
    }

    /**
     * Duels of the same people that end together can each be holding a row the
     * other one waits for. The database settles that by giving one of them up,
     * and that duel was as good as never played: no battle, no history, nothing
     * for its players but a result with a zero in it.
     */
    @Test
    void aSettlementTheDatabaseGaveUpIsWrittenAfterAll() {
        long one = player("Qulf bir");
        long two = player("Qulf ikki");
        willThrow(new CannotAcquireLockException("deadlock detected"))
                .willCallRealMethod()
                .given(results)
                .record(any(), anyLong(), any());

        DuelSession duel = playAndLose(one, two);

        assertThat(user(one).getBattles()).isEqualTo(1);
        assertThat(user(two).getWins()).isEqualTo(1);
        assertThat(matches.findHistory(one, PageRequest.of(0, 10)))
                .extracting(MatchEntity::getDuelId)
                .containsExactly(duel.id());
    }

    @Test
    void norIsATeamDuelLostToOne() {
        long one = player("Qulf uch");
        long two = player("Qulf to'rt");
        long three = player("Qulf besh");
        long four = player("Qulf olti");
        willThrow(new CannotAcquireLockException("deadlock detected"))
                .willCallRealMethod()
                .given(teamResults)
                .record(any(), anyBoolean(), any());

        TeamDuelSession duel = playAndLose(one, two, three, four);

        for (long player : List.of(one, two, three, four)) {
            assertThat(user(player).getBattles()).isEqualTo(1);
            assertThat(ratingPointsOf(player)).isEqualTo(1);
        }
        assertThat(teamMatches.findAll()).extracting(TeamMatchEntity::getDuelId).contains(duel.id());
    }

    /** A server that has just come up remembers nothing, and what it finds on record is only counted once. */
    @Test
    void aRestartDoesNotStartTheDayAgain() {
        long one = player("Restart bir");
        long two = player("Restart ikki");
        playAndLose(one, two);
        playAndLose(one, two);

        RatedDuels restarted = new RatedDuels(matches, teamMatches, props);
        assertThat(claimOn(restarted, one, two, Instant.now())).as("two on record").isTrue();
        assertThat(claimOn(restarted, two, one, Instant.now())).as("and one since").isFalse();

        // The server that played them knows them twice over.
        assertThat(duels.start(one, two).rated()).isTrue();
    }

    /** Rows from before the id was kept cannot be recognised, and need not be: no server has them in memory. */
    @Test
    void duelsFromBeforeTheIdWasKeptCount() {
        long one = player("Eski bir");
        long two = player("Eski ikki");
        Instant now = Instant.now();
        for (int i = 0; i < 3; i++) matches.save(settled(one, two, now, null));

        assertThat(claimOn(new RatedDuels(matches, teamMatches, props), one, two, now)).isFalse();
    }

    /** Midnight in Tashkent is seven in the evening by the clock the database keeps. */
    @Test
    void theDayIsThePlayersOwn() {
        assertThat(props.timeZone()).isEqualTo(TASHKENT);
        long one = player("Tun bir");
        long two = player("Tun ikki");
        LocalDate day = LocalDate.of(2026, 3, 10);
        Instant lateEvening = LocalDateTime.of(day, LocalTime.of(23, 58)).atZone(TASHKENT).toInstant();
        Instant lastMinute = LocalDateTime.of(day, LocalTime.of(23, 59)).atZone(TASHKENT).toInstant();
        Instant midnight = day.plusDays(1).atStartOfDay(TASHKENT).toInstant();
        for (int i = 0; i < 3; i++) matches.save(settled(one, two, lateEvening, "evening-" + i));
        RatedDuels ratedDuels = new RatedDuels(matches, teamMatches, props);

        assertThat(claimOn(ratedDuels, one, two, lastMinute)).isFalse();
        for (int i = 0; i < 3; i++) {
            assertThat(claimOn(ratedDuels, one, two, midnight.plusSeconds(i))).as("the new day's %d", i).isTrue();
        }
        assertThat(claimOn(ratedDuels, one, two, midnight.plusSeconds(3))).isFalse();
        // Noon in Tashkent is still the same day; the next midnight is not.
        assertThat(claimOn(ratedDuels, one, two, midnight.plus(Duration.ofHours(12)))).isFalse();
        assertThat(claimOn(ratedDuels, one, two, midnight.plus(Duration.ofHours(24)))).isTrue();
    }

    @Test
    void howManyIsASetting() {
        AppProperties once = spy(props);
        given(once.rating()).willReturn(new AppProperties.Rating(Duration.ofHours(24), 1, 3, 4));
        RatedDuels ratedDuels = new RatedDuels(matches, teamMatches, once);
        long one = player("Sozlama bir");
        long two = player("Sozlama ikki");

        assertThat(claimOn(ratedDuels, one, two, Instant.now())).isTrue();
        assertThat(claimOn(ratedDuels, one, two, Instant.now())).isFalse();
    }

    @Test
    void theSameTwoTeamsHaveTheirOwnThree() {
        long a = player("Jamoa a");
        long b = player("Jamoa b");
        long c = player("Jamoa c");
        long d = player("Jamoa d");
        Phone phone = online.connect(a);
        // On either side of the board, and whoever of the two invited the other.
        assertThat(playAndLose(a, b, c, d).rated()).isTrue();
        assertThat(playAndLose(d, c, a, b).rated()).isTrue();
        assertThat(playAndLose(b, a, d, c).rated()).isTrue();
        assertThat(phone.payloadOf("team_duel.finished").path("rated").asBoolean()).isTrue();
        double before = user(a).getRating();

        TeamDuelSession fourth = teamDuels.start(a, b, c, d);
        assertThat(fourth.rated()).isFalse();
        assertThat(phone.payloadOf("team_duel.match_found").path("rated").asBoolean()).isFalse();
        teamDuels.sendState(fourth, a);
        assertThat(phone.payloadOf("team_duel.update").path("rated").asBoolean()).isFalse();
        teamDuels.forfeitAndAwaitSettlement(c);
        assertThat(phone.payloadOf("team_duel.finished").path("rated").asBoolean()).isFalse();
        assertThat(phone.payloadOf("team_duel.finished").path("delta").asInt()).isZero();

        assertThat(user(a).getRating()).isEqualTo(before);
        assertThat(user(a).getBattles()).isEqualTo(4);
        assertThat(ratingPointsOf(a)).isEqualTo(3);
        assertThat(ratingPointsOf(d)).isEqualTo(3);
        assertThat(claimOn(new RatedDuels(matches, teamMatches, props), List.of(c, d), List.of(b, a), Instant.now()))
                .as("after a restart")
                .isFalse();

        // The same four divided up otherwise are two other teams.
        assertThat(playAndLose(a, c, b, d).rated()).isTrue();
        // And what two of them do on their own is a matter of its own.
        assertThat(playAndLose(a, c).rated()).isTrue();
    }

    /** A duel the opponent's account did not live to see the end of moved nobody's rating, and is not on record as if it had. */
    @Test
    void aDuelLeftWithOnePlayerIsNotWrittenDownAsRated() {
        long gone = player("Ketgan");
        long left = player("Qolgan");
        DuelSession session = new DuelSession("gone-in-between", gone, left, false, 0, null, "battle", Set.of());
        User account = user(gone);
        account.anonymise(Instant.now());
        users.save(account);

        Long matchId = results.record(session, left, EndReason.FORFEIT).matchId();

        assertThat(matches.findById(matchId).orElseThrow().isRated()).isFalse();
        assertThat(ratingPointsOf(left)).isZero();
    }

    // --------------------------------------------------------------- helpers

    private static boolean claimOn(RatedDuels ratedDuels, long one, long two, Instant at) {
        return claimOn(ratedDuels, List.of(one), List.of(two), at);
    }

    private static boolean claimOn(RatedDuels ratedDuels, List<Long> one, List<Long> two, Instant at) {
        return ratedDuels.tally(one, two, at).claim(UUID.randomUUID().toString());
    }

    /** A duel from beginning to end, which the first of the two walks out of. */
    private DuelSession playAndLose(long loser, long winner) {
        DuelSession duel = duels.start(loser, winner);
        assertThat(duel).isNotNull();
        duels.forfeitAndAwaitSettlement(loser);
        return duel;
    }

    private TeamDuelSession playAndLose(long loser, long partner, long rival, long rivalPartner) {
        TeamDuelSession duel = teamDuels.start(loser, partner, rival, rivalPartner);
        assertThat(duel).isNotNull();
        teamDuels.forfeitAndAwaitSettlement(loser);
        return duel;
    }

    private static MatchEntity settled(long one, long two, Instant startedAt, String duelId) {
        MatchEntity match = new MatchEntity(one, two, false, startedAt);
        match.setWinnerId(one);
        match.setEndReason(EndReason.FORFEIT);
        match.setFinishedAt(startedAt.plusSeconds(20));
        match.setDuelId(duelId);
        return match;
    }

    private void awaitBattles(long userId, int expected) throws InterruptedException {
        for (int attempt = 0; attempt < 1000 && user(userId).getBattles() < expected; attempt++) Thread.sleep(10);
        assertThat(user(userId).getBattles()).isEqualTo(expected);
    }

    private long ratingPointsOf(long userId) {
        return ratingHistory.findAll().stream().map(RatingHistory::getUserId).filter(id -> id == userId).count();
    }

    private User user(long id) {
        return users.findById(id).orElseThrow();
    }

    private void setRating(long id, double rating) {
        User user = user(id);
        user.setRating(rating);
        users.save(user);
    }

    private long player(String displayName) {
        long id = users.save(User.withoutProvider(displayName)).getId();
        players.add(id);
        return id;
    }
}
