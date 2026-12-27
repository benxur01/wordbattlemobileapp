package uz.wordbattle.common;

import java.time.Duration;
import java.util.HashMap;
import java.util.Map;
import java.util.function.LongSupplier;
import org.slf4j.Logger;
import org.springframework.core.NestedExceptionUtils;
import org.springframework.stereotype.Component;

/**
 * Writes down a failure nobody expected: the first of its kind with the whole
 * trace, and the ones after it as a number.
 *
 * <p>A trace is some thirty-five kilobytes. Whoever finds a request that causes
 * one can send it again as fast as the server answers, and used to fill the disk
 * with the same page over and over. What an operator needs of the second and the
 * ten thousandth is that they happened.
 *
 * <p>The kind is what was thrown and where in this code — and never what it says,
 * which can have something of the caller's in it and be different each time.
 */
@Component
public class RepeatedFailures {

    /** Between two lines about the same failure. */
    private static final Duration LINE_EVERY = Duration.ofMinutes(1);

    /** After this the trace is written once more, or a log that is rotated would lose it. */
    private static final Duration TRACE_EVERY = Duration.ofHours(6);

    /** More kinds than there are places here to fail. Past it they are one kind together. */
    private static final int MAX_KINDS = 500;

    private static final String OURS = "uz.wordbattle.";

    private static final class Kind {
        long tracedAt;
        long loggedAt;
        long unsaid;
    }

    private final Map<String, Kind> kinds = new HashMap<>();
    private final LongSupplier nanos;

    public RepeatedFailures() {
        this(System::nanoTime);
    }

    /** Test seam: the clock. */
    RepeatedFailures(LongSupplier nanos) {
        this.nanos = nanos;
    }

    public void log(Logger log, String what, Throwable failure) {
        String name = kindOf(failure);
        long now = nanos.getAsLong();
        long unsaid;
        boolean trace;
        synchronized (kinds) {
            String key = kinds.containsKey(name) || kinds.size() < MAX_KINDS ? name : "";
            Kind kind = kinds.get(key);
            boolean isNew = kind == null;
            if (isNew) {
                kind = new Kind();
                kinds.put(key, kind);
            }
            kind.unsaid++;
            trace = isNew || now - kind.tracedAt >= TRACE_EVERY.toNanos();
            if (!trace && now - kind.loggedAt < LINE_EVERY.toNanos()) return;
            unsaid = kind.unsaid;
            kind.unsaid = 0;
            kind.loggedAt = now;
            if (trace) kind.tracedAt = now;
        }
        if (trace) {
            log.error(what, failure);
        } else {
            log.error("{}: {} again, {} time(s) since the last line about it", what, name, unsaid);
        }
    }

    private static String kindOf(Throwable failure) {
        Throwable cause = NestedExceptionUtils.getMostSpecificCause(failure);
        return failure.getClass().getName()
                + (cause == failure ? "" : " (" + cause.getClass().getName() + ")")
                + " at " + placeOf(failure);
    }

    private static String placeOf(Throwable failure) {
        StackTraceElement[] trace = failure.getStackTrace();
        for (StackTraceElement frame : trace) {
            // A proxy's class is numbered as it is made; the method behind it follows.
            if (frame.getClassName().startsWith(OURS) && !frame.getClassName().contains("$$")) {
                return frame.toString();
            }
        }
        return trace.length == 0 ? "an unknown place" : trace[0].toString();
    }
}
