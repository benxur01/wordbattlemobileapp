package uz.wordbattle.moderation;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.ArrayList;
import java.util.List;
import java.util.Random;
import java.util.function.IntToDoubleFunction;
import java.util.function.Supplier;
import org.junit.jupiter.api.Test;
import uz.wordbattle.config.AppProperties.Protection.PaceLimits;
import uz.wordbattle.config.BuiltInDefaults;

/**
 * Who is taken for a program, on the numbers the server ships with. The people
 * are drawn rather than picked, thousands of duels of each kind with a fixed
 * seed: one false alarm in a hundred duels would not show in a single example.
 */
class PaceTest {

    private static final PaceLimits LIMITS = BuiltInDefaults.protection().pace();
    private static final int DUELS = 20_000;

    private final Random random = new Random(20261228);

    // ---------------------------------------------------------------- programs

    @Test
    void aProgramThatAnswersAtOnceIsFast() {
        // Forty to two hundred milliseconds, most of it the network's.
        double noticed = shareNoticed(() -> duel(letters -> 40 + random.nextInt(160)));

        assertThat(noticed).isGreaterThan(.99);
    }

    @Test
    void oneSlowAnswerDoesNotHideIt() {
        assertThat(pace(new int[] {5, 4, 6, 3, 7, 5, 8}, new int[] {90, 110, 95, 120, 7_000, 100, 105}).fast()).isTrue();
    }

    @Test
    void aProgramThatWaitsTheSameTimeEveryTimeIsSteady() {
        double noticed = shareNoticed(() -> duel(letters -> 2_500 + random.nextGaussian() * 60));

        assertThat(noticed).isGreaterThan(.99);
    }

    @Test
    void soIsOneThatWaitsTheSameForEveryLetter() {
        double noticed = shareNoticed(() -> duel(letters -> letters * 300 + random.nextGaussian() * 40));

        assertThat(noticed).isGreaterThan(.95);
    }

    // ------------------------------------------------------------------ people

    /**
     * A person looks even now and then by chance, in some duels out of a thousand.
     * It is several of them, and a good part of all there are, that a player is
     * shown for, and for that a chance like it does not do.
     */
    @Test
    void nobodyIsShownForWhatHappensByChance() {
        for (Supplier<List<Pace.Answer>> person : List.<Supplier<List<Pace.Answer>>>of(
                this::fastestTypist, this::fastOnAPhone, this::shortWords, this::steadiest, this::readyBeforehand)) {
            for (int player = 0; player < 1_000; player++) {
                int suspicious = 0;
                for (int i = 1; i <= 40; i++) {
                    if (suspicious(person.get())) suspicious++;
                    assertThat(suspicious >= LIMITS.minDuels() && suspicious >= LIMITS.minShare() * i).isFalse();
                }
            }
        }
    }

    /**
     * Two hundred words a minute, which hardly anybody reaches, the shortest time
     * there is to see a letter and begin, and not a moment to think of a word.
     */
    @Test
    void theFastestTypistThereIsIsNotFast() {
        assertThat(shareNoticed(this::fastestTypist)).isLessThan(.005);
    }

    private List<Pace.Answer> fastestTypist() {
        return duel(letters -> 250 + 60 * (letters + 1) + Math.abs(random.nextGaussian() * 120));
    }

    @Test
    void aFastPlayerOnAPhoneIsNeither() {
        assertThat(shareNoticed(this::fastOnAPhone)).isLessThan(.002);
    }

    private List<Pace.Answer> fastOnAPhone() {
        return duel(letters -> 300 + thought(500, .5) + letters * thought(130, .2));
    }

    /** Three letters every time, which take no time to type: the finger is quick, but the eye is not. */
    @Test
    void shortWordsAreNotFast() {
        assertThat(shareNoticed(this::shortWords)).isLessThan(.006);
    }

    private List<Pace.Answer> shortWords() {
        return answers(3, 3, letters -> 250 + thought(350, .4) + letters * 90);
    }

    /**
     * The least a person's answers vary by: a fifth of the average is what they do
     * in a laboratory, pressing one button when a light comes on.
     */
    @Test
    void theSteadiestPersonThereIsIsNotSteady() {
        assertThat(shareNoticed(this::steadiest)).isLessThan(.003);
    }

    private List<Pace.Answer> steadiest() {
        return duel(letters -> 3_000 * (1 + random.nextGaussian() * .2));
    }

    /**
     * The field takes text while the opponent is answering, so a word can stand in
     * it ready to be sent and be right by luck. It is, for one letter in three at
     * the very best.
     */
    @Test
    void aWordTypedBeforehandIsNotEveryWord() {
        assertThat(shareNoticed(this::readyBeforehand)).isLessThan(.006);
    }

    private List<Pace.Answer> readyBeforehand() {
        return duel(letters -> random.nextInt(3) == 0 ? 250 : 900 + thought(1_500, .6) + letters * 180);
    }

    /** Whoever sends every word as the clock runs out is even, and is playing a game with the clock. */
    @Test
    void waitingForTheClockIsNotSteady() {
        assertThat(shareNoticed(() -> duel(letters -> 13_500 + random.nextGaussian() * 200))).isZero();
    }

    /** The same fast player behind a poor network, and a very poor one. */
    @Test
    void aPoorNetworkOnlyMakesAPersonSlower() {
        for (int delay : new int[] {300, 1_500}) {
            double noticed = shareNoticed(() -> duel(letters ->
                    300 + thought(500, .5) + letters * 130 + delay * (.5 + random.nextDouble())));
            assertThat(noticed).as("%d ms", delay).isLessThan(.005);
        }
    }

    @Test
    void aFewWordsAreNotLookedAt() {
        int[] letters = {4, 5, 3, 4, 6};
        assertThat(Pace.of(answers(letters, new int[] {50, 50, 50, 50, 50}), LIMITS)).isEmpty();
        assertThat(Pace.of(List.of(), LIMITS)).isEmpty();
    }

    @Test
    void theFiguresAreWhatTheyAreCalled() {
        Pace pace = pace(new int[] {4, 4, 5, 5, 10, 4}, new int[] {200, 400, 1_000, 500, 1_000, 2_000});

        assertThat(pace.words()).isEqualTo(6);
        assertThat(pace.fastWords()).isEqualTo(1);
        // 50, 100, 200, 100, 100, 500 for a letter.
        assertThat(pace.msPerLetter()).isEqualTo(100);
        assertThat(pace.averageMs()).isEqualTo(850);
        assertThat(pace.suspicious()).isFalse();
    }

    // ----------------------------------------------------------------- helpers

    private double shareNoticed(Supplier<List<Pace.Answer>> duel) {
        int noticed = 0;
        for (int i = 0; i < DUELS; i++) if (suspicious(duel.get())) noticed++;
        return (double) noticed / DUELS;
    }

    private static boolean suspicious(List<Pace.Answer> answers) {
        return Pace.of(answers, LIMITS).orElseThrow().suspicious();
    }

    /** Six to nine words of three to eight letters. */
    private List<Pace.Answer> duel(IntToDoubleFunction time) {
        return answers(3, 8, time);
    }

    private List<Pace.Answer> answers(int shortest, int longest, IntToDoubleFunction time) {
        List<Pace.Answer> answers = new ArrayList<>();
        int words = 6 + random.nextInt(4);
        for (int i = 0; i < words; i++) {
            int letters = shortest + random.nextInt(longest - shortest + 1);
            answers.add(new Pace.Answer(letters, (int) Math.max(1, time.applyAsDouble(letters))));
        }
        return answers;
    }

    /** A time with the long tail human ones have, around {@code typical}. */
    private double thought(double typical, double spread) {
        return typical * Math.exp(random.nextGaussian() * spread);
    }

    private static Pace pace(int[] letters, int[] times) {
        return Pace.of(answers(letters, times), LIMITS).orElseThrow();
    }

    private static List<Pace.Answer> answers(int[] letters, int[] times) {
        List<Pace.Answer> answers = new ArrayList<>();
        for (int i = 0; i < letters.length; i++) answers.add(new Pace.Answer(letters[i], times[i]));
        return answers;
    }
}
