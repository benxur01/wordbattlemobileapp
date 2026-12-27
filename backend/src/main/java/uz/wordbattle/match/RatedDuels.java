package uz.wordbattle.match;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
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
 * <p>Duels between friends have a second limit, {@link
 * AppProperties.Rating#ratedFriendDuelsPerDay()} for each player in a day and
 * whoever they are with. The one above is a limit on a pair, and somebody who
 * makes themselves ten opponents to lose to them has ten pairs. The queue picks
 * its opponents itself, and has only the first limit; so has a tournament.
 *
 * <p>In 2v2 the two sides are the two teams: the same two pairs of people,
 * whoever invited whom. Any of them beside somebody else is another team.
 */
@Component
public class RatedDuels {

    /** Who is up against whom, whichever way round, on one local day. */
    private record Encounter(Set<Set<Long>> sides, LocalDate day) {}

    /** One player's duels with friends on one local day. */
    private record Friendly(long userId, LocalDate day) {}

    /** The rated duels that began here, by their ids. */
    private final Map<Encounter, Set<String>> begun = new ConcurrentHashMap<>();

    /** Those of them that somebody was invited to, once for each of the two. */
    private final Map<Friendly, Set<String>> begunByInvitation = new ConcurrentHashMap<>();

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
        return tally(oneSide, otherSide, startedAt, false);
    }

    /** @param invited whether one of the two asked the other for it */
    Tally tally(List<Long> oneSide, List<Long> otherSide, Instant startedAt, boolean invited) {
        ZoneId zone = props.timeZone();
        LocalDate day = startedAt.atZone(zone).toLocalDate();
        if (day.isAfter(newestDay)) {
            newestDay = day;
            // Nothing asks about a past day any more. Yesterday is left alone,
            // for a duel that is being let in at midnight.
            begun.keySet().removeIf(encounter -> encounter.day().isBefore(day.minusDays(1)));
            begunByInvitation.keySet().removeIf(friendly -> friendly.day().isBefore(day.minusDays(1)));
        }
        Instant midnight = day.atStartOfDay(zone).toInstant();
        List<String> onRecord = oneSide.size() == 1
                ? matches.findRatedDuelIds(oneSide.get(0), otherSide.get(0), midnight)
                : teamMatches.findRatedDuelIds(oneSide, otherSide, midnight);
        Map<Friendly, List<String>> friendlies = new HashMap<>();
        if (invited) {
            for (long userId : List.of(oneSide.get(0), otherSide.get(0))) {
                friendlies.put(new Friendly(userId, day), matches.findRatedInvitedDuelIds(userId, midnight));
            }
        }
        return new Tally(
                new Encounter(Set.of(Set.copyOf(oneSide), Set.copyOf(otherSide)), day), onRecord, friendlies);
    }

    /** The day's rated duels between two sides that are on record, for {@link #claim} to add the rest to. */
    final class Tally {

        private final Encounter encounter;

        /** Their ids — null for one from before the id was written down with it. */
        private final List<String> onRecord;

        /** The same for each of the two on their own, and empty for a duel nobody was invited to. */
        private final Map<Friendly, List<String>> friendlies;

        private Tally(Encounter encounter, List<String> onRecord, Map<Friendly, List<String>> friendlies) {
            this.encounter = encounter;
            this.onRecord = onRecord;
            this.friendlies = friendlies;
        }

        /**
         * Whether this duel is one of the few that count, and if it is, that is
         * one fewer. To be asked while the duel is being let in and nobody else
         * can be: it looks at nothing but memory.
         */
        boolean claim(String duelId) {
            Set<String> here = begun.computeIfAbsent(encounter, sides -> ConcurrentHashMap.newKeySet());
            if (counted(onRecord, here) >= props.rating().ratedDuelsPerPairPerDay()) return false;
            for (Map.Entry<Friendly, List<String>> friendly : friendlies.entrySet()) {
                Set<String> theirs = begunByInvitation.getOrDefault(friendly.getKey(), Set.of());
                if (counted(friendly.getValue(), theirs) >= props.rating().ratedFriendDuelsPerDay()) return false;
            }
            for (Friendly friendly : friendlies.keySet()) {
                begunByInvitation
                        .computeIfAbsent(friendly, day -> ConcurrentHashMap.newKeySet())
                        .add(duelId);
            }
            return here.add(duelId);
        }

        private static long counted(List<String> onRecord, Set<String> here) {
            return onRecord.stream().filter(id -> id == null || !here.contains(id)).count() + here.size();
        }
    }
}
