package uz.wordbattle.match;

import java.util.List;
import java.util.Map;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import uz.wordbattle.common.ApiException;
import uz.wordbattle.user.UserDto;
import uz.wordbattle.user.UserService;

/**
 * Computes lifetime head-to-head scorelines, current win streaks, and recent
 * match history between two human players.
 */
@Service
public class HeadToHeadService {

    static final int DEFAULT_RECENT_LIMIT = 10;
    static final int MAX_RECENT_LIMIT = 20;
    static final int STREAK_WINDOW = 50;

    private final MatchRepository matches;
    private final UserService users;

    public HeadToHeadService(MatchRepository matches, UserService users) {
        this.matches = matches;
        this.users = users;
    }

    public record HeadToHeadDto(
            UserDto opponent,
            long totalMatches,
            long wins,
            long losses,
            int myStreak,
            int opponentStreak,
            int bestChain,
            List<MatchController.MatchSummary> recentMatches) {}

    public HeadToHeadDto between(Long me, Long opponentId, int limit) {
        if (opponentId == null || opponentId.equals(me)) {
            throw ApiException.badRequest(
                    "self_head_to_head", "O'zingiz bilan o'zaro statistika mavjud emas");
        }

        UserDto opponent = UserDto.of(users.require(opponentId));
        long total = matches.countHeadToHeadTotal(me, opponentId);
        if (total == 0) {
            return new HeadToHeadDto(opponent, 0, 0, 0, 0, 0, 0, List.of());
        }

        int safeLimit = Math.max(1, Math.min(limit, MAX_RECENT_LIMIT));
        int fetchSize = Math.max(safeLimit, STREAK_WINDOW);
        long wins = matches.countHeadToHeadWins(me, opponentId, me);
        long losses = matches.countHeadToHeadWins(me, opponentId, opponentId);
        int bestChain = matches.findHeadToHeadMaxChain(me, opponentId);
        List<MatchEntity> latest =
                matches.findHeadToHead(me, opponentId, PageRequest.of(0, fetchSize));

        int myStreak = consecutiveWins(latest, me);
        int opponentStreak = myStreak > 0 ? 0 : consecutiveWins(latest, opponentId);
        Map<Long, UserDto> known = Map.of(opponentId, opponent);
        List<MatchController.MatchSummary> recent = latest.stream()
                .limit(safeLimit)
                .map(match -> MatchController.summarise(match, me, known))
                .toList();

        return new HeadToHeadDto(
                opponent, total, wins, losses, myStreak, opponentStreak, bestChain, recent);
    }

    private int consecutiveWins(List<MatchEntity> newestFirst, Long playerId) {
        int streak = 0;
        for (MatchEntity match : newestFirst) {
            if (!playerId.equals(match.getWinnerId())) {
                break;
            }
            streak++;
        }
        return streak;
    }
}
