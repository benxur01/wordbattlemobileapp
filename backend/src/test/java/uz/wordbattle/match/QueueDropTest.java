package uz.wordbattle.match;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.BDDMockito.given;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;

import java.time.Instant;
import java.util.Collection;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import uz.wordbattle.common.ApiException;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.moderation.BlockService;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserService;
import uz.wordbattle.ws.SocketRegistry;

/**
 * A pairing that comes to nothing in the moment it is made. Whoever it failed
 * over leaves the queue and is told, and whoever they were paired with goes on
 * searching with the wait they had served: neither is to be left on a search
 * screen that nothing is searching for.
 *
 * <p>Those moments are too short to be met from outside, so the two queues are
 * built here by hand, around engines that refuse when they are told to.
 */
class QueueDropTest {

    private static final long A_ONE = 1;
    private static final long A_TWO = 2;
    private static final long B_ONE = 3;
    private static final long B_TWO = 4;

    private final AppProperties props = mock(AppProperties.class);
    private final SocketRegistry sockets = mock(SocketRegistry.class);
    private final UserService users = mock(UserService.class);
    private final BlockService blocks = mock(BlockService.class);
    private final DuelService duels = mock(DuelService.class);
    private final TeamDuelService teamDuels = mock(TeamDuelService.class);
    private final LiveDuels live = new LiveDuels();
    private final TeamService teams = new TeamService(sockets);
    private final TeamMatchmakingService teamQueue =
            new TeamMatchmakingService(props, teamDuels, live, teams, users, sockets, blocks);
    private final MatchmakingService queue = new MatchmakingService(props, duels, live, users, sockets, blocks);

    private final Set<Long> connected = new HashSet<>(Set.of(A_ONE, A_TWO, B_ONE, B_TWO));
    private final Set<Long> busy = new HashSet<>();
    private final Set<Long> banned = new HashSet<>();

    @BeforeEach
    void everybodyIsFree() {
        given(props.matchmaking()).willReturn(new AppProperties.Matchmaking(75, 40, 500, 3, 0, 75));
        live.addEngine(busy::contains);
        given(sockets.isConnected(anyLong())).willAnswer(call -> connected.contains(call.<Long>getArgument(0)));
        given(users.require(anyLong())).willAnswer(call -> user(call.getArgument(0)));
        given(users.allByIds(any())).willAnswer(call ->
                call.<Collection<Long>>getArgument(0).stream().map(this::user).toList());
    }

    @Test
    void aTeamWithABannedMemberIsToldAndTheOtherKeepsItsPlace() {
        TeamService.Team one = teams.form(A_ONE, A_TWO);
        TeamService.Team two = teams.form(B_ONE, B_TWO);
        // The ban is written, and the socket not closed yet.
        banned.add(A_TWO);
        teamQueue.join(A_ONE);

        teamQueue.join(B_ONE);

        assertThat(teamQueue.queuedSince(one.id())).isEmpty();
        assertDropped(A_ONE, A_TWO);
        assertThat(teamQueue.queuedSince(two.id())).isPresent();
        assertStillSearching(B_ONE, B_TWO);
    }

    @Test
    void norDoesTheOtherLoseItToAnAccountThatIsNotThere() {
        TeamService.Team one = teams.form(A_ONE, A_TWO);
        TeamService.Team two = teams.form(B_ONE, B_TWO);
        given(teamDuels.start(A_ONE, A_TWO, B_ONE, B_TWO)).willAnswer(call -> {
            connected.remove(B_TWO);
            throw ApiException.notFound("user_not_found", "Foydalanuvchi topilmadi");
        });
        teamQueue.join(A_ONE);
        Instant since = teamQueue.queuedSince(one.id()).orElseThrow();

        teamQueue.join(B_ONE);

        assertThat(teamQueue.queuedSince(one.id())).as("the wait already served").contains(since);
        assertStillSearching(A_ONE, A_TWO);
        assertThat(teamQueue.queuedSince(two.id())).isEmpty();
        assertDropped(B_ONE, B_TWO);
    }

    @Test
    void aTeamOneOfWhichIsPlayingByTheTimeItIsPairedIsTold() {
        TeamService.Team one = teams.form(A_ONE, A_TWO);
        TeamService.Team two = teams.form(B_ONE, B_TWO);
        given(teamDuels.start(A_ONE, A_TWO, B_ONE, B_TWO)).willAnswer(call -> {
            busy.add(A_ONE);
            return null;
        });
        teamQueue.join(A_ONE);

        teamQueue.join(B_ONE);

        assertThat(teamQueue.queuedSince(one.id())).isEmpty();
        assertDropped(A_ONE, A_TWO);
        assertThat(teamQueue.queuedSince(two.id())).isPresent();
        assertStillSearching(B_ONE, B_TWO);
    }

    /** Their old search has nothing to do with the team they are in now. */
    @Test
    void somebodyInAnotherTeamByThenIsNotTakenOffItsSearch() {
        teams.form(A_ONE, A_TWO);
        teamQueue.join(A_ONE);
        teams.form(A_TWO, B_ONE);

        teamQueue.tick();

        assertDropped(A_ONE);
        assertStillSearching(A_TWO, B_ONE);
    }

    @Test
    void aPlayerPairedWithAnAccountThatIsNotThereGoesOnSearching() {
        given(duels.start(A_ONE, B_ONE)).willAnswer(call -> {
            connected.remove(B_ONE);
            throw ApiException.notFound("user_not_found", "Foydalanuvchi topilmadi");
        });
        queue.join(A_ONE);
        Instant since = queue.queuedSince(A_ONE).orElseThrow();

        queue.join(B_ONE);

        assertThat(queue.queuedSince(A_ONE)).contains(since);
        assertThat(queue.isQueued(B_ONE)).isFalse();
    }

    @Test
    void norIsOneForgottenWhoseBotDuelCouldNotBeStarted() {
        given(duels.startAgainstBot(A_ONE)).willThrow(new IllegalStateException("the database is away"));
        queue.join(A_ONE);

        queue.tick();

        verify(duels).startAgainstBot(A_ONE);
        assertThat(queue.isQueued(A_ONE)).isTrue();
    }

    // --------------------------------------------------------------- helpers

    private void assertDropped(long... players) {
        for (long player : players) verify(sockets, times(1)).send(player, "team.queue.left", Map.of());
    }

    private void assertStillSearching(long... players) {
        for (long player : players) verify(sockets, never()).send(eq(player), eq("team.queue.left"), any());
    }

    private User user(long id) {
        User user = mock(User.class);
        given(user.getId()).willReturn(id);
        given(user.getRating()).willReturn(1200.0);
        given(user.isBanned()).willReturn(banned.contains(id));
        return user;
    }
}
