package uz.wordbattle.match;

import java.time.Duration;
import java.time.Instant;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Who turned whom down a moment ago. Asked again at once, and again after that,
 * a friend who has said no has a screen that will not stay closed.
 *
 * <p>One direction only: whoever refused may well be the next to ask. And there
 * is nothing here nobody was asked about, so what it holds is bounded by the
 * invites that were really sent, for as long as the pause lasts.
 */
final class RecentRefusals {

    private record Asked(long fromUserId, long toUserId) {}

    private final Map<Asked, Instant> refused = new ConcurrentHashMap<>();
    private final Duration pause;

    RecentRefusals(Duration pause) {
        this.pause = pause;
    }

    void turnedDown(long fromUserId, long toUserId) {
        if (pause.isPositive()) refused.put(new Asked(fromUserId, toUserId), Instant.now());
    }

    boolean tooSoon(long fromUserId, long toUserId) {
        Instant at = refused.get(new Asked(fromUserId, toUserId));
        return at != null && at.plus(pause).isAfter(Instant.now());
    }

    void forgetOld() {
        Instant longAgo = Instant.now().minus(pause);
        refused.values().removeIf(at -> !at.isAfter(longAgo));
    }
}
