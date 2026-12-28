package uz.wordbattle.match;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.stream.Stream;
import org.springframework.stereotype.Component;
import uz.wordbattle.config.AppProperties;

/**
 * Which duels count for rating: the first few between the same two sides on any
 * one day, and no more.
 *
 * <p>Two friends taking turns to lose used to be the quickest way up the ladder.
 * What the fourth duel of the day between two people says about which of them is
 * better, the first three have said already. So anything past {@link
 * AppProperties.Rating#ratedDuelsPerPairPerDay()} is an ordinary duel in every
 * other way, statistics and history included, and moves nobody's rating.
 *
 * <p>It is settled as a duel begins, since that is when its players are told,
 * and by the local day on which it begins. Two places know what has been played
 * by then, and neither is enough alone. The database has every duel that was
 * written down — but not one that is over and still on its way there, and a
 * rematch can start within that second. This class has every one that has begun
 * since the server came up, settled or not — and nothing from before. A duel
 * known to both has the same id in both and is counted once.
 *
 * <p>Where a player could have chosen whom to meet there is a second limit, for
 * each player in a day and whoever they are with. The one above is a limit on a
 * pair, and somebody who makes themselves ten opponents to lose to them has ten
 * pairs. There are two such ways to meet, and each has its own: {@link
 * AppProperties.Rating#ratedFriendDuelsPerDay()} between friends, and {@link
 * AppProperties.Rating#ratedTournamentDuelsPerDay()} in the tournaments players
 * make. 1v1 and 2v2 are counted together, or the one would begin where the other
 * ended. The queue picks its opponents itself, and has only the first limit; so
 * has a tournament of the administrators' or the server's own.
 *
 * <p>In 2v2 the two sides are the two teams: the same two pairs of people,
 * whoever invited whom. Any of them beside somebody else is another team. An
 * invitation there makes a team and not a duel, and the queue finds it another:
 * so a duel is one between friends when somebody has a friend on the other side.
 */
@Component
public class RatedDuels {

    /** Who is up against whom, whichever way round, on one local day. */
    private record Encounter(Set<Set<Long>> sides, LocalDate day) {}

    /** One player's duels of one kind on one local day. */
    private record Share(long userId, DuelOrigin origin, LocalDate day) {}

    /** The rated duels that began here, by their ids. */
    private final Map<Encounter, Set<String>> begun = new ConcurrentHashMap<>();

    /** Those of them that have a limit for each player, once for everybody in them. */
    private final Map<Share, Set<String>> begunByPlayer = new ConcurrentHashMap<>();

    private volatile LocalDate newestDay = LocalDate.MIN;

    private final MatchRepository matches;
    private final TeamMatchRepository teamMatches;
    private final AppProperties props;

    public RatedDuels(MatchRepository matches, TeamMatchRepository teamMatches, AppProperties props) {
        this.matches = matches;
        this.teamMatches = teamMatches;
        this.props = props;
    }

    /**
     * Looks up what is on record between two sides for the day a duel begins. A
     * database call, so it is made before the duel is let in and not while: see
     * {@link LiveDuels#register}. Whatever is written down between the two is a
     * duel that began here, and is counted from memory.
     */
    Tally tally(List<Long> oneSide, List<Long> otherSide, Instant startedAt) {
        return tally(oneSide, otherSide, startedAt, DuelOrigin.DRAWN);
    }

    /** @param origin which of the two limits for each player it falls under, if either */
    Tally tally(List<Long> oneSide, List<Long> otherSide, Instant startedAt, DuelOrigin origin) {
        ZoneId zone = props.timeZone();
        LocalDate day = startedAt.atZone(zone).toLocalDate();
        if (day.isAfter(newestDay)) {
            newestDay = day;
            // Nothing asks about a past day any more. Yesterday is left alone,
            // for a duel that is being let in at midnight.
            begun.keySet().removeIf(encounter -> encounter.day().isBefore(day.minusDays(1)));
            begunByPlayer.keySet().removeIf(share -> share.day().isBefore(day.minusDays(1)));
        }
        Instant midnight = day.atStartOfDay(zone).toInstant();
        List<String> onRecord = oneSide.size() == 1
                ? matches.findRatedDuelIds(oneSide.get(0), otherSide.get(0), midnight)
                : teamMatches.findRatedDuelIds(oneSide, otherSide, midnight);
        Map<Share, List<String>> shares = new HashMap<>();
        if (origin != DuelOrigin.DRAWN) {
            Stream.concat(oneSide.stream(), otherSide.stream())
                    .forEach(userId ->
                            shares.put(new Share(userId, origin, day), ratedDuelIdsOf(userId, origin, midnight)));
        }
        return new Tally(
                new Encounter(Set.of(Set.copyOf(oneSide), Set.copyOf(otherSide)), day), onRecord, shares);
    }

    private List<String> ratedDuelIdsOf(long userId, DuelOrigin origin, Instant midnight) {
        boolean friends = origin == DuelOrigin.FRIENDS;
        List<String> alone = friends
                ? matches.findRatedInvitedDuelIds(userId, midnight)
                : matches.findRatedPlayerTournamentDuelIds(userId, midnight);
        List<String> inTeams = friends
                ? teamMatches.findRatedAmongFriendsDuelIds(userId, midnight)
                : teamMatches.findRatedPlayerTournamentDuelIds(userId, midnight);
        return Stream.concat(alone.stream(), inTeams.stream()).toList();
    }

    private int limitFor(DuelOrigin origin) {
        return origin == DuelOrigin.FRIENDS
                ? props.rating().ratedFriendDuelsPerDay()
                : props.rating().ratedTournamentDuelsPerDay();
    }

    /** The day's rated duels between two sides that are on record, for {@link #claim} to add the rest to. */
    final class Tally {

        private final Encounter encounter;

        /** Their ids — null for one from before the id was written down with it. */
        private final List<String> onRecord;

        /** The same for everybody in it on their own, and empty for a duel that has no such limit. */
        private final Map<Share, List<String>> shares;

        private Tally(Encounter encounter, List<String> onRecord, Map<Share, List<String>> shares) {
            this.encounter = encounter;
            this.onRecord = onRecord;
            this.shares = shares;
        }

        /**
         * Whether this duel is one of the few that count, and if it is, that is
         * one fewer. To be asked while the duel is being let in and nobody else
         * can be: it looks at nothing but memory.
         */
        boolean claim(String duelId) {
            Set<String> here = begun.computeIfAbsent(encounter, sides -> ConcurrentHashMap.newKeySet());
            if (counted(onRecord, here) >= props.rating().ratedDuelsPerPairPerDay()) return false;
            for (Map.Entry<Share, List<String>> share : shares.entrySet()) {
                Set<String> theirs = begunByPlayer.getOrDefault(share.getKey(), Set.of());
                if (counted(share.getValue(), theirs) >= limitFor(share.getKey().origin())) return false;
            }
            for (Share share : shares.keySet()) {
                begunByPlayer.computeIfAbsent(share, day -> ConcurrentHashMap.newKeySet()).add(duelId);
            }
            return here.add(duelId);
        }

        private static long counted(List<String> onRecord, Set<String> here) {
            return onRecord.stream().filter(id -> id == null || !here.contains(id)).count() + here.size();
        }
    }
}
