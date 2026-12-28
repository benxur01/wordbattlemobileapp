package uz.wordbattle.match;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.BDDMockito.given;
import static org.mockito.Mockito.spy;

import com.fasterxml.jackson.databind.JsonNode;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.stream.LongStream;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.friend.FriendService;
import uz.wordbattle.tournament.TournamentEntity;
import uz.wordbattle.tournament.TournamentEntity.Format;
import uz.wordbattle.tournament.TournamentEntity.Visibility;
import uz.wordbattle.tournament.TournamentMatch;
import uz.wordbattle.tournament.TournamentMatchRepository;
import uz.wordbattle.tournament.TournamentService;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserRepository;
import uz.wordbattle.ws.OnlinePlayers;
import uz.wordbattle.ws.SocketRegistry;

/**
 * A bracket of one's own with one's own spare accounts in it: every opponent is
 * another pair, and nobody was invited to a duel. The limit on a pair is {@link
 * RatedDuelLimitTest}'s and the one on challenges {@link RatedFriendDuelTest}'s.
 */
@SpringBootTest
class RatedTournamentDuelTest {

    @Autowired
    private TournamentService tournaments;

    @Autowired
    private TournamentMatchRepository bracket;

    @Autowired
    private DuelService duels;

    @Autowired
    private TeamDuelService teamDuels;

    @Autowired
    private MatchRepository matches;

    @Autowired
    private TeamMatchRepository teamMatches;

    @Autowired
    private FriendService friends;

    @Autowired
    private UserRepository users;

    @Autowired
    private SocketRegistry sockets;

    @Autowired
    private AppProperties props;

    private final List<Long> players = new ArrayList<>();
    private OnlinePlayers online;

    @BeforeEach
    void goOnline() {
        online = new OnlinePlayers(sockets);
    }

    @AfterEach
    void leaveNobodyFighting() {
        for (long player : players) {
            duels.forfeitAndAwaitSettlement(player);
            teamDuels.forfeitAndAwaitSettlement(player);
        }
        online.disconnectAll();
    }

    /** Three brackets of four are six duels won, and the bracket is won by all of them. */
    @Test
    void fourDuelsOfPlayersOwnTournamentsCountInADay() {
        long farmer = player("Turnirchi");
        List<Boolean> rated = new ArrayList<>();
        double ratingAfterFour = 0;
        for (int i = 0; i < 3; i++) {
            TournamentEntity tournament = friendly(i == 1 ? Visibility.PUBLIC : Visibility.PRIVATE, farmer, "T" + i);
            for (int round = 1; round <= 2; round++) {
                rated.add(winNextMatch(farmer));
                if (rated.size() == 4) ratingAfterFour = user(farmer).getRating();
            }
            // Whatever a duel was worth, it moved the bracket on.
            TournamentEntity over = tournaments.require(tournament.getId());
            assertThat(over.getStatus()).isEqualTo(TournamentEntity.Status.COMPLETED);
            assertThat(over.getChampionUserId()).isEqualTo(farmer);
            assertThat(bracket.findByTournamentIdOrderByRoundAscSlotAsc(tournament.getId()))
                    .allSatisfy(match -> {
                        assertThat(match.getStatus()).isEqualTo(TournamentMatch.Status.DONE);
                        assertThat(match.isWalkover()).isFalse();
                    });
        }

        assertThat(rated).containsExactly(true, true, true, true, false, false);
        assertThat(user(farmer).getRating()).isEqualTo(ratingAfterFour);
        assertThat(user(farmer).getWins()).isEqualTo(6);
        // Losing on purpose is no better than winning: it is the same duel.
        assertThat(user(farmer).getBattles()).isEqualTo(6);
    }

    /** It is enough that one of the two has had theirs, whichever side of the draw they are on. */
    @Test
    void itHoldsForWhoeverTheyMeet() {
        long tired = player("Charchagan");
        for (int i = 0; i < 2; i++) {
            friendly(Visibility.PRIVATE, tired, "C" + i);
            winNextMatch(tired);
            winNextMatch(tired);
        }
        long fresh = player("Yangi kelgan");
        double before = user(fresh).getRating();

        TournamentEntity tournament = tournaments.createByUser(fresh, "Yangi davra", 4, Visibility.PUBLIC);
        for (long entrant : List.of(tired, fresh, player("Y1"), player("Y2"))) {
            // The strongest meets the weakest first.
            setRating(entrant, entrant == tired ? 2000 : entrant == fresh ? 100 : 1000);
            tournaments.join(entrant, tournament.getId());
        }

        assertThat(play(readyFor(tired), tired)).isFalse();
        assertThat(user(fresh).getRating()).isEqualTo(100);
        assertThat(user(fresh).getWins()).isEqualTo(1);
        assertThat(before).isNotEqualTo(100);
        // And those who have had none of theirs play a rated one beside it.
        assertThat(play(readyFor(players.get(players.size() - 1)), players.get(players.size() - 1))).isTrue();
    }

    @Test
    void theAdministratorsAndTheServersOwnAreAsTheyWere() {
        long regular = player("Doimiy");
        for (int i = 0; i < 3; i++) {
            TournamentEntity tournament = tournaments.create(regular, "Admin turniri " + i, 4);
            for (long entrant : entrantsWith(regular, "A" + i)) {
                tournaments.invite(regular, tournament.getId(), entrant);
                tournaments.accept(entrant, tournament.getId());
            }
            tournaments.start(regular, tournament.getId());
            assertThat(winNextMatch(regular)).as("bracket %d, semifinal", i).isTrue();
            assertThat(winNextMatch(regular)).as("bracket %d, final", i).isTrue();
        }
        // Nor do those take from what is left for the players' own.
        friendly(Visibility.PRIVATE, regular, "Keyin");
        assertThat(winNextMatch(regular)).isTrue();
    }

    /** What the server that has just come up has to go by is on record, for either of the two and in either table. */
    @Test
    void aRestartDoesNotStartTheDayAgain() {
        long farmer = player("Qayta turnirchi");
        long partner = friendOf(farmer, "Qayta sherik");
        friendly(Visibility.PRIVATE, farmer, "Q");
        winNextMatch(farmer);
        long lost = readyFor(farmer).getPlayerOneUserId() == farmer
                ? readyFor(farmer).getPlayerTwoUserId()
                : readyFor(farmer).getPlayerOneUserId();
        winNextMatch(farmer);
        assertThat(claims(lost, DuelOrigin.PLAYERS_TOURNAMENT)).as("two of them are the loser's as well").isEqualTo(2);
        assertThat(claims(farmer, DuelOrigin.PLAYERS_TOURNAMENT)).isEqualTo(2);

        TournamentEntity teams =
                tournaments.createByUser(farmer, "Qayta juftlar", 4, Visibility.PRIVATE, Format.TEAM);
        seatTeam(teams, farmer, partner);
        for (int team = 0; team < 3; team++) seatTeam(teams, friendOf(farmer, "x" + team), friendOf(farmer, "y" + team));
        tournaments.startByUser(farmer, teams.getId());
        winNextMatch(farmer);
        assertThat(claims(farmer, DuelOrigin.PLAYERS_TOURNAMENT)).isEqualTo(1);
        assertThat(claims(partner, DuelOrigin.PLAYERS_TOURNAMENT)).isEqualTo(3);
        winNextMatch(farmer);
        assertThat(claims(farmer, DuelOrigin.PLAYERS_TOURNAMENT)).isZero();
        assertThat(claims(farmer, DuelOrigin.FRIENDS)).as("a count of its own").isEqualTo(3);

        // And the one between friends, for all four of them.
        long rival = friendOf(farmer, "Qayta raqib");
        long beside = player("Qayta notanish");
        loseTo(farmer, partner, rival, beside);
        for (long player : List.of(farmer, partner, rival, beside)) {
            assertThat(claims(player, DuelOrigin.FRIENDS)).isEqualTo(2);
        }
    }

    @Test
    void howManyIsASetting() {
        assertThat(props.rating().ratedTournamentDuelsPerDay()).isEqualTo(4);
        AppProperties one = spy(props);
        given(one.rating()).willReturn(new AppProperties.Rating(Duration.ofHours(24), 3, 3, 1));

        assertThat(claims(new RatedDuels(matches, teamMatches, one), player("Sozlama"), DuelOrigin.PLAYERS_TOURNAMENT))
                .isEqualTo(1);
    }

    /** Two on a side share the one count with the duels they play alone, all four of them. */
    @Test
    void twoAgainstTwoAreCountedAlongWithThem() {
        long farmer = player("Juft turnirchi");
        friendly(Visibility.PRIVATE, farmer, "J");
        assertThat(winNextMatch(farmer)).isTrue();
        assertThat(winNextMatch(farmer)).isTrue();

        long partner = friendOf(farmer, "Sherik");
        List<Boolean> rated = new ArrayList<>();
        for (int i = 0; i < 2; i++) {
            TournamentEntity tournament =
                    tournaments.createByUser(farmer, "Juftlar " + i, 4, Visibility.PRIVATE, Format.TEAM);
            seatTeam(tournament, farmer, partner);
            for (int team = 0; team < 3; team++) {
                seatTeam(tournament, friendOf(farmer, "a" + i + team), friendOf(farmer, "b" + i + team));
            }
            tournaments.startByUser(farmer, tournament.getId());
            for (int round = 0; round < 2; round++) rated.add(winNextMatch(farmer));
            assertThat(tournaments.require(tournament.getId()).getChampionUserId()).isEqualTo(farmer);
        }

        assertThat(rated).containsExactly(true, true, false, false);
        assertThat(user(farmer).getWins()).isEqualTo(6);
    }

    // ------------------------------------------- two against two, between friends

    /**
     * Nobody can challenge a team: friends make one, and the queue finds it
     * another. But on a quiet evening the only other one there is the one that
     * was asked to be, so where friends sit on both sides of the board it counts
     * as a duel between friends does.
     */
    @Test
    void teamsWithFriendsOnBothSidesHaveTheFriendsLimit() {
        long farmer = player("Jamoa yig'uvchi");
        long partner = friendOf(farmer, "Jamoadosh");
        List<Boolean> rated = new ArrayList<>();
        for (int i = 0; i < 4; i++) {
            long friend = friendOf(farmer, "Narigi " + i);
            rated.add(loseTo(farmer, partner, friend, player("Notanish " + i)));
        }
        assertThat(rated).containsExactly(true, true, true, false);

        // The four of them are no strangers to a challenge either: it is one count.
        DuelSession challenge = duels.startInvited(farmer, friendOf(farmer, "Chaqirilgan do'st"));
        assertThat(challenge.rated()).isFalse();
        duels.forfeitAndAwaitSettlement(farmer);
        // Teams that nobody has a friend in on the other side are what they were.
        assertThat(loseTo(farmer, partner, player("Begona 1"), player("Begona 2"))).isTrue();
    }

    // --------------------------------------------------------------- helpers

    /** A bracket of four that {@code champion} organizes and is the strongest in, started. */
    private TournamentEntity friendly(Visibility visibility, long champion, String name) {
        TournamentEntity tournament = tournaments.createByUser(champion, name, 4, visibility);
        for (long entrant : entrantsWith(champion, name)) {
            if (visibility == Visibility.PUBLIC) {
                tournaments.join(entrant, tournament.getId());
            } else if (entrant == champion) {
                // Nobody is their own friend, so an organizer plays by an administrator's invite.
                tournaments.invite(champion, tournament.getId(), entrant);
                tournaments.accept(entrant, tournament.getId());
            } else {
                tournaments.inviteByUser(champion, tournament.getId(), entrant);
                tournaments.accept(entrant, tournament.getId());
            }
        }
        if (visibility == Visibility.PRIVATE) tournaments.startByUser(champion, tournament.getId());
        return tournament;
    }

    private List<Long> entrantsWith(long champion, String name) {
        List<Long> entrants = new ArrayList<>(List.of(champion));
        for (int i = 0; i < 3; i++) entrants.add(friendOf(champion, name + " raqib " + i));
        return entrants;
    }

    private void seatTeam(TournamentEntity tournament, long one, long two) {
        // By an administrator's hand again, for the organizer's own seat.
        tournaments.inviteTeam(tournament.getCreatedByAdminId(), tournament.getId(), one, two);
        tournaments.accept(one, tournament.getId());
        tournaments.accept(two, tournament.getId());
    }

    /** The other semifinal is played too, or there would be nobody in the final. @return whether it was rated */
    private boolean winNextMatch(long winner) {
        TournamentMatch match = readyFor(winner);
        for (TournamentMatch other : bracket.findByTournamentIdOrderByRoundAscSlotAsc(match.getTournamentId())) {
            if (other.getStatus() == TournamentMatch.Status.READY && !other.getId().equals(match.getId())) {
                play(other, other.getPlayerTwoUserId());
            }
        }
        return play(match, match.getPlayerOneUserId() == winner ? match.getPlayerTwoUserId() : match.getPlayerOneUserId());
    }

    /** @return whether it was a rated one, as its players were told */
    private boolean play(TournamentMatch match, long loser) {
        boolean team = match.getPlayerOnePartnerUserId() != null;
        online.connectPlayersOf(match);
        OnlinePlayers.Phone phone = online.connect(loser);
        phone.forget();
        tournaments.startMatch(loser, match.getId());
        JsonNode found = phone.payloadOf(team ? "team_duel.match_found" : "match.found");
        if (team) {
            teamDuels.forfeitAndAwaitSettlement(loser);
        } else {
            duels.forfeitAndAwaitSettlement(loser);
        }
        JsonNode finished = phone.payloadOf(team ? "team_duel.finished" : "duel.finished");
        assertThat(finished.path("rated").asBoolean()).isEqualTo(found.path("rated").asBoolean());
        return found.path("rated").asBoolean();
    }

    private boolean loseTo(long winner, long partner, long loser, long loserPartner) {
        TeamDuelSession duel = teamDuels.start(winner, partner, loser, loserPartner);
        assertThat(duel).isNotNull();
        teamDuels.forfeitAndAwaitSettlement(loser);
        return duel.rated();
    }

    /** How many more rated duels a server that has only just started would give this player, against somebody new each time. */
    private long claims(long player, DuelOrigin origin) {
        return claims(new RatedDuels(matches, teamMatches, props), player, origin);
    }

    private static long claims(RatedDuels ratedDuels, long player, DuelOrigin origin) {
        return LongStream.rangeClosed(1, 10)
                .filter(rival -> ratedDuels
                        .tally(List.of(player), List.of(-rival), Instant.now(), origin)
                        .claim(UUID.randomUUID().toString()))
                .count();
    }

    private TournamentMatch readyFor(long player) {
        List<TournamentMatch> ready = bracket.findReadyFor(player);
        assertThat(ready).hasSize(1);
        return ready.get(0);
    }

    private User user(long id) {
        return users.findById(id).orElseThrow();
    }

    private void setRating(long id, double rating) {
        User user = user(id);
        user.setRating(rating);
        users.save(user);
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
