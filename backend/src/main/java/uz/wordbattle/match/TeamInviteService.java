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
 * Teaming up for 2v2 — the friend-only "form a team" step that has to happen
 * before {@link TeamMatchmakingService} will queue anyone. Structured exactly
 * like {@link InviteService}: an in-memory invite keyed by a random id, the
 * same timeout, the same validation-at-every-step discipline, the same
 * friends-only gate. The one thing this does differently on acceptance is
 * form a {@link TeamService.Team} instead of starting a duel outright — a
 * formed team still has to be taken to {@code team.queue.join} before either
 * member plays anything.
 */
@Service
public class TeamInviteService {

    public record TeamInvite(String id, long fromUserId, long toUserId, Instant createdAt) {}

    private final Map<String, TeamInvite> invites = new ConcurrentHashMap<>();
    private final RecentRefusals refusals;

    private final AppProperties props;
    private final SocketRegistry sockets;
    private final UserService users;
    private final FriendService friends;
    private final LiveDuels live;
    private final TeamService teams;
    private final BlockService blocks;

    public TeamInviteService(
            AppProperties props,
            SocketRegistry sockets,
            UserService users,
            FriendService friends,
            LiveDuels live,
            TeamService teams,
            BlockService blocks) {
        this.props = props;
        this.sockets = sockets;
        this.users = users;
        this.friends = friends;
        this.live = live;
        this.teams = teams;
        this.blocks = blocks;
        this.refusals = new RecentRefusals(props.protection().play().pauseAfterRefusal());
    }

    public void send(long fromUserId, long toUserId) {
        if (fromUserId == toUserId) {
            sockets.sendError(fromUserId, "self_invite", "O'zingizni chaqira olmaysiz");
            return;
        }
        // Ahead of the friendship check for the reason InviteService.send
        // gives.
        if (blocks.blockedEitherWay(fromUserId, toUserId)) {
            sockets.sendError(fromUserId, "blocked", "Bu o'yinchini jamoaga taklif qilib bo'lmaydi");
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
        if (teams.teamOf(fromUserId).isPresent()) {
            sockets.sendError(fromUserId, "already_teamed", "Sizda allaqachon jamoa bor");
            return;
        }
        if (teams.teamOf(toUserId).isPresent()) {
            sockets.sendError(fromUserId, "opponent_teamed", "Bu o'yinchida allaqachon jamoa bor");
            return;
        }
        if (!sockets.isPresent(toUserId)) {
            sockets.sendError(fromUserId, "opponent_offline", "Raqib oflayn");
            return;
        }

        if (refusals.tooSoon(fromUserId, toUserId)) {
            sockets.sendError(fromUserId, "invite_refused", "Do'stingiz hozirgina rad etdi — birozdan keyin taklif qiling");
            return;
        }

        TeamInvite invite = new TeamInvite(UUID.randomUUID().toString(), fromUserId, toUserId, Instant.now());
        if (!addUnlessWaiting(invite)) {
            sockets.sendError(fromUserId, "invite_pending", "Taklif allaqachon yuborilgan — javobini kuting");
            return;
        }

        UserDto from = UserDto.of(users.require(fromUserId));
        UserDto to = UserDto.of(users.require(toUserId));
        int expiresIn = props.duel().inviteTimeoutSeconds();

        // Same ordering as InviteService.send, and for the same reason: the
        // sender's own "waiting for X" screen opens on team_invite.sent, and a
        // recipient who answers in the same instant must not have their
        // answer delivered before that frame was ever written.
        sockets.send(fromUserId, "team_invite.sent", Map.of(
                "inviteId", invite.id(),
                "to", to,
                "expiresInSeconds", expiresIn));
        sockets.send(toUserId, "team_invite.incoming", Map.of(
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
    private synchronized boolean addUnlessWaiting(TeamInvite invite) {
        for (TeamInvite waiting : invites.values()) {
            if (waiting.fromUserId() == invite.fromUserId() && waiting.toUserId() == invite.toUserId()) return false;
        }
        invites.put(invite.id(), invite);
        return true;
    }

    /**
     * Both sides are re-checked here, not just at {@link #send} — see {@code
     * InviteService.accept} for why an invite sitting out its whole timeout
     * cannot trust what was true when it was sent.
     */
    public void accept(long userId, String inviteId) {
        // A frame need not say which: this map takes no null, and threw.
        TeamInvite invite = inviteId == null ? null : invites.get(inviteId);
        if (invite == null || invite.toUserId() != userId) {
            if (invite != null) invites.remove(inviteId);
            sockets.sendError(userId, "invite_gone", "Chaqiruv topilmadi yoki eskirgan");
            return;
        }
        if (teams.teamOf(userId).isPresent()) {
            invites.remove(inviteId);
            sockets.sendError(userId, "already_teamed", "Sizda allaqachon jamoa bor");
            return;
        }
        if (blocks.blockedEitherWay(userId, invite.fromUserId())) {
            invites.remove(inviteId);
            sockets.sendError(userId, "blocked", "Bu o'yinchi bilan jamoa tuzib bo'lmaydi");
            sockets.send(invite.fromUserId(), "team_invite.expired", Map.of("inviteId", inviteId));
            return;
        }
        if (live.isBusy(userId)) {
            invites.remove(inviteId);
            sockets.sendError(userId, "already_in_duel", "Siz allaqachon jangdasiz");
            return;
        }
        if (teams.teamOf(invite.fromUserId()).isPresent() || live.isBusy(invite.fromUserId())) {
            invites.remove(inviteId);
            sockets.sendError(userId, "opponent_busy", "Chaqiruvchi band");
            sockets.send(invite.fromUserId(), "team_invite.expired", Map.of("inviteId", inviteId));
            return;
        }
        if (!sockets.isConnected(invite.fromUserId())) {
            invites.remove(inviteId);
            sockets.sendError(userId, "opponent_offline", "Chaqiruvchi oflayn");
            return;
        }
        invites.remove(inviteId);

        TeamService.Team team = teams.form(invite.fromUserId(), userId);
        UserDto from = UserDto.of(users.require(invite.fromUserId()));
        UserDto to = UserDto.of(users.require(userId));
        sockets.send(invite.fromUserId(), "team.formed", Map.of("teamId", team.id(), "partner", to));
        sockets.send(userId, "team.formed", Map.of("teamId", team.id(), "partner", from));
    }

    public void decline(long userId, String inviteId) {
        TeamInvite invite = inviteId == null ? null : invites.get(inviteId);
        if (invite == null || (invite.fromUserId() != userId && invite.toUserId() != userId)) return;
        invites.remove(inviteId);
        // Taking back an invite of one's own refuses nobody.
        if (invite.toUserId() == userId) refusals.turnedDown(invite.fromUserId(), userId);
        long other = invite.fromUserId() == userId ? invite.toUserId() : invite.fromUserId();
        sockets.send(other, "team_invite.declined", Map.of("inviteId", inviteId));
    }

    /** Cancels every team invite the player is part of (used on disconnect). */
    public void cancelAllFor(long userId) {
        invites.values().removeIf(invite -> {
            if (invite.fromUserId() != userId && invite.toUserId() != userId) return false;
            long other = invite.fromUserId() == userId ? invite.toUserId() : invite.fromUserId();
            sockets.send(other, "team_invite.expired", Map.of("inviteId", invite.id()));
            return true;
        });
    }

    @Scheduled(fixedDelay = 1000)
    public void expireOldInvites() {
        refusals.forgetOld();
        Instant deadline = Instant.now().minusSeconds(props.duel().inviteTimeoutSeconds());
        invites.values().removeIf(invite -> {
            if (invite.createdAt().isAfter(deadline)) return false;
            sockets.send(invite.toUserId(), "team_invite.expired", Map.of("inviteId", invite.id()));
            sockets.send(invite.fromUserId(), "team_invite.expired", Map.of("inviteId", invite.id()));
            return true;
        });
    }
}
