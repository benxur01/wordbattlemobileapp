package uz.wordbattle.protection;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

/** {@link KeyedBuckets} and {@link KeyedWindows}: what is owed, and what it takes to have it forgotten. */
class AllowancesTest {

    private static final double HARDLY_EVER = 1 / 3600.0;

    @Test
    void theBurstIsSpentAndComesBackWithTime() throws Exception {
        KeyedBuckets<String> buckets = new KeyedBuckets<>(20, 2, 10);
        assertThat(buckets.tryTake("a")).isTrue();
        assertThat(buckets.tryTake("a")).isTrue();
        assertThat(buckets.tryTake("a")).isFalse();
        assertThat(buckets.tryTake("b")).isTrue();

        Thread.sleep(80);

        assertThat(buckets.tryTake("a")).isTrue();
    }

    @Test
    void whatIsGivenBackCanBeTakenAgain() {
        KeyedBuckets<String> buckets = new KeyedBuckets<>(HARDLY_EVER, 1, 10);
        assertThat(buckets.tryTake("a")).isTrue();
        buckets.giveBack("a");
        buckets.giveBack("a");
        assertThat(buckets.tryTake("a")).isTrue();
        assertThat(buckets.tryTake("a")).isFalse();
        buckets.forget("a");
        assertThat(buckets.tryTake("a")).isTrue();
    }

    /**
     * There is only so much room, and the keys are the caller's to invent. The
     * one that owes the most is the last to be forgotten, or inventing them would
     * be the way to be forgiven.
     */
    @Test
    void nobodyBuysTheirDebtBackWithNewKeys() {
        KeyedBuckets<String> buckets = new KeyedBuckets<>(HARDLY_EVER, 3, 100);
        while (buckets.tryTake("debtor")) {
            // Spend it all.
        }

        for (int i = 0; i < 10_000; i++) buckets.tryTake("invented " + i);

        assertThat(buckets.size()).isLessThanOrEqualTo(100);
        assertThat(buckets.tryTake("debtor")).isFalse();
    }

    @Test
    void norInAWindow() {
        KeyedWindows<String> windows = new KeyedWindows<>(3, Duration.ofHours(1), 100);
        while (windows.tryTake("debtor")) {
            // Spend it all.
        }

        for (int i = 0; i < 10_000; i++) windows.tryTake("invented " + i);

        assertThat(windows.size()).isLessThanOrEqualTo(100);
        assertThat(windows.tryTake("debtor")).isFalse();
    }

    @Test
    void aWindowMovesOn() throws Exception {
        KeyedWindows<String> windows = new KeyedWindows<>(2, Duration.ofMillis(150), 10);
        assertThat(windows.tryTake("a")).isTrue();
        assertThat(windows.tryTake("a")).isTrue();
        assertThat(windows.hasRoom("a")).isFalse();
        assertThat(windows.tryTake("a")).isFalse();
        windows.giveBack("a");
        assertThat(windows.tryTake("a")).isTrue();

        Thread.sleep(200);

        assertThat(windows.tryTake("a")).isTrue();
        Thread.sleep(200);
        windows.sweep();
        assertThat(windows.size()).isZero();
    }

    @Test
    void zeroIsNoLimitAtAll() {
        KeyedBuckets<String> buckets = new KeyedBuckets<>(0, 0, 10);
        KeyedWindows<String> windows = new KeyedWindows<>(0, Duration.ofDays(1), 10);
        for (int i = 0; i < 1000; i++) {
            assertThat(buckets.tryTake("a")).isTrue();
            assertThat(windows.tryTake("a")).isTrue();
        }
        assertThat(windows.size()).isZero();
    }

    /**
     * A flood is not refused whole: a little of it gets through for as long as it
     * lasts, and each time used to be the end of one episode and the beginning
     * of the next, with a line for both.
     */
    @Test
    void aFloodThatIsLetThroughNowAndThenIsStillOne() throws Exception {
        List<String> told = new ArrayList<>();
        KeyedBuckets<String> buckets =
                new KeyedBuckets<>(100, 20, 10, key -> told.add("limited"), refused -> told.add("lifted"));
        long end = System.nanoTime() + Duration.ofMillis(500).toNanos();
        int passed = 0;
        while (System.nanoTime() < end) if (buckets.tryTake("a")) passed++;

        assertThat(passed).isGreaterThan(40);
        assertThat(told).containsExactly("limited");

        Thread.sleep(200);
        buckets.tryTake("a");
        assertThat(told).containsExactly("limited", "lifted");
    }

    /** A line at home has as many IPv6 addresses as it likes, and all of them begin the same. */
    @ParameterizedTest
    @CsvSource({
        "203.0.113.7,                 203.0.113.7,               true",
        "203.0.113.7,                 203.0.113.8,               false",
        "2001:db8:1:2::1,             2001:db8:1:2:ffff:1:2:3,   true",
        "2001:db8:1:2::1,             2001:db8:1:3::1,           false",
        "::ffff:203.0.113.7,          203.0.113.7,               true",
        "not:an:address:at:all:x,     203.0.113.7,               false"
    })
    void whoseAddressItIs(String one, String other, boolean same) {
        assertThat(ClientAddress.keyOf(one).equals(ClientAddress.keyOf(other))).isEqualTo(same);
    }
}
