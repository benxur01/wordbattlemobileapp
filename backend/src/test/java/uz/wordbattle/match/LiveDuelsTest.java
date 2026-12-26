package uz.wordbattle.match;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.List;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;

/**
 * The door both engines let a duel in by, with two of them behind it.
 *
 * <p>{@code OneDuelAtATimeTest} runs the real ones past each other; what it
 * cannot do is stop one of them half way in, and that is the moment the shared
 * lock is there for.
 */
class LiveDuelsTest {

    private final Set<Long> singles = ConcurrentHashMap.newKeySet();
    private final Set<Long> teams = ConcurrentHashMap.newKeySet();
    private final LiveDuels live = new LiveDuels();

    LiveDuelsTest() {
        live.addEngine(singles::contains);
        live.addEngine(teams::contains);
    }

    @Test
    void aPlayerOfEitherEngineIsBusy() {
        singles.add(1L);
        teams.add(2L);

        assertThat(live.isBusy(1)).isTrue();
        assertThat(live.isBusy(2)).isTrue();
        assertThat(live.isBusy(3)).isFalse();
    }

    @Test
    void oneBusyPlayerKeepsTheWholeDuelOut() {
        singles.add(4L);

        assertThat(live.register(List.of(1L, 2L, 3L, 4L), () -> teams.addAll(List.of(1L, 2L, 3L, 4L)))).isFalse();

        assertThat(teams).isEmpty();
        assertThat(live.isBusy(1)).isFalse();
    }

    @Test
    void aDuelOfOneKindWaitsForTheOtherToBeRegisteredBeforeItLooks() throws Exception {
        CountDownLatch halfWayIn = new CountDownLatch(1);
        CountDownLatch goOn = new CountDownLatch(1);
        ExecutorService threads = Executors.newFixedThreadPool(2);
        try {
            Future<Boolean> team = threads.submit(() -> live.register(List.of(1L, 2L, 3L, 4L), () -> {
                halfWayIn.countDown();
                await(goOn);
                teams.addAll(List.of(1L, 2L, 3L, 4L));
            }));
            assertThat(halfWayIn.await(5, TimeUnit.SECONDS)).isTrue();

            // Nothing says player 4 is busy yet, and that is the point: this
            // one must not take that for an answer.
            Future<Boolean> single = threads.submit(() -> live.register(List.of(4L, 5L), () -> singles.addAll(List.of(4L, 5L))));
            Thread.sleep(200);
            assertThat(single.isDone()).isFalse();
            goOn.countDown();

            assertThat(team.get(5, TimeUnit.SECONDS)).isTrue();
            assertThat(single.get(5, TimeUnit.SECONDS)).isFalse();
            assertThat(singles).isEmpty();
        } finally {
            goOn.countDown();
            threads.shutdownNow();
        }
    }

    private static void await(CountDownLatch latch) {
        try {
            latch.await(5, TimeUnit.SECONDS);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }
}
