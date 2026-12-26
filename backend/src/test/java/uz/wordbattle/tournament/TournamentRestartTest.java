package uz.wordbattle.tournament;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.within;

import java.sql.Timestamp;
import java.time.Duration;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.boot.SpringApplication;
import org.springframework.context.ConfigurableApplicationContext;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.scheduling.config.FixedDelayTask;
import org.springframework.scheduling.config.ScheduledTask;
import org.springframework.scheduling.config.ScheduledTaskHolder;
import uz.wordbattle.WordBattleApplication;
import uz.wordbattle.match.DuelService;
import uz.wordbattle.user.UserService;
import uz.wordbattle.ws.OnlinePlayers;
import uz.wordbattle.ws.SocketRegistry;

/**
 * A tournament match that was being played when the server went down.
 *
 * <p>The bracket is in the database and the duel was in the server's memory, so
 * a restart keeps one and loses the other: the match came back marked as being
 * played, by a duel that no longer existed. Nothing ever finished it, nobody
 * was offered it again, and the whole bracket stopped behind it.
 *
 * <p>Two servers started by hand on one database, because that is what a
 * restart is and a shared test context has no way to have one.
 */
class TournamentRestartTest {

    /** Named, and kept until the JVM goes, so that it outlives the server that filled it. */
    private static final String DATABASE = "jdbc:h2:mem:restart-" + UUID.randomUUID()
            + ";MODE=PostgreSQL;DATABASE_TO_LOWER=TRUE;DB_CLOSE_DELAY=-1";

    @Test
    void aMatchInPlayWhenTheServerStopsCanBePlayedOnceItIsBack() {
        long matchId;
        long winner;
        long loser;
        long cancelledMatchId;

        try (ConfigurableApplicationContext server = startServer()) {
            TournamentService tournaments = server.getBean(TournamentService.class);
            TournamentMatch match = startedMatch(server, "Qayta ishga tushish");
            matchId = match.getId();
            winner = match.getPlayerOneUserId();
            loser = match.getPlayerTwoUserId();
            // A bracket called off with a duel still running stays called off.
            TournamentMatch other = startedMatch(server, "Bekor qilingan");
            cancelledMatchId = other.getId();
            tournaments.cancel(other.getPlayerOneUserId(), other.getTournamentId());

            assertThat(statusOf(server, matchId)).isEqualTo(TournamentMatch.Status.LIVE);
        }

        try (ConfigurableApplicationContext server = startServer()) {
            TournamentService tournaments = server.getBean(TournamentService.class);
            assertThat(statusOf(server, matchId)).isEqualTo(TournamentMatch.Status.READY);
            assertThat(tournaments.mine(loser).readyMatches())
                    .extracting(TournamentMatchPromptDto::tournamentMatchId)
                    .containsExactly(matchId);
            assertThat(tournaments.mine(matchOf(server, cancelledMatchId).getPlayerOneUserId()).readyMatches())
                    .isEmpty();
            // It has the whole of its time ahead of it again, and both players
            // were in the duel the restart ended: they have come for it.
            TournamentMatch waiting = matchOf(server, matchId);
            assertThat(waiting.getReadyDeadline())
                    .isCloseTo(Instant.now().plus(Duration.ofHours(24)), within(2, ChronoUnit.MINUTES));
            assertThat(waiting.arrivalsOnSlotOne()).isEqualTo(1);
            assertThat(waiting.arrivalsOnSlotTwo()).isEqualTo(1);

            new OnlinePlayers(server.getBean(SocketRegistry.class)).connectPlayersOf(matchOf(server, matchId));
            tournaments.startMatch(loser, matchId);
            server.getBean(DuelService.class).forfeitAndAwaitSettlement(loser);

            TournamentMatch settled = matchOf(server, matchId);
            assertThat(settled.getStatus()).isEqualTo(TournamentMatch.Status.DONE);
            assertThat(settled.getWinnerUserId()).isEqualTo(winner);
        }
    }

    /** A deadline goes on running while the server is down, and nobody is there to see it pass. */
    @Test
    void aDeadlineThatPassedWhileTheServerWasDownIsSettledSoonAfterItIsBack() throws Exception {
        long matchId;
        long came;
        try (ConfigurableApplicationContext server = startServer()) {
            TournamentMatch other = startedMatch(server, "O'chiq paytda");
            TournamentMatch match = server.getBean(TournamentMatchRepository.class)
                    .findByTournamentIdAndRoundAndSlot(other.getTournamentId(), 1, 1)
                    .orElseThrow();
            matchId = match.getId();
            came = match.getPlayerTwoUserId();
            new OnlinePlayers(server.getBean(SocketRegistry.class)).connect(came);
            server.getBean(TournamentService.class).startMatch(came, matchId);
            server.getBean(JdbcTemplate.class).update(
                    "update tournament_matches set ready_deadline = ? where id = ?",
                    Timestamp.from(Instant.now().minusSeconds(1)), matchId);
        }

        try (ConfigurableApplicationContext server = startServer()) {
            assertThat(statusOf(server, matchId)).isEqualTo(TournamentMatch.Status.READY);
            // What the scheduler calls, and when: the first time seconds after
            // the start, and many times within the shortest deadline there is.
            FixedDelayTask scheduled = server.getBeansOfType(ScheduledTaskHolder.class).values().stream()
                    .flatMap(holder -> holder.getScheduledTasks().stream())
                    .map(ScheduledTask::getTask)
                    .filter(task -> task.toString().endsWith("TournamentSweep.tick"))
                    .map(FixedDelayTask.class::cast)
                    .findFirst()
                    .orElseThrow();
            assertThat(scheduled.getInitialDelayDuration()).isLessThanOrEqualTo(Duration.ofSeconds(30));
            assertThat(scheduled.getIntervalDuration()).isLessThanOrEqualTo(Duration.ofMinutes(1));

            server.getBean(TournamentSweep.class).tick();
            long giveUp = System.currentTimeMillis() + 5_000;
            while (statusOf(server, matchId) != TournamentMatch.Status.DONE && System.currentTimeMillis() < giveUp) {
                Thread.sleep(50);
            }
            TournamentMatch settled = matchOf(server, matchId);
            assertThat(settled.isWalkover()).isTrue();
            // Who had come was known to the server that went down, and still is.
            assertThat(settled.getWinnerUserId()).isEqualTo(came);
        }
    }

    /** A four-player bracket with its first match being played. */
    private static TournamentMatch startedMatch(ConfigurableApplicationContext server, String name) {
        TournamentService tournaments = server.getBean(TournamentService.class);
        UserService users = server.getBean(UserService.class);
        long adminId = users.createDevUser(name).getId();
        TournamentEntity tournament = tournaments.create(adminId, name, 4);
        for (int i = 0; i < 4; i++) {
            long id = users.createDevUser(name + " " + i).getId();
            tournaments.invite(adminId, tournament.getId(), id);
            tournaments.accept(id, tournament.getId());
        }
        tournaments.start(adminId, tournament.getId());
        TournamentMatch match = server.getBean(TournamentMatchRepository.class)
                .findByTournamentIdOrderByRoundAscSlotAsc(tournament.getId())
                .get(0);
        new OnlinePlayers(server.getBean(SocketRegistry.class)).connectPlayersOf(match);
        tournaments.startMatch(match.getPlayerOneUserId(), match.getId());
        return match;
    }

    private static TournamentMatch matchOf(ConfigurableApplicationContext server, long matchId) {
        return server.getBean(TournamentMatchRepository.class).findById(matchId).orElseThrow();
    }

    private static TournamentMatch.Status statusOf(ConfigurableApplicationContext server, long matchId) {
        return matchOf(server, matchId).getStatus();
    }

    private static ConfigurableApplicationContext startServer() {
        return SpringApplication.run(
                WordBattleApplication.class,
                "--server.port=0",
                "--spring.datasource.url=" + DATABASE,
                "--spring.jpa.hibernate.ddl-auto=update");
    }
}
