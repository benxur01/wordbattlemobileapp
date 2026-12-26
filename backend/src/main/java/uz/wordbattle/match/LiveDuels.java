package uz.wordbattle.match;

import java.util.List;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.function.LongPredicate;
import org.springframework.stereotype.Component;

/**
 * Who is in a duel right now, whichever of the two engines is running it.
 *
 * <p>{@link DuelService} and {@link TeamDuelService} each keep their own duels
 * and neither looks into the other's. One question does not split that way: a
 * player is one person with one screen, so being in a 2v2 is as good a reason
 * to refuse them a 1v1 as being in another 1v1. The 1v1 side used to ask only
 * itself, and the queue, a friend's challenge or a tournament match could put
 * somebody in the middle of a team duel onto a second board — where the timer
 * they were not looking at ran out and charged them for it.
 *
 * <p>Asking is half of it. Two starts that both ask before either has
 * registered are both told the player is free, so looking and registering are
 * one step under one lock, and it has to be the same lock for both engines:
 * that is why it lives here and in neither of them.
 *
 * <p>This depends on nothing, so that anything may depend on it. The engines
 * come to it with their own answer rather than being reached for, which is what
 * keeps the two of them, the queues and the invites out of a circle.
 */
@Component
public class LiveDuels {

    private final List<LongPredicate> engines = new CopyOnWriteArrayList<>();

    /**
     * Held only by {@link #register}, and for no longer than its map writes.
     * Whoever comes in may already hold a queue's monitor or a tournament's
     * row; nothing in here ever goes after either, so the order is always the
     * same and nobody can be waiting on a thread that is waiting on them.
     */
    private final Object startLock = new Object();

    /** Each engine hands over its own {@code isPlaying} once, while it is being built. */
    void addEngine(LongPredicate isPlaying) {
        engines.add(isPlaying);
    }

    /** Playing anything at all — a 1v1 duel or a team duel. */
    public boolean isBusy(long playerId) {
        for (LongPredicate engine : engines) {
            if (engine.test(playerId)) return true;
        }
        return false;
    }

    /**
     * Lets a duel in, unless one of its players is already in another.
     *
     * <p>{@code registration} puts it into its engine's registries — and settles
     * whether it is a rated one, which has to happen with nobody else starting —
     * and touches nothing but maps: every duel start on the server waits its turn
     * here, so a database read or a socket write belongs before this or after.
     *
     * @return false when somebody was busy, and nothing has been registered.
     */
    boolean register(List<Long> players, Runnable registration) {
        synchronized (startLock) {
            for (long playerId : players) {
                if (isBusy(playerId)) return false;
            }
            registration.run();
            return true;
        }
    }
}
