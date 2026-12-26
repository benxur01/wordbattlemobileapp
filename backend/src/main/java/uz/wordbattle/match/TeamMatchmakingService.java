package uz.wordbattle.match;

import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.concurrent.ConcurrentHashMap;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.moderation.BlockService;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserService;
import uz.wordbattle.ws.SocketRegistry;

/**
 * The 2v2 queue — structurally {@link MatchmakingService} again, keyed by
 * team instead of by lone player. Reuses that class's rating-window formula
 * outright ({@link MatchmakingService#bandAfter}) and the same {@code
 * wordbattle.matchmaking} config block, rather than inventing a parallel
 * tunable for an algorithm that is not actually changing: only what counts as
 * "one side" of a pairing is different, not how wide either side is allowed to
 * search.
 *
 * <p>There is no bot fallback here — matching a team of two against a single bot
 * has no sensible shape, so a team with nobody to play simply keeps searching
 * until another team turns up.
 */
@Service
public class TeamMatchmakingService {

    private static final Logger log = LoggerFactory.getLogger(TeamMatchmakingService.class);

    private record Waiting(long teamId, long memberOne, long memberTwo, double rating, Instant since) {}

    private final Map<Long, Waiting> queue = new ConcurrentHashMap<>();

    private final AppProperties props;
    private final TeamDuelService teamDuels;
    private final LiveDuels live;
    private final TeamService teams;
    private final UserService users;
    private final SocketRegistry sockets;
    private final BlockService blocks;

    public TeamMatchmakingService(
            AppProperties props,
            TeamDuelService teamDuels,
            LiveDuels live,
            TeamService teams,
            UserService users,
            SocketRegistry sockets,
            BlockService blocks) {
        this.props = props;
        this.teamDuels = teamDuels;
        this.live = live;
        this.teams = teams;
        this.users = users;
        this.sockets = sockets;
        this.blocks = blocks;
    }

    public void join(long userId) {
        TeamService.Team team = teams.teamOf(userId).orElse(null);
        if (team == null) {
            sockets.sendError(userId, "no_team", "Avval jamoa tuzish kerak");
            return;
        }
        if (live.isBusy(team.memberOne()) || live.isBusy(team.memberTwo())) {
            sockets.sendError(userId, "already_in_duel", "Jamoangizdan biri allaqachon jangda");
            return;
        }
        // Re-joining preserves the wait already served, exactly as
        // MatchmakingService.join does for the same reason: restarting the
        // clock would narrow a rating window that had already widened.
        Waiting existing = queue.get(team.id());
        if (existing == null) {
            double rating = averageRatingOf(team);
            existing = new Waiting(team.id(), team.memberOne(), team.memberTwo(), rating, Instant.now());
            queue.put(team.id(), existing);
        }
        sockets.send(team.memberOne(), "team.queue.joined", Map.of("since", existing.since().toString()));
        sockets.send(team.memberTwo(), "team.queue.joined", Map.of("since", existing.since().toString()));
        pair();
    }

    public void leave(long userId) {
        TeamService.Team team = teams.teamOf(userId).orElse(null);
        if (team == null) return;
        if (queue.remove(team.id()) != null) {
            sockets.send(team.memberOne(), "team.queue.left", Map.of());
            sockets.send(team.memberTwo(), "team.queue.left", Map.of());
        }
    }

    /** Since when this team has been searching, if it is. */
    public Optional<Instant> queuedSince(long teamId) {
        return Optional.ofNullable(queue.get(teamId)).map(Waiting::since);
    }

    private double averageRatingOf(TeamService.Team team) {
        User one = users.require(team.memberOne());
        User two = users.require(team.memberTwo());
        return (one.getRating() + two.getRating()) / 2.0;
    }

    @Scheduled(fixedDelay = 1000)
    public void tick() {
        if (queue.isEmpty()) {
            return;
        }
        pair();
    }

    /**
     * Mirrors {@code MatchmakingService.pair} exactly, widening band and all —
     * only every candidate here is a team of two, so "still eligible" means
     * both members still teamed together, still connected and not already
     * playing anything, rather than just one player.
     *
     * <p>And a team that is dropped is told. A lone player leaves the 1v1 queue
     * this way only for a duel that is on their screen by then, or with no socket
     * left to be told on; here it takes only one of the two, and the other would
     * be left on a search screen that nothing is searching for.
     */
    private synchronized void pair() {
        List<Waiting> waiting = new ArrayList<>(queue.values());
        waiting.sort((a, b) -> a.since().compareTo(b.since()));

        for (int i = 0; i < waiting.size(); i++) {
            Waiting first = waiting.get(i);
            if (!queue.containsKey(first.teamId())) continue;
            if (!stillEligible(first)) {
                drop(first);
                continue;
            }

            double band = bandFor(first);
            Waiting best = null;
            double bestGap = Double.MAX_VALUE;

            for (int j = i + 1; j < waiting.size(); j++) {
                Waiting other = waiting.get(j);
                if (!queue.containsKey(other.teamId())) continue;
                if (!stillEligible(other)) {
                    drop(other);
                    continue;
                }
                double gap = Math.abs(first.rating() - other.rating());
                // MatchmakingService.pair's block check, across two teams: a
                // block between any member of one and any member of the other.
                if (gap <= Math.max(band, bandFor(other))
                        && gap < bestGap
                        && !blocks.blockedAcross(
                                List.of(first.memberOne(), first.memberTwo()),
                                List.of(other.memberOne(), other.memberTwo()))) {
                    best = other;
                    bestGap = gap;
                }
            }

            if (best != null) {
                queue.remove(first.teamId());
                queue.remove(best.teamId());
                log.info("Paired team {} and team {} (rating gap {})", first.teamId(), best.teamId(), Math.round(bestGap));
                if (!startDuel(first, best)) {
                    // One of the four was registered into some other duel, or
                    // had their account taken away, between the checks above
                    // and the start — the same race MatchmakingService.pair
                    // guards against for a single player.
                    requeue(first);
                    requeue(best);
                    dropIfBarred(first);
                    dropIfBarred(best);
                }
            }
        }
    }

    /** False when there is no duel, an account that is not there any more included. */
    private boolean startDuel(Waiting one, Waiting two) {
        try {
            return teamDuels.start(one.memberOne(), one.memberTwo(), two.memberOne(), two.memberTwo()) != null;
        } catch (RuntimeException e) {
            log.warn("Team duel between {} and {} did not start", one.teamId(), two.teamId(), e);
            return false;
        }
    }

    private boolean stillEligible(Waiting waiting) {
        return teams.isCurrentTeam(waiting.memberOne(), waiting.teamId())
                && teams.isCurrentTeam(waiting.memberTwo(), waiting.teamId())
                && sockets.isConnected(waiting.memberOne())
                && sockets.isConnected(waiting.memberTwo())
                && !live.isBusy(waiting.memberOne())
                && !live.isBusy(waiting.memberTwo());
    }

    /** Back into the queue with the wait already served, unless the refusal was about this very team. */
    private void requeue(Waiting waiting) {
        if (stillEligible(waiting)) {
            queue.putIfAbsent(waiting.teamId(), waiting);
        } else {
            tellDropped(waiting);
        }
    }

    /**
     * Out of the queue again if one of the two has been banned or has deleted
     * their account. Only a refused start asks: the socket is closed right
     * around such a moment, and {@link #stillEligible} sees that by itself. By
     * now both teams are back in, so a database that does not answer costs
     * neither its place.
     */
    private void dropIfBarred(Waiting waiting) {
        long able = users.allByIds(List.of(waiting.memberOne(), waiting.memberTwo())).stream()
                .filter(member -> !member.isBanned())
                .count();
        if (able < 2) drop(waiting);
    }

    private void drop(Waiting waiting) {
        // Whoever takes it out does the telling, and leave() may have been first.
        if (queue.remove(waiting.teamId(), waiting)) tellDropped(waiting);
    }

    /**
     * The frame {@link #leave} sends, which takes the app off the search screen
     * and says that the partner has ended the search. For the one it is news to,
     * that is so: whichever of the two is playing or gone knows it already.
     */
    private void tellDropped(Waiting waiting) {
        for (long memberId : List.of(waiting.memberOne(), waiting.memberTwo())) {
            // Not to somebody with another team by now, whose search this is not.
            if (teams.teamOf(memberId).filter(team -> team.id() != waiting.teamId()).isPresent()) continue;
            sockets.send(memberId, "team.queue.left", Map.of());
        }
    }

    private double bandFor(Waiting waiting) {
        return MatchmakingService.bandAfter(props.matchmaking(), Duration.between(waiting.since(), Instant.now()).toSeconds());
    }
}
