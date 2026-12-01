package uz.wordbattle.match;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.List;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.test.util.ReflectionTestUtils;
import uz.wordbattle.common.ApiException;
import uz.wordbattle.match.MatchEntity.EndReason;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserService;

class HeadToHeadServiceTest {

    private MatchRepository matches;
    private UserService users;
    private HeadToHeadService service;

    @BeforeEach
    void setUp() {
        matches = mock(MatchRepository.class);
        users = mock(UserService.class);
        service = new HeadToHeadService(matches, users);
    }

    @Test
    void rejectsSelfHeadToHeadLookup() {
        assertThatThrownBy(() -> service.between(7L, 7L, 10))
                .isInstanceOf(ApiException.class)
                .hasMessageContaining("O'zingiz");
        assertThatThrownBy(() -> service.between(7L, null, 10))
                .isInstanceOf(ApiException.class);
        verify(matches, never()).countHeadToHeadTotal(any(), any());
    }

    @Test
    void returnsZeroSummaryWhenPlayersHaveNeverDuelled() {
        User friend = User.withoutProvider("Aziza");
        ReflectionTestUtils.setField(friend, "id", 12L);
        friend.setNickname("aziza_m");
        when(users.require(12L)).thenReturn(friend);
        when(matches.countHeadToHeadTotal(7L, 12L)).thenReturn(0L);

        var dto = service.between(7L, 12L, 10);

        assertThat(dto.opponent().id()).isEqualTo(12L);
        assertThat(dto.totalMatches()).isZero();
        assertThat(dto.wins()).isZero();
        assertThat(dto.losses()).isZero();
        assertThat(dto.myStreak()).isZero();
        assertThat(dto.opponentStreak()).isZero();
        assertThat(dto.bestChain()).isZero();
        assertThat(dto.recentMatches()).isEmpty();
        verify(matches, never()).findHeadToHead(any(), any(), any());
    }

    @Test
    void computesCountsConsecutiveStreakAndClampsRecentMatches() {
        User friend = User.withoutProvider("Diyor");
        ReflectionTestUtils.setField(friend, "id", 21L);
        friend.setNickname("diyor_k");
        when(users.require(21L)).thenReturn(friend);

        Instant now = Instant.now();
        MatchEntity m1 = match(101L, 7L, 21L, 7L, 16, now.minus(1, ChronoUnit.HOURS));
        MatchEntity m2 = match(102L, 21L, 7L, 7L, 12, now.minus(3, ChronoUnit.HOURS));
        MatchEntity m3 = match(103L, 7L, 21L, 21L, 19, now.minus(1, ChronoUnit.DAYS));

        when(matches.countHeadToHeadTotal(7L, 21L)).thenReturn(3L);
        when(matches.countHeadToHeadWins(7L, 21L, 7L)).thenReturn(2L);
        when(matches.countHeadToHeadWins(7L, 21L, 21L)).thenReturn(1L);
        when(matches.findHeadToHeadMaxChain(7L, 21L)).thenReturn(19);
        when(matches.findHeadToHead(eq(7L), eq(21L), any())).thenReturn(List.of(m1, m2, m3));

        var dto = service.between(7L, 21L, 2);

        assertThat(dto.totalMatches()).isEqualTo(3L);
        assertThat(dto.wins()).isEqualTo(2L);
        assertThat(dto.losses()).isEqualTo(1L);
        assertThat(dto.myStreak()).isEqualTo(2);
        assertThat(dto.opponentStreak()).isZero();
        assertThat(dto.bestChain()).isEqualTo(19);
        assertThat(dto.recentMatches()).hasSize(2);
        assertThat(dto.recentMatches().get(0).won()).isTrue();
        assertThat(dto.recentMatches().get(1).won()).isTrue();
    }

    private static MatchEntity match(
            Long id, Long p1, Long p2, Long winnerId, int chainLength, Instant finishedAt) {
        MatchEntity m = new MatchEntity(p1, p2, false, finishedAt.minusSeconds(120));
        ReflectionTestUtils.setField(m, "id", id);
        m.setWinnerId(winnerId);
        m.setEndReason(EndReason.WORDS_LIMIT);
        m.setChainLength(chainLength);
        m.setPlayerOneRatingBefore(1300);
        m.setPlayerOneRatingAfter(winnerId.equals(p1) ? 1316 : 1284);
        m.setPlayerTwoRatingBefore(1300.0);
        m.setPlayerTwoRatingAfter(winnerId.equals(p2) ? 1316.0 : 1284.0);
        m.setFinishedAt(finishedAt);
        return m;
    }
}
