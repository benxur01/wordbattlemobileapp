package uz.wordbattle.match;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.BDDMockito.given;
import static org.mockito.BDDMockito.willAnswer;
import static org.mockito.Mockito.mock;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.CyclicBarrier;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.locks.LockSupport;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;
import uz.wordbattle.friend.FriendService;
import uz.wordbattle.tournament.TournamentEntity;
import uz.wordbattle.tournament.TournamentMatch;
import uz.wordbattle.tournament.TournamentMatchRepository;
import uz.wordbattle.tournament.TournamentService;
import uz.wordbattle.user.UserService;
import uz.wordbattle.ws.SocketRegistry;

/**
 * One player, one duel — of either kind.
 *
 * <p>1v1 and 2v2 are run by two engines with a registry each, and the 1v1 one
 * used to look only in its own. Everything that starts a 1v1 went through that
 * blind spot: the queue, a friend's challenge, a bot, a tournament match. The
 * player ended up on two boards with one screen, and whichever they were not
 * looking at ran its timer out and charged them for it.
 */
@SpringBootTest
class OneDuelAtATimeTest {

    /** Races run: one is a coin toss, a dozen is a reliable verdict. */
    private static final int ROUNDS = 12;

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
    private UserService users;

    @Autowired
    private SocketRegistry sockets;

    @Autowired
    private ObjectMapper mapper;

    /** Whoever a test put in a duel, so that none is left running for the next one. */
    private final List<Long> players = new ArrayList<>();

    private final List<Runnable> cleanUp = new ArrayList<>();

    @AfterEach
    void leaveNobodyFighting() {
        cleanUp.forEach(Runnable::run);
        for (long player : players) {
            matchmaking.leave(player);
            duels.forfeit(player);
            teamDuels.forfeit(player);
        }
    }

    @Test
    void aPlayerInATeamDuelIsRefusedEveryOneOnOne() {
        long host = player("Two boards host");
        long rival = player("Two boards rival");
        startTeamDuelWith(host);

        assertThat(duels.start(host, rival)).isNull();
        assertThat(duels.start(rival, host)).isNull();
        assertThat(duels.startAgainstBot(host)).isNull();
        assertThat(duels.isPlaying(host)).isFalse();
        assertThat(duels.isPlaying(rival)).as("the free one was left with nobody to play").isFalse();
        // The refusal is about that player and nobody else.
        assertThat(duels.startAgainstBot(rival)).isNotNull();
    }

    @Test
    void aPlayerInAOneOnOneIsRefusedATeamDuel() {
        long host = player("One board host");
        assertThat(duels.start(host, player("One board rival"))).isNotNull();

        // Whichever of the four seats they would have taken.
        long[] others = {player("One board a"), player("One board b"), player("One board c")};
        assertThat(teamDuels.start(host, others[0], others[1], others[2])).isNull();
        assertThat(teamDuels.start(others[0], host, others[1], others[2])).isNull();
        assertThat(teamDuels.start(others[0], others[1], host, others[2])).isNull();
        assertThat(teamDuels.start(others[0], others[1], others[2], host)).isNull();
        assertThat(teamDuels.isPlaying(others[0])).isFalse();
    }

    /** The queue has to notice both somebody asking to join it and somebody already waiting in it. */
    @Test
    void theQueueLeavesAPlayerInATeamDuelAlone() throws Exception {
        long late = player("Queue late");
        Screen lateScreen = connect(late);
        startTeamDuelWith(late);
        matchmaking.join(late);
        assertThat(matchmaking.isQueued(late)).isFalse();
        assertThat(lateScreen.lastError()).isEqualTo("already_in_duel");
        matchmaking.joinAgainstBot(late, 600, null);
        assertThat(lateScreen.lastError()).isEqualTo("already_in_duel");
        assertThat(duels.isPlaying(late)).isFalse();

        long waiting = player("Queue waiting");
        connect(waiting);
        matchmaking.join(waiting);
        assertThat(matchmaking.isQueued(waiting)).isTrue();
        // Their team was paired while they were still searching on their own.
        startTeamDuelWith(waiting);
        long newcomer = player("Queue newcomer");
        connect(newcomer);
        matchmaking.join(newcomer);

        assertThat(duels.isPlaying(waiting)).isFalse();
        assertThat(matchmaking.isQueued(waiting)).isFalse();
        assertThat(matchmaking.isQueued(newcomer)).as("the newcomer goes on searching").isTrue();
    }

    @Test
    void aChallengeCannotPullAPlayerOutOfATeamDuel() throws Exception {
        long fighting = player("Challenge fighting");
        long friend = player("Challenge friend");
        friends.accept(friend, friends.sendRequest(fighting, friend).getId());
        Screen fightingScreen = connect(fighting);
        Screen friendScreen = connect(friend);

        // Sent while both were free, answered once one of them was not.
        invites.send(friend, fighting);
        String fromFriend = fightingScreen.payloadOf("invite.incoming").get("inviteId").asText();
        invites.send(fighting, friend);
        String toFriend = friendScreen.payloadOf("invite.incoming").get("inviteId").asText();
        startTeamDuelWith(fighting);

        invites.accept(fighting, fromFriend);
        assertThat(fightingScreen.lastError()).isEqualTo("already_in_duel");
        invites.accept(friend, toFriend);
        assertThat(friendScreen.lastError()).isEqualTo("opponent_busy");

        // And neither can be asked afresh.
        invites.send(friend, fighting);
        assertThat(friendScreen.lastError()).isEqualTo("opponent_busy");
        invites.send(fighting, friend);
        assertThat(fightingScreen.lastError()).isEqualTo("already_in_duel");

        assertThat(duels.isPlaying(fighting)).isFalse();
        assertThat(duels.isPlaying(friend)).isFalse();
    }

    /** Watching is one more board on the same screen, and is refused for the same reason. */
    @Test
    void aPlayerInATeamDuelCannotWatchAOneOnOne() throws Exception {
        long fighting = player("Watch fighting");
        long friend = player("Watch friend");
        friends.accept(friend, friends.sendRequest(fighting, friend).getId());
        Screen screen = connect(fighting);
        assertThat(duels.start(friend, player("Watch rival"))).isNotNull();
        startTeamDuelWith(fighting);

        duels.spectate(fighting, friend);

        assertThat(screen.lastError()).isEqualTo("already_in_duel");
        assertThat(screen.has("duel.spectate_state")).isFalse();
    }

    @Test
    void aTournamentMatchWaitsForAPlayerWhoIsInATeamDuel() throws Exception {
        TournamentMatch match = readyMatch(TournamentEntity.Format.SOLO);
        long busy = match.getPlayerOneUserId();
        long free = match.getPlayerTwoUserId();
        startTeamDuelWith(busy);
        connect(busy);
        Screen screen = connect(free);

        tournaments.startMatch(free, match.getId());

        assertThat(screen.lastError()).isEqualTo("duel_unavailable");
        assertThat(duels.isPlaying(busy)).isFalse();
        assertThat(duels.isPlaying(free)).isFalse();
        assertThat(statusOf(match)).isEqualTo(TournamentMatch.Status.READY);

        // Not lost, only waiting: the team duel over, the match starts.
        teamDuels.forfeitAndAwaitSettlement(busy);
        tournaments.startMatch(free, match.getId());
        assertThat(duels.isPlaying(busy)).isTrue();
        assertThat(statusOf(match)).isEqualTo(TournamentMatch.Status.LIVE);
    }

    @Test
    void aTeamTournamentMatchWaitsForAPlayerWhoIsInAOneOnOne() throws Exception {
        TournamentMatch match = readyMatch(TournamentEntity.Format.TEAM);
        long busy = match.getPlayerTwoPartnerUserId();
        long free = match.getPlayerOneUserId();
        assertThat(duels.start(busy, player("Team match rival"))).isNotNull();
        connect(match.getPlayerOnePartnerUserId());
        connect(match.getPlayerTwoUserId());
        connect(busy);
        Screen screen = connect(free);

        tournaments.startMatch(free, match.getId());

        assertThat(screen.lastError()).isEqualTo("duel_unavailable");
        assertThat(teamDuels.isPlaying(busy)).isFalse();
        assertThat(teamDuels.isPlaying(free)).isFalse();
        assertThat(statusOf(match)).isEqualTo(TournamentMatch.Status.READY);

        duels.forfeitAndAwaitSettlement(busy);
        tournaments.startMatch(free, match.getId());
        assertThat(teamDuels.isPlaying(busy)).isTrue();
        assertThat(statusOf(match)).isEqualTo(TournamentMatch.Status.LIVE);
    }

    /** Both engines asked about one player in the same instant, which is where a check of its own each is not enough. */
    @Test
    void aOneOnOneAndATeamDuelStartedTogetherLeaveThePlayerInExactlyOne() throws Exception {
        ExecutorService threads = Executors.newFixedThreadPool(2);
        try {
            for (int round = 0; round < ROUNDS; round++) {
                long host = player("Both host " + round);
                long rival = player("Both rival " + round);
                long[] team = {player("Both a " + round), player("Both b " + round), player("Both c " + round)};

                CyclicBarrier ready = new CyclicBarrier(2);
                // A team duel has twice as many players to look up, so left to
                // itself it always comes second. A head start that grows with
                // the round walks the two of them past each other.
                long headStart = TimeUnit.MICROSECONDS.toNanos(250L * round);
                Future<DuelSession> single = threads.submit(() -> {
                    ready.await();
                    LockSupport.parkNanos(headStart);
                    return duels.start(host, rival);
                });
                Future<TeamDuelSession> four = threads.submit(() -> {
                    ready.await();
                    return teamDuels.start(host, team[0], team[1], team[2]);
                });
                boolean startedSingle = single.get(10, TimeUnit.SECONDS) != null;
                boolean startedFour = four.get(10, TimeUnit.SECONDS) != null;

                assertThat(startedSingle ^ startedFour)
                        .as("round %d: 1v1 started=%s, 2v2 started=%s", round, startedSingle, startedFour)
                        .isTrue();
                assertThat(duels.isPlaying(host)).isEqualTo(startedSingle);
                assertThat(teamDuels.isPlaying(host)).isEqualTo(startedFour);
                duels.forfeit(host);
                teamDuels.forfeit(host);
            }
        } finally {
            threads.shutdownNow();
        }
    }

    // --------------------------------------------------------------- helpers

    /** Everything one player's app was sent, standing in for a socket there is no server here to connect. */
    private class Screen {
        private final List<JsonNode> frames = new CopyOnWriteArrayList<>();

        boolean has(String type) {
            return frames.stream().anyMatch(frame -> type.equals(frame.path("type").asText()));
        }

        JsonNode payloadOf(String type) {
            return frames.stream()
                    .filter(frame -> type.equals(frame.path("type").asText()))
                    .findFirst()
                    .orElseThrow(() -> new AssertionError("No '" + type + "' among " + frames))
                    .path("payload");
        }

        /** The code of the latest refusal, or null when the last thing asked for was not refused. */
        String lastError() {
            JsonNode last = frames.isEmpty() ? null : frames.get(frames.size() - 1);
            return last == null || !"error".equals(last.path("type").asText())
                    ? null
                    : last.path("payload").path("code").asText();
        }
    }

    private Screen connect(long userId) throws Exception {
        Screen screen = new Screen();
        WebSocketSession socket = mock(WebSocketSession.class);
        given(socket.isOpen()).willReturn(true);
        willAnswer(call -> {
                    screen.frames.add(mapper.readTree(((TextMessage) call.getArgument(0)).getPayload()));
                    return null;
                })
                .given(socket)
                .sendMessage(any());
        sockets.register(userId, socket);
        cleanUp.add(() -> sockets.unregister(userId, socket));
        return screen;
    }

    private void startTeamDuelWith(long userId) {
        assertThat(teamDuels.start(userId, player("Mate"), player("Foe one"), player("Foe two")))
                .isNotNull();
    }

    /** The first match of a bracket that has just been drawn. */
    private TournamentMatch readyMatch(TournamentEntity.Format format) {
        long adminId = player("One duel admin");
        TournamentEntity tournament = tournaments.create(adminId, "Bitta jang", 4, format);
        for (int i = 0; i < 4; i++) {
            long primary = player("One duel primary " + i);
            if (format == TournamentEntity.Format.TEAM) {
                long partner = player("One duel partner " + i);
                tournaments.inviteTeam(adminId, tournament.getId(), primary, partner);
                tournaments.accept(partner, tournament.getId());
            } else {
                tournaments.invite(adminId, tournament.getId(), primary);
            }
            tournaments.accept(primary, tournament.getId());
        }
        tournaments.start(adminId, tournament.getId());
        return tournamentMatches
                .findByTournamentIdOrderByRoundAscSlotAsc(tournament.getId())
                .get(0);
    }

    private TournamentMatch.Status statusOf(TournamentMatch match) {
        return tournamentMatches.findById(match.getId()).orElseThrow().getStatus();
    }

    private long player(String name) {
        long id = users.createDevUser(name).getId();
        players.add(id);
        return id;
    }
}
