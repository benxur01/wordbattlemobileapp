package uz.wordbattle.protection;

import java.time.Duration;
import java.util.ArrayDeque;
import java.util.Comparator;
import java.util.Deque;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * So many per key in any stretch of time of a given length — an hour, a day —
 * and not one more, whenever in it they came.
 *
 * <p>Bounded the way {@link KeyedBuckets} is: past the ceiling the keys that
 * have used the least go first. In memory only, so a restart begins the count
 * again; what must not be is counted in the database instead. A limit of zero
 * is one that is switched off.
 */
public final class KeyedWindows<K> {

    private final Map<K, Deque<Long>> taken = new HashMap<>();
    private final int limit;
    private final long windowNanos;
    private final int maxKeys;

    public KeyedWindows(int limit, Duration window, int maxKeys) {
        this.limit = limit;
        this.windowNanos = window.toNanos();
        this.maxKeys = maxKeys;
    }

    private boolean isOff() {
        return limit <= 0;
    }

    /** Whether {@link #tryTake} would say yes just now. */
    public synchronized boolean hasRoom(K key) {
        if (isOff()) return true;
        Deque<Long> times = taken.get(key);
        if (times == null) return true;
        forgetOld(times, System.nanoTime());
        return times.size() < limit;
    }

    public synchronized boolean tryTake(K key) {
        if (!hasRoom(key)) return false;
        if (isOff()) return true;
        if (!taken.containsKey(key) && taken.size() >= maxKeys) makeRoom(System.nanoTime());
        taken.computeIfAbsent(key, k -> new ArrayDeque<>(2)).addLast(System.nanoTime());
        return true;
    }

    /** Puts the last one back, for something that did not happen after all. */
    public synchronized void giveBack(K key) {
        Deque<Long> times = taken.get(key);
        if (times == null) return;
        times.pollLast();
        if (times.isEmpty()) taken.remove(key);
    }

    /** Lets go of the keys whose time has passed. */
    public synchronized void sweep() {
        dropEmpty(System.nanoTime());
    }

    synchronized int size() {
        return taken.size();
    }

    private void forgetOld(Deque<Long> times, long now) {
        while (!times.isEmpty() && now - times.peekFirst() >= windowNanos) times.pollFirst();
    }

    private void dropEmpty(long now) {
        taken.values().removeIf(times -> {
            forgetOld(times, now);
            return times.isEmpty();
        });
    }

    private void makeRoom(long now) {
        dropEmpty(now);
        int tooMany = taken.size() - (maxKeys - Math.max(1, maxKeys / 10));
        if (tooMany <= 0) return;
        List<K> leastUsed = taken.entrySet().stream()
                .sorted(Comparator.comparingInt(entry -> entry.getValue().size()))
                .limit(tooMany)
                .map(Map.Entry::getKey)
                .toList();
        leastUsed.forEach(taken::remove);
    }
}
