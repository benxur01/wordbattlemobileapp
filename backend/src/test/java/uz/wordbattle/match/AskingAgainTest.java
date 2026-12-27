package uz.wordbattle.match;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.assertj.core.api.ThrowableAssert.ThrowingCallable;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import uz.wordbattle.common.ApiException;
import uz.wordbattle.friend.FriendService;
import uz.wordbattle.tournament.TournamentEntity;
import uz.wordbattle.tournament.TournamentService;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserRepository;
import uz.wordbattle.ws.OnlinePlayers;
import uz.wordbattle.ws.OnlinePlayers.Phone;
import uz.wordbattle.ws.SocketRegistry;

/** How often one player can put something in front of another, or into the list everybody reads. */
@SpringBootTest
class AskingAgainTest {

    @Autowired
    private InviteService invites;

    @Autowired
    private TeamInviteService teamInvites;

    @Autowired
    private TournamentService tournaments;

    @Autowired
    private FriendService friends;

    @Autowired
    private UserRepository users;

    @Autowired
    private SocketRegistry sockets;

    private OnlinePlayers online;

    @BeforeEach
    void goOnline() {
        online = new OnlinePlayers(sockets);
    }

    @AfterEach
    void goOffline() {
        online.disconnectAll();
    }

    // ------------------------------------------------- challenges and team invites

    @Test
    void aChallengeIsSentOnceUntilItIsAnswered() {
        long host = player("Chaqiruvchi");
        long guest = friendOf(host, "Mehmon");
        Phone hostPhone = online.connect(host);
        Phone guestPhone = online.connect(guest);

        for (int i = 0; i < 5; i++) invites.send(host, guest);

        assertThat(guestPhone.payloadsOf("invite.incoming")).hasSize(1);
        assertThat(hostPhone.payloadOf("error").path("code").asText()).isEqualTo("invite_pending");
        // Taken back, it can be sent again at once: nobody has said no to anything.
        invites.decline(host, inviteOn(guestPhone, "invite.incoming"));
        invites.send(host, guest);
        assertThat(guestPhone.payloadsOf("invite.incoming")).hasSize(2);
        invites.cancelAllFor(host);
    }

    @Test
    void aRefusalHoldsForAWhile() {
        long host = player("Qaysar");
        long guest = friendOf(host, "Band");
        long other = friendOf(host, "Bo'sh");
        Phone hostPhone = online.connect(host);
        Phone guestPhone = online.connect(guest);
        Phone otherPhone = online.connect(other);
        invites.send(host, guest);
        invites.decline(guest, inviteOn(guestPhone, "invite.incoming"));

        invites.send(host, guest);

        assertThat(guestPhone.payloadsOf("invite.incoming")).hasSize(1);
        assertThat(hostPhone.payloadOf("error").path("code").asText()).isEqualTo("invite_refused");
        // Neither anybody else nor whoever refused has to wait.
        invites.send(host, other);
        assertThat(otherPhone.payloadsOf("invite.incoming")).hasSize(1);
        invites.send(guest, host);
        assertThat(hostPhone.payloadsOf("invite.incoming")).hasSize(1);
        invites.cancelAllFor(host);
    }

    @Test
    void norCanATeamBeAskedForWithoutEnd() {
        long host = player("Sardor");
        long guest = friendOf(host, "Sherik");
        Phone hostPhone = online.connect(host);
        Phone guestPhone = online.connect(guest);
        for (int i = 0; i < 5; i++) teamInvites.send(host, guest);
        assertThat(guestPhone.payloadsOf("team_invite.incoming")).hasSize(1);
        assertThat(hostPhone.payloadOf("error").path("code").asText()).isEqualTo("invite_pending");

        teamInvites.decline(guest, inviteOn(guestPhone, "team_invite.incoming"));
        teamInvites.send(host, guest);

        assertThat(guestPhone.payloadsOf("team_invite.incoming")).hasSize(1);
        assertThat(hostPhone.payloadOf("error").path("code").asText()).isEqualTo("invite_refused");
    }

    @Test
    void anInviteThatIsNotNamedIsGone() {
        long player = player("Bo'sh javob");
        Phone phone = online.connect(player);

        invites.accept(player, null);
        assertThat(phone.payloadOf("error").path("code").asText()).isEqualTo("invite_gone");
        phone.forget();
        teamInvites.accept(player, null);
        assertThat(phone.payloadOf("error").path("code").asText()).isEqualTo("invite_gone");
        invites.decline(player, null);
        teamInvites.decline(player, null);
    }

    // ------------------------------------------------------------- tournaments

    @Test
    void threeTournamentsAreAllOneOrganizerLooksAfter() {
        long organizer = player("Tashkilotchi");
        List<TournamentEntity> open = new ArrayList<>();
        for (int i = 0; i < 3; i++) open.add(organize(organizer));

        refused(() -> organize(organizer), "too_many_tournaments");

        // One that is over leaves room for another, up to ten in a day.
        for (int i = 3; i < 10; i++) {
            tournaments.cancelByUser(organizer, open.removeFirst().getId());
            open.add(organize(organizer));
        }
        tournaments.cancelByUser(organizer, open.removeFirst().getId());
        refused(() -> organize(organizer), "tournament_limit");

        // Somebody else's, and an administrator's, are another matter.
        organize(player("Boshqa tashkilotchi"));
        for (int i = 0; i < 12; i++) tournaments.create(organizer, "Admin turniri", 4);
    }

    /** Sent together, each of them used to find only what the others had not written yet. */
    @Test
    void norDoManyAtOnceMakeAFourth() throws Exception {
        long organizer = player("Shoshqaloq");
        AtomicInteger opened = new AtomicInteger();
        try (ExecutorService threads = Executors.newFixedThreadPool(8)) {
            List<Future<?>> all = new ArrayList<>();
            for (int i = 0; i < 16; i++) {
                all.add(threads.submit(() -> {
                    organize(organizer);
                    opened.incrementAndGet();
                }));
            }
            for (Future<?> one : all) {
                try {
                    one.get(20, TimeUnit.SECONDS);
                } catch (ExecutionException e) {
                    assertThat(e.getCause()).isInstanceOf(ApiException.class);
                }
            }
        }
        assertThat(opened).hasValue(3);
    }

    @Test
    void aTurnedDownTournamentIsNotOfferedForEver() {
        long organizer = player("Takliflar");
        long friend = friendOf(organizer, "Rad etuvchi");
        Phone phone = online.connect(friend);
        long first = organize(organizer).getId();
        for (int i = 0; i < 2; i++) {
            tournaments.inviteByUser(organizer, first, friend);
            tournaments.decline(friend, first);
        }
        // Taking the seat back leaves nothing of it, and used to begin it all again.
        tournaments.inviteByUser(organizer, first, friend);
        tournaments.removeByUser(organizer, first, friend);

        refused(() -> tournaments.inviteByUser(organizer, first, friend), "tournament_invite_limit");

        assertThat(phone.payloadsOf("tournament.invite")).hasSize(3);
        assertThat(tournaments.participantsOf(first)).isEmpty();
        // Another tournament is another question, and so is an administrator's.
        tournaments.inviteByUser(organizer, organize(organizer).getId(), friend);
        tournaments.invite(organizer, first, friend);
        assertThat(phone.payloadsOf("tournament.invite")).hasSize(5);
    }

    // --------------------------------------------------------- friend requests

    @Test
    void fiftyFriendRequestsAreADaysWorth() {
        long eager = player("Do'stparvar");
        long first = player("Birinchi");
        friends.sendRequest(eager, first);
        for (int i = 1; i < 50; i++) friends.sendRequest(eager, player("Nomzod " + i));

        // The one that is waiting already is only looked at.
        friends.sendRequest(eager, first);
        long asked = player("Ellik birinchi");
        refused(() -> friends.sendRequest(eager, asked), "friend_request_limit");
        // Nor does saying yes take one: they asked first.
        friends.sendRequest(asked, eager);
        friends.sendRequest(eager, asked);
        assertThat(friends.areFriends(eager, asked)).isTrue();
    }

    // --------------------------------------------------------------- helpers

    private static String inviteOn(Phone phone, String type) {
        return phone.payloadOf(type).path("inviteId").asText();
    }

    private static void refused(ThrowingCallable call, String code) {
        assertThatThrownBy(call)
                .isInstanceOfSatisfying(ApiException.class, e -> assertThat(e.code()).isEqualTo(code));
    }

    private TournamentEntity organize(long organizer) {
        return tournaments.createByUser(organizer, "Do'stlar", 4, TournamentEntity.Visibility.PRIVATE);
    }

    private long player(String name) {
        return users.save(User.withoutProvider(name)).getId();
    }

    private long friendOf(long player, String name) {
        long friend = player(name);
        friends.accept(friend, friends.sendRequest(player, friend).getId());
        return friend;
    }
}
