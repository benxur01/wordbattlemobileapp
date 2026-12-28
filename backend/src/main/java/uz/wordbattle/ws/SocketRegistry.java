package uz.wordbattle.ws;

import java.io.IOException;
import java.time.Instant;
import java.util.Map;
import java.util.Optional;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ConcurrentHashMap;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;
import org.springframework.web.socket.CloseStatus;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;
import tools.jackson.core.JacksonException;
import tools.jackson.databind.ObjectMapper;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.friend.PresenceService;

/**
 * Keeps one live socket per player. What goes down it, and in what order, is
 * {@link PlayerSocket}'s.
 *
 * <p>Also the answer to who is online: this map is the only place that knows,
 * so {@link PresenceService} asks it rather than keeping a list beside it —
 * see there for the count that once climbed and never came down.
 */
@Component
public class SocketRegistry implements PresenceService.ConnectedPlayers {

    private static final Logger log = LoggerFactory.getLogger(SocketRegistry.class);

    /**
     * What a device is closed with when the player has gone on to another one.
     * From the range the protocol leaves to applications, so that no proxy and
     * no library ever sends it by itself: an app that is told this has not lost
     * its connection and must not dial again, or two devices would go on taking
     * the account from each other for ever.
     */
    public static final CloseStatus REPLACED = new CloseStatus(4001, "replaced");

    private final Map<Long, PlayerSocket> sessions = new ConcurrentHashMap<>();
    private final ObjectMapper mapper;
    private final AppProperties.Presence presence;

    public SocketRegistry(ObjectMapper mapper, AppProperties props) {
        this.mapper = mapper;
        this.presence = props.presence();
    }

    public void register(Long userId, WebSocketSession session) {
        takeOver(userId, session, new PlayerSocket(userId, session));
    }

    /**
     * {@link #register} for a socket that has something to say before anybody
     * else does. The player can be reached on it from now on — they are online,
     * and what is sent to them is kept in order — but none of it leaves before
     * the frame {@link #open} is given.
     */
    PlayerSocket registerUnopened(Long userId, WebSocketSession session) {
        PlayerSocket socket = PlayerSocket.unopened(userId, session);
        takeOver(userId, session, socket);
        return socket;
    }

    void open(PlayerSocket socket, String type, Object payload) throws IOException {
        socket.open(frame(type, payload));
    }

    /**
     * The newest socket is the one that counts, whether the old one belongs to
     * another device or is what is left of a connection this very phone has
     * lost. Nobody can tell the two apart from here, so both are treated alike:
     * the old one is told and closed, and only a device that is still there will
     * notice.
     *
     * <p>On a thread of its own, because a phone that has gone is exactly the
     * kind that does not read, and the new socket is not to wait for that.
     */
    private void takeOver(Long userId, WebSocketSession session, PlayerSocket socket) {
        PlayerSocket previous = sessions.put(userId, socket);
        if (previous == null || !previous.isOpen() || previous.wraps(session)) return;
        Thread.ofVirtual().name("socket-replaced").start(() -> {
            try {
                previous.retire(
                        frame("session.replaced", Map.of("message", "Hisobingiz boshqa qurilmada ochildi")), REPLACED);
            } catch (IOException e) {
                previous.close();
            }
        });
    }

    /**
     * Whether this is the socket the player is on, and not one that another has
     * taken the place of or that their sessions were ended along with.
     */
    boolean isCurrent(Long userId, WebSocketSession session) {
        PlayerSocket current = sessions.get(userId);
        return current != null && current.wraps(session);
    }

    /**
     * Drops the session, but only if it is still the one registered for this
     * player, and says whether it was. A reconnect swaps the entry before the
     * old socket's close callback arrives, so {@code false} means "this close
     * belongs to a socket that has already been replaced" — the caller must
     * then leave the player's state alone.
     */
    public boolean unregister(Long userId, WebSocketSession session) {
        PlayerSocket current = sessions.get(userId);
        // Removed only if it is still the entry just looked at, so a reconnect
        // that swaps it between the two lines keeps its own.
        if (current == null || !current.wraps(session) || !sessions.remove(userId, current)) return false;
        // One that closed before it had been opened has nobody left to answer
        // for what was sent to it in between.
        current.takeNoMore();
        return true;
    }

    /**
     * Closes the player's socket, if they have one.
     *
     * <p>The entry goes now rather than when the close callback runs, because
     * the caller is ending the account's sessions and nothing more may be sent
     * to a player being erased or signed out. That leaves the callback with no
     * session to recognise, so it reads its own close as a replaced socket and
     * returns early — meaning whoever calls this owns the teardown that callback
     * would have done. {@code SocketSessionEnder} does: matchmaking, invites and
     * the duel, all of which it runs after this rather than before, so that
     * nothing new can be started for a player who can no longer be reached — see
     * there. It did not own presence, and could not have known it had to, which
     * is why presence is read from here instead.
     *
     * @return whether there was a socket to close
     */
    public boolean disconnect(Long userId) {
        PlayerSocket socket = sessions.remove(userId);
        if (socket == null) return false;
        socket.close();
        socket.takeNoMore();
        return true;
    }

    /** The player's connection has said something, whatever it was. */
    void heardFrom(Long userId, Instant at) {
        PlayerSocket socket = sessions.get(userId);
        if (socket != null) socket.heard(at);
    }

    /** Whether the player has the app out of sight, as the app itself has just said. */
    void setAway(Long userId, boolean away, Instant at) {
        PlayerSocket socket = sessions.get(userId);
        if (socket != null) socket.setAway(away, at);
    }

    /**
     * Whether there is a connection to write to, which is all this says: a phone
     * that went to sleep in a pocket keeps one, as does for a good while one that
     * has left the network. What a duel or a search asks before it gives a
     * player up — see {@link #isPresent} and {@link #isAtHand} for who is there.
     */
    public boolean isConnected(Long userId) {
        PlayerSocket socket = sessions.get(userId);
        return socket != null && socket.isOpen();
    }

    /**
     * {@inheritDoc}
     *
     * <p>A silent connection is left open rather than closed. Closing would end
     * more than this says — a team that has been formed, an answer that is being
     * waited for — for a player whose next frame puts everything right by itself.
     * A duel needs no help from here: whoever is silent in one has run out of
     * their turn before this notices.
     */
    @Override
    public boolean isPresent(Long userId) {
        PlayerSocket socket = sessions.get(userId);
        return socket != null && isPresent(socket);
    }

    private boolean isPresent(PlayerSocket socket) {
        return socket.isOpen() && !socket.heardAt().isBefore(Instant.now().minus(presence.silenceLimit()));
    }

    /**
     * {@link #isPresent}, and with the game in front of them as well: whether a
     * duel nobody has asked this player about in the last few seconds may be
     * started for them. Android lets an app go on running behind another one, or
     * behind a dark screen, and it goes on pinging from there. An app from before
     * it began to say so counts as in front for as long as it is heard from.
     */
    public boolean isAtHand(Long userId) {
        PlayerSocket socket = sessions.get(userId);
        return socket != null
                && isPresent(socket)
                && !socket.awayBefore(Instant.now().minus(presence.awayGrace()));
    }

    @Override
    public Optional<Instant> lastHeardFrom(Long userId) {
        return Optional.ofNullable(sessions.get(userId)).map(PlayerSocket::heardAt);
    }

    /**
     * How many players are there. A walk over the sessions rather than
     * {@code size()}, so that it answers the same question {@link #isPresent}
     * does — a socket already reported closed is nobody's presence. The map
     * holds one entry per connected player, and this is asked twice per
     * connection, so the cost is not worth a counter to go wrong.
     */
    @Override
    public int connectedCount() {
        return (int) sessions.values().stream().filter(this::isPresent).count();
    }

    /**
     * Sends a frame to the player, and answers whether it went.
     *
     * <p>The answer is there by the time this returns, but for one case: another
     * thread is in the middle of writing to the same player. The frame is then
     * left with that thread, so that a phone slow to read holds up nobody else,
     * and the answer comes once the frame has gone or it is certain that it
     * never will — see {@link PlayerSocket}.
     *
     * <p>{@code false} means it did not go — there was no socket, it had closed
     * since, or the write failed. Most callers have nothing to do about any of
     * the three and ignore the answer, which is why this stayed void for so
     * long. A duel's finish frame is the exception: it is the only thing a
     * player is ever owed rather than merely sent, and its caller has a shelf to
     * put it on for their return — but only if it is told the write did not
     * land. It was not, so a socket that closed between being looked up and
     * being written to swallowed the result, at DEBUG, and the duel ended with
     * the rating moved and the player never told which way. See {@code
     * DuelService.deliverFinish}.
     */
    public CompletableFuture<Boolean> send(Long userId, String type, Object payload) {
        PlayerSocket socket = sessions.get(userId);
        if (socket == null || !socket.isOpen()) return CompletableFuture.completedFuture(false);
        try {
            return socket.send(frame(type, payload));
        } catch (IOException e) {
            log.debug("Frame to {} dropped: {}", userId, e.getMessage());
            return CompletableFuture.completedFuture(false);
        }
    }

    private TextMessage frame(String type, Object payload) throws IOException {
        try {
            return new TextMessage(mapper.writeValueAsString(Map.of("type", type, "payload", payload)));
        } catch (JacksonException e) {
            // Unchecked, and whoever sends a frame may be in the middle of a duel.
            throw new IOException(e.getOriginalMessage(), e);
        }
    }

    public void sendError(Long userId, String code, String message) {
        send(userId, "error", Map.of("code", code, "message", message));
    }
}
