package uz.wordbattle.moderation;

import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;
import java.text.Normalizer;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.springframework.core.io.ClassPathResource;

/**
 * Whether what a player writes for others to read — a nickname, the name of a
 * tournament, a message in a duel — has an obscenity, a sexual insult or a slur
 * in it, in Uzbek, Russian or English.
 *
 * <p>The words are in {@code moderation/offensive.txt}, along with how they are
 * written there and which ones are left out on purpose. It is not {@code
 * bot-excluded-en.txt}: that one keeps the bot from words nobody would miss, and
 * may take ten innocent ones along with each rude one. Here an innocent word
 * refused is somebody who said nothing wrong and cannot say it, while a rude
 * one let through is still somebody who can be blocked and reported. So a word
 * is looked for whole, or from its beginning, unless nothing innocent contains
 * it.
 *
 * <p>It sees through the disguises that take no effort — {@link #fold} and
 * {@link #LOOKALIKES} — and no others: a filter is a hint about what belongs
 * here and not a lock, and every step further costs more innocent words than it
 * catches rude ones. Two words are never read as one across a space for that
 * reason: {@code my pen is red}, {@code купи здесь}.
 *
 * <p>What it was given is never logged, here or by whoever asks.
 */
public final class OffensiveLanguage {

    /**
     * What else a letter may be written as: a digit or a sign that looks like
     * it, and the letter of the other alphabet nobody can tell from it. The
     * same goes for whole words — {@code cyka} is {@code сука} typed on a Latin
     * keyboard, and is found by the Russian entry.
     */
    private static final Map<Character, String> LOOKALIKES = Map.ofEntries(
            Map.entry('a', "aа@4"),
            Map.entry('b', "b68"),
            Map.entry('c', "cс"),
            Map.entry('e', "eе3"),
            Map.entry('g', "g9"),
            Map.entry('i', "iіı1"),
            Map.entry('j', "jј"),
            Map.entry('k', "kк"),
            Map.entry('l', "l1"),
            Map.entry('m', "mм"),
            Map.entry('o', "oо0"),
            Map.entry('p', "pр"),
            Map.entry('s', "sѕ$5"),
            Map.entry('t', "tт7"),
            Map.entry('x', "xх"),
            Map.entry('y', "yу"),
            Map.entry('z', "z3"),
            Map.entry('а', "аa@4"),
            Map.entry('б', "б6"),
            Map.entry('в', "вb8"),
            Map.entry('е', "еeё3"),
            Map.entry('з', "зz3"),
            Map.entry('и', "иuіi1"),
            Map.entry('к', "кk"),
            Map.entry('м', "мm"),
            Map.entry('н', "нh"),
            Map.entry('о', "оo0"),
            Map.entry('п', "пn"),
            Map.entry('р', "рp"),
            Map.entry('с', "сc$"),
            Map.entry('т', "тt7"),
            Map.entry('у', "уy"),
            Map.entry('х', "хx"),
            Map.entry('ч', "ч4"),
            Map.entry('ь', "ьb"));

    /** Every sign the apostrophe of o' and g' is typed as. */
    private static final String APOSTROPHES = "'`´‘’‛ʻʼʹˈ′";

    /** The Cyrillic letters whose mark makes them another letter, and not the same one with an accent. */
    private static final String LETTERS_OF_THEIR_OWN = "йёў";

    /** The longest ending a word cut in two is still known by: {@code -ец}, {@code -ker}. */
    private static final int ENDING = 3;

    /** Longer than any entry, stretched letters included. Joining stops here. */
    private static final int LONGEST_JOINED = 24;

    private static final Pattern TRAILING_DIGITS = Pattern.compile("[0-9]+$");
    private static final Pattern SPELLED_OUT = Pattern.compile("(?<![^ .])[^ .](?:[ .][^ .]){2,}(?![^ .])");

    private static final Words OFFENSIVE = Words.load("moderation/offensive.txt");

    private OffensiveLanguage() {}

    /** Whether there is any in {@code text}. */
    public static boolean in(String text) {
        if (text == null) return false;
        String folded = fold(text);
        for (String unspaced : folded.split(" ")) {
            String[] words = unspaced.split("\\.");
            for (int from = 0; from < words.length; from++) {
                if (isOffensive(words[from]) || isCutUp(words, from)) return true;
            }
        }
        Matcher letters = SPELLED_OUT.matcher(folded);
        while (letters.find()) {
            if (isOffensive(letters.group().replaceAll("[ .]", ""))) return true;
        }
        return false;
    }

    /**
     * One word, as it stands and taken apart at its digits. Those at the end are
     * never letters in disguise — {@code ana1} is Ana and a number, and so is
     * {@code suka1} a word and a number — and those in the middle may be either:
     * {@code p0rn}, {@code suka2009bek}.
     */
    private static boolean isOffensive(String word) {
        String bare = TRAILING_DIGITS.matcher(word).replaceFirst("");
        if (OFFENSIVE.foundIn(bare)) return true;
        for (String part : bare.split("[0-9]+")) {
            if (part.length() < bare.length() && OFFENSIVE.foundIn(part)) return true;
        }
        return false;
    }

    /**
     * Whether the words from this one on, with only punctuation between them,
     * are one entry cut up: {@code su_ka}, {@code х-уй}. They have to be all of
     * it and nothing else, since punctuation also stands between words that
     * have nothing to do with each other: {@code X.Uyg'unov}, {@code yeb,ana}.
     * Only an entry no innocent word contains may have an ending on it: {@code
     * пиз-дец}. Single letters are left to {@link #SPELLED_OUT}, which reads all
     * of them together.
     */
    private static boolean isCutUp(String[] words, int from) {
        StringBuilder joined = new StringBuilder(words[from]);
        boolean spelledOut = words[from].length() == 1;
        for (int to = from + 1; to < words.length; to++) {
            joined.append(words[to]);
            if (joined.length() > LONGEST_JOINED) return false;
            spelledOut &= words[to].length() == 1;
            if (!spelledOut && OFFENSIVE.isPutTogether(TRAILING_DIGITS.matcher(joined).replaceFirst(""))) return true;
        }
        return false;
    }

    /**
     * The text as words of small letters and digits, with a space between two of
     * them where there was one and a dot where there was only punctuation.
     *
     * <p>Accents and invisible characters go, and so do the apostrophes, except
     * that o' and g' become the one letter each of them is — written as in
     * Cyrillic, which is how {@code ko't} and {@code kot} stay two words. A sign
     * is a letter only where it could be nothing else: {@code sh!t}, and not the
     * end of {@code kel!}.
     */
    private static String fold(String text) {
        String plain = Normalizer.normalize(text, Normalizer.Form.NFKC).toLowerCase(Locale.ROOT);
        StringBuilder folded = new StringBuilder(plain.length());
        char gap = 0;
        for (int i = 0; i < plain.length(); i++) {
            char c = plain.charAt(i);
            int type = Character.getType(c);
            if (type == Character.FORMAT || type == Character.NON_SPACING_MARK) continue;
            if (APOSTROPHES.indexOf(c) >= 0) {
                int last = folded.length() - 1;
                if (gap != 0 || last < 0) continue;
                if (folded.charAt(last) == 'o') folded.setCharAt(last, 'ў');
                if (folded.charAt(last) == 'g') folded.setCharAt(last, 'ғ');
                continue;
            }
            char letter = letter(c, isInAWord(plain, i - 1), isInAWord(plain, i + 1));
            if (letter == 0) {
                gap = gap == ' ' || Character.isWhitespace(c) || Character.isSpaceChar(c) ? ' ' : '.';
                continue;
            }
            if (gap != 0 && !folded.isEmpty()) folded.append(gap);
            gap = 0;
            folded.append(letter);
        }
        return folded.toString();
    }

    /** The letter, digit or sign a character counts as, or 0 for one that stands between words. */
    private static char letter(char c, boolean afterAWord, boolean beforeAWord) {
        if (Character.isLetter(c)) {
            return LETTERS_OF_THEIR_OWN.indexOf(c) >= 0
                    ? c
                    : Normalizer.normalize(String.valueOf(c), Normalizer.Form.NFD).charAt(0);
        }
        if (c >= '0' && c <= '9') return c;
        if (c == '@' || c == '$') return afterAWord || beforeAWord ? c : 0;
        if (c == '!' || c == '|') return afterAWord && beforeAWord ? '1' : 0;
        return 0;
    }

    private static boolean isInAWord(String text, int at) {
        return at >= 0 && at < text.length() && Character.isLetterOrDigit(text.charAt(at));
    }

    /** The list, as the three questions asked of it. */
    private record Words(Pattern inAWord, Pattern cutUp, Pattern innocent) {

        static Words load(String path) {
            List<String> offensive = new ArrayList<>();
            List<String> cutUp = new ArrayList<>();
            List<String> innocent = new ArrayList<>();
            try (InputStream in = new ClassPathResource(path).getInputStream();
                    BufferedReader lines = new BufferedReader(new InputStreamReader(in, StandardCharsets.UTF_8))) {
                for (String line = lines.readLine(); line != null; line = lines.readLine()) {
                    String entry = line.strip();
                    if (entry.isEmpty() || entry.startsWith("#")) continue;
                    if (entry.startsWith("!")) {
                        innocent.add(placed(entry.substring(1), Pattern.quote(root(entry))));
                    } else {
                        String disguised = disguised(root(entry));
                        offensive.add(placed(entry, disguised));
                        cutUp.add(entry.startsWith("*") ? disguised + ".{0," + ENDING + "}" : disguised);
                    }
                }
            } catch (IOException e) {
                throw new UncheckedIOException(e);
            }
            return new Words(
                    Pattern.compile(String.join("|", offensive)),
                    Pattern.compile("^(?:" + String.join("|", cutUp) + ")$"),
                    Pattern.compile(String.join("|", innocent)));
        }

        /** Whether an entry is found in this word, where that entry may be found. */
        boolean foundIn(String word) {
            return found(inAWord, word);
        }

        /** Whether this, put together from several words, is one of the entries. */
        boolean isPutTogether(String word) {
            return found(cutUp, word);
        }

        private boolean found(Pattern offensive, String word) {
            Matcher match = offensive.matcher(word);
            while (match.find()) {
                if (mostlyLetters(match.group())) return !innocent.matcher(word).find();
            }
            return false;
        }

        /** Digits stand in for letters only among letters: {@code 5ex}, but not {@code 53x}. */
        private static boolean mostlyLetters(String match) {
            long digits = match.chars().filter(c -> c >= '0' && c <= '9').count();
            return digits * 2 < match.length();
        }

        private static String root(String entry) {
            return fold(entry.replace("*", "").replace("!", ""));
        }

        /** Where in a word the entry counts: anywhere, at the beginning, or as the whole of it. */
        private static String placed(String entry, String regex) {
            if (entry.startsWith("*")) return "(?:" + regex + ")";
            return "^(?:" + regex + ")" + (entry.endsWith("*") ? "" : "$");
        }

        /** The entry with every letter open to its lookalikes and to being held down: {@code suuuka}. */
        private static String disguised(String root) {
            StringBuilder regex = new StringBuilder();
            for (int from = 0, to; from < root.length(); from = to) {
                char letter = root.charAt(from);
                to = from;
                while (to < root.length() && root.charAt(to) == letter) to++;
                regex.append('[')
                        .append(LOOKALIKES.getOrDefault(letter, String.valueOf(letter)))
                        .append("]{")
                        .append(to - from)
                        .append(",}");
            }
            return regex.toString();
        }
    }
}
