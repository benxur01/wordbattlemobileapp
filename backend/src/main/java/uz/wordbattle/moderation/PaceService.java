package uz.wordbattle.moderation;

import java.time.Instant;
import java.util.Collection;
import java.util.List;
import java.util.Optional;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.data.domain.PageRequest;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import uz.wordbattle.admin.AdminAuditService;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.config.AppProperties.Protection.PaceLimits;
import uz.wordbattle.match.DuelSession.ChainWord;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserRepository;

/**
 * Players who let a program play for them, as far as the clock can tell. Rated
 * duels against people are looked at once they are over, and those in which
 * somebody answered at a {@link Pace} no person keeps are noted down. Whoever has
 * several, and enough of them among all they played, is on a list the
 * administrators see.
 *
 * <p>And that is all it does. No rating moves, nobody is banned and the player is
 * told nothing: it can be wrong, and only somebody who has looked at the duels
 * can say. A program that takes its time as people do is not noticed at all.
 */
@Service
public class PaceService {

    private static final Logger log = LoggerFactory.getLogger(PaceService.class);

    /** Of the list. Each player on it is counted by a query of their own. */
    private static final int MOST_PLAYERS = 100;

    private final PaceSignRepository signs;
    private final PaceReviewRepository reviews;
    private final UserRepository users;
    private final AdminAuditService audit;
    private final PaceLimits limits;

    public PaceService(
            PaceSignRepository signs,
            PaceReviewRepository reviews,
            UserRepository users,
            AdminAuditService audit,
            AppProperties props) {
        this.signs = signs;
        this.reviews = reviews;
        this.users = users;
        this.audit = audit;
        this.limits = props.protection().pace();
    }

    /**
     * One player on the list.
     *
     * @param judgedDuels their rated duels in the same time that were long enough
     *     to judge, the {@code signs} among them
     */
    public record Suspect(User player, long judgedDuels, List<PaceSign> signs) {}

    // ------------------------------------------------------------- noting down

    /** A settled 1v1 duel. {@code matchId} is null when it was not written down, and then neither is this. */
    public void look(Long matchId, Collection<Long> players, List<ChainWord> chain) {
        if (matchId != null) look(matchId, null, players, chain);
    }

    public void lookAtTeams(Long teamMatchId, Collection<Long> players, List<ChainWord> chain) {
        if (teamMatchId != null) look(null, teamMatchId, players, chain);
    }

    /**
     * Never throws: the duel is over and its players have their result, and this
     * is nothing to them. The database is not asked for anything unless there is
     * something to write.
     */
    private void look(Long matchId, Long teamMatchId, Collection<Long> players, List<ChainWord> chain) {
        if (limits.minDuels() <= 0) return;
        for (long playerId : players) {
            try {
                Pace.of(answersOf(playerId, chain), limits)
                        .filter(Pace::suspicious)
                        .filter(pace -> users.findById(playerId).filter(user -> !user.isDeleted()).isPresent())
                        .ifPresent(pace ->
                                signs.save(new PaceSign(playerId, matchId, teamMatchId, Instant.now(), pace)));
            } catch (RuntimeException e) {
                log.error("The pace of duel {} could not be looked at", matchId == null ? teamMatchId : matchId, e);
            }
        }
    }

    private static List<Pace.Answer> answersOf(long playerId, List<ChainWord> chain) {
        return chain.stream()
                .filter(word -> word.playerId() == playerId)
                .map(word -> new Pace.Answer(word.word().length(), word.spentMs()))
                .toList();
    }

    // ------------------------------------------------------------ the list

    public PaceLimits limits() {
        return limits;
    }

    /** Everybody an administrator should look at, whoever gave the last reason first. */
    @Transactional(readOnly = true)
    public List<Suspect> suspects() {
        if (limits.minDuels() <= 0) return List.of();
        Instant since = Instant.now().minus(limits.window());
        return signs.findPlayersWithAtLeast(limits.minDuels(), since, PageRequest.of(0, MOST_PLAYERS)).stream()
                .map(userId -> suspect(userId, since))
                .flatMap(Optional::stream)
                .toList();
    }

    private Optional<Suspect> suspect(long userId, Instant since) {
        // Both halves of the share are counted from the same moment, or a player
        // who was looked at yesterday would be measured against the whole month.
        Instant after = reviews.findById(userId)
                .map(PaceReview::getReviewedAt)
                .filter(reviewed -> reviewed.isAfter(since))
                .orElse(since);
        List<PaceSign> noticed = signs.findByUserIdAndPlayedAtAfterOrderByPlayedAtDesc(userId, after);
        long judged = signs.countJudgedDuels(userId, after, limits.minWords())
                + signs.countJudgedTeamDuels(userId, after, limits.minWords());
        if (noticed.size() < limits.minDuels() || noticed.size() < limits.minShare() * judged) return Optional.empty();
        return users.findById(userId).filter(user -> !user.isDeleted()).map(user -> new Suspect(user, judged, noticed));
    }

    /**
     * An administrator has looked, whatever they made of it. The player leaves the
     * list and comes back only for duels played after this. Said of somebody who is
     * not on it, it changes nothing and records nothing.
     */
    @Transactional
    public void review(long adminId, long userId) {
        Suspect suspect = suspect(userId, Instant.now().minus(limits.window())).orElse(null);
        if (suspect == null) return;
        reviews.save(new PaceReview(userId, adminId, Instant.now()));
        audit.record(
                adminId,
                AdminAuditService.PACE_REVIEW,
                userId,
                suspect.signs().size() + "/" + suspect.judgedDuels() + " jang");
        log.info("Admin {} looked at the pace of player {}", adminId, userId);
    }

    // ------------------------------------------------------------- forgetting

    /** For an account that is being deleted. Joins the transaction that does it. */
    @Transactional
    public void forget(long userId) {
        signs.deleteByUserId(userId);
        reviews.deleteByUserId(userId);
    }

    @Scheduled(fixedDelay = 60 * 60 * 1000L)
    @Transactional
    public void forgetOld() {
        Instant before = Instant.now().minus(limits.window());
        signs.deleteOlderThan(before);
        reviews.deleteOlderThan(before);
    }
}
