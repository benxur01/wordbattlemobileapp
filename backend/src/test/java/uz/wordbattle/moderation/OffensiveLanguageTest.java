package uz.wordbattle.moderation;

import static org.assertj.core.api.Assertions.assertThat;
import static org.junit.jupiter.api.Assertions.assertTimeoutPreemptively;

import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.stream.Stream;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.core.io.ClassPathResource;

/**
 * What {@link OffensiveLanguage} refuses, and — the longer half, because it is
 * the half that hurts people who did nothing — what it lets by.
 */
class OffensiveLanguageTest {

    @ParameterizedTest
    @ValueSource(strings = {
        // Uzbek, in both alphabets and as typed without the letters a phone hides
        "jalab", "Jalabsan", "жалаб", "жалаблар", "qo'toq", "qotoq", "қўтоқ", "кутак", "sikaman", "siktir", "сиктир",
        "ko't", "ko'tingga", "кўт", "haromzoda", "ҳаромзода", "fohisha", "фоҳиша", "dalbayob", "далбаёб",
        // Russian, and Russian in Latin letters
        "хуй", "нахуй", "охуенно", "пиздец", "ебать", "ёбаный", "долбоёб", "заебал", "блять", "блядский", "сука",
        "мудак", "пидорас", "гандон", "шлюха", "залупа", "чурка", "ниггер",
        "xuy", "naxuy", "huynya", "pizdets", "yebat", "blyat", "suka", "mudak", "pidoras", "gandon",
        // English
        "fuck", "motherfucker", "shit", "bullshit", "bitch", "sonofabitch", "cunt", "asshole", "whore", "slut",
        "nigger", "faggot", "penis", "porn"
    })
    void itKnowsTheWordsInEveryLanguageTheyAreSaidIn(String word) {
        assertThat(OffensiveLanguage.in(word)).isTrue();
        assertThat(OffensiveLanguage.in("sen " + word + ", eshitdingmi?")).isTrue();
        assertThat(OffensiveLanguage.in("«" + word + "»!!!")).isTrue();
    }

    @ParameterizedTest
    @ValueSource(strings = {
        // capitals, and letters held down
        "FuCk", "СУКА", "ЁБАНЫЙ", "fuuuuck", "сууукааа", "JALAAAB", "xuyyyy",
        // digits and signs for letters, and the other alphabet's letters
        "p0rn", "b1tch", "sh!t", "5uka", "$uka", "сук@", "j4lab", "пи3да", "6лять", "cyka", "xyй", "cукa", "пuдор",
        // taken apart
        "f.u.c.k", "f u c k you", "х_у_й", "s - u - k - a", "su_ka", "ja-lab", "х-уй", "jala.b", "qo'_toq",
        "пиз-дец", "fu.cker", "bi_tches",
        // with something hung on it
        "suka77", "777suka", "suka2009bek", "men_jalabman", "the.bitch", "xx_fuck_xx",
        // what an eye does not see, or does not care about
        "ｆｕｃｋ", "𝐟𝐮𝐜𝐤", "fu\u200Bck", "f\u00ADuck", "fück", "súka", "sh'it",
        // every way a phone writes the Uzbek apostrophe
        "qo‘toq", "qoʻtoq", "qo’toq", "qo`toq", "qoʼtoq"
    })
    void aDisguiseThatTakesNoEffortDoesNotHelp(String text) {
        assertThat(OffensiveLanguage.in(text)).isTrue();
    }

    /** Everything in the list does something: no entry is misspelt, and none is undone by an innocent one. */
    @Test
    void everyWordInTheListIsRefusedAndEveryExceptionIsNot() throws IOException {
        List<String> entries = lines("moderation/offensive.txt");
        assertThat(entries).hasSizeGreaterThan(500).doesNotHaveDuplicates();
        for (String entry : entries) {
            String word = entry.replace("*", "").replace("!", "");
            assertThat(OffensiveLanguage.in(word)).as(entry).isEqualTo(!entry.startsWith("!"));
        }
    }

    @ParameterizedTest
    @ValueSource(strings = {"", "   ", "...", "123", "5:3", "100%", "🔥🔥🔥", "'", "!!!", "$$$", "@", "1 2 3 4 5", "ў", "о‘"})
    void thereIsNothingInATextWithNoWordsInIt(String text) {
        assertThat(OffensiveLanguage.in(text)).isFalse();
    }

    @Test
    void norInNoTextAtAll() {
        assertThat(OffensiveLanguage.in(null)).isFalse();
    }

    /**
     * Words, names and whole lines people write here every day, most of them
     * picked because something rude is spelled inside. The Uzbek ones are read
     * in Cyrillic as well, and once more as they come out of a Russian keyboard
     * that has none of the four letters Uzbek adds.
     */
    @Test
    void ordinaryWordsAndNamesPass() throws IOException {
        List<String> refused = new ArrayList<>();
        String language = "";
        int words = 0;
        for (String line : lines("moderation/ordinary.txt")) {
            if (line.startsWith("[")) {
                language = line;
                continue;
            }
            List<String> spellings = new ArrayList<>(List.of(line));
            if (language.equals("[uz]")) {
                String cyrillic = inCyrillic(line);
                spellings.add(cyrillic);
                spellings.add(cyrillic.replace('ў', 'у').replace('қ', 'к').replace('ғ', 'г').replace('ҳ', 'х'));
            }
            for (String spelling : spellings) {
                Stream.concat(Stream.of(spelling), Stream.of(spelling.split(" ")))
                        .filter(OffensiveLanguage::in)
                        .forEach(refused::add);
            }
            words += line.split(" ").length;
        }
        assertThat(refused).isEmpty();
        assertThat(words).isGreaterThan(1500);
    }

    /** Everything the game itself says: the bot's words, the themes, the practice cards. */
    @ParameterizedTest
    @ValueSource(strings = {
        "common-en.txt", "invalid-en.txt", "practice-words.tsv", "theme-animals-en.txt", "theme-body-en.txt",
        "theme-food-en.txt", "theme-jobs-en.txt", "theme-nature-en.txt", "theme-sports-en.txt",
        "theme-technology-en.txt", "theme-travel-en.txt"
    })
    void theGamesOwnWordsPass(String pool) throws IOException {
        assertThat(lines("words/" + pool)).isNotEmpty().noneMatch(OffensiveLanguage::in);
    }

    /**
     * The bot's list is broad on purpose and was put together by hand, so any of
     * the 350 thousand words of the dictionary refused here and missing there is
     * most likely one that did nothing — which is how {@code seeks} and {@code
     * wrapping} were found.
     */
    @Test
    void noEnglishWordIsRefusedThatTheBotIsAllowedToSay() throws IOException {
        Set<String> offLimitsToTheBot = new HashSet<>(lines("words/bot-excluded-en.txt"));

        List<String> refused =
                lines("words/valid-en.txt").stream().filter(OffensiveLanguage::in).toList();

        assertThat(refused).hasSizeGreaterThan(100);
        assertThat(offLimitsToTheBot).containsAll(refused);
    }

    /** Punctuation joins a word cut in two, and must not make one out of two that met by chance. */
    @Test
    void twoNamesSideBySideDoNotMakeAWordNeitherOfThemIs() throws IOException {
        List<String> all = lines("moderation/ordinary.txt");
        List<String> names = all.subList(all.indexOf("[names]") + 1, all.indexOf("[nicknames]")).stream()
                .flatMap(line -> Stream.of(line.split(" ")))
                .filter(name -> name.length() <= 6)
                .toList();
        List<String> refused = new ArrayList<>();
        for (String first : names) {
            for (String second : names) {
                if (OffensiveLanguage.in(first + "_" + second)) refused.add(first + "_" + second);
            }
        }
        assertThat(names).hasSizeGreaterThan(150);
        assertThat(refused).isEmpty();
    }

    /** Written the way a chat is, with no space after the comma. */
    @ParameterizedTest
    @ValueSource(strings = {"osh yeb,ana shunda", "jala,bir zumda", "купи,здесь дёшево", "X.Uyg'unov", "S.Ikromov kubogi", "sikka,yetadi"})
    void aMissingSpaceDoesNotMakeAWordEither(String text) {
        assertThat(OffensiveLanguage.in(text)).isFalse();
    }

    /** A message is checked on the thread that carries the duel, so none may be slow, however it was made up. */
    @ParameterizedTest
    @ValueSource(strings = {"a.", "su.", "suk.", "1a", "1l", "x u ", "п", "ss", "$@", "xu-", "'"})
    void nothingAnybodyCanSendTakesLong(String repeated) {
        String text = repeated.repeat(200).substring(0, 200);
        assertTimeoutPreemptively(Duration.ofSeconds(2), () -> OffensiveLanguage.in(text));
    }

    private static List<String> lines(String resource) throws IOException {
        try (BufferedReader reader = new BufferedReader(new InputStreamReader(
                new ClassPathResource(resource).getInputStream(), StandardCharsets.UTF_8))) {
            return reader.lines()
                    .map(String::strip)
                    .filter(line -> !line.isEmpty() && !line.startsWith("#"))
                    .toList();
        }
    }

    /** Uzbek from one of its alphabets to the other, as far as telling words apart needs it. */
    private static String inCyrillic(String latin) {
        String text = latin.toLowerCase().replaceAll("(^| )e", "$1э");
        String[][] pairs = {
            {"sh", "ш"}, {"ch", "ч"}, {"o'", "ў"}, {"g'", "ғ"}, {"yo", "ё"}, {"yu", "ю"}, {"ya", "я"}, {"ye", "е"},
            {"'", "ъ"}
        };
        for (String[] pair : pairs) text = text.replace(pair[0], pair[1]);
        String from = "abdefghijklmnopqrstuvxyzc";
        String to = "абдефгҳижклмнопқрстувхйзс";
        for (int i = 0; i < from.length(); i++) text = text.replace(from.charAt(i), to.charAt(i));
        return text;
    }
}
