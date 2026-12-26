package uz.wordbattle.ws;

import static org.assertj.core.api.Assertions.assertThat;
import static org.junit.jupiter.api.Assertions.assertTimeoutPreemptively;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.BDDMockito.given;
import static org.mockito.BDDMockito.willAnswer;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.timeout;
import static org.mockito.Mockito.verify;

import java.io.IOException;
import java.time.Duration;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;

/**
 * What becomes of a frame for a phone that is not reading: the answer its sender
 * gets, and the point at which the phone loses its socket. The real limits are
 * seconds and hundreds of kilobytes, so the sockets here are given small ones —
 * {@link StuckPhoneTest} has the real one, against the real Tomcat.
 */
class PlayerSocketTest {

    private static final Duration PLENTY_OF_TIME = Duration.ofMinutes(1);
    private static final int PLENTY_OF_ROOM = 1_000_000;

    /** What reached the phone. */
    private final List<String> received = Collections.synchronizedList(new ArrayList<>());

    private final AtomicBoolean open = new AtomicBoolean(true);

    /** Whether a write waits for {@link #letGo}, and what it does afterwards. */
    private final AtomicBoolean reading = new AtomicBoolean();
    private final AtomicBoolean writeFails = new AtomicBoolean();
    private final CountDownLatch caught = new CountDownLatch(1);
    private final CountDownLatch letGo = new CountDownLatch(1);

    private final WebSocketSession phone = mock(WebSocketSession.class);

    @BeforeEach
    void aPhoneThatIsNotReading() throws Exception {
        given(phone.isOpen()).willAnswer(invocation -> open.get());
        willAnswer(invocation -> {
            if (!reading.get()) {
                caught.countDown();
                letGo.await(10, TimeUnit.SECONDS);
            }
            if (writeFails.get()) {
                open.set(false);
                throw new IOException("write timed out");
            }
            received.add(invocation.<TextMessage>getArgument(0).getPayload());
            return null;
        }).given(phone).sendMessage(any());
    }

    @AfterEach
    void tearDown() {
        letGo.countDown();
    }

    @Test
    void aFrameLeftWithTheWriterIsAnsweredOnceItHasGone() throws Exception {
        PlayerSocket socket = new PlayerSocket(7, phone, PLENTY_OF_TIME, PLENTY_OF_ROOM);
        CompletableFuture<Boolean> first = sendAndGetCaught(socket, "first");
        CompletableFuture<Boolean> second = socket.send(new TextMessage("second"));
        CompletableFuture<Boolean> third = socket.send(new TextMessage("third"));
        assertThat(second).isNotDone();

        letGo.countDown();

        assertThat(first.get(5, TimeUnit.SECONDS)).isTrue();
        assertThat(second.get(5, TimeUnit.SECONDS)).isTrue();
        assertThat(third.get(5, TimeUnit.SECONDS)).isTrue();
        assertThat(received).containsExactly("first", "second", "third");
    }

    /** The one answer Spring's own decorator never gives, and the one a duel's result cannot do without. */
    @Test
    void aFrameBehindAWriteThatFailsIsAnsweredForAsWell() throws Exception {
        PlayerSocket socket = new PlayerSocket(7, phone, PLENTY_OF_TIME, PLENTY_OF_ROOM);
        CompletableFuture<Boolean> first = sendAndGetCaught(socket, "first");
        CompletableFuture<Boolean> second = socket.send(new TextMessage("second"));

        writeFails.set(true);
        letGo.countDown();

        assertThat(first.get(5, TimeUnit.SECONDS)).isFalse();
        assertThat(second.get(5, TimeUnit.SECONDS)).isFalse();
        assertThat(received).isEmpty();
    }

    @Test
    void aWriteThatOutlastsItsLimitCostsThePhoneItsSocket() throws Exception {
        // Closing waits for the write that is stuck, as Tomcat's own close does.
        willAnswer(invocation -> letGo.await(10, TimeUnit.SECONDS)).given(phone).close();
        PlayerSocket socket = new PlayerSocket(7, phone, Duration.ofMillis(500), PLENTY_OF_ROOM);
        CompletableFuture<Boolean> stuck = sendAndGetCaught(socket, "stuck");
        CompletableFuture<Boolean> waiting = socket.send(new TextMessage("waiting"));
        assertThat(waiting).isNotDone();
        assertThat(socket.isOpen()).isTrue();

        Thread.sleep(600);
        CompletableFuture<Boolean> late = assertTimeoutPreemptively(
                Duration.ofSeconds(2),
                () -> socket.send(new TextMessage("late")),
                "whoever notices has a duel to get on with and must not wait for the close");

        assertThat(waiting).isCompletedWithValue(false);
        assertThat(late).isCompletedWithValue(false);
        assertThat(socket.isOpen()).isFalse();
        verify(phone, timeout(5_000)).close();

        // Nothing follows the frame that was already on its way out.
        letGo.countDown();
        stuck.get(5, TimeUnit.SECONDS);
        assertThat(socket.send(new TextMessage("too late"))).isCompletedWithValue(false);
        assertThat(received).containsExactly("stuck");
    }

    @Test
    void aPhoneTooFarBehindLosesItsSocketBeforeTheTimeIsUp() throws Exception {
        PlayerSocket socket = new PlayerSocket(7, phone, PLENTY_OF_TIME, 10);
        sendAndGetCaught(socket, "stuck");

        CompletableFuture<Boolean> fits = socket.send(new TextMessage("12345678"));
        assertThat(fits).isNotDone();
        assertThat(socket.send(new TextMessage("12345678"))).isCompletedWithValue(false);

        assertThat(fits).isCompletedWithValue(false);
        assertThat(socket.isOpen()).isFalse();
        verify(phone, timeout(5_000)).close();
    }

    /** The clock is the write's own, not the time since the socket was last written to. */
    @Test
    void aSocketThatHasBeenQuietIsNotTakenForAStuckOne() throws Exception {
        PlayerSocket socket = new PlayerSocket(7, phone, Duration.ofSeconds(1), PLENTY_OF_ROOM);
        reading.set(true);
        assertThat(socket.send(new TextMessage("a while ago"))).isCompletedWithValue(true);
        Thread.sleep(1_100);

        reading.set(false);
        sendAndGetCaught(socket, "just now");
        assertThat(socket.send(new TextMessage("right behind it"))).isNotDone();

        assertThat(socket.isOpen()).isTrue();
        verify(phone, never()).close();
    }

    /**
     * What is waited for before the first frame is this server's own database,
     * and a phone that reads everything it is sent is not to pay for that.
     */
    @Test
    void aSocketThatTakesLongToOpenIsNotTakenForAStuckOne() throws Exception {
        reading.set(true);
        PlayerSocket socket = PlayerSocket.unopened(7, phone, Duration.ofMillis(200), PLENTY_OF_ROOM);
        Thread.sleep(300);
        CompletableFuture<Boolean> early = socket.send(new TextMessage("early"));
        assertThat(early).isNotDone();

        socket.open(new TextMessage("hello"));

        assertThat(early).isCompletedWithValue(true);
        assertThat(received).containsExactly("hello", "early");
        assertThat(socket.isOpen()).isTrue();
        verify(phone, never()).close();
    }

    /** From its first frame on it is a socket like any other, and what may wait for that frame has an end as well. */
    @Test
    void aSocketThatIsNotOpenYetHasItsLimitsAllTheSame() throws Exception {
        PlayerSocket stuck = PlayerSocket.unopened(7, phone, Duration.ofMillis(200), PLENTY_OF_ROOM);
        CompletableFuture.runAsync(() -> stuck.open(new TextMessage("hello")));
        assertThat(caught.await(5, TimeUnit.SECONDS)).isTrue();
        Thread.sleep(300);
        assertThat(stuck.send(new TextMessage("late"))).isCompletedWithValue(false);
        assertThat(stuck.isOpen()).isFalse();

        PlayerSocket flooded = PlayerSocket.unopened(8, phone, PLENTY_OF_TIME, 10);
        CompletableFuture<Boolean> fits = flooded.send(new TextMessage("12345678"));
        assertThat(fits).isNotDone();
        assertThat(flooded.send(new TextMessage("12345678"))).isCompletedWithValue(false);
        assertThat(fits).isCompletedWithValue(false);
        assertThat(flooded.isOpen()).isFalse();
    }

    /** Sends from a thread of its own, and returns once that thread is caught in the write. */
    private CompletableFuture<Boolean> sendAndGetCaught(PlayerSocket socket, String payload) throws Exception {
        CompletableFuture<Boolean> went = CompletableFuture.supplyAsync(() -> socket.send(new TextMessage(payload)))
                .thenCompose(answer -> answer);
        assertThat(caught.await(5, TimeUnit.SECONDS)).isTrue();
        return went;
    }
}
