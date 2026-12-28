package uz.wordbattle.ws;

import java.io.IOException;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.lang.NonNull;
import org.springframework.stereotype.Component;
import org.springframework.web.socket.CloseStatus;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;
import org.springframework.web.socket.handler.TextWebSocketHandler;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;
import tools.jackson.databind.node.MissingNode;
import uz.wordbattle.auth.JwtService;
import uz.wordbattle.common.ApiException;
import uz.wordbattle.common.RepeatedFailures;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.friend.FriendService;
import uz.wordbattle.friend.PresenceService;
import uz.wordbattle.match.DuelService;
import uz.wordbattle.match.DuelSession;
import uz.wordbattle.match.InviteService;
import uz.wordbattle.match.MatchmakingService;
import uz.wordbattle.match.TeamDuelService;
import uz.wordbattle.match.TeamDuelSession;
import uz.wordbattle.match.TeamInviteService;
import uz.wordbattle.match.TeamMatchmakingService;
import uz.wordbattle.match.TeamService;
import uz.wordbattle.protection.JsonInput;
import uz.wordbattle.protection.PlayLimits;
import uz.wordbattle.tournament.TournamentService;
import uz.wordbattle.user.UserDto;
import uz.wordbattle.user.UserService;

/**
 * The single realtime endpoint. Frames are {@code {"type": ..., "payload": ...}}
 * — see the protocol table in the README.
 */
@Component
public class GameSocketHandler extends TextWebSocketHandler {

    private static final Logger log = LoggerFactory.getLogger(GameSocketHandler.class);

    /** Where a connection keeps the time it was last heard from — see {@link #afterConnectionClosed}. */
    private static final String HEARD_AT = "heardAt";

    /** The longest frame there is: a chat line, four bytes to a character, with room to spare. */
    private static final int MAX_FRAME = 8 * 1024;

    /** What of an unknown frame's type is worth repeating to whoever sent it. */
    private static final int MAX_ECHO = 32;

    /** Frames that ask for a game. Any of them can end in a duel, and a duel is written down. */
    private static final Set<String> ASKS_FOR_A_GAME =
            Set.of("queue.join", "queue.bot", "invite.send", "team_invite.send", "team.queue.join");

    private final ObjectMapper mapper;
    private final JwtService jwt;
    private final SocketRegistry sockets;
    private final FrameRateLimiter rateLimiter;
    private final MatchmakingService matchmaking;
    private final DuelService duels;
    private final InviteService invites;
    private final PresenceService presence;
    private final UserService users;
    private final FriendService friends;
    private final AppProperties props;
    private final TournamentService tournaments;
    private final TeamInviteService teamInvites;
    private final TeamMatchmakingService teamMatchmaking;
    private final TeamDuelService teamDuels;
    private final TeamService teams;
    private final PlayLimits limits;
    private final RepeatedFailures failures;

    public GameSocketHandler(
            ObjectMapper mapper,
            JwtService jwt,
            SocketRegistry sockets,
            FrameRateLimiter rateLimiter,
            MatchmakingService matchmaking,
            DuelService duels,
            InviteService invites,
            PresenceService presence,
            UserService users,
            FriendService friends,
            AppProperties props,
            TournamentService tournaments,
            TeamInviteService teamInvites,
            TeamMatchmakingService teamMatchmaking,
            TeamDuelService teamDuels,
            TeamService teams,
            PlayLimits limits,
            RepeatedFailures failures) {
        this.mapper = mapper;
        this.jwt = jwt;
        this.sockets = sockets;
        this.rateLimiter = rateLimiter;
        this.matchmaking = matchmaking;
        this.duels = duels;
        this.invites = invites;
        this.presence = presence;
        this.users = users;
        this.friends = friends;
        this.props = props;
        this.tournaments = tournaments;
        this.teamInvites = teamInvites;
        this.teamMatchmaking = teamMatchmaking;
        this.teamDuels = teamDuels;
        this.teams = teams;
        this.limits = limits;
        this.failures = failures;
    }

    private Long userIdOf(WebSocketSession session) {
        Object value = session.getAttributes().get(HandshakeAuthInterceptor.USER_ID);
        return value instanceof Long id ? id : null;
    }

    /**
     * Nothing may escape from here, or from {@link #handleTextMessage}. Spring
     * closes the session of a handler that throws and writes it down at ERROR
     * along with the address it was opened at — and in a browser that is where
     * the token is.
     */
    @Override
    public void afterConnectionEstablished(@NonNull WebSocketSession session) {
        Long userId = userIdOf(session);
        if (userId == null) return;
        try {
            welcome(session, userId);
        } catch (IOException | RuntimeException e) {
            // An account deleted while its socket was being opened is no failure.
            if (!(e instanceof ApiException)) failures.log(log, "Socket could not be opened", e);
            try {
                session.close(CloseStatus.SERVER_ERROR);
            } catch (IOException ignored) {
                // Gone already.
            }
        }
    }

    private void welcome(WebSocketSession session, Long userId) throws IOException {
        session.setTextMessageSizeLimit(MAX_FRAME);
        session.getAttributes().put(HEARD_AT, Instant.now());

        // Registering is also what puts them online — presence reads the live
        // sockets rather than being told about them separately. Anything they are
        // sent from here on is kept for them, behind the hello further down: a
        // connection always opens with that, and what it says about the player
        // is never older than a frame they have been shown already.
        PlayerSocket socket = sockets.registerUnopened(userId, session);
        // The token is asked about a second time, now that there is a socket to
        // close. A sign-out, a password reset or a ban that committed after the
        // handshake had read the token looked for one before the line above and
        // found nothing, and nothing would ever have looked at this socket again.
        // Registering first is what makes the two meet: whichever of them comes
        // second sees the other.
        if (jwt.userIdFrom((String) session.getAttributes().remove(HandshakeAuthInterceptor.TOKEN)).isEmpty()) {
            log.info("Socket refused: user={} was signed out while it was being opened", userId);
            sockets.unregister(userId, session);
            session.close(CloseStatus.POLICY_VIOLATION);
            return;
        }
        // Back inside the grace window: the drop must not cost them the duel.
        duels.connectionRestored(userId);
        teamDuels.connectionRestored(userId);
        // Read before this connection is written over it: what happened to them
        // since then is what they have not been told.
        Instant lastSeen = users.require(userId).getLastSeenAt();
        users.markSeen(userId);
        log.info("Socket connected: user={} online={}", userId, presence.onlineCount());

        Map<String, Object> hello = new LinkedHashMap<>();
        hello.put("user", UserDto.own(users.require(userId)));
        hello.put("rules", Map.of(
                "turnSeconds", props.duel().turnSeconds(),
                "minWordLength", props.duel().minWordLength(),
                "wordsToWin", props.duel().wordsToWin(),
                "inviteTimeoutSeconds", props.duel().inviteTimeoutSeconds(),
                "ratedDuelsPerPairPerDay", props.rating().ratedDuelsPerPairPerDay()));
        hello.put("onlineCount", presence.onlineCount());
        hello.put("pendingFriendRequests", friends.pendingRequestCount(userId));
        hello.put("state", liveStateOf(userId));
        sockets.open(socket, "hello", hello);

        // A tournament invite or a ready match is a real row, not a 12-second
        // in-memory challenge, so it survives however long this player was
        // disconnected — but nothing pushes it to them until they have a socket
        // to push it down again. This is that push, standing in for the FCM this
        // server does not have (see the README's "Hali yo'q").
        tournaments.sendPendingNoticesTo(userId, lastSeen);

        // Reconnecting mid-duel: hand the player back their live state. If the
        // duel ended while they were away, hand them the result instead — the
        // finish frame went to a socket that was already gone, and without it
        // the app sits on a duel screen that will never move again.
        duels.duelOf(userId).ifPresentOrElse(
                duel -> {
                    presence.battleStarted(userId);
                    duels.sendState(duel, userId);
                },
                () -> duels.sendMissedFinish(userId));
        // Same reconnect handling for a 2v2 duel — a player is never in both
        // at once, so at most one of these two branches ever does anything.
        teamDuels.teamDuelOf(userId).ifPresentOrElse(
                duel -> {
                    presence.battleStarted(userId);
                    teamDuels.sendState(duel, userId);
                },
                () -> teamDuels.sendMissedFinish(userId));
    }

    private LiveState liveStateOf(long userId) {
        // The duels first. One that ends while the rest is being put together
        // has then either been seen here, or its result is found below.
        String duelId = duels.duelOf(userId).map(DuelSession::id).orElse(null);
        String teamDuelId = teamDuels.teamDuelOf(userId).map(TeamDuelSession::id).orElse(null);
        boolean playing = duelId != null || teamDuelId != null;
        return new LiveState(
                duelId,
                teamDuelId,
                teams.teamOf(userId).map(team -> teamView(team, teamDuelId != null)).orElse(null),
                // A search somebody was taken out of by a duel is over, even in
                // the second it takes the queue to notice.
                playing ? null : matchmaking.queuedSince(userId).map(LiveState.Queue::new).orElse(null),
                !playing && (duels.resultFollows(userId) || teamDuels.resultFollows(userId)));
    }

    private LiveState.Team teamView(TeamService.Team team, boolean playing) {
        Instant queuedSince = playing ? null : teamMatchmaking.queuedSince(team.id()).orElse(null);
        return new LiveState.Team(
                team.id(),
                List.of(UserDto.of(users.require(team.memberOne())), UserDto.of(users.require(team.memberTwo()))),
                playing ? LiveState.PLAYING : queuedSince != null ? LiveState.QUEUED : LiveState.FORMED,
                queuedSince);
    }

    @Override
    protected void handleTextMessage(@NonNull WebSocketSession session, @NonNull TextMessage message) {
        Long userId = userIdOf(session);
        if (userId == null) return;
        Instant now = Instant.now();
        session.getAttributes().put(HEARD_AT, now);

        // A device that has been replaced is still connected for the moment it
        // takes to be told so, and no longer speaks for the player. Leaving the
        // board on it, for one, is a forfeit — of the duel they have just gone
        // on with on the other device.
        if (!sockets.isCurrent(userId, session)) return;
        sockets.heardFrom(userId, now);

        if (!rateLimiter.allow(userId)) {
            sockets.sendError(userId, "too_many_frames", "Juda ko'p so'rov — biroz kuting");
            return;
        }

        Envelope envelope;
        try {
            envelope = JsonInput.read(mapper, message.getPayload(), Envelope.class);
        } catch (Exception e) {
            sockets.sendError(userId, "bad_frame", "Xabarni o'qib bo'lmadi");
            return;
        }
        // Which is how JSON writes nothing at all.
        if (envelope == null) {
            sockets.sendError(userId, "bad_frame", "Xabarni o'qib bo'lmadi");
            return;
        }

        String type = envelope.type() == null ? "" : envelope.type();
        // Per-frame traffic at INFO buried everything else in the log.
        if (!"ping".equals(type)) log.debug("Frame from {}: {}", userId, type);
        if (ASKS_FOR_A_GAME.contains(type) && !limits.allowGame(userId)) {
            sockets.sendError(userId, "too_many_games", "Juda tez-tez jang boshlayapsiz — biroz kuting");
            return;
        }
        try {
            switch (type) {
                case "ping" -> {
                    sockets.setAway(userId, flag(envelope, "away"), now);
                    sockets.send(userId, "pong", Map.of());
                }
                case "queue.join" -> matchmaking.join(userId);
                case "queue.leave" -> matchmaking.leave(userId);
                case "queue.bot" -> matchmaking.joinAgainstBot(
                        userId, doubleValue(envelope, "rating"), text(envelope, "theme"));
                case "duel.submit" -> duels.submit(userId, text(envelope, "word"));
                case "duel.forfeit" -> duels.forfeit(userId);
                case "duel.power_up" -> duels.usePowerUp(userId, text(envelope, "type"));
                case "duel.chat" -> duels.sendChat(userId, text(envelope, "text"));
                case "duel.reaction" -> duels.sendReaction(userId, text(envelope, "emoji"));
                case "duel.spectate" -> spectate(userId, longValue(envelope, "userId"));
                case "duel.unspectate" -> {
                    // One frame stops either kind of watch: the client is not
                    // told which engine took its `duel.spectate`, so it cannot
                    // be asked to name one on the way out. Whichever service
                    // this caller was not watching through does nothing.
                    duels.stopSpectating(userId);
                    teamDuels.stopSpectating(userId);
                }
                case "invite.send" -> invites.send(userId, longValue(envelope, "userId"));
                case "invite.accept" -> invites.accept(userId, text(envelope, "inviteId"));
                case "invite.decline" -> invites.decline(userId, text(envelope, "inviteId"));
                case "tournament.accept" -> tournaments.accept(userId, longValue(envelope, "tournamentId"));
                case "tournament.decline" -> tournaments.decline(userId, longValue(envelope, "tournamentId"));
                case "tournament.match_start" -> tournaments.startMatch(userId, longValue(envelope, "tournamentMatchId"));
                case "team_invite.send" -> teamInvites.send(userId, longValue(envelope, "userId"));
                case "team_invite.accept" -> teamInvites.accept(userId, text(envelope, "inviteId"));
                case "team_invite.decline" -> teamInvites.decline(userId, text(envelope, "inviteId"));
                case "team.cancel" -> teams.disbandFor(userId, "cancelled");
                case "team.queue.join" -> teamMatchmaking.join(userId);
                case "team.queue.leave" -> teamMatchmaking.leave(userId);
                case "team_duel.submit" -> teamDuels.submit(userId, text(envelope, "word"));
                case "team_duel.forfeit" -> teamDuels.forfeit(userId);
                case "team_duel.chat" -> teamDuels.sendChat(userId, text(envelope, "text"));
                case "team_duel.reaction" -> teamDuels.sendReaction(userId, text(envelope, "emoji"));
                default -> sockets.sendError(userId, "unknown_type", "Noma'lum xabar turi: " + echoOf(type));
            }
        } catch (ApiException e) {
            // The tournament actions above are the only frames that fail this way
            // — everything else on this switch answers a bad request with its own
            // sockets.sendError rather than throwing. Their code and message are
            // worth keeping, the same way GlobalExceptionHandler keeps them for
            // the REST routes that share this service.
            sockets.sendError(userId, e.code(), e.getMessage());
        } catch (Exception e) {
            failures.log(log, "Socket frame '" + type + "' failed", e);
            sockets.sendError(userId, "frame_failed", "Amalni bajarib bo'lmadi");
        }
    }

    @Override
    public void afterConnectionClosed(@NonNull WebSocketSession session, @NonNull CloseStatus status) {
        Long userId = userIdOf(session);
        if (userId == null) return;

        // A reconnect registers the new socket before the old one's close
        // callback arrives, and every step below keys off the user id alone —
        // running them for a socket that has already been replaced would tear
        // down the state of the session that is right now live and playing.
        // Only unregister can tell the two apart, so it decides.
        //
        // It cannot always tell, and that is worth knowing before adding
        // anything here: taking the entry out of the registry directly, as
        // SocketRegistry.disconnect does for SocketSessionEnder, makes an
        // ordinary close look like a replaced socket when there is no new one
        // at all. Whoever does that owns this teardown, so a line added below
        // belongs there too. Presence used to be
        // part of it and was the one thing nobody thought to hand over — a
        // deleted player stayed in the online count until the server was
        // restarted — so it is now read from the registry instead of tracked.
        if (!sockets.unregister(userId, session)) {
            log.info("Stale socket closed: user={} status={} (already reconnected)", userId, status);
            return;
        }

        rateLimiter.disconnected(userId);
        matchmaking.leave(userId);
        invites.cancelAllFor(userId);
        // Dropping out of a live duel hands the win to the opponent, exactly as
        // quitting does — otherwise pulling the plug would be a free escape.
        // The app reconnects by itself though, so the forfeit is held back for
        // a grace period rather than landing on every flaky-network blip.
        duels.connectionLost(userId);
        duels.stopSpectating(userId);
        // Same teardown for everything 2v2: the team queue, any pending team
        // invite, a formed-but-not-yet-queued team, and a live team duel.
        teamMatchmaking.leave(userId);
        teamInvites.cancelAllFor(userId);
        teams.cancelAllFor(userId);
        teamDuels.connectionLost(userId);
        teamDuels.stopSpectating(userId);
        presence.disconnected(userId);
        // As of when they were last heard from, which the app sees to every 25
        // seconds. A phone that leaves the network without a word is found out
        // about only when a write to it fails, a quarter of an hour later
        // perhaps, and what it was sent until then has reached nobody: counted
        // from here, it is told again — see TournamentService.sendPendingNoticesTo.
        users.markSeen(userId, (Instant) session.getAttributes().getOrDefault(HEARD_AT, Instant.now()));
        log.info("Socket closed: user={} status={}", userId, status);
    }

    /**
     * Hands a request to watch {@code targetUserId} to whichever engine has
     * them, and is the only place that knows both exist.
     *
     * <p>The app asks to watch a person, not a duel, and cannot tell which mode
     * that person is playing: {@code PresenceService} flags them as fighting
     * either way. The choice therefore has to be made here, because neither
     * service can make it — {@link DuelService} knows of its own boards and no
     * others, and asking it about a player it has never heard of came back
     * {@code not_in_duel} for a friend who was very much mid-battle.
     *
     * <p>Whichever service is chosen answers the whole request, refusals
     * included, so exactly one error frame is ever sent. The other is only told
     * to drop a watch this caller may still hold with it, which is what keeps a
     * spectator from being registered with both at once and fed two boards.
     */
    private void spectate(long callerId, long targetUserId) {
        if (teamDuels.isPlaying(targetUserId)) {
            duels.stopSpectating(callerId);
            teamDuels.spectate(callerId, targetUserId);
        } else {
            teamDuels.stopSpectating(callerId);
            duels.spectate(callerId, targetUserId);
        }
    }

    /** Cut by whole characters, since half of one cannot be sent. */
    private static String echoOf(String type) {
        return type.codePoints()
                .limit(MAX_ECHO)
                .collect(StringBuilder::new, StringBuilder::appendCodePoint, StringBuilder::append)
                .toString();
    }

    // Read as Jackson 2 read them, for the apps written against it: whatever is
    // not what was asked for is the nearest thing to it, and never an exception.

    private static JsonNode field(Envelope envelope, String field) {
        return envelope.payload() == null ? MissingNode.getInstance() : envelope.payload().path(field);
    }

    /** Null where there is none, and empty for what is no text and cannot be read as any. */
    private static String text(Envelope envelope, String field) {
        JsonNode value = field(envelope, field);
        return value.isContainer() ? "" : value.asString(null);
    }

    /** False when it is not there, which is what an app that does not know of the field sends. */
    private static boolean flag(Envelope envelope, String field) {
        return field(envelope, field).asBoolean(false);
    }

    private static long longValue(Envelope envelope, String field) {
        JsonNode value = field(envelope, field);
        return value.canConvertToLong() ? value.asLong(0) : (long) doubleValue(envelope, field);
    }

    /** A missing or unreadable number reads as 0, which the receiver clamps. */
    private static double doubleValue(Envelope envelope, String field) {
        JsonNode value = field(envelope, field);
        if (!value.isString()) return value.asDouble(0);
        try {
            return Double.parseDouble(value.stringValue());
        } catch (NumberFormatException e) {
            return 0;
        }
    }
}
