package uz.wordbattle.ws;

import jakarta.websocket.Session;
import java.io.IOException;
import java.time.Duration;
import java.util.ArrayDeque;
import java.util.List;
import java.util.Queue;
import java.util.concurrent.CompletableFuture;
import org.apache.tomcat.websocket.Constants;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;
import org.springframework.web.socket.adapter.NativeWebSocketSession;

/**
 * One player's socket, and the frames waiting to go down it.
 *
 * <p>Frames leave one at a time and in the order they were sent. A thread that
 * finds nobody writing writes its own frame there and then; a thread that finds
 * somebody writing leaves the frame with them and goes on. The second half is
 * what this class is for. A duel speaks to its players and to whoever is
 * watching from inside its own monitor, so a phone that had stopped reading —
 * locked, or out of coverage with the connection still up — did not only miss
 * its own frames: every thread with something to tell it stood in line behind
 * the write it was not taking, and the player on the other side of the board
 * waited along with them.
 *
 * <p>And no write waits for ever. A frame has {@link #WRITE_LIMIT} to leave, and
 * no more than {@link #WAITING_LIMIT} may gather behind it. Past either the
 * socket is closed, rather than have frames dropped out of the middle of it: the
 * app reconnects by itself and is handed its whole state, where a board that had
 * missed one move would go on being wrong.
 *
 * <p>Spring's {@code ConcurrentWebSocketSessionDecorator} keeps the same kind of
 * queue and is deliberately not used. It answers for a frame it has only queued
 * exactly as it does for one that went, and when the write in front of it fails
 * nobody is told about the ones behind. One of those can be a duel's result,
 * which the player is owed and not merely sent, so here every frame gets an
 * answer — see {@link SocketRegistry#send}.
 */
final class PlayerSocket {

    private static final Logger log = LoggerFactory.getLogger(PlayerSocket.class);

    /**
     * How long one frame may take to leave. The network takes a frame at once
     * unless a good many before it are still unread at the other end, so a write
     * that has waited this long is not a slow line but a phone that has gone.
     */
    static final Duration WRITE_LIMIT = Duration.ofSeconds(5);

    /** How many characters may wait behind a write — a great deal more than a duel says in that time. */
    static final int WAITING_LIMIT = 512 * 1024;

    /** {@code went} completes once it is known whether the frame did. */
    private record Frame(TextMessage message, CompletableFuture<Boolean> went) {}

    private final long userId;
    private final WebSocketSession session;
    private final Duration writeLimit;
    private final int waitingLimit;

    /**
     * Also the lock for the three fields under it. Held to look at the queue and
     * never over a write, or for the answer to a frame: what is done with that
     * answer is not this class's to know.
     */
    private final Queue<Frame> waiting = new ArrayDeque<>();

    private int waitingLength;
    private boolean writing;
    private long writingSince;

    private volatile boolean givenUp;

    PlayerSocket(long userId, WebSocketSession session) {
        this(userId, session, WRITE_LIMIT, WAITING_LIMIT);
    }

    /** Test seam: the limits, without waiting out the real ones. */
    PlayerSocket(long userId, WebSocketSession session, Duration writeLimit, int waitingLimit) {
        this.userId = userId;
        this.session = session;
        this.writeLimit = writeLimit;
        this.waitingLimit = waitingLimit;
        limitTomcatsWrites();
    }

    /**
     * Has Tomcat fail a write after the limit rather than after 20 seconds of
     * its own. The queue keeps every other thread out of a stuck write; this is
     * what lets go of the one already in it.
     */
    private void limitTomcatsWrites() {
        if (!(session instanceof NativeWebSocketSession wrapper)) return;
        Session nativeSession = wrapper.getNativeSession(Session.class);
        if (nativeSession == null) return;
        try {
            nativeSession.getUserProperties().put(Constants.BLOCKING_SEND_TIMEOUT_PROPERTY, writeLimit.toMillis());
        } catch (IllegalStateException e) {
            // Closed before it was ever written to; there is nothing left to limit.
        }
    }

    /** Whether this is the socket behind {@code session}: the very same one, not one like it. */
    boolean wraps(WebSocketSession session) {
        return this.session == session;
    }

    /** {@code false} from the moment it is given up on, although the close itself takes a little longer. */
    boolean isOpen() {
        return !givenUp && session.isOpen();
    }

    /**
     * Sends a frame, or leaves it with the thread that is already writing.
     *
     * @return whether the frame went — answered by the time this returns unless
     *     the frame had to be left, and otherwise by whichever thread finds out
     */
    CompletableFuture<Boolean> send(TextMessage message) {
        Frame frame = new Frame(message, new CompletableFuture<>());
        boolean ours;
        boolean stuck;
        synchronized (waiting) {
            if (givenUp) return CompletableFuture.completedFuture(false);
            waiting.add(frame);
            waitingLength += message.getPayloadLength();
            ours = !writing;
            if (ours) startedWriting();
            stuck = waitingLength > waitingLimit || System.nanoTime() - writingSince > writeLimit.toNanos();
        }
        if (ours) {
            writeWaiting();
        } else if (stuck) {
            giveUp();
        }
        return frame.went();
    }

    private void writeWaiting() {
        for (Frame next = takeNext(); next != null; next = takeNext()) {
            next.went().complete(write(next.message()));
        }
    }

    private Frame takeNext() {
        synchronized (waiting) {
            Frame next = waiting.poll();
            if (next == null) {
                writing = false;
                return null;
            }
            waitingLength -= next.message().getPayloadLength();
            startedWriting();
            return next;
        }
    }

    private void startedWriting() {
        writing = true;
        writingSince = System.nanoTime();
    }

    /**
     * {@code IllegalStateException} is among the failures caught here for the
     * same closed-in-between reason {@code IOException} is: {@link
     * WebSocketSession#isOpen()} and Tomcat's own write are two separate checks,
     * not one atomic step, and a session whose close has begun on another thread
     * in between answers the write with that exception instead — two players'
     * sockets closing in the same instant is exactly the shape a bulk disconnect
     * (a test tearing down, or a browser closed with several tabs open) takes.
     * Nothing else may escape either: the frame can be somebody else's, and the
     * thread writing it has work of its own to get back to.
     */
    private boolean write(TextMessage message) {
        if (!session.isOpen()) return false;
        try {
            session.sendMessage(message);
            return true;
        } catch (IOException | RuntimeException e) {
            log.debug("Frame to {} dropped: {}", userId, e.getMessage());
            return false;
        }
    }

    /**
     * Closes a socket that is not taking what is written to it, and answers for
     * everything still waiting. The close goes on a thread of its own: it has to
     * wait for the stuck write as well, and whoever noticed was only passing.
     */
    private void giveUp() {
        List<Frame> lost;
        synchronized (waiting) {
            if (givenUp) return;
            givenUp = true;
            lost = List.copyOf(waiting);
            waiting.clear();
            waitingLength = 0;
        }
        log.info("Socket given up on: user={} is not reading, {} frames were waiting", userId, lost.size());
        Thread.ofVirtual().name("socket-close").start(this::close);
        lost.forEach(frame -> frame.went().complete(false));
    }

    void close() {
        try {
            session.close();
        } catch (IOException ignored) {
            // nothing useful to do, the socket is already gone
        }
    }
}
