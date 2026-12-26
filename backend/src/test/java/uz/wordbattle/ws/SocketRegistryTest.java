package uz.wordbattle.ws;

import static org.assertj.core.api.Assertions.assertThat;
import static org.junit.jupiter.api.Assertions.assertTimeoutPreemptively;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.BDDMockito.given;
import static org.mockito.BDDMockito.willAnswer;
import static org.mockito.Mockito.inOrder;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.timeout;
import static org.mockito.Mockito.verify;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.time.Duration;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.mockito.InOrder;
import org.springframework.boot.context.properties.bind.Binder;
import org.springframework.boot.context.properties.source.ConfigurationPropertySources;
import org.springframework.core.env.MapPropertySource;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;
import uz.wordbattle.config.AppProperties;

/**
 * Whose socket is whose, and what one that has stopped reading costs everybody
 * else. {@link PlayerSocketTest} has the limits on a single socket.
 */
class SocketRegistryTest {

    private static final long PLAYER = 7;

    private final ObjectMapper mapper = new ObjectMapper();
    private final SocketRegistry registry = new SocketRegistry(mapper, defaults());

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

        verify(old, timeout(5_000)).close(SocketRegistry.REPLACED);
        verify(current, never()).close();
        verify(current, never()).close(any());
        assertThat(registry.unregister(PLAYER, old)).isFalse();
        assertThat(registry.isConnected(PLAYER)).isTrue();

        assertThat(registry.unregister(PLAYER, current)).isTrue();
        assertThat(registry.isConnected(PLAYER)).isFalse();
        assertThat(registry.unregister(PLAYER, current)).isFalse();
    }

    /** The player has picked up another device. The one they put down must not dial again and take them back. */
    @Test
    void aDeviceThatIsReplacedIsToldSoBeforeItIsClosed() throws Exception {
        WebSocketSession old = openSession();
        WebSocketSession current = openSession();
        registry.register(PLAYER, old);
        registry.register(PLAYER, current);

        verify(old, timeout(5_000)).close(SocketRegistry.REPLACED);
        InOrder farewell = inOrder(old);
        ArgumentCaptor<TextMessage> frame = ArgumentCaptor.forClass(TextMessage.class);
        farewell.verify(old).sendMessage(frame.capture());
        farewell.verify(old).close(SocketRegistry.REPLACED);
        JsonNode told = mapper.readTree(frame.getValue().getPayload());
        assertThat(told.path("type").asText()).isEqualTo("session.replaced");
        assertThat(told.path("payload").path("message").asText()).isNotBlank();
        // Its own code, or the app could not tell it from a connection it has lost.
        assertThat(SocketRegistry.REPLACED.getCode()).isEqualTo(4001);

        verify(current, never()).sendMessage(any());
        registry.send(PLAYER, "for the new one", "x");
        verify(current).sendMessage(any());
        verify(old).sendMessage(any());
    }

    /** What is left of a connection the phone has lost: open as far as anybody here can tell, and taking nothing. */
    @Test
    void aSocketThatDoesNotReadDoesNotHoldUpTheOneThatReplacesIt() throws Exception {
        CountDownLatch letGo = new CountDownLatch(1);
        WebSocketSession dead = openSession();
        willAnswer(invocation -> letGo.await(10, TimeUnit.SECONDS)).given(dead).sendMessage(any());
        WebSocketSession current = openSession();
        registry.register(PLAYER, dead);
        try {
            assertTimeoutPreemptively(Duration.ofSeconds(2), () -> {
                registry.register(PLAYER, current);
                registry.send(PLAYER, "hello", "x");
            });
            verify(current).sendMessage(any());
        } finally {
            letGo.countDown();
        }
        verify(dead, timeout(5_000)).close(SocketRegistry.REPLACED);
    }

    @Test
    void whatIsSentToASocketThatIsNotOpenYetWaitsForItsFirstFrame() throws Exception {
        List<String> received = Collections.synchronizedList(new ArrayList<>());
        WebSocketSession phone = openSession();
        willAnswer(invocation -> {
            TextMessage message = invocation.getArgument(0);
            received.add(mapper.readTree(message.getPayload()).get("type").asText());
            return null;
        }).given(phone).sendMessage(any());

        PlayerSocket socket = registry.registerUnopened(PLAYER, phone);
        CompletableFuture<Boolean> early = registry.send(PLAYER, "early", "x");
        CompletableFuture<Boolean> alsoEarly = registry.send(PLAYER, "also early", "x");
        assertThat(registry.isConnected(PLAYER)).as("reachable all the same").isTrue();
        assertThat(received).isEmpty();
        assertThat(early).isNotDone();

        registry.open(socket, "hello", "x");

        assertThat(received).containsExactly("hello", "early", "also early");
        assertThat(early).isCompletedWithValue(true);
        assertThat(alsoEarly).isCompletedWithValue(true);
        assertThat(registry.send(PLAYER, "later", "x")).isCompletedWithValue(true);
    }

    /** Opening it failed half way. Whoever is waiting to hear whether a duel's result went has to be told it did not. */
    @Test
    void aSocketThatClosesBeforeItIsOpenAnswersForWhatItWasSent() throws Exception {
        WebSocketSession phone = openSession();
        registry.registerUnopened(PLAYER, phone);
        CompletableFuture<Boolean> closed = registry.send(PLAYER, "waiting", "x");
        assertThat(registry.unregister(PLAYER, phone)).isTrue();
        assertThat(closed).isCompletedWithValue(false);

        PlayerSocket signedOut = registry.registerUnopened(PLAYER, phone);
        CompletableFuture<Boolean> ended = registry.send(PLAYER, "waiting", "x");
        assertThat(registry.disconnect(PLAYER)).isTrue();
        assertThat(ended).isCompletedWithValue(false);

        registry.open(signedOut, "hello", "x");
        verify(phone, never()).sendMessage(any());
    }

    @Test
    void onlyTheNewestSocketIsThePlayers() {
        WebSocketSession old = openSession();
        WebSocketSession current = openSession();
        registry.register(PLAYER, old);
        assertThat(registry.isCurrent(PLAYER, old)).isTrue();

        registry.register(PLAYER, current);
        assertThat(registry.isCurrent(PLAYER, old)).isFalse();
        assertThat(registry.isCurrent(PLAYER, current)).isTrue();

        registry.disconnect(PLAYER);
        assertThat(registry.isCurrent(PLAYER, current)).isFalse();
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

    private static AppProperties defaults() {
        return new Binder(ConfigurationPropertySources.from(new MapPropertySource("none", Map.of())))
                .bindOrCreate("wordbattle", AppProperties.class);
    }

    private static WebSocketSession openSession() {
        WebSocketSession session = mock(WebSocketSession.class);
        given(session.isOpen()).willReturn(true);
        given(session.getId()).willReturn(UUID.randomUUID().toString());
        return session;
    }
}
