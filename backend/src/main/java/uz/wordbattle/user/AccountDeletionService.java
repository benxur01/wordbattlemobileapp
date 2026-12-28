package uz.wordbattle.user;

import java.time.Instant;
import java.util.function.Consumer;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;
import uz.wordbattle.admin.AdminSecondFactors;
import uz.wordbattle.auth.AuthRecoveryCodeRepository;
import uz.wordbattle.common.ApiException;
import uz.wordbattle.common.RetriedTransactions;
import uz.wordbattle.friend.FriendRequestRepository;
import uz.wordbattle.friend.FriendshipRepository;
import uz.wordbattle.moderation.PaceService;
import uz.wordbattle.moderation.UserBlockRepository;
import uz.wordbattle.rating.RatingHistoryRepository;

/**
 * Deletes a player's account, which the store this app ships through requires
 * to be reachable from inside the app.
 *
 * <p>Everything that belongs to the player alone is deleted outright:
 * friendships, pending requests, blocks in either direction, their
 * learned-word list, their rating chart, what was noted about the pace of their
 * answers, an administrator's second factor. Reports they filed or that were
 * filed about them stay: those are the moderation record, and point at the shell.
 * The {@code users} row itself is kept but stripped of every identifying field
 * — other players' match history points at it, and erasing their record of a
 * duel they played is not this player's to do. What remains is an anonymous
 * shell: no Google identity, no nickname, no name, no city.
 *
 * <p>Releasing the Google subject matters: it means signing in again starts a
 * genuinely new account rather than resurrecting this one.
 */
@Service
public class AccountDeletionService {

    private static final Logger log = LoggerFactory.getLogger(AccountDeletionService.class);

    /** Broken by the socket layer, which the user package must not depend on. */
    public interface SessionEnder {
        void endSessionOf(long userId);
    }

    /**
     * Gives up the places that are being kept for an account nobody can play
     * from any more. Broken by the tournaments, for the same reason. Called once
     * the account is gone, and never fails the caller: a seat left over is no
     * reason to keep an account.
     */
    public interface SeatReleaser {
        void releaseSeatsOf(long userId);
    }

    private final UserRepository users;
    private final FriendshipRepository friendships;
    private final FriendRequestRepository friendRequests;
    private final UserBlockRepository userBlocks;
    private final UserWordRepository userWords;
    private final FavoriteWordRepository favoriteWords;
    private final RatingHistoryRepository ratingHistory;
    private final AuthRecoveryCodeRepository recoveryCodes;
    private final PaceService pace;
    private final AdminSecondFactors secondFactors;
    private final SessionEnder sessionEnder;
    private final SeatReleaser seatReleaser;
    private final RetriedTransactions transactions;

    public AccountDeletionService(
            UserRepository users,
            FriendshipRepository friendships,
            FriendRequestRepository friendRequests,
            UserBlockRepository userBlocks,
            UserWordRepository userWords,
            FavoriteWordRepository favoriteWords,
            RatingHistoryRepository ratingHistory,
            AuthRecoveryCodeRepository recoveryCodes,
            PaceService pace,
            AdminSecondFactors secondFactors,
            SessionEnder sessionEnder,
            SeatReleaser seatReleaser,
            RetriedTransactions transactions) {
        this.users = users;
        this.friendships = friendships;
        this.friendRequests = friendRequests;
        this.userBlocks = userBlocks;
        this.userWords = userWords;
        this.favoriteWords = favoriteWords;
        this.ratingHistory = ratingHistory;
        this.recoveryCodes = recoveryCodes;
        this.pace = pace;
        this.secondFactors = secondFactors;
        this.sessionEnder = sessionEnder;
        this.seatReleaser = seatReleaser;
        this.transactions = transactions;
    }

    /**
     * Erases the account, trying again if the database refuses the write.
     *
     * <p>The {@code users} row is versioned, and a settlement racing this one
     * for it is refused at commit — which used to come back to the player as a
     * raw failure, on the one screen the store insists must work. The wait in
     * {@code DuelService.forfeitAndAwaitSettlement} makes that rare rather than
     * impossible: it gives up after five seconds and lets the deletion go ahead,
     * so a slow settlement can still commit in the gap between this reading the
     * row and writing it back. Nor is that row all there is to lose: the erasing
     * goes through a dozen tables, and somebody else's block or friend request
     * going through the same rows in another order can end in a deadlock.
     *
     * <p>Replaying the whole transaction is both safe and the right amount:
     * every step of it is written to be repeatable, and a settlement that landed
     * between the attempts has its rating-history row swept up by the next one
     * rather than surviving the deletion. See {@link RetriedTransactions}. When
     * every attempt has been refused the account is left whole and the player is
     * told to try again.
     */
    public void delete(Long userId) {
        // Asked for again, an account already gone is the answer the player wanted.
        delete(userId, account -> {}, () -> {});
    }

    /**
     * The same deletion on somebody else's word: an administrator's, for a
     * player who asked for it without the app. Both halves of what is added
     * belong to the transaction that erases the account, and may run more than
     * once, as it may.
     *
     * @param permit is shown the account while it is still whole, and throws to
     *     leave it that way. One already deleted is shown to it as well.
     * @param record writes down that the account was erased, and commits with
     *     it or not at all. Not called when there was nothing left to erase.
     */
    public void delete(Long userId, Consumer<User> permit, Runnable record) {
        // Out of any duel and off the socket before the row is so much as read:
        // a live session holding a now-anonymous account has nothing sensible
        // to render, and ending a duel writes its result from another thread.
        // Reading the player first would mean deleting rows that settlement was
        // still creating, and writing back over a rating it had already moved.
        sessionEnder.endSessionOf(userId);
        transactions.run("Deleting account " + userId, () -> erase(userId, permit, record));
        // Last, because the tournaments read from the row whether there is still
        // somebody to wait for.
        seatReleaser.releaseSeatsOf(userId);
    }

    private void erase(Long userId, Consumer<User> permit, Runnable record) {
        User user = users.findById(userId)
                .orElseThrow(() -> ApiException.notFound("user_not_found", "Foydalanuvchi topilmadi"));
        permit.accept(user);
        if (user.isDeleted()) return;

        friendships.deleteByUserId(userId);
        friendships.deleteByFriendId(userId);
        friendRequests.deleteByFromUserIdOrToUserId(userId, userId);
        userBlocks.deleteByBlockerIdOrBlockedId(userId, userId);
        userWords.deleteByUserId(userId);
        favoriteWords.deleteByUserId(userId);
        ratingHistory.deleteByUserId(userId);
        recoveryCodes.deleteByUserId(userId);
        pace.forget(userId);
        secondFactors.forget(userId);

        user.anonymise(Instant.now());
        users.saveAndFlush(user);
        // After the row, so that of two deletions at once the second waits for
        // it here rather than at a log entry both of them have already made.
        record.run();
        log.info("Account {} deleted", userId);
    }
}
