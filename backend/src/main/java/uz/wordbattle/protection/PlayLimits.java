package uz.wordbattle.protection;

import java.time.Duration;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import uz.wordbattle.config.AppProperties;

/** How much of the game one player may begin, or ask of another. */
@Component
public class PlayLimits {

    private static final int MAX_KEYS = 100_000;

    private record TournamentGuest(long tournamentId, long userId) {}

    private final KeyedBuckets<Long> games;
    private final KeyedWindows<Long> friendRequests;
    private final KeyedWindows<TournamentGuest> tournamentInvites;

    public PlayLimits(AppProperties props) {
        AppProperties.Protection.Play limits = props.protection().play();
        this.games = new KeyedBuckets<>(limits.gamesPerMinute() / 60.0, limits.gameBurst(), MAX_KEYS);
        this.friendRequests = new KeyedWindows<>(limits.friendRequestsPerDay(), Duration.ofDays(1), MAX_KEYS);
        this.tournamentInvites =
                new KeyedWindows<>(limits.tournamentInvitesPerPlayerPerDay(), Duration.ofDays(1), MAX_KEYS);
    }

    /**
     * Whether this player may look for another game, or ask for one. Every duel
     * is a row in the database with its words behind it, won in a second or not,
     * and a script can start and give up ten of them in that time.
     */
    public boolean allowGame(long userId) {
        return games.tryTake(userId);
    }

    public boolean allowFriendRequest(long fromUserId) {
        return friendRequests.tryTake(fromUserId);
    }

    /**
     * Whether this player may be invited to this tournament once more, having
     * declined, said nothing or been taken out of it. Counted here and not on
     * their seat, which is deleted along with everything it remembers when the
     * organizer takes it back.
     */
    public boolean allowTournamentInvite(long tournamentId, long userId) {
        return tournamentInvites.tryTake(new TournamentGuest(tournamentId, userId));
    }

    @Scheduled(fixedDelay = 5 * 60 * 1000L)
    void forgetIdle() {
        games.sweep();
        friendRequests.sweep();
        tournamentInvites.sweep();
    }
}
