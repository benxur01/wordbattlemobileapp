package uz.wordbattle.protection;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import java.io.IOException;

/**
 * Text that is not text: a zero character, or half of a character that takes two.
 *
 * <p>JSON lets both be written as escapes, and Java carries both about without a
 * word. PostgreSQL refuses the first in any text there is, which came back as a
 * 500 and thirty-five kilobytes of stack trace for each of them. The second
 * cannot be sent on: the write of a chat line that had one failed half way, and
 * took the connection of the player it was meant for with it.
 */
public final class BrokenText {

    private BrokenText() {}

    public static boolean in(String text) {
        for (int i = 0; i < text.length(); i++) {
            char c = text.charAt(i);
            if (c == 0 || Character.isLowSurrogate(c)) return true;
            if (Character.isHighSurrogate(c)) {
                if (++i == text.length() || !Character.isLowSurrogate(text.charAt(i))) return true;
            }
        }
        return false;
    }

    /**
     * Whether there is any in a JSON document, the names of its fields and the
     * parts nobody asks for included. What is not JSON is not answered for:
     * whoever reads it next will find that out for themselves.
     */
    static boolean in(JsonParser json) throws IOException {
        for (JsonToken token = json.nextToken(); token != null; token = json.nextToken()) {
            if (token == JsonToken.FIELD_NAME && in(json.currentName())) return true;
            if (token == JsonToken.VALUE_STRING && in(json.getText())) return true;
        }
        return false;
    }
}
