package uz.wordbattle.ws;

import static org.assertj.core.api.Assertions.assertThat;
import static org.junit.jupiter.api.Assertions.assertTimeoutPreemptively;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.BDDMockito.given;
import static org.mockito.BDDMockito.willAnswer;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.time.Duration;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;

/**
 * Whose socket is whose, and what one that has stopped reading costs everybody
 * else. {@link PlayerSocketTest} has the limits on a single socket.
 */
class SocketRegistryTest {

    private static final long PLAYER = 7;

    private final ObjectMapper mapper = new ObjectMapper();
    private final SocketRegistry registry = new SocketRegistry(mapper);

    /**
     * The phone of whoever is being played against has locked itself with the
     * connection still up. One thread is caught writing to it; the next one with
     * something to tell that player is as likely as not holding a duel, and must
     * be able to say it and get on.
     */
    @Test
    void aPhoneThatHasStoppedReadingHoldsUpNobodyElse() throws Exception {
        CountDownLatch writing = new CountDownLatch(1);
        CountDownLatch readingAgain = new CountDownLatch(1);
        List<String> received = Collections.synchronizedList(new ArrayList<>());
        WebSocketSession phone = openSession();
        willAnswer(invocation -> {
            writing.countDown();
            readingAgain.await(10, TimeUnit.SECONDS);
            TextMessage message = invocation.getArgument(0);
            received.add(mapper.readTree(message.getPayload()).get("type").asText());
            return null;
        }).given(phone).sendMessage(any());
        registry.register(PLAYER, phone);

        CompletableFuture<Void> caught = CompletableFuture.runAsync(() -> registry.send(PLAYER, "first", "x"));
        assertThat(writing.await(5, TimeUnit.SECONDS)).isTrue();
        try {
            assertTimeoutPreemptively(Duration.ofSeconds(2), () -> {
                registry.send(PLAYER, "second", "x");
                registry.send(PLAYER, "third", "x");
            });
        } finally {
            readingAgain.countDown();
        }

        // Nothing was dropped for it, and nothing overtook anything.
        caught.get(5, TimeUnit.SECONDS);
        assertThat(received).containsExactly("first", "second", "third");
    }

    /** A reconnect swaps the entry first; the old socket's close arrives after it. */
    @Test
    void theCloseOfAReplacedSocketDoesNotTakeTheNewOneWithIt() throws Exception {
        WebSocketSession old = openSession();
        WebSocketSession current = openSession();
        registry.register(PLAYER, old);
        registry.register(PLAYER, current);

        verify(old).close();
        verify(current, never()).close();
        assertThat(registry.unregister(PLAYER, old)).isFalse();
        assertThat(registry.isConnected(PLAYER)).isTrue();

        assertThat(registry.unregister(PLAYER, current)).isTrue();
        assertThat(registry.isConnected(PLAYER)).isFalse();
        assertThat(registry.unregister(PLAYER, current)).isFalse();
    }

    @Test
    void disconnectingLeavesTheSocketsOwnCloseNothingToUnregister() throws Exception {
        WebSocketSession session = openSession();
        registry.register(PLAYER, session);

        assertThat(registry.disconnect(PLAYER)).isTrue();

        verify(session).close();
        assertThat(registry.isConnected(PLAYER)).isFalse();
        assertThat(registry.unregister(PLAYER, session)).isFalse();
        assertThat(registry.disconnect(PLAYER)).isFalse();
    }

    /** Between a socket closing and its callback arriving the entry is still there, and nobody is behind it. */
    @Test
    void aSocketThatHasClosedIsNobodysPresence() {
        WebSocketSession closed = mock(WebSocketSession.class);
        registry.register(PLAYER, closed);
        registry.register(PLAYER + 1, openSession());

        assertThat(registry.isConnected(PLAYER)).isFalse();
        assertThat(registry.isConnected(PLAYER + 1)).isTrue();
        assertThat(registry.connectedCount()).isEqualTo(1);
    }

    private static WebSocketSession openSession() {
        WebSocketSession session = mock(WebSocketSession.class);
        given(session.isOpen()).willReturn(true);
        given(session.getId()).willReturn(UUID.randomUUID().toString());
        return session;
    }
}
