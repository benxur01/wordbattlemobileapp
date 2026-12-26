package uz.wordbattle.tournament;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.within;

import com.fasterxml.jackson.databind.JsonNode;
import java.time.Duration;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.util.ReflectionTestUtils;
import uz.wordbattle.admin.AdminUserService;
import uz.wordbattle.common.UzbekDates;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.match.DuelService;
import uz.wordbattle.match.TeamDuelService;
import uz.wordbattle.user.AccountDeletionService;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserRepository;
import uz.wordbattle.user.UserService;
import uz.wordbattle.ws.OnlinePlayers;
import uz.wordbattle.ws.OnlinePlayers.Phone;
import uz.wordbattle.ws.SocketRegistry;

/**
 * A match nobody plays, which used to end one of two ways: started against a
 * phone that was switched off, whose owner then lost a rated duel they never
 * saw, or never started at all — and with it everything behind it in the
 * bracket, and behind the weekly Global bracket every later week.
 */
@SpringBootTest
class TournamentNoShowTest {

    @Autowired
    private TournamentService tournaments;

    @Autowired
    private TournamentSweep sweep;

    @Autowired
    private TournamentRepository tournamentRepo;

    @Autowired
    private TournamentMatchRepository matchRepo;

    @Autowired
    private TournamentParticipantRepository participantRepo;

    @Autowired
    private DuelService duels;

    @Autowired
    private TeamDuelService teamDuels;

    @Autowired
    private UserService users;

    @Autowired
    private UserRepository userRepo;

    @Autowired
    private AdminUserService adminUsers;

    @Autowired
    private AccountDeletionService accounts;

    @Autowired
    private SocketRegistry sockets;

    @Autowired
    private AppProperties props;

    @Autowired
    private JdbcTemplate jdbc;

    private OnlinePlayers online;

    /** Whoever a test put in a duel, so that none is left running for the next one. */
    private final List<Long> fighting = new ArrayList<>();

    @BeforeEach
    void openTheApp() {
        online = new OnlinePlayers(sockets);
    }

    @AfterEach
    void closeTheApp() {
        for (long player : fighting) {
            duels.forfeitAndAwaitSettlement(player);
            teamDuels.forfeitAndAwaitSettlement(player);
        }
        online.disconnectAll();
    }

    // ----------------------------------------------------------- starting a match

    @Test
    void aMatchDoesNotStartAgainstAPlayerWhoIsNotThere() {
        Bracket bracket = soloBracket("Yolg'iz boshlash", 1400, 1300, 1200, 1100);
        TournamentMatch match = bracket.match(1, 0);
        long here = match.getPlayerOneUserId();
        long away = match.getPlayerTwoUserId();
        Phone phone = online.connect(here);

        tournaments.startMatch(here, match.getId());

        assertThat(duels.isPlaying(here)).isFalse();
        assertThat(duels.isPlaying(away)).as("put in a duel they know nothing of").isFalse();
        TournamentMatch waiting = reload(match);
        assertThat(waiting.getStatus()).isEqualTo(TournamentMatch.Status.READY);
        assertThat(waiting.arrivalsOnSlotOne()).isEqualTo(1);
        assertThat(waiting.arrivalsOnSlotTwo()).isZero();

        JsonNode refusal = phone.payloadOf("error");
        assertThat(refusal.path("code").asText()).isEqualTo("opponent_offline");
        // Who is missing, and until when they are waited for.
        assertThat(refusal.path("message").asText())
                .contains(users.require(away).getDisplayName())
                .contains(UzbekDates.dayAndTime(waiting.getReadyDeadline(), props.timeZone()));

        fighting.add(here);
        online.connect(away);
        tournaments.startMatch(away, match.getId());
        assertThat(duels.isPlaying(here)).isTrue();
        assertThat(reload(match).getStatus()).isEqualTo(TournamentMatch.Status.LIVE);
        assertThat(reload(match).getReadyDeadline()).isNull();
    }

    /** A phone that went to sleep in a pocket: the connection is up, and nobody is behind it. */
    @Test
    void norAgainstAPhoneThatHasGoneSilent() {
        Bracket bracket = soloBracket("Uxlagan telefon", 1400, 1300, 1200, 1100);
        TournamentMatch match = bracket.match(1, 0);
        long here = match.getPlayerOneUserId();
        long asleep = match.getPlayerTwoUserId();
        Phone phone = online.connect(here);
        online.connect(asleep);
        online.heardFrom(asleep, Instant.now().minus(props.presence().silenceLimit()).minusSeconds(1));
        assertThat(sockets.isConnected(asleep)).isTrue();

        assertNotStartedFor(phone, here, asleep, match);

        // One ping is all it takes to be there again.
        online.heardFrom(asleep, Instant.now());
        fighting.add(here);
        tournaments.startMatch(here, match.getId());
        assertThat(duels.isPlaying(asleep)).isTrue();
    }

    /** Android lets the app go on pinging behind a dark screen, so only the app itself can say that it is. */
    @Test
    void norAgainstAnAppThatHasBeenOutOfSightForAWhile() {
        Bracket bracket = soloBracket("Orqa fonda", 1400, 1300, 1200, 1100);
        TournamentMatch match = bracket.match(1, 0);
        long here = match.getPlayerOneUserId();
        long aside = match.getPlayerTwoUserId();
        Phone phone = online.connect(here);
        online.connect(aside);
        online.putAside(aside, Instant.now().minus(props.presence().awayGrace()).minusSeconds(1));
        // Saying so again does not start the time over.
        online.putAside(aside, Instant.now());

        assertNotStartedFor(phone, here, aside, match);

        online.bringBack(aside);
        fighting.add(here);
        tournaments.startMatch(here, match.getId());
        assertThat(duels.isPlaying(aside)).isTrue();
    }

    @Test
    void aGlanceAtAnotherAppIsNotBeingAway() {
        Bracket bracket = soloBracket("Bir qarab qo'ydi", 1400, 1300, 1200, 1100);
        TournamentMatch match = bracket.match(1, 0);
        long here = match.getPlayerOneUserId();
        online.connectPlayersOf(match);
        online.putAside(match.getPlayerTwoUserId(), Instant.now().minusSeconds(3));

        fighting.add(here);
        tournaments.startMatch(here, match.getId());

        assertThat(duels.isPlaying(here)).isTrue();
    }

    /** The one who came goes on, and the phone in the pocket is what a no-show looks like. */
    @Test
    void whoeverCameGoesOnWhenTheOtherPhoneSleptThroughTheDeadline() {
        Bracket bracket = soloBracket("Uxlab qoldi", 1400, 1300, 1200, 1100);
        TournamentMatch match = bracket.match(1, 0);
        // The lower rated of the two is the one who turned up.
        long came = match.getPlayerTwoUserId();
        long asleep = match.getPlayerOneUserId();
        online.connectPlayersOf(match);
        online.heardFrom(asleep, Instant.now().minus(props.presence().silenceLimit()).minusSeconds(1));
        String before = standingOf(asleep);

        tournaments.startMatch(came, match.getId());
        pastDeadline(match);
        sweep.settleOverdueMatches();

        assertThat(reload(match).isWalkover()).isTrue();
        assertThat(reload(match).getWinnerUserId()).isEqualTo(came);
        assertThat(standingOf(asleep)).isEqualTo(before);
    }

    private void assertNotStartedFor(Phone phone, long here, long missing, TournamentMatch match) {
        tournaments.startMatch(here, match.getId());

        assertThat(duels.isPlaying(missing)).as("put in a duel they know nothing of").isFalse();
        assertThat(reload(match).getStatus()).isEqualTo(TournamentMatch.Status.READY);
        assertThat(reload(match).arrivalsOnSlotOne()).isEqualTo(1);
        assertThat(reload(match).arrivalsOnSlotTwo()).isZero();
        assertThat(phone.payloadOf("error").path("code").asText()).isEqualTo("opponent_offline");
        assertThat(phone.payloadOf("error").path("message").asText())
                .contains(users.require(missing).getDisplayName());
    }

    @Test
    void aTeamMatchWaitsForAllFour() {
        Bracket bracket = teamBracket("To'rttasi ham", 1400, 1300, 1200, 1100);
        TournamentMatch match = bracket.match(1, 0);
        long presser = match.getPlayerOnePartnerUserId();
        Phone phone = online.connect(presser);
        online.connect(match.getPlayerOneUserId());
        online.connect(match.getPlayerTwoUserId());

        tournaments.startMatch(presser, match.getId());

        assertThat(teamDuels.isPlaying(presser)).isFalse();
        JsonNode refusal = phone.payloadOf("error");
        assertThat(refusal.path("code").asText()).isEqualTo("opponent_offline");
        assertThat(refusal.path("message").asText())
                .contains(users.require(match.getPlayerTwoPartnerUserId()).getDisplayName())
                .doesNotContain(users.require(match.getPlayerTwoUserId()).getDisplayName());
        assertThat(reload(match).arrivalsOnSlotOne()).isEqualTo(1);

        fighting.add(presser);
        online.connect(match.getPlayerTwoPartnerUserId());
        tournaments.startMatch(presser, match.getId());
        assertThat(teamDuels.isPlaying(presser)).isTrue();
        assertThat(teamDuels.isPlaying(match.getPlayerTwoPartnerUserId())).isTrue();
        // All four were in the duel, so all four have come.
        assertThat(reload(match).arrivalsOnSlotOne()).isEqualTo(2);
        assertThat(reload(match).arrivalsOnSlotTwo()).isEqualTo(2);
    }

    @Test
    void comingForAMatchCountsEvenWhenTheOtherPlayerIsInADuelElsewhere() {
        Bracket bracket = soloBracket("Band raqib", 1400, 1300, 1200, 1100);
        TournamentMatch match = bracket.match(1, 0);
        long here = match.getPlayerOneUserId();
        long busy = match.getPlayerTwoUserId();
        Phone phone = online.connect(here);
        online.connect(busy);
        startElsewhere(busy);

        tournaments.startMatch(here, match.getId());

        JsonNode refusal = phone.payloadOf("error");
        assertThat(refusal.path("code").asText()).isEqualTo("duel_unavailable");
        assertThat(refusal.path("message").asText()).contains(users.require(busy).getDisplayName());
        assertThat(reload(match).arrivalsOnSlotOne()).isEqualTo(1);
    }

    // ------------------------------------------------------------- the deadline

    @Test
    void aMatchHasADeadlineFromTheMomentItCanBePlayed() {
        Bracket bracket = soloBracket("Bir sutka", 1400, 1300, 1200, 1100);
        Instant tomorrow = Instant.now().plus(Duration.ofHours(24));
        for (TournamentMatch match : bracket.round(1)) {
            assertThat(match.getReadyDeadline()).isCloseTo(tomorrow, within(1, ChronoUnit.MINUTES));
        }
        TournamentMatch last = bracket.match(2, 0);
        assertThat(last.getReadyDeadline()).as("not playable yet").isNull();

        TournamentMatchPromptDto prompt = tournaments.mine(bracket.ids[0]).readyMatches().get(0);
        assertThat(prompt.deadline()).isEqualTo(bracket.match(1, 0).getReadyDeadline());
        TournamentDetailDto detail = tournaments.detail(bracket.id);
        assertThat(detail.rounds().get(0).matches().get(0).deadline()).isEqualTo(prompt.deadline());
        assertThat(detail.rounds().get(0).matches().get(0).walkover()).isFalse();
        assertThat(detail.rounds().get(1).matches().get(0).deadline()).isNull();

        for (TournamentMatch match : bracket.round(1)) {
            tournaments.onDuelFinished(match.getId(), match.getPlayerOneUserId(), null);
        }
        assertThat(bracket.match(2, 0).getReadyDeadline()).isCloseTo(tomorrow, within(1, ChronoUnit.MINUTES));
    }

    @Test
    void aGlobalBracketIsPlayedInOneEvening() {
        TournamentEntity tournament = tournaments.createGlobalTournament(4, 0);
        seat(tournament, 1400, 1300, 1200, 1100);
        tournaments.finalizeOpenGlobal(TournamentEntity.Format.SOLO);

        TournamentMatch match = matchRepo.findByTournamentIdAndRoundAndSlot(tournament.getId(), 1, 0).orElseThrow();
        assertThat(match.getReadyDeadline())
                .isCloseTo(Instant.now().plus(Duration.ofMinutes(45)), within(1, ChronoUnit.MINUTES));
        tournaments.cancel(player("Global admin", 1000), tournament.getId());
    }

    @Test
    void whoeverCameGoesOnOnceTheDeadlineHasPassedAndNothingElseAboutEitherOfThemMoves() {
        Bracket bracket = soloBracket("Kelgan o'tadi", 1400, 1300, 1200, 1100);
        TournamentMatch match = bracket.match(1, 0);
        // The lower rated of the two is the one who turned up.
        long came = match.getPlayerTwoUserId();
        long missing = match.getPlayerOneUserId();
        Phone phone = online.connect(came);
        tournaments.startMatch(came, match.getId());

        sweep.settleOverdueMatches();
        assertThat(reload(match).getStatus()).as("before its time").isEqualTo(TournamentMatch.Status.READY);

        String before = standingOf(came) + standingOf(missing);
        pastDeadline(match);
        phone.forget();
        sweep.settleOverdueMatches();

        TournamentMatch settled = reload(match);
        assertThat(settled.getStatus()).isEqualTo(TournamentMatch.Status.DONE);
        assertThat(settled.getWinnerUserId()).isEqualTo(came);
        assertThat(settled.isWalkover()).isTrue();
        assertThat(settled.getMatchId()).isNull();
        assertThat(standingOf(came) + standingOf(missing)).isEqualTo(before);
        assertThat(jdbc.queryForObject(
                        "select count(*) from matches where player_one_id in (?, ?) or player_two_id in (?, ?)",
                        Integer.class, came, missing, came, missing))
                .isZero();

        TournamentDetailDto.MatchView shown = tournaments.detail(bracket.id).rounds().get(0).matches().get(0);
        assertThat(shown.walkover()).isTrue();
        assertThat(shown.winnerUserId()).isEqualTo(came);
        assertThat(shown.deadline()).isNull();
        assertThat(bracket.match(2, 0).getPlayerOneUserId()).isEqualTo(came);

        JsonNode told = phone.payloadOf("tournament.match_walkover");
        assertThat(told.path("advanced").asBoolean()).isTrue();
        assertThat(told.path("reason").asText()).isEqualTo("no_show");
        assertThat(told.path("winnerUserId").asLong()).isEqualTo(came);
        assertThat(told.path("message").asText()).isNotBlank();
        assertThat(told.path("match").path("tournamentMatchId").asLong()).isEqualTo(match.getId());
        assertThat(told.path("match").path("walkover").asBoolean()).isTrue();
        assertThat(told.path("match").path("opponent").path("id").asLong()).isEqualTo(missing);
        assertThat(phone.types()).contains("tournament.bracket_update");
    }

    /** "You are through" and "here is who you play next" are two frames, and only make sense in that order. */
    @Test
    void theWinnerHearsOfTheWalkoverBeforeTheirNextMatch() {
        Bracket bracket = soloBracket("Tartib", 1400, 1300, 1200, 1100);
        TournamentMatch first = bracket.match(1, 0);
        TournamentMatch second = bracket.match(1, 1);
        tournaments.onDuelFinished(second.getId(), second.getPlayerOneUserId(), null);
        Phone phone = online.connect(first.getPlayerOneUserId());

        pastDeadline(first);
        sweep.settleOverdueMatches();

        assertThat(phone.types()).containsSubsequence("tournament.match_walkover", "tournament.match_ready");
        assertThat(phone.payloadOf("tournament.match_ready").path("round").asInt()).isEqualTo(2);
        assertThat(phone.payloadOf("tournament.match_ready").path("deadline").asText()).isNotBlank();
    }

    @Test
    void withNobodyThereTheHigherRatingGoesOnAndTheSeedBetweenEqualOnes() {
        // The strongest signed up last, so that the earlier seed is the higher id.
        Bracket bracket = soloBracket("Hech kim", 1100, 1200, 1300, 1400);
        TournamentMatch first = bracket.match(1, 0);
        TournamentMatch second = bracket.match(1, 1);
        // Ratings as they are now, not as they were when the bracket was drawn.
        setRating(first.getPlayerTwoUserId(), 1900);
        setRating(second.getPlayerOneUserId(), 1250);
        setRating(second.getPlayerTwoUserId(), 1250);
        pastDeadline(first);
        pastDeadline(second);
        Phone lost = online.connect(first.getPlayerOneUserId());

        sweep.settleOverdueMatches();

        assertThat(reload(first).getWinnerUserId()).isEqualTo(first.getPlayerTwoUserId());
        long betterSeed = bracket.seedOf(second.getPlayerOneUserId()) < bracket.seedOf(second.getPlayerTwoUserId())
                ? second.getPlayerOneUserId()
                : second.getPlayerTwoUserId();
        assertThat(betterSeed).isEqualTo(Math.max(second.getPlayerOneUserId(), second.getPlayerTwoUserId()));
        assertThat(reload(second).getWinnerUserId()).isEqualTo(betterSeed);
        assertThat(lost.payloadOf("tournament.match_walkover").path("advanced").asBoolean()).isFalse();
        assertThat(lost.payloadOf("tournament.match_walkover").path("reason").asText()).isEqualTo("rating");
    }

    @Test
    void aTeamIsCountedByItsMembersAndRatedByTheirSum() {
        Bracket bracket = teamBracket("Jamoa hisobi", 1400, 1300, 1200, 1100);
        TournamentMatch first = bracket.match(1, 0);
        TournamentMatch second = bracket.match(1, 1);
        // Both of the weaker team, one of the stronger.
        for (long member : List.of(
                first.getPlayerTwoUserId(), first.getPlayerTwoPartnerUserId(), first.getPlayerOneUserId())) {
            online.connect(member);
            tournaments.startMatch(member, first.getId());
        }
        // One of each, and the sum on the side of the lower rated primary.
        for (long member : List.of(second.getPlayerOneUserId(), second.getPlayerTwoPartnerUserId())) {
            online.connect(member);
            tournaments.startMatch(member, second.getId());
        }
        setRating(second.getPlayerOneUserId(), 1500);
        setRating(second.getPlayerOnePartnerUserId(), 1000);
        setRating(second.getPlayerTwoUserId(), 1200);
        setRating(second.getPlayerTwoPartnerUserId(), 1400);
        pastDeadline(first);
        pastDeadline(second);

        sweep.settleOverdueMatches();

        assertThat(reload(first).getWinnerUserId()).isEqualTo(first.getPlayerTwoUserId());
        assertThat(reload(second).getWinnerUserId()).isEqualTo(second.getPlayerTwoUserId());
        TournamentMatch last = bracket.match(2, 0);
        assertThat(last.getPlayerOnePartnerUserId()).isEqualTo(first.getPlayerTwoPartnerUserId());
        assertThat(last.getPlayerTwoPartnerUserId()).isEqualTo(second.getPlayerTwoPartnerUserId());
        assertThat(last.getStatus()).isEqualTo(TournamentMatch.Status.READY);
    }

    @Test
    void aMatchIsLeftAloneWhileOneOfItsPlayersIsInADuelElsewhere() {
        Bracket bracket = soloBracket("Boshqa jangda", 1400, 1300, 1200, 1100);
        TournamentMatch match = bracket.match(1, 0);
        long busy = match.getPlayerTwoUserId();
        startElsewhere(busy);
        pastDeadline(match);

        sweep.settleOverdueMatches();
        assertThat(reload(match).getStatus()).isEqualTo(TournamentMatch.Status.READY);

        duels.forfeitAndAwaitSettlement(busy);
        sweep.settleOverdueMatches();
        assertThat(reload(match).isWalkover()).isTrue();
    }

    /** The whole point: a bracket none of whose players ever comes back still ends, and next week's can open. */
    @Test
    void aGlobalBracketNobodyPlaysIsOverAllTheSame() {
        TournamentEntity tournament = tournaments.createGlobalTournament(4, 0);
        long[] ids = seat(tournament, 1400, 1300, 1200, 1100);
        tournaments.finalizeOpenGlobal(TournamentEntity.Format.SOLO);
        assertThat(tournamentRepo.existsActiveGlobal(TournamentEntity.Format.SOLO)).isTrue();

        for (int round = 1; round <= 2; round++) {
            for (TournamentMatch match : matchRepo.findByTournamentIdOrderByRoundAscSlotAsc(tournament.getId())) {
                if (match.getRound() == round) pastDeadline(match);
            }
            sweep.settleOverdueMatches();
        }

        TournamentEntity over = tournaments.require(tournament.getId());
        assertThat(over.getStatus()).isEqualTo(TournamentEntity.Status.COMPLETED);
        assertThat(over.getChampionUserId()).isEqualTo(ids[0]);
        assertThat(over.getFinishedAt()).isNotNull();
        assertThat(tournamentRepo.existsActiveGlobal(TournamentEntity.Format.SOLO)).isFalse();
    }

    @Test
    void aBracketCalledOffIsNotSettled() {
        Bracket bracket = soloBracket("Bekor", 1400, 1300, 1200, 1100);
        TournamentMatch match = bracket.match(1, 0);
        pastDeadline(match);
        tournaments.cancel(bracket.adminId, bracket.id);

        sweep.settleOverdueMatches();
        tournaments.settleOverdue(bracket.id);

        assertThat(reload(match).getStatus()).isEqualTo(TournamentMatch.Status.READY);
    }

    @Test
    void aDuelThatIsCalledOffGivesTheMatchAFreshDeadlineAndRemembersWhoCame() throws Exception {
        Bracket bracket = soloBracket("Uzilib qoldi", 1400, 1300, 1200, 1100);
        TournamentMatch match = bracket.match(1, 0);
        online.connectPlayersOf(match);
        tournaments.startMatch(match.getPlayerOneUserId(), match.getId());
        assertThat(reload(match).getStatus()).isEqualTo(TournamentMatch.Status.LIVE);

        ReflectionTestUtils.invokeMethod(
                duels, "abort", duels.duelOf(match.getPlayerOneUserId()).orElseThrow());
        long giveUp = System.currentTimeMillis() + 5_000;
        while (reload(match).getStatus() != TournamentMatch.Status.READY && System.currentTimeMillis() < giveUp) {
            Thread.sleep(50);
        }

        TournamentMatch waiting = reload(match);
        assertThat(waiting.getStatus()).isEqualTo(TournamentMatch.Status.READY);
        assertThat(waiting.getReadyDeadline())
                .isCloseTo(Instant.now().plus(Duration.ofHours(24)), within(1, ChronoUnit.MINUTES));
        assertThat(waiting.arrivalsOnSlotOne()).isEqualTo(1);
        assertThat(waiting.arrivalsOnSlotTwo()).isEqualTo(1);
    }

    /** The one who did not come is the one who is not there to be told. */
    @Test
    void whoeverWasAwayIsToldWhenTheyComeBackAndOnlyOnce() {
        Bracket bracket = soloBracket("Keyin bildi", 1400, 1300, 1200, 1100);
        TournamentMatch match = bracket.match(1, 0);
        long came = match.getPlayerOneUserId();
        long away = match.getPlayerTwoUserId();
        Instant lastHere = Instant.now();
        online.connect(came);
        tournaments.startMatch(came, match.getId());
        pastDeadline(match);
        sweep.settleOverdueMatches();

        Phone phone = online.connect(away);
        tournaments.sendPendingNoticesTo(away, lastHere);
        JsonNode told = phone.payloadOf("tournament.match_walkover");
        assertThat(told.path("advanced").asBoolean()).isFalse();
        assertThat(told.path("reason").asText()).isEqualTo("no_show");
        assertThat(told.path("match").path("tournamentMatchId").asLong()).isEqualTo(match.getId());

        phone.forget();
        tournaments.sendPendingNoticesTo(away, Instant.now());
        assertThat(phone.types()).doesNotContain("tournament.match_walkover");
    }

    // ------------------------------------------------- accounts that are gone

    @Test
    void theOpponentOfAPlayerWhoIsBannedGoesOnAtOnce() {
        Bracket bracket = soloBracket("Bloklangan", 1400, 1300, 1200, 1100);
        TournamentMatch match = bracket.match(1, 0);
        long banned = match.getPlayerOneUserId();
        long left = match.getPlayerTwoUserId();
        Phone phone = online.connect(left);

        adminUsers.ban(bracket.adminId, banned, "sinov");

        TournamentMatch settled = reload(match);
        assertThat(settled.isWalkover()).isTrue();
        assertThat(settled.getWinnerUserId()).isEqualTo(left);
        assertThat(phone.payloadOf("tournament.match_walkover").path("reason").asText()).isEqualTo("unavailable");
        assertThat(reload(bracket.match(1, 1)).getStatus())
                .as("the other match has nothing to do with it")
                .isEqualTo(TournamentMatch.Status.READY);
    }

    @Test
    void theOpponentOfAPlayerWhoDeletesTheirAccountGoesOnAtOnce() {
        Bracket bracket = soloBracket("O'chirilgan", 1400, 1300, 1200, 1100);
        TournamentMatch match = bracket.match(1, 0);
        Phone phone = online.connect(match.getPlayerTwoUserId());

        accounts.delete(match.getPlayerOneUserId());

        assertThat(reload(match).getWinnerUserId()).isEqualTo(match.getPlayerTwoUserId());
        assertThat(phone.payloadOf("tournament.match_walkover").path("match").hasNonNull("opponent"))
                .as("nothing is left of the account to be named by")
                .isFalse();
    }

    /** Through already, and waiting for the other semifinal: there is nobody to give the win to until it ends. */
    @Test
    void aFinalistWhoIsGoneLosesAsSoonAsThereIsSomebodyToLoseTo() {
        Bracket bracket = soloBracket("Finalchi ketdi", 1400, 1300, 1200, 1100);
        TournamentMatch first = bracket.match(1, 0);
        TournamentMatch second = bracket.match(1, 1);
        long finalist = first.getPlayerOneUserId();
        tournaments.onDuelFinished(first.getId(), finalist, null);
        adminUsers.ban(bracket.adminId, finalist, "sinov");
        assertThat(bracket.match(2, 0).getStatus()).isEqualTo(TournamentMatch.Status.PENDING);

        long winner = second.getPlayerTwoUserId();
        Phone phone = online.connect(winner);
        tournaments.onDuelFinished(second.getId(), winner, null);

        assertThat(bracket.match(2, 0).isWalkover()).isTrue();
        TournamentEntity over = tournaments.require(bracket.id);
        assertThat(over.getStatus()).isEqualTo(TournamentEntity.Status.COMPLETED);
        assertThat(over.getChampionUserId()).isEqualTo(winner);
        assertThat(phone.types()).as("no match to be offered").doesNotContain("tournament.match_ready");
        assertThat(phone.payloadOf("tournament.match_walkover").path("advanced").asBoolean()).isTrue();
    }

    @Test
    void aBracketWithNobodyLeftOnEitherSideStillFinishes() {
        Bracket bracket = soloBracket("Ikkisi ham ketdi", 1400, 1300, 1200, 1100);
        TournamentMatch first = bracket.match(1, 0);
        TournamentMatch second = bracket.match(1, 1);

        // One side of the draw empties completely, and the other plays on.
        ban(first.getPlayerOneUserId());
        ban(first.getPlayerTwoUserId());
        sweep.settleOverdueMatches();
        assertThat(reload(first).getStatus()).isEqualTo(TournamentMatch.Status.DONE);
        long champion = second.getPlayerOneUserId();
        tournaments.onDuelFinished(second.getId(), champion, null);
        assertThat(tournaments.require(bracket.id).getChampionUserId()).isEqualTo(champion);

        // And here everybody goes, which leaves a final with nobody to win it.
        Bracket empty = soloBracket("Hammasi ketdi", 1400, 1300, 1200, 1100);
        for (long id : empty.ids) ban(id);
        sweep.settleOverdueMatches();
        TournamentEntity over = tournaments.require(empty.id);
        assertThat(over.getStatus()).isEqualTo(TournamentEntity.Status.COMPLETED);
        assertThat(over.getChampionUserId()).isNull();
        assertThat(empty.match(2, 0).getWinnerUserId()).isNull();
        assertThat(tournaments.detail(empty.id).champion()).isNull();
    }

    @Test
    void aTeamWithoutOneOfItsTwoIsNoTeam() {
        Bracket bracket = teamBracket("Yarim jamoa", 1400, 1300, 1200, 1100);
        TournamentMatch match = bracket.match(1, 0);
        Phone teammate = online.connect(match.getPlayerOneUserId());

        adminUsers.ban(bracket.adminId, match.getPlayerOnePartnerUserId(), "sinov");

        assertThat(reload(match).getWinnerUserId()).isEqualTo(match.getPlayerTwoUserId());
        assertThat(teammate.payloadOf("tournament.match_walkover").path("advanced").asBoolean()).isFalse();
    }

    @Test
    void pressingStartAgainstSomebodyWhoIsGoneSettlesTheMatchThereAndThen() {
        Bracket bracket = soloBracket("Kutib o'tirmaydi", 1400, 1300, 1200, 1100);
        TournamentMatch match = bracket.match(1, 0);
        long here = match.getPlayerTwoUserId();
        Phone phone = online.connect(here);
        // Straight in the database: nothing has been told that they are gone.
        ban(match.getPlayerOneUserId());

        tournaments.startMatch(here, match.getId());

        assertThat(reload(match).getWinnerUserId()).isEqualTo(here);
        assertThat(phone.payloadOf("tournament.match_walkover").path("advanced").asBoolean()).isTrue();
        assertThat(phone.types()).doesNotContain("error");
    }

    @Test
    void theSeatOfAnAccountThatIsGoneIsFreeAgainBeforeTheStart() {
        long adminId = player("No-show ochiq admin", 1000);
        TournamentEntity tournament = tournaments.create(adminId, "Joy bo'shadi", 4);
        long[] ids = seat(tournament, 1400, 1300, 1200, 1100);
        long late = player("No-show o'rniga", 1000);
        Phone organizer = online.connect(adminId);

        accounts.delete(ids[1]);

        assertThat(participantRepo.findSeatOf(tournament.getId(), ids[1])).isEmpty();
        assertThat(organizer.types()).contains("tournament.bracket_update");
        tournaments.invite(adminId, tournament.getId(), late);
        tournaments.accept(late, tournament.getId());
        tournaments.start(adminId, tournament.getId());
        assertThat(tournaments.require(tournament.getId()).getStatus())
                .isEqualTo(TournamentEntity.Status.IN_PROGRESS);
    }

    @Test
    void theTeammateOfAnAccountThatIsGoneIsToldAndCanBeSeatedBesideSomebodyElse() {
        long adminId = player("No-show jamoa admin", 1000);
        TournamentEntity tournament =
                tournaments.create(adminId, "Sherik ketdi", 4, TournamentEntity.Format.TEAM);
        long gone = player("No-show ketgan sherik", 1000);
        long left = player("No-show qolgan sherik", 1000);
        tournaments.inviteTeam(adminId, tournament.getId(), gone, left);
        tournaments.accept(gone, tournament.getId());
        tournaments.accept(left, tournament.getId());
        Phone phone = online.connect(left);

        adminUsers.ban(adminId, gone, "sinov");

        assertThat(participantRepo.findSeatOf(tournament.getId(), left)).isEmpty();
        JsonNode told = phone.payloadOf("tournament.removed");
        assertThat(told.path("tournamentId").asLong()).isEqualTo(tournament.getId());
        assertThat(told.path("message").asText()).contains("Sherik ketdi");

        long another = player("No-show yangi sherik", 1000);
        tournaments.inviteTeam(adminId, tournament.getId(), left, another);
        assertThat(participantRepo.findSeatOf(tournament.getId(), left)).isPresent();
    }

    @Test
    void theLadderFillsTheSeatOfAnAccountThatIsGoneFromAnOpenGlobalBracket() {
        TournamentEntity tournament = tournaments.createGlobalTournament(4, 0);
        long[] ids = seat(tournament, 1400, 1300, 1200, 1100);
        // The best of everybody who has not been asked yet, so that it is them the ladder comes to.
        long next = ranked("noshownext", 9000);

        ban(ids[2]);
        sweep.releaseDepartedSeats();

        assertThat(participantRepo.findSeatOf(tournament.getId(), ids[2]).orElseThrow().getStatus())
                .isEqualTo(TournamentParticipant.Status.DECLINED);
        assertThat(participantRepo.findSeatOf(tournament.getId(), next).orElseThrow().getStatus())
                .isEqualTo(TournamentParticipant.Status.INVITED);

        // Found once: a seat that has already been given up is not offered on again.
        int seats = participantRepo.findByTournamentIdOrderByIdAsc(tournament.getId()).size();
        sweep.releaseDepartedSeats();
        assertThat(participantRepo.findByTournamentIdOrderByIdAsc(tournament.getId())).hasSize(seats);
        tournaments.cancel(player("Global seat admin", 1000), tournament.getId());
    }

    // --------------------------------------------- organizers who are gone

    /** Only its organizer could ever have started it, so everybody it was keeping a seat for would wait for ever. */
    @Test
    void aPrivateBracketIsCalledOffWithItsOrganizer() {
        long organizer = player("Ketgan tashkilotchi", 1000);
        TournamentEntity tournament = friendly(organizer, "Egasiz", TournamentEntity.Visibility.PRIVATE);
        long[] ids = seat(tournament, 1400, 1300);
        Phone phone = online.connect(ids[1]);

        accounts.delete(organizer);

        TournamentEntity over = tournaments.require(tournament.getId());
        assertThat(over.getStatus()).isEqualTo(TournamentEntity.Status.CANCELLED);
        assertThat(over.getFinishedAt()).isNotNull();
        JsonNode told = phone.payloadOf("tournament.cancelled");
        assertThat(told.path("tournamentId").asLong()).isEqualTo(tournament.getId());
        assertThat(told.path("name").asText()).isEqualTo("Egasiz");
        assertThat(phone.payloadsOf("tournament.cancelled")).hasSize(1);
    }

    /** One who had a seat in it as well is found twice over, and it is still called off once. */
    @Test
    void norDoesABannedOrganizersGoOnWaiting() {
        long organizer = player("Bloklangan tashkilotchi", 1000);
        TournamentEntity tournament = friendly(organizer, "Bloklangan egasi", TournamentEntity.Visibility.PRIVATE);
        participantRepo.save(TournamentParticipant.selfJoined(tournament.getId(), organizer));
        long[] ids = seat(tournament, 1400, 1300);
        Phone phone = online.connect(ids[0]);

        adminUsers.ban(player("Bloklovchi admin", 1000), organizer, "sinov");

        assertThat(tournaments.require(tournament.getId()).getStatus())
                .isEqualTo(TournamentEntity.Status.CANCELLED);
        assertThat(phone.payloadsOf("tournament.cancelled")).hasSize(1);
        assertThat(participantRepo.findByTournamentIdOrderByIdAsc(tournament.getId())).hasSize(3);
    }

    @Test
    void theSweepFindsTheBracketsWhoseOrganizerWentEarlier() {
        long organizer = player("Avval ketgan", 1000);
        TournamentEntity tournament = friendly(organizer, "Avvaldan egasiz", TournamentEntity.Visibility.PRIVATE);
        // Straight in the database: nothing has been told that they are gone.
        ban(organizer);

        sweep.releaseDepartedSeats();

        assertThat(tournaments.require(tournament.getId()).getStatus())
                .isEqualTo(TournamentEntity.Status.CANCELLED);
        assertThat(tournaments.bracketsWithDepartedSeats()).doesNotContain(tournament.getId());
    }

    /** Nobody but its organizer can bring a team in, so an open door is no use to it. */
    @Test
    void aPublicBracketOfTeamsIsCalledOffWithItsOrganizer() {
        long organizer = player("Jamoalar egasi", 1000);
        TournamentEntity tournament = tournaments.createByUser(
                organizer, "Ochiq jamoalar", 4, TournamentEntity.Visibility.PUBLIC, TournamentEntity.Format.TEAM);
        long one = player("Ochiq jamoa bir", 1200);
        long two = player("Ochiq jamoa ikki", 1200);
        participantRepo.save(new TournamentParticipant(tournament.getId(), one, two));
        Phone phone = online.connect(two);

        accounts.delete(organizer);

        assertThat(tournaments.require(tournament.getId()).getStatus())
                .isEqualTo(TournamentEntity.Status.CANCELLED);
        assertThat(phone.payloadsOf("tournament.cancelled")).hasSize(1);
    }

    /**
     * Joining starts a public bracket and accepting does not, so one whose last
     * seat went to somebody invited is full, still open, and waiting for its
     * organizer after all.
     */
    @Test
    void soIsAPublicOneItsInvitesHaveFilled() {
        long organizer = player("To'ldirgan", 1000);
        TournamentEntity tournament = friendly(organizer, "To'la ochiq", TournamentEntity.Visibility.PUBLIC);
        seat(tournament, 1400, 1300, 1200);
        long last = player("Oxirgi taklif", 1100);
        participantRepo.save(new TournamentParticipant(tournament.getId(), last));
        ban(organizer);

        // A seat is left, so somebody may still come and start it.
        sweep.releaseDepartedSeats();
        assertThat(tournaments.require(tournament.getId()).getStatus()).isEqualTo(TournamentEntity.Status.OPEN);

        tournaments.accept(last, tournament.getId());
        Phone phone = online.connect(last);
        sweep.releaseDepartedSeats();

        assertThat(tournaments.require(tournament.getId()).getStatus())
                .isEqualTo(TournamentEntity.Status.CANCELLED);
        assertThat(phone.payloadsOf("tournament.cancelled")).hasSize(1);
        assertThat(tournaments.bracketsWithDepartedSeats()).doesNotContain(tournament.getId());
    }

    /** Their own seat is one of the four, and it is free again as soon as they are gone. */
    @Test
    void aFullPublicOneItsOrganizerWasPlayingInOpensUpInstead() {
        long organizer = player("O'zi ham o'ynagan", 1000);
        TournamentEntity tournament = friendly(organizer, "Joyi bo'shagan", TournamentEntity.Visibility.PUBLIC);
        seat(tournament, 1400, 1300, 1200);
        participantRepo.save(TournamentParticipant.selfJoined(tournament.getId(), organizer));

        adminUsers.ban(player("Yana bir admin", 1000), organizer, "sinov");

        assertThat(tournaments.require(tournament.getId()).getStatus()).isEqualTo(TournamentEntity.Status.OPEN);
        tournaments.join(player("Bo'sh joyga", 1100), tournament.getId());
        assertThat(tournaments.require(tournament.getId()).getStatus())
                .isEqualTo(TournamentEntity.Status.IN_PROGRESS);
    }

    @Test
    void whatDoesNotNeedItsOrganizerGoesOnWithoutThem() {
        long organizer = player("Kerak emas", 1000);
        TournamentEntity running = friendly(organizer, "O'ynalmoqda", TournamentEntity.Visibility.PRIVATE);
        seat(running, 1400, 1300, 1200, 1100);
        tournaments.startByUser(organizer, running.getId());
        // Starts by itself with whoever takes its last seat.
        TournamentEntity open = friendly(organizer, "Hammaga ochiq", TournamentEntity.Visibility.PUBLIC);
        // Any other admin can run it.
        TournamentEntity admins = tournaments.create(organizer, "Adminniki", 4);

        adminUsers.ban(player("Boshqa admin", 1000), organizer, "sinov");
        sweep.releaseDepartedSeats();

        assertThat(tournaments.require(running.getId()).getStatus())
                .isEqualTo(TournamentEntity.Status.IN_PROGRESS);
        assertThat(tournaments.require(open.getId()).getStatus()).isEqualTo(TournamentEntity.Status.OPEN);
        assertThat(tournaments.require(admins.getId()).getStatus()).isEqualTo(TournamentEntity.Status.OPEN);
    }

    // --------------------------------------------------------------- helpers

    private TournamentEntity friendly(long organizer, String name, TournamentEntity.Visibility visibility) {
        return tournaments.createByUser(organizer, name, 4, visibility);
    }

    /** A bracket that has just started, and everybody in it from the first seed down. */
    private final class Bracket {
        final long id;
        final long adminId;
        final long[] ids;

        Bracket(long id, long adminId, long[] ids) {
            this.id = id;
            this.adminId = adminId;
            this.ids = ids;
        }

        TournamentMatch match(int round, int slot) {
            return matchRepo.findByTournamentIdAndRoundAndSlot(id, round, slot).orElseThrow();
        }

        List<TournamentMatch> round(int round) {
            return matchRepo.findByTournamentIdOrderByRoundAscSlotAsc(id).stream()
                    .filter(match -> match.getRound() == round)
                    .toList();
        }

        int seedOf(long userId) {
            return participantRepo.findSeatOf(id, userId).orElseThrow().getSeed();
        }
    }

    private Bracket soloBracket(String name, double... ratings) {
        long adminId = player(name + " admin", 1000);
        TournamentEntity tournament = tournaments.create(adminId, name, ratings.length);
        long[] ids = seat(tournament, ratings);
        tournaments.start(adminId, tournament.getId());
        return new Bracket(tournament.getId(), adminId, ids);
    }

    private Bracket teamBracket(String name, double... ratings) {
        long adminId = player(name + " admin", 1000);
        TournamentEntity tournament =
                tournaments.create(adminId, name, ratings.length, TournamentEntity.Format.TEAM);
        long[] primaries = new long[ratings.length];
        for (int i = 0; i < ratings.length; i++) {
            primaries[i] = player(name + " asosiy " + i, ratings[i]);
            long partner = player(name + " sherik " + i, ratings[i]);
            tournaments.inviteTeam(adminId, tournament.getId(), primaries[i], partner);
            tournaments.accept(primaries[i], tournament.getId());
            tournaments.accept(partner, tournament.getId());
        }
        tournaments.start(adminId, tournament.getId());
        return new Bracket(tournament.getId(), adminId, primaries);
    }

    /** New players with these ratings, each with an accepted seat of their own. */
    private long[] seat(TournamentEntity tournament, double... ratings) {
        long[] ids = Arrays.stream(ratings)
                .mapToLong(rating -> player(tournament.getName() + " " + (int) rating, rating))
                .toArray();
        for (long id : ids) {
            participantRepo.save(TournamentParticipant.selfJoined(tournament.getId(), id));
        }
        return ids;
    }

    private long player(String name, double rating) {
        long id = users.createDevUser(name).getId();
        setRating(id, rating);
        return id;
    }

    /** Somebody the ladder knows, which takes a nickname. */
    private long ranked(String nickname, double rating) {
        long id = player(nickname, rating);
        users.claimNickname(id, nickname);
        return id;
    }

    private void setRating(long id, double rating) {
        jdbc.update("update users set rating = ? where id = ?", rating, id);
    }

    private void ban(long id) {
        jdbc.update("update users set banned_at = now() where id = ?", id);
    }

    private void pastDeadline(TournamentMatch match) {
        jdbc.update("update tournament_matches set ready_deadline = ? where id = ?",
                java.sql.Timestamp.from(Instant.now().minusSeconds(1)), match.getId());
    }

    private TournamentMatch reload(TournamentMatch match) {
        return matchRepo.findById(match.getId()).orElseThrow();
    }

    private void startElsewhere(long userId) {
        assertThat(duels.start(userId, player("Boshqa raqib", 1000))).isNotNull();
        fighting.add(userId);
    }

    /** Everything a duel would have changed about a player. */
    private String standingOf(long userId) {
        User user = userRepo.findById(userId).orElseThrow();
        return String.join("|",
                String.valueOf(user.getRating()),
                String.valueOf(user.getRatingDeviation()),
                String.valueOf(user.getRatingPeriodAt()),
                String.valueOf(user.getBattles()),
                String.valueOf(user.getWins()),
                String.valueOf(user.getStreakDays()),
                String.valueOf(user.getLastPlayedOn()));
    }
}
