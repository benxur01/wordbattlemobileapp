package uz.wordbattle.common;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Duration;
import java.util.List;
import java.util.concurrent.atomic.AtomicLong;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;

/** A failure somebody can cause at will is a page of the log once, and a number from then on. */
@ExtendWith(OutputCaptureExtension.class)
class RepeatedFailuresTest {

    private static final Logger LOG = LoggerFactory.getLogger(RepeatedFailuresTest.class);

    private final AtomicLong now = new AtomicLong();
    private final RepeatedFailures failures = new RepeatedFailures(now::get);

    private static RuntimeException oneKind(String message) {
        return new IllegalStateException(message);
    }

    private static RuntimeException another() {
        return new IllegalArgumentException("another");
    }

    @Test
    void theFirstIsWrittenWholeAndTheRestAreCounted(CapturedOutput output) {
        for (int i = 0; i < 1000; i++) failures.log(LOG, "Unhandled exception", oneKind("caller's text " + i));

        assertThat(output).containsOnlyOnce("caller's text 0");
        assertThat(output.getAll().lines().filter(line -> line.startsWith("\tat ")).count()).isLessThan(150);
        assertThat(output).doesNotContain("caller's text 1");

        now.addAndGet(Duration.ofMinutes(2).toNanos());
        failures.log(LOG, "Unhandled exception", oneKind("caller's text 1000"));

        assertThat(output).contains("again, 1000 time(s) since the last line about it");
        assertThat(output).doesNotContain("caller's text 1000");
    }

    @Test
    void somethingElseIsNews(CapturedOutput output) {
        failures.log(LOG, "First", oneKind("one"));
        failures.log(LOG, "Second", another());
        failures.log(LOG, "Third", oneKind("one again"));

        assertThat(output).contains("First").contains("Second").doesNotContain("Third");
    }

    /** A log is rotated, and the page has to be in what is left of it. */
    @Test
    void theTraceComesBackAfterAWhile(CapturedOutput output) {
        for (String day : List.of("monday", "tuesday")) {
            failures.log(LOG, "Unhandled exception", oneKind(day));
            now.addAndGet(Duration.ofHours(7).toNanos());
        }
        assertThat(output).contains("monday").contains("tuesday");
    }
}
