package uz.wordbattle.ws;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.BDDMockito.given;
import static org.mockito.BDDMockito.willAnswer;
import static org.mockito.Mockito.mock;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.io.IOException;
import java.time.Instant;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.stream.Stream;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;
import uz.wordbattle.tournament.TournamentMatch;

/**
 * Players who are online for the length of a test: each has an open session in
 * the registry, standing in for a phone there is no server here to connect, and
 * every frame it is sent is kept.
 *
 * <p>Spring hands one context, and so one registry, to many test classes. Call
 * {@link #disconnectAll} when a test is over.
 */
public final class OnlinePlayers {

    private static final ObjectMapper MAPPER = new ObjectMapper();

    private final SocketRegistry sockets;
    private final Map<Long, Phone> phones = new ConcurrentHashMap<>();

    public OnlinePlayers(SocketRegistry sockets) {
        this.sockets = sockets;
    }

    /** Puts the player online. One who already is keeps the phone they have, and the frames on it. */
    public Phone connect(long userId) {
        return phones.computeIfAbsent(userId, id -> {
            Phone phone = new Phone();
            sockets.register(id, phone.session);
            return phone;
        });
    }

    /**
     * A phone that dials the server like the app does, and hears everything a new
     * connection is told. It takes the place of any the player had; that one goes
     * on collecting what it is still sent.
     */
    Phone dial(long userId, String token, GameSocketHandler handler) throws IOException {
        Phone phone = new Phone();
        Map<String, Object> attributes = new HashMap<>();
        attributes.put(HandshakeAuthInterceptor.USER_ID, userId);
        attributes.put(HandshakeAuthInterceptor.TOKEN, token);
        given(phone.session.getAttributes()).willReturn(attributes);
        phones.put(userId, phone);
        handler.afterConnectionEstablished(phone.session);
        return phone;
    }

    /** Everybody a tournament match is between, which is who has to be there for it to start. */
    public void connectPlayersOf(TournamentMatch match) {
        Stream.of(
                        match.getPlayerOneUserId(),
                        match.getPlayerOnePartnerUserId(),
                        match.getPlayerTwoUserId(),
                        match.getPlayerTwoPartnerUserId())
                .filter(Objects::nonNull)
                .forEach(this::connect);
    }

    /** The connection stays, and what the player last said on it was then: now, for one who has just said something. */
    public void heardFrom(long userId, Instant at) {
        sockets.heardFrom(userId, at);
    }

    /** The app is out of sight, still pinging, and said so for the first time then. */
    public void putAside(long userId, Instant since) {
        sockets.setAway(userId, true, since);
    }

    public void bringBack(long userId) {
        sockets.setAway(userId, false, Instant.now());
    }

    public void disconnect(long userId) {
        Phone phone = phones.remove(userId);
        if (phone != null) sockets.unregister(userId, phone.session);
    }

    public void disconnectAll() {
        List.copyOf(phones.keySet()).forEach(this::disconnect);
    }

    public static final class Phone {

        final WebSocketSession session = mock(WebSocketSession.class);
        private final List<JsonNode> frames = new CopyOnWriteArrayList<>();

        private Phone() {
            given(session.isOpen()).willReturn(true);
            try {
                willAnswer(call -> {
                            frames.add(read(call.getArgument(0)));
                            return null;
                        })
                        .given(session)
                        .sendMessage(any());
            } catch (IOException e) {
                throw new AssertionError(e);
            }
        }

        private static JsonNode read(TextMessage message) throws JsonProcessingException {
            return MAPPER.readTree(message.getPayload());
        }

        /** The types of everything received, in the order it came. */
        public List<String> types() {
            return frames.stream().map(frame -> frame.path("type").asText()).toList();
        }

        /** Every payload that came in a frame of this type. */
        public List<JsonNode> payloadsOf(String type) {
            return frames.stream()
                    .filter(frame -> type.equals(frame.path("type").asText()))
                    .map(frame -> frame.path("payload"))
                    .toList();
        }

        /** The latest of them, which there has to be one of. */
        public JsonNode payloadOf(String type) {
            List<JsonNode> payloads = payloadsOf(type);
            if (payloads.isEmpty()) throw new AssertionError("No '" + type + "' among " + frames);
            return payloads.get(payloads.size() - 1);
        }

        /** {@link #payloadOf}, for a frame that somebody else's thread is still about to send. */
        public JsonNode awaitPayloadOf(String type) throws InterruptedException {
            for (int attempt = 0; attempt < 500 && payloadsOf(type).isEmpty(); attempt++) Thread.sleep(10);
            return payloadOf(type);
        }

        public void forget() {
            frames.clear();
        }
    }
}
