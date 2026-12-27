package uz.wordbattle.protection;

/**
 * Text typed by one player for others to read, without the characters nobody can
 * see: control characters, and the marks that turn the direction of writing
 * round. With those a name can be made to read as something it does not say, or
 * to turn over what the screen writes behind it.
 *
 * <p>Taken out rather than refused: they come along with pasted text, and whoever
 * pasted it cannot find them. A line break becomes the space it was. The joiner
 * that makes one emoji of several is the exception, and stays.
 */
public final class CleanText {

    private static final char ZERO_WIDTH_JOINER = '\u200D';

    private CleanText() {}

    /** Null for null, and never padded with blanks. */
    public static String of(String text) {
        if (text == null) return null;
        StringBuilder clean = new StringBuilder(text.length());
        text.codePoints().forEach(c -> {
            switch (Character.getType(c)) {
                case Character.CONTROL -> {
                    if (Character.isWhitespace(c)) clean.append(' ');
                }
                case Character.LINE_SEPARATOR, Character.PARAGRAPH_SEPARATOR -> clean.append(' ');
                case Character.FORMAT -> {
                    if (c == ZERO_WIDTH_JOINER) clean.appendCodePoint(c);
                }
                default -> clean.appendCodePoint(c);
            }
        });
        return clean.toString().strip();
    }
}
