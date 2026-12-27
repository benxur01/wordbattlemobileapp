package uz.wordbattle.common;

import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Sort;

/** The page of a list a caller asked for, brought within what can be asked of a database. */
public final class Pages {

    /**
     * Past the end of any list here. Where a page begins is its number times its
     * size, and the database is told that as an {@code int}: a page number of two
     * billion was a 500, and one a little below it a walk over the whole table.
     */
    private static final int LAST = 10_000;

    private Pages() {}

    public static PageRequest of(int page, int size, int maxSize, Sort sort) {
        return PageRequest.of(Math.clamp(page, 0, LAST), Math.clamp(size, 1, maxSize), sort);
    }
}
