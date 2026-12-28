package uz.wordbattle.moderation;

import java.util.Arrays;
import java.util.List;
import java.util.Optional;
import uz.wordbattle.config.AppProperties.Protection.PaceLimits;

/**
 * How one player answered in one duel, and whether a person could have. Two
 * things give a program away, and either is enough: <em>fast</em>, nearly every
 * word there sooner than anybody could have typed it, and <em>steady</em>, every
 * answer after the same time as the last. The numbers they are held to are in
 * application.yml, {@code wordbattle.protection.pace}, along with where they
 * come from.
 *
 * <p>The clock is the server's own, from the moment the turn passed to the player
 * to the moment the word was here. A slow network is in it, and only ever makes
 * somebody look slower and less even.
 *
 * <p>One duel proves nothing, and nothing is made of one: see {@link PaceService}.
 *
 * @param fastWords how many of the {@code words} came at a machine's pace
 * @param msPerLetter the time for a letter in the word in the middle, so that
 *     neither one long thought nor one lucky word changes it
 * @param averageMs the time for a whole word
 * @param spreadPercent how far the times were from their average, in percent of it
 */
public record Pace(
        int words, int fastWords, int msPerLetter, int averageMs, int spreadPercent, boolean fast, boolean steady) {

    /** A word a player answered with, and the time it took. */
    public record Answer(int letters, int spentMs) {

        double perLetter() {
            return (double) spentMs / letters;
        }
    }

    public boolean suspicious() {
        return fast || steady;
    }

    /** Empty when there are too few words to say anything by. */
    static Optional<Pace> of(List<Answer> answers, PaceLimits limits) {
        if (answers.size() < Math.max(2, limits.minWords())) return Optional.empty();

        double[] times = answers.stream().mapToDouble(Answer::spentMs).toArray();
        double[] perLetter = answers.stream().mapToDouble(Answer::perLetter).toArray();
        int fastWords = (int) Arrays.stream(perLetter).filter(ms -> ms <= limits.machineMsPerLetter()).count();
        double average = Arrays.stream(times).average().orElseThrow();
        // A program that waits waits for a time of its own, or for one per letter.
        double spread = Math.min(spreadOf(times), spreadOf(perLetter));

        return Optional.of(new Pace(
                answers.size(),
                fastWords,
                (int) Math.round(middleOf(perLetter)),
                (int) Math.round(average),
                (int) Math.round(spread * 100),
                fastWords >= limits.machineShare() * answers.size(),
                spread <= limits.steadySpread() && average <= limits.steadyWithin().toMillis()));
    }

    /** The standard deviation as a part of the average. */
    private static double spreadOf(double[] values) {
        double average = Arrays.stream(values).average().orElseThrow();
        if (average <= 0) return 0;
        double squares = Arrays.stream(values).map(value -> (value - average) * (value - average)).sum();
        return Math.sqrt(squares / (values.length - 1)) / average;
    }

    private static double middleOf(double[] values) {
        double[] sorted = values.clone();
        Arrays.sort(sorted);
        int half = sorted.length / 2;
        return sorted.length % 2 == 1 ? sorted[half] : (sorted[half - 1] + sorted[half]) / 2;
    }
}
