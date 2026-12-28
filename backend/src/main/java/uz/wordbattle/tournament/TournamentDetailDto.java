package uz.wordbattle.tournament;

import java.time.Instant;
import java.util.List;
import uz.wordbattle.user.UserDto;

/**
 * The whole bracket, exactly as {@code tournament_bracket_screen.dart} draws
 * it. A public or a Global one is readable by any signed-in player, participant
 * or not — the bracket is meant to be watched — and a private one by its own
 * people: see {@code TournamentService#requireVisible}.
 *
 * <p>{@code organizer} is null if that account has since been deleted, or if
 * there never was one — a {@code GLOBAL} tournament has nobody running it. See
 * {@link TournamentInviteDto} for who it can otherwise be. {@code minRating}
 * is set only when {@code kind} is {@code "global"}.
 *
 * <p>Every {@code ...Partner} field below is filled only when {@code format}
 * is {@code "team"}, and is the second member of the team the field beside it
 * names — the pair a bracket screen draws as one seat.
 */
public record TournamentDetailDto(
        Long id,
        String name,
        int size,
        String status,
        int totalRounds,
        List<RoundView> rounds,
        UserDto champion,
        UserDto organizer,
        String visibility,
        String kind,
        Double minRating,
        String format,
        UserDto championPartner) {

    public record RoundView(int round, List<MatchView> matches) {}

    /**
     * {@code playerOne}/{@code playerTwo} are null until an earlier round
     * decides them. {@code deadline} is set only while the match is {@code
     * "ready"} — until when it waits to be played — and {@code walkover} is true
     * for one that was decided without a duel. A {@code "done"} match with no
     * {@code winnerUserId} is a final that nobody was left to win.
     */
    public record MatchView(
            int slot,
            Long id,
            UserDto playerOne,
            UserDto playerTwo,
            Long winnerUserId,
            String status,
            UserDto playerOnePartner,
            UserDto playerTwoPartner,
            Instant deadline,
            boolean walkover) {}
}
