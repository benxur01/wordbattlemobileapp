package uz.wordbattle.common;

import java.time.Instant;
import java.time.ZoneId;
import java.time.ZonedDateTime;
import java.util.List;
import java.util.Locale;

/**
 * A moment as a message to a player spells it: {@code 27-dekabr, soat 19:45}.
 *
 * <p>The month names are written out here rather than asked of {@code
 * DateTimeFormatter}: the JDK keeps its Uzbek ones in a module a slimmed-down
 * runtime leaves out, and what it falls back to without a word is English.
 */
public final class UzbekDates {

    private static final List<String> MONTHS = List.of(
            "yanvar", "fevral", "mart", "aprel", "may", "iyun",
            "iyul", "avgust", "sentabr", "oktabr", "noyabr", "dekabr");

    private UzbekDates() {}

    /** {@code 27-dekabr}. */
    public static String day(Instant at, ZoneId zone) {
        ZonedDateTime local = at.atZone(zone);
        return local.getDayOfMonth() + "-" + MONTHS.get(local.getMonthValue() - 1);
    }

    /** {@code 27-dekabr, soat 19:45}. */
    public static String dayAndTime(Instant at, ZoneId zone) {
        ZonedDateTime local = at.atZone(zone);
        return day(at, zone)
                + ", soat " + String.format(Locale.ROOT, "%02d:%02d", local.getHour(), local.getMinute());
    }
}
