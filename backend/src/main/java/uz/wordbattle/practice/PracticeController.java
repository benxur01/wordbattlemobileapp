package uz.wordbattle.practice;

import java.time.LocalDate;
import java.util.List;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.web.bind.annotation.*;
import uz.wordbattle.common.ApiException;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.dictionary.DictionaryService;

@RestController
@RequestMapping("/api/practice")
public class PracticeController {

    private final PracticeWordRepository words;
    private final DictionaryService dictionary;
    private final AppProperties props;
    private final RareLetterDrillService drills;

    @Autowired
    public PracticeController(
            PracticeWordRepository words,
            DictionaryService dictionary,
            AppProperties props,
            RareLetterDrillService drills) {
        this.words = words;
        this.dictionary = dictionary;
        this.props = props;
        this.drills = drills;
    }

    /** Convenience constructor for unit tests without a Spring context. */
    PracticeController(PracticeWordRepository words, DictionaryService dictionary, AppProperties props) {
        this(words, dictionary, props, new RareLetterDrillService(dictionary, props));
    }

    public record WordOfTheDay(String word, String ipa, String meaning) {}

    public record WordCheckResult(String word, boolean valid, String reason) {}

    /** Rotates once per day so the practice screen has fresh content. */
    @GetMapping("/word")
    public WordOfTheDay wordOfTheDay() {
        List<PracticeWord> all = words.findAllByOrderByIdAsc();
        if (all.isEmpty()) {
            throw ApiException.notFound("no_practice_words", "Mashq so'zlari yuklanmagan");
        }
        long day = LocalDate.now(props.timeZone()).toEpochDay();
        PracticeWord word = all.get((int) Math.floorMod(day, all.size()));
        return new WordOfTheDay(word.getWord(), word.getIpa(), word.getMeaning());
    }

    /**
     * The "?" button and practice filters: words starting with [letter] and
     * optionally bounded by [minLength]..[maxLength].
     */
    @GetMapping("/hints")
    public List<String> hints(
            @RequestParam("letter") String letter,
            @RequestParam(value = "limit", defaultValue = "3") int limit,
            @RequestParam(value = "minLength", required = false) Integer minLength,
            @RequestParam(value = "maxLength", required = false) Integer maxLength) {
        // Trimmed and then looked at: a control character is not blank, and
        // nothing is left of it all the same.
        if (letter == null || letter.trim().isEmpty()) {
            throw ApiException.badRequest("letter_required", "Harf ko'rsatilmagan");
        }
        char first = letter.trim().toLowerCase().charAt(0);
        if (first < 'a' || first > 'z') {
            throw ApiException.badRequest("letter_invalid", "Faqat ingliz harfi");
        }
        if ((minLength != null && minLength < 1) || (maxLength != null && maxLength < 1)) {
            throw ApiException.badRequest("length_invalid", "So'z uzunligi musbat bo'lishi kerak");
        }
        if (minLength != null && maxLength != null && minLength > maxLength) {
            throw ApiException.badRequest("length_range_invalid", "Uzunlik oralig'i noto'g'ri");
        }
        // Clamped rather than trusted: `limit=-1` reached `new ArrayList<>(-1)`
        // and came back as a 500.
        int clampedLimit = Math.max(1, Math.min(limit, 12));
        if (minLength == null && maxLength == null) {
            return dictionary.hints(first, List.of(), clampedLimit);
        }
        return dictionary.hints(first, List.of(), clampedLimit, minLength, maxLength);
    }

    /** Convenience overload preserving two-argument programmatic callers and tests. */
    List<String> hints(String letter, int limit) {
        return hints(letter, limit, null, null);
    }

    /** Interactive practice validation: checks chain rules and the duel dictionary. */
    @GetMapping("/check")
    public WordCheckResult check(
            @RequestParam("word") String rawWord,
            @RequestParam(value = "requiredLetter", required = false) String requiredLetter) {
        String word = rawWord == null ? "" : rawWord.trim().toLowerCase();
        if (word.isEmpty()) {
            return new WordCheckResult("", false, "Avval so'z yozing");
        }
        if (word.length() > props.limits().maxWordLength()) {
            return new WordCheckResult(word, false, "Bunday uzun so'z yo'q");
        }
        if (!word.chars().allMatch(c -> c >= 'a' && c <= 'z')) {
            return new WordCheckResult(word, false, "Faqat ingliz harflari");
        }
        int minLength = props.duel().minWordLength();
        if (word.length() < minLength) {
            return new WordCheckResult(word, false, "Kamida " + minLength + " ta harf");
        }
        if (requiredLetter != null && !requiredLetter.trim().isEmpty()) {
            char expected = Character.toLowerCase(requiredLetter.trim().charAt(0));
            if (word.charAt(0) != expected) {
                return new WordCheckResult(
                        word,
                        false,
                        "«" + Character.toUpperCase(expected) + "» harfi bilan boshlanishi kerak");
            }
        }
        if (!dictionary.isValid(word)) {
            return new WordCheckResult(word, false, "Bu so'z ingliz lug'atida yo'q");
        }
        return new WordCheckResult(word, true, null);
    }

    /** Lists rare-letter specialization drills (currently X and Q). */
    @GetMapping("/drills")
    public List<RareLetterDrillService.RareLetterDrillDto> drills(
            @RequestParam(value = "offset", defaultValue = "0") int offset) {
        return drills.listDrills(offset);
    }

    /** Fetches a single rare-letter drill (`x` or `q`), supporting prompt rotation via [offset]. */
    @GetMapping("/drills/{letter}")
    public RareLetterDrillService.RareLetterDrillDto drill(
            @PathVariable("letter") String letter,
            @RequestParam(value = "offset", defaultValue = "0") int offset) {
        return drills.getDrill(letter, offset);
    }
}
