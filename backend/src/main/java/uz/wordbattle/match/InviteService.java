package uz.wordbattle.match;

import java.time.Instant;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.friend.FriendService;
import uz.wordbattle.moderation.BlockService;
import uz.wordbattle.user.UserDto;
import uz.wordbattle.user.UserService;
import uz.wordbattle.ws.SocketRegistry;

/**
 * Direct "Jang" challenges between friends — the invite / incoming-challenge
 * screens. An invite dies on its own after the configured timeout, which is
 * what the receiving screen counts down.
 */
@Service
public class InviteService {

    public record Invite(String id, long fromUserId, long toUserId, Instant createdAt) {}

    private final Map<String, Invite> invites = new ConcurrentHashMap<>();
    private final RecentRefusals refusals;

    private final AppProperties props;
    private final SocketRegistry sockets;
    private final UserService users;
    private final FriendService friends;
    private final DuelService duels;
    private final LiveDuels live;
    private final MatchmakingService matchmaking;
    private final BlockService blocks;

    public InviteService(
            AppProperties props,
            SocketRegistry sockets,
            UserService users,
            FriendService friends,
            DuelService duels,
            LiveDuels live,
            MatchmakingService matchmaking,
            BlockService blocks) {
        this.props = props;
        this.sockets = sockets;
        this.users = users;
        this.friends = friends;
        this.duels = duels;
        this.live = live;
        this.matchmaking = matchmaking;
        this.blocks = blocks;
        this.refusals = new RecentRefusals(props.protection().play().pauseAfterRefusal());
    }

    public void send(long fromUserId, long toUserId) {
        if (fromUserId == toUserId) {
            sockets.sendError(fromUserId, "self_invite", "O'zingizni chaqira olmaysiz");
            return;
        }
        // Ahead of the friendship check, which a block has already ended, so
        // the refusal names the block rather than a friendship nobody removed
        // by hand.
        if (blocks.blockedEitherWay(fromUserId, toUserId)) {
            sockets.sendError(fromUserId, "blocked", "Bu o'yinchini jangga chaqirib bo'lmaydi");
            return;
        }
        if (!friends.areFriends(fromUserId, toUserId)) {
            sockets.sendError(fromUserId, "not_friends", "Avval do'st bo'lish kerak");
            return;
        }
        if (live.isBusy(fromUserId)) {
            sockets.sendError(fromUserId, "already_in_duel", "Siz allaqachon jangdasiz");
            return;
        }
        if (live.isBusy(toUserId)) {
            sockets.sendError(fromUserId, "opponent_busy", "Raqib hozir jangda");
            return;
        }
        if (!sockets.isPresent(toUserId)) {
            sockets.sendError(fromUserId, "opponent_offline", "Raqib oflayn");
            return;
        }

        if (refusals.tooSoon(fromUserId, toUserId)) {
            sockets.sendError(fromUserId, "invite_refused", "Do'stingiz hozirgina rad etdi — birozdan keyin chaqiring");
            return;
        }

        Invite invite = new Invite(UUID.randomUUID().toString(), fromUserId, toUserId, Instant.now());
        if (!addUnlessWaiting(invite)) {
            sockets.sendError(fromUserId, "invite_pending", "Chaqiruv allaqachon yuborilgan — javobini kuting");
            return;
        }

        UserDto from = UserDto.of(users.require(fromUserId));
        UserDto to = UserDto.of(users.require(toUserId));
        int expiresIn = props.duel().inviteTimeoutSeconds();

        // The challenger is told first, and both lookups happen before either
        // frame goes out. The other way round lost a race live: a client that
        // refused the instant the challenge landed had its "invite.declined"
        // delivered while this thread was still loading the receiver for the
        // frame below, so the challenger heard the answer to an invite it had
        // never been told it had sent. These are two sockets and nothing orders
        // them against each other — but a receiver cannot answer a frame that
        // has not been written yet, and the challenger's own socket keeps the
        // order its frames were written in. The app opens its "waiting for X"
        // screen on invite.sent, which is what the reversal skipped, or left
        // standing with the frame that would have closed it already spent.
        sockets.send(fromUserId, "invite.sent", Map.of(
                "inviteId", invite.id(),
                "to", to,
                "expiresInSeconds", expiresIn));
        sockets.send(toUserId, "invite.incoming", Map.of(
                "inviteId", invite.id(),
                "from", from,
                "expiresInSeconds", expiresIn));
    }

    /**
     * One at a time from the same player to the same friend: an invite is a
     * screen over whatever they were doing, and a script could put up twenty of
     * them a second. Looked for and added in one step, or the twenty would all
     * find nothing there. Two who ask each other at once may.
     */
    private synchronized boolean addUnlessWaiting(Invite invite) {
        for (Invite waiting : invites.values()) {
            if (waiting.fromUserId() == invite.fromUserId() && waiting.toUserId() == invite.toUserId()) return false;
        }
        invites.put(invite.id(), invite);
        return true;
    }

    /**
     * Both sides are re-checked here, not just at {@link #send}: an invite sits
     * around for its whole timeout, and either player can start a duel through
     * matchmaking while it waits. Accepting without looking used to start a
     * second duel for someone already playing — and when the first one ended it
     * cleared the second one's registration, leaving that player on a duel
     * screen whose every word came back "no active duel".
     */
    public void accept(long userId, String inviteId) {
        // A frame need not say which: this map takes no null, and threw.
        Invite invite = inviteId == null ? null : invites.get(inviteId);
        if (invite == null || invite.toUserId() != userId) {
            if (invite != null) invites.remove(inviteId);
            sockets.sendError(userId, "invite_gone", "Chaqiruv topilmadi yoki eskirgan");
            return;
        }
        if (live.isBusy(userId)) {
            sockets.sendError(userId, "already_in_duel", "Siz allaqachon jangdasiz");
            return;
        }
        // A block placed while the invite waited out its timeout.
        if (blocks.blockedEitherWay(userId, invite.fromUserId())) {
            invites.remove(inviteId);
            sockets.sendError(userId, "blocked", "Bu o'yinchi bilan jang boshlab bo'lmaydi");
            sockets.send(invite.fromUserId(), "invite.expired", Map.of("inviteId", inviteId));
            return;
        }
        if (live.isBusy(invite.fromUserId())) {
            invites.remove(inviteId);
            sockets.sendError(userId, "opponent_busy", "Chaqiruvchi boshqa jangga kirib ketdi");
            sockets.send(invite.fromUserId(), "invite.expired", Map.of("inviteId", inviteId));
            return;
        }
        if (!sockets.isConnected(invite.fromUserId())) {
            invites.remove(inviteId);
            sockets.sendError(userId, "opponent_offline", "Chaqiruvchi oflayn");
            return;
        }
        invites.remove(inviteId);
        if (duels.startInvited(invite.fromUserId(), invite.toUserId()) == null) {
            // Refused because one of the two was registered into a duel in the
            // instant between the checks above and the start. Either could be
            // the busy one, so neither is blamed — but somebody has to be told,
            // or whoever is still free waits out a duel that is not coming.
            sockets.sendError(userId, "duel_unavailable", "Jang boshlanmadi, qaytadan urinib ko'ring");
            sockets.send(invite.fromUserId(), "invite.expired", Map.of("inviteId", inviteId));
            return;
        }
        // Either side may have been searching for a random opponent while this
        // invite waited out its timeout, and nothing so far has told the queue
        // that they just found one. A second duel is already impossible —
        // LiveDuels.register refuses it under its own lock — but the abandoned
        // entry keeps counting toward queueSize(), keeps isQueued() lying, and
        // costs pair() a wasted start against some unrelated third player, who
        // is dropped from the queue and requeued for nothing. Leaving here is
        // free; waiting for pair() to notice is not.
        matchmaking.leave(invite.fromUserId());
        matchmaking.leave(invite.toUserId());
    }

    public void decline(long userId, String inviteId) {
        Invite invite = inviteId == null ? null : invites.get(inviteId);
        // Only the two players in an invite may cancel it.
        if (invite == null || (invite.fromUserId() != userId && invite.toUserId() != userId)) return;
        invites.remove(inviteId);
        // Taking back an invite of one's own refuses nobody.
        if (invite.toUserId() == userId) refusals.turnedDown(invite.fromUserId(), userId);
        long other = invite.fromUserId() == userId ? invite.toUserId() : invite.fromUserId();
        sockets.send(other, "invite.declined", Map.of("inviteId", inviteId));
    }

    /** Cancels every invite the player is part of (used on disconnect). */
    public void cancelAllFor(long userId) {
        invites.values().removeIf(invite -> {
            if (invite.fromUserId() != userId && invite.toUserId() != userId) return false;
            long other = invite.fromUserId() == userId ? invite.toUserId() : invite.fromUserId();
            sockets.send(other, "invite.expired", Map.of("inviteId", invite.id()));
            return true;
        });
    }

    @Scheduled(fixedDelay = 1000)
    public void expireOldInvites() {
        refusals.forgetOld();
        Instant deadline = Instant.now().minusSeconds(props.duel().inviteTimeoutSeconds());
        invites.values().removeIf(invite -> {
            if (invite.createdAt().isAfter(deadline)) return false;
            sockets.send(invite.toUserId(), "invite.expired", Map.of("inviteId", invite.id()));
            sockets.send(invite.fromUserId(), "invite.expired", Map.of("inviteId", invite.id()));
            return true;
        });
    }
}
