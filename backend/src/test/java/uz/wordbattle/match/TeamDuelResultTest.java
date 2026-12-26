package uz.wordbattle.match;

import static org.assertj.core.api.Assertions.assertThat;

import com.fasterxml.jackson.databind.JsonNode;
import java.util.ArrayList;
import java.util.List;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserRepository;
import uz.wordbattle.ws.OnlinePlayers;
import uz.wordbattle.ws.OnlinePlayers.Phone;
import uz.wordbattle.ws.SocketRegistry;

/**
 * Who a 2v2 result was played with and against. All three went out empty: the
 * duel had already left the registries when the result was put together, and the
 * names were looked up there. The app cannot read a result without them, so its
 * players were left on the board of a duel that was over.
 */
@SpringBootTest
class TeamDuelResultTest {

    @Autowired
    private TeamDuelService teamDuels;

    @Autowired
    private UserRepository users;

    @Autowired
    private SocketRegistry sockets;

    private final List<Long> players = new ArrayList<>();
    private OnlinePlayers online;

    @BeforeEach
    void openTheApp() {
        online = new OnlinePlayers(sockets);
    }

    @AfterEach
    void closeTheApp() {
        players.forEach(teamDuels::forfeitAndAwaitSettlement);
        online.disconnectAll();
    }

    @Test
    void aResultNamesTheOtherThree() {
        long one = player("Natija bir");
        long two = player("Natija ikki");
        long three = player("Natija uch");
        long four = player("Natija to'rt");
        Phone winner = online.connect(one);
        Phone loser = online.connect(four);

        assertThat(teamDuels.start(one, two, three, four)).isNotNull();
        teamDuels.forfeitAndAwaitSettlement(three);

        assertNames(winner.payloadOf("team_duel.finished"), two, three, four);
        assertNames(loser.payloadOf("team_duel.finished"), three, one, two);
    }

    @Test
    void soDoesOneThatWaitedForItsPlayerToComeBack() {
        long away = player("Kutgan bir");
        long two = player("Kutgan ikki");
        long three = player("Kutgan uch");
        long four = player("Kutgan to'rt");
        assertThat(teamDuels.start(away, two, three, four)).isNotNull();
        teamDuels.forfeitAndAwaitSettlement(three);

        Phone back = online.connect(away);
        teamDuels.sendMissedFinish(away);

        assertNames(back.payloadOf("team_duel.finished"), two, three, four);
    }

    private static void assertNames(JsonNode result, long partner, long opponentOne, long opponentTwo) {
        assertThat(result.path("partner").path("id").asLong()).as("partner").isEqualTo(partner);
        assertThat(result.path("opponentOne").path("id").asLong()).as("first opponent").isEqualTo(opponentOne);
        assertThat(result.path("opponentTwo").path("id").asLong()).as("second opponent").isEqualTo(opponentTwo);
    }

    private long player(String displayName) {
        long id = users.save(User.withoutProvider(displayName)).getId();
        players.add(id);
        return id;
    }
}
