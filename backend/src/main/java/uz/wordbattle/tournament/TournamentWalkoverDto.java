package uz.wordbattle.tournament;

/**
 * "This match was decided without a duel" — pushed live as {@code
 * tournament.match_walkover} to everybody who was to play it, and on reconnect
 * to whoever was not there to be told, which is usually the one who lost by it.
 *
 * <p>{@code match} is the match as {@link TournamentMatchPromptDto} describes
 * it to this recipient, with {@code walkover} true. {@code advanced} is whether
 * they go on, or have won the whole bracket when it was the final. {@code
 * reason} is one of the three constants below, and {@code message} says the
 * same in words, ready to be shown.
 *
 * @param winnerUserId the winning side's primary member, and null for a final
 *     that neither side was left to win.
 */
public record TournamentWalkoverDto(
        TournamentMatchPromptDto match, Long winnerUserId, boolean advanced, String reason, String message) {

    /** More of the winning side's players came for it. */
    static final String NO_SHOW = "no_show";

    /** As many came on either side, none included: the higher rating went through, or the better seed of two equal ones. */
    static final String RATING = "rating";

    /** Somebody on the losing side no longer has an account to play from. */
    static final String UNAVAILABLE = "unavailable";

    static TournamentWalkoverDto of(
            TournamentMatchPromptDto match, Long winnerUserId, boolean advanced, String reason) {
        boolean team = match.format().equals("team");
        boolean isFinal = match.round() == match.totalRounds();
        String message = why(reason, advanced, team) + " — " + outcome(winnerUserId != null, advanced, isFinal, team);
        return new TournamentWalkoverDto(match, winnerUserId, advanced, reason, message);
    }

    private static String why(String reason, boolean advanced, boolean team) {
        return switch (reason) {
            case UNAVAILABLE -> advanced ? "Raqib tomon endi qatnashmaydi" : "Jamoangiz to'liq emas";
            case NO_SHOW -> advanced
                    ? (team ? "Raqib jamoa jangga to'liq kelmadi" : "Raqibingiz jangga kelmadi")
                    : (team ? "Jamoangiz jangga to'liq kelmadi" : "Siz jangga kelmadingiz");
            default -> "Jang muddatida o'ynalmadi, g'olib reyting bo'yicha aniqlandi";
        };
    }

    private static String outcome(boolean decided, boolean advanced, boolean isFinal, boolean team) {
        if (!decided) return "turnir g'olibi aniqlanmadi";
        if (isFinal) {
            if (!advanced) return "turnirda raqib tomon g'olib bo'ldi";
            return team ? "turnirda jamoangiz g'olib bo'ldi!" : "siz turnir g'olibisiz!";
        }
        if (!advanced) return "keyingi bosqichga raqib tomon chiqdi";
        return team ? "jamoangiz keyingi bosqichga chiqdi" : "siz keyingi bosqichga chiqdingiz";
    }
}
