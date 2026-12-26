package uz.wordbattle.ws;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.within;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.web.socket.TextMessage;
import uz.wordbattle.auth.JwtService;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.friend.FriendDto;
import uz.wordbattle.friend.FriendService;
import uz.wordbattle.friend.PresenceService;
import uz.wordbattle.match.DuelService;
import uz.wordbattle.match.InviteService;
import uz.wordbattle.match.MatchmakingService;
import uz.wordbattle.match.TeamInviteService;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserRepository;
import uz.wordbattle.ws.OnlinePlayers.Phone;

/**
 * A phone asleep in a pocket keeps its connection, and used to be a player who
 * was online for as long as it did. What tells the two apart is whether anything
 * has been heard from it, and, while the app runs on behind another one, what the
 * app says about itself. {@code TournamentNoShowTest} has what a tournament match
 * makes of it.
 *
 * <p>No grace here for an app that is put aside, so that what it says can be seen
 * at once.
 */
@SpringBootTest(properties = "wordbattle.presence.away-grace=PT0S")
class SleepingPhoneTest {

    @Autowired
    private GameSocketHandler handler;

    @Autowired
    private SocketRegistry sockets;

    @Autowired
    private PresenceService presence;

    @Autowired
    private FriendService friends;

    @Autowired
    private InviteService invites;

    @Autowired
    private TeamInviteService teamInvites;

    @Autowired
    private DuelService duels;

    @Autowired
    private MatchmakingService matchmaking;

    @Autowired
    private UserRepository users;

    @Autowired
    private JwtService jwt;

    @Autowired
    private AppProperties props;

    private OnlinePlayers online;
    private long me;
    private long friend;

    @BeforeEach
    void twoFriends() {
        online = new OnlinePlayers(sockets);
        me = player("Uyg'oq");
        friend = player("Uxlagan");
        friends.accept(friend, friends.sendRequest(me, friend).getId());
    }

    @AfterEach
    void tearDown() {
        for (long id : List.of(me, friend)) {
            matchmaking.leave(id);
            invites.cancelAllFor(id);
            teamInvites.cancelAllFor(id);
            duels.forfeitAndAwaitSettlement(id);
        }
        online.disconnectAll();
    }

    @Test
    void aConnectionThatHasGoneSilentIsNobodyBeingOnline() throws Exception {
        dial(me);
        Phone phone = dial(friend);
        int before = presence.onlineCount();
        assertThat(presence.isOnline(friend)).isTrue();

        Instant last = fallAsleep(friend);

        assertThat(presence.isOnline(friend)).isFalse();
        assertThat(presence.onlineCount()).isEqualTo(before - 1);
        // "Ko'rilgan" is when they were last heard from, and not when they connected.
        FriendDto shown = friends.friendsOf(me).get(0);
        assertThat(shown.online()).isFalse();
        assertThat(shown.lastSeenAt()).isCloseTo(last, within(1, ChronoUnit.MILLIS));
        assertThat(sockets.isConnected(friend)).as("the connection is left alone").isTrue();

        // Any frame at all, from an app that has never heard of being away.
        handler.handleMessage(phone.session, frame("ping", Map.of()));

        assertThat(presence.isOnline(friend)).isTrue();
        assertThat(presence.onlineCount()).isEqualTo(before);
    }

    @Test
    void nobodyIsInvitedWhoIsAsleep() throws Exception {
        Phone phone = dial(me);
        Phone asleep = dial(friend);
        fallAsleep(friend);

        invites.send(me, friend);
        assertThat(phone.payloadOf("error").path("code").asText()).isEqualTo("opponent_offline");
        phone.forget();
        teamInvites.send(me, friend);
        assertThat(phone.payloadOf("error").path("code").asText()).isEqualTo("opponent_offline");
        assertThat(asleep.types()).doesNotContain("invite.incoming", "team.invite.incoming");

        handler.handleMessage(asleep.session, frame("ping", Map.of()));
        invites.send(me, friend);
        assertThat(asleep.types()).contains("invite.incoming");
    }

    @Test
    void theAppSaysWithItsPingWhetherItIsInFront() throws Exception {
        Phone phone = dial(friend);
        assertThat(sockets.isAtHand(friend)).isTrue();

        handler.handleMessage(phone.session, frame("ping", Map.of("away", true)));
        assertThat(sockets.isAtHand(friend)).isFalse();
        assertThat(phone.types()).as("answered like any other").contains("pong");

        handler.handleMessage(phone.session, frame("ping", Map.of()));
        assertThat(sockets.isAtHand(friend)).isTrue();

        // Nor is a new connection held to what the last one said.
        handler.handleMessage(phone.session, frame("ping", Map.of("away", true)));
        dial(friend);
        assertThat(sockets.isAtHand(friend)).isTrue();
    }

    /** It is about the start of a tournament match and nothing else: nobody is taken out of anything for it. */
    @Test
    void beingOutOfSightCostsNothingElse() throws Exception {
        dial(me);
        Phone phone = dial(friend);
        online.putAside(friend, Instant.now().minus(props.presence().awayGrace()).minusSeconds(1));
        assertThat(sockets.isAtHand(friend)).isFalse();

        assertThat(presence.isOnline(friend)).isTrue();
        invites.send(me, friend);
        assertThat(phone.types()).contains("invite.incoming");

        matchmaking.join(friend);
        handler.handleMessage(phone.session, frame("ping", Map.of("away", true)));
        assertThat(matchmaking.isQueued(friend)).isTrue();
        matchmaking.leave(friend);

        duels.start(me, friend);
        handler.handleMessage(phone.session, frame("ping", Map.of("away", true)));
        assertThat(duels.isPlaying(friend)).isTrue();
    }

    /** Says nothing for a little longer than is allowed, and gives back when it last did. */
    private Instant fallAsleep(long userId) {
        Instant last = Instant.now().minus(props.presence().silenceLimit()).minusSeconds(1);
        online.heardFrom(userId, last);
        return last;
    }

    private TextMessage frame(String type, Map<String, Object> payload) throws Exception {
        return new TextMessage(new ObjectMapper().writeValueAsString(Map.of("type", type, "payload", payload)));
    }

    private Phone dial(long userId) throws Exception {
        User user = users.findById(userId).orElseThrow();
        return online.dial(userId, jwt.issue(userId, user.getTokenGeneration()), handler);
    }

    private long player(String displayName) {
        return users.save(User.withoutProvider(displayName)).getId();
    }
}
