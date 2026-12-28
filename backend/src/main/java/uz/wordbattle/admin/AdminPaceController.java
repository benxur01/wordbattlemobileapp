package uz.wordbattle.admin;

import java.time.Instant;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.stream.Collectors;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.*;
import uz.wordbattle.auth.AuthPrincipal;
import uz.wordbattle.auth.CurrentUser;
import uz.wordbattle.config.AppProperties.Protection.PaceLimits;
import uz.wordbattle.match.MatchEntity;
import uz.wordbattle.match.MatchRepository;
import uz.wordbattle.match.TeamMatchEntity;
import uz.wordbattle.match.TeamMatchRepository;
import uz.wordbattle.moderation.PaceService;
import uz.wordbattle.moderation.PaceService.Suspect;
import uz.wordbattle.moderation.PaceSign;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserRepository;

/**
 * Players whose answers look like a program's, with the figures that say so and
 * the duels they come from — see {@link PaceService}. What is done about one of
 * them is done on the account's own page, as after a report; here they can only be
 * marked as looked at.
 */
@RestController
@RequestMapping("/api/admin/pace")
public class AdminPaceController {

    private final PaceService pace;
    private final MatchRepository matches;
    private final TeamMatchRepository teamMatches;
    private final UserRepository users;

    public AdminPaceController(
            PaceService pace, MatchRepository matches, TeamMatchRepository teamMatches, UserRepository users) {
        this.pace = pace;
        this.matches = matches;
        this.teamMatches = teamMatches;
        this.users = users;
    }

    /** What the figures are held to, for the panel to say so in the same numbers. */
    public record Limits(int machineMsPerLetter, int steadySpreadPercent, long windowDays) {}

    /** {@code id} is of {@code matches}, or of {@code team_matches} when {@code team}. */
    public record DuelRow(
            Long id,
            boolean team,
            List<String> others,
            Instant playedAt,
            int words,
            int fastWords,
            int msPerLetter,
            int averageMs,
            int spreadPercent,
            boolean fast,
            boolean steady) {}

    /** {@code judgedDuels} is how many rated ones there were to notice something in, the {@code duels} among them. */
    public record PlayerRow(
            Long userId, String nickname, int rating, boolean banned, long judgedDuels, List<DuelRow> duels) {}

    public record PaceList(Limits limits, List<PlayerRow> players) {}

    @GetMapping
    public PaceList list() {
        PaceLimits limits = pace.limits();
        List<Suspect> suspects = pace.suspects();
        Map<PaceSign, List<Long>> others = othersIn(suspects);
        Map<Long, String> names = users.findAllById(
                        others.values().stream().flatMap(List::stream).collect(Collectors.toSet()))
                .stream()
                .collect(Collectors.toMap(User::getId, AdminController::nameOf));
        return new PaceList(
                new Limits(
                        limits.machineMsPerLetter(),
                        (int) Math.round(limits.steadySpread() * 100),
                        limits.window().toDays()),
                suspects.stream().map(suspect -> row(suspect, others, names)).toList());
    }

    @PostMapping("/{userId}/review")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void review(@CurrentUser AuthPrincipal principal, @PathVariable("userId") long userId) {
        pace.review(principal.userId(), userId);
    }

    private static PlayerRow row(Suspect suspect, Map<PaceSign, List<Long>> others, Map<Long, String> names) {
        User player = suspect.player();
        return new PlayerRow(
                player.getId(),
                AdminController.nameOf(player),
                (int) Math.round(player.getRating()),
                player.isBanned(),
                suspect.judgedDuels(),
                suspect.signs().stream()
                        .map(sign -> new DuelRow(
                                sign.getTeamMatchId() == null ? sign.getMatchId() : sign.getTeamMatchId(),
                                sign.getTeamMatchId() != null,
                                others.get(sign).stream().map(id -> names.getOrDefault(id, "#" + id)).toList(),
                                sign.getPlayedAt(),
                                sign.getWords(),
                                sign.getFastWords(),
                                sign.getMsPerLetter(),
                                sign.getAverageMs(),
                                sign.getSpreadPercent(),
                                sign.isFast(),
                                sign.isSteady()))
                        .toList());
    }

    /** Whom each duel was played with, read in one query for all the 1v1 ones and one for the 2v2. */
    private Map<PaceSign, List<Long>> othersIn(List<Suspect> suspects) {
        List<PaceSign> signs = suspects.stream().flatMap(suspect -> suspect.signs().stream()).toList();
        Map<Long, MatchEntity> solo = matches.findAllById(idsOf(signs, false)).stream()
                .collect(Collectors.toMap(MatchEntity::getId, match -> match));
        Map<Long, TeamMatchEntity> team = teamMatches.findAllById(idsOf(signs, true)).stream()
                .collect(Collectors.toMap(TeamMatchEntity::getId, match -> match));

        Map<PaceSign, List<Long>> others = new HashMap<>();
        for (PaceSign sign : signs) {
            List<Long> players = new ArrayList<>();
            if (sign.getTeamMatchId() == null) {
                MatchEntity match = solo.get(sign.getMatchId());
                players.add(match.getPlayerOneId());
                // Nobody, if they deleted the account while the duel was being settled.
                if (match.getPlayerTwoId() != null) players.add(match.getPlayerTwoId());
            } else {
                TeamMatchEntity match = team.get(sign.getTeamMatchId());
                players.addAll(List.of(
                        match.getTeamAMemberOneId(), match.getTeamAMemberTwoId(),
                        match.getTeamBMemberOneId(), match.getTeamBMemberTwoId()));
            }
            players.remove(sign.getUserId());
            others.put(sign, players);
        }
        return others;
    }

    private static Set<Long> idsOf(List<PaceSign> signs, boolean team) {
        return signs.stream()
                .map(team ? PaceSign::getTeamMatchId : PaceSign::getMatchId)
                .filter(id -> id != null)
                .collect(Collectors.toSet());
    }
}
