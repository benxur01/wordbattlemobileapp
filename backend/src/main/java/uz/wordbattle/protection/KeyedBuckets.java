package uz.wordbattle.protection;

import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Consumer;
import java.util.function.LongConsumer;

/**
 * A token bucket per key: so many at once, so many more each second. What every
 * limit here on how <em>fast</em> something may be done is made of; how
 * <em>many</em> in an hour or a day is {@link KeyedWindows}'.
 *
 * <p>The keys are often chosen by whoever is being limited, so there is a
 * ceiling on how many are remembered. Past it the full buckets go first — one
 * that has filled up again is no different from one never made — and after them
 * those with the least taken out of them. So nobody can have their own debt
 * forgotten by inventing keys: the one that owes the most is the last to go.
 *
 * <p>A rate or a burst of zero, or below, is a limit that is switched off.
 */
public final class KeyedBuckets<K> {

    private static final double NANOS = 1_000_000_000.0;

    private static final class Bucket {
        double tokens;
        long lastRefillNanos;

        /**
         * Refused since the key was last left alone; zero while it is not being
         * limited. A line per refusal is a line for every request the offending
         * caller can write, which is the flood landing in the log instead.
         */
        long refusedInEpisode;

        Bucket(double tokens, long now) {
            this.tokens = tokens;
            this.lastRefillNanos = now;
        }
    }

    private final Map<K, Bucket> buckets = new HashMap<>();
    private final double perSecond;
    private final double burst;
    private final int maxKeys;
    private final Consumer<K> onLimited;
    private final LongConsumer onLifted;

    public KeyedBuckets(double perSecond, double burst, int maxKeys) {
        this(perSecond, burst, maxKeys, key -> {}, refused -> {});
    }

    /**
     * @param onLimited is told of the first refusal of an episode, and
     *     {@code onLifted} of how many there were once it is over
     */
    public KeyedBuckets(
            double perSecond, double burst, int maxKeys, Consumer<K> onLimited, LongConsumer onLifted) {
        this.perSecond = perSecond;
        this.burst = burst;
        this.maxKeys = maxKeys;
        this.onLimited = onLimited;
        this.onLifted = onLifted;
    }

    private boolean isOff() {
        return perSecond <= 0 || burst < 1;
    }

    /** Takes one, or says that there is none left. */
    public synchronized boolean tryTake(K key) {
        if (isOff()) return true;
        long now = System.nanoTime();
        Bucket bucket = buckets.get(key);
        if (bucket == null) {
            if (buckets.size() >= maxKeys) makeRoom(now);
            bucket = new Bucket(burst, now);
            buckets.put(key, bucket);
        }
        refill(bucket, now);
        if (bucket.tokens < 1) {
            if (bucket.refusedInEpisode++ == 0) onLimited.accept(key);
            return false;
        }
        // Over once half of it is back, and not with the first that gets
        // through: a flood is let through a little at a time for as long as it
        // lasts, and would open and close an episode with every bit of it.
        if (bucket.refusedInEpisode > 0 && bucket.tokens >= Math.max(1, burst / 2)) endEpisode(bucket);
        bucket.tokens -= 1;
        return true;
    }

    /** Puts one back that turned out not to be what is being counted. */
    public synchronized void giveBack(K key) {
        Bucket bucket = buckets.get(key);
        if (bucket != null) bucket.tokens = Math.min(burst, bucket.tokens + 1);
    }

    /** Forgives the key whatever it owed. */
    public synchronized void forget(K key) {
        buckets.remove(key);
    }

    /** Ends the episode a key is in, if any, and says what it came to. What the key owes stays owed. */
    public synchronized long endEpisode(K key) {
        Bucket bucket = buckets.get(key);
        if (bucket == null) return 0;
        long refused = bucket.refusedInEpisode;
        bucket.refusedInEpisode = 0;
        return refused;
    }

    /** Lets go of the buckets that have filled up again. Costs nobody anything, and no key can hurry it. */
    public synchronized void sweep() {
        dropFull(System.nanoTime());
    }

    synchronized int size() {
        return buckets.size();
    }

    private void refill(Bucket bucket, long now) {
        double elapsedSeconds = (now - bucket.lastRefillNanos) / NANOS;
        bucket.lastRefillNanos = now;
        bucket.tokens = Math.min(burst, bucket.tokens + elapsedSeconds * perSecond);
    }

    private void endEpisode(Bucket bucket) {
        onLifted.accept(bucket.refusedInEpisode);
        bucket.refusedInEpisode = 0;
    }

    private void dropFull(long now) {
        buckets.values().removeIf(bucket -> {
            refill(bucket, now);
            if (bucket.tokens < burst) return false;
            if (bucket.refusedInEpisode > 0) endEpisode(bucket);
            return true;
        });
    }

    /** A tenth at a time, so that sorting them is not done again for the very next key. */
    private void makeRoom(long now) {
        dropFull(now);
        int tooMany = buckets.size() - (maxKeys - Math.max(1, maxKeys / 10));
        if (tooMany <= 0) return;
        List<K> leastOwed = buckets.entrySet().stream()
                .sorted(Comparator.comparingDouble(entry -> -entry.getValue().tokens))
                .limit(tooMany)
                .map(Map.Entry::getKey)
                .toList();
        leastOwed.forEach(buckets::remove);
    }
}
