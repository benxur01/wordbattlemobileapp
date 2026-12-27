package uz.wordbattle.match;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.ArrayList;
import java.util.List;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import uz.wordbattle.friend.FriendService;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserRepository;
import uz.wordbattle.ws.OnlinePlayers;
import uz.wordbattle.ws.OnlinePlayers.Phone;
import uz.wordbattle.ws.SocketRegistry;

/**
 * Losing on purpose to a friend, with as many friends as it takes. The limit on
 * a pair is {@link RatedDuelLimitTest}'s; a second account is another pair, and
 * so is a tenth.
 */
@SpringBootTest
class RatedFriendDuelTest {

    @Autowired
    private InviteService invites;

    @Autowired
    private DuelService duels;

    @Autowired
    private FriendService friends;

    @Autowired
    private UserRepository users;

    @Autowired
    private SocketRegistry sockets;

    private final List<Long> players = new ArrayList<>();
    private OnlinePlayers online;

    @BeforeEach
    void goOnline() {
        online = new OnlinePlayers(sockets);
    }

    @AfterEach
    void leaveNobodyFighting() {
        for (long player : players) duels.forfeitAndAwaitSettlement(player);
        online.disconnectAll();
    }

    @Test
    void threeDuelsWithFriendsCountInADayWhoeverTheyAreWith() {
        long farmer = player("Yig'uvchi");
        for (int i = 0; i < 3; i++) assertThat(loseTo(farmer, "Soxta " + i)).as("friend %d", i).isTrue();
        double before = users.findById(farmer).orElseThrow().getRating();

        // Played like any other from then on, and nobody's rating moves.
        assertThat(loseTo(farmer, "Soxta 4")).isFalse();
        assertThat(loseTo(farmer, "Soxta 5")).isFalse();

        assertThat(users.findById(farmer).orElseThrow().getRating()).isEqualTo(before);
        assertThat(users.findById(farmer).orElseThrow().getWins()).isEqualTo(5);
    }

    /** It is enough that one of the two has had theirs, whoever of them asks. */
    @Test
    void itHoldsForTheOneWhoIsInvitedAsWell() {
        long farmer = player("Chaqirilgan");
        for (int i = 0; i < 3; i++) loseTo(farmer, "Yordamchi " + i);

        long friend = friendOf(farmer, "Yangi do'st");
        assertThat(inviteAndLose(farmer, friend, friend)).isFalse();
    }

    @Test
    void theQueueIsAsItWas() {
        long player = player("Navbatchi");
        for (int i = 0; i < 5; i++) {
            DuelSession duel = duels.start(player, player("Raqib " + i));
            assertThat(duel.rated()).as("opponent %d", i).isTrue();
            duels.forfeitAndAwaitSettlement(player);
        }
        // Nor do those take from what is left for friends.
        assertThat(loseTo(player, "Haqiqiy do'st")).isTrue();
    }

    /** @return whether it was a rated one, as the players were told */
    private boolean loseTo(long farmer, String name) {
        long friend = friendOf(farmer, name);
        return inviteAndLose(friend, farmer, friend);
    }

    private boolean inviteAndLose(long host, long guest, long loser) {
        online.connect(host);
        Phone guestPhone = online.connect(guest);
        guestPhone.forget();
        invites.send(host, guest);
        invites.accept(guest, guestPhone.payloadOf("invite.incoming").path("inviteId").asText());
        boolean rated = guestPhone.payloadOf("match.found").path("rated").asBoolean();
        duels.forfeitAndAwaitSettlement(loser);
        return rated;
    }

    private long friendOf(long player, String name) {
        long friend = player(name);
        friends.accept(friend, friends.sendRequest(player, friend).getId());
        return friend;
    }

    private long player(String name) {
        long id = users.save(User.withoutProvider(name)).getId();
        players.add(id);
        return id;
    }
}
