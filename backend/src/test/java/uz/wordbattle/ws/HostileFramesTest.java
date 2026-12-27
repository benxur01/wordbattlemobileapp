package uz.wordbattle.ws;

import static org.assertj.core.api.Assertions.assertThat;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.util.List;
import java.util.Map;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.boot.test.web.client.TestRestTemplate;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.lang.NonNull;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;
import org.springframework.web.socket.client.standard.StandardWebSocketClient;
import org.springframework.web.socket.handler.TextWebSocketHandler;

/**
 * Frames no app sends. Each of them is answered as somebody's mistake: {@code
 * frame_failed} is the server not having expected it, and was a stack trace.
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@ExtendWith(OutputCaptureExtension.class)
class HostileFramesTest {

    private static final List<String> EVERY_TYPE = List.of(
            "ping", "queue.leave", "duel.submit", "duel.forfeit", "duel.power_up", "duel.chat", "duel.reaction",
            "duel.spectate", "duel.unspectate", "invite.send", "invite.accept", "invite.decline",
            "tournament.accept", "tournament.decline", "tournament.match_start", "team_invite.send",
            "team_invite.accept", "team_invite.decline", "team.cancel", "team.queue.join", "team.queue.leave",
            "team_duel.submit", "team_duel.forfeit", "team_duel.chat", "team_duel.reaction");

    @LocalServerPort
    private int port;

    @Autowired
    private ObjectMapper mapper;

    private final TestRestTemplate rest = new TestRestTemplate();
    private final BlockingQueue<JsonNode> frames = new LinkedBlockingQueue<>();
    private WebSocketSession session;
    private String token;

    private void connect() throws Exception {
        token = mapper.readTree(rest.postForObject(
                        "http://localhost:" + port + "/api/auth/dev", Map.of("displayName", "Hujumchi"), String.class))
                .get("token")
                .asText();
        session = new StandardWebSocketClient()
                .execute(
                        new TextWebSocketHandler() {
                            @Override
                            protected void handleTextMessage(
                                    @NonNull WebSocketSession session, @NonNull TextMessage message) throws Exception {
                                frames.add(mapper.readTree(message.getPayload()));
                            }
                        },
                        "ws://localhost:" + port + "/ws?token=" + token)
                .get(5, TimeUnit.SECONDS);
        await("hello");
    }

    @AfterEach
    void hangUp() throws Exception {
        if (session != null) session.close();
    }

    private void send(String frame) throws Exception {
        session.sendMessage(new TextMessage(frame));
    }

    private JsonNode await(String type) throws Exception {
        for (JsonNode frame = frames.poll(5, TimeUnit.SECONDS); frame != null; frame = frames.poll(5, TimeUnit.SECONDS)) {
            assertThat(frame.path("payload").path("code").asText()).isNotEqualTo("frame_failed");
            if (type.equals(frame.path("type").asText())) return frame.path("payload");
        }
        throw new AssertionError("No '" + type + "'");
    }

    /** In a duel, so that the frames about one get as far as they can. */
    @ParameterizedTest
    @ValueSource(strings = {"", ",\"payload\":null", ",\"payload\":{}", ",\"payload\":[1]", ",\"payload\":\"x\"",
        ",\"payload\":{\"inviteId\":null,\"emoji\":null,\"text\":null,\"word\":null,\"type\":null,\"userId\":null}",
        ",\"payload\":{\"inviteId\":[],\"emoji\":{},\"text\":7,\"word\":{},\"userId\":1e400,\"tournamentId\":"
                + "99999999999999999999999,\"tournamentMatchId\":-9223372036854775808,\"away\":\"x\"}"})
    void noFrameIsMoreThanAMistake(String payload, CapturedOutput output) throws Exception {
        connect();
        send("{\"type\":\"queue.bot\",\"payload\":{\"rating\":\"NaN\"}}");
        assertThat(await("match.found").path("opponent").path("rating").asInt()).isGreaterThanOrEqualTo(200);

        for (String type : EVERY_TYPE) {
            send("{\"type\":\"" + type + "\"" + payload + "}");
            Thread.sleep(60);
        }
        send("{\"type\":\"ping\"}");
        await("pong");

        Thread.sleep(100);
        assertThat(frames).noneMatch(frame -> "frame_failed".equals(frame.path("payload").path("code").asText()));
        assertThat(output).doesNotContain("failed", "\tat uz.wordbattle");
    }

    /**
     * What Spring does with a handler that throws is to close the session and
     * write down which one it was, address and all: {@code null} is a whole JSON
     * document, and put the token of whoever sent it in the log.
     */
    @Test
    void nothingIsNotAFrame(CapturedOutput output) throws Exception {
        connect();

        for (String nothing : List.of("null", "", "[]", "7", "\"ping\"", "{", "{\"type\":null}", "{\"type\":{}}")) {
            send(nothing);
            assertThat(await("error").path("code").asText()).as(nothing).isIn("bad_frame", "unknown_type");
        }

        assertThat(session.isOpen()).isTrue();
        assertThat(output).doesNotContain(token);
    }

    @Test
    void textThatIsNotTextGoesNowhere() throws Exception {
        connect();

        send("{\"type\":\"duel.chat\",\"payload\":{\"text\":\"a\\u0000b\"}}");
        assertThat(await("error").path("code").asText()).isEqualTo("bad_frame");
        send("{\"type\":\"duel.chat\",\"payload\":{\"text\":\"\\ud83d\"}}");
        assertThat(await("error").path("code").asText()).isEqualTo("bad_frame");
        send("{\"type\":\"duel.chat\",\"payload\":{\"a\\u0000\":1}}");
        assertThat(await("error").path("code").asText()).isEqualTo("bad_frame");
        // Echoed whole, half a character took the sender's own connection down.
        send("{\"type\":\"" + "x".repeat(500) + "\"}");
        assertThat(await("error").path("message").asText()).hasSizeLessThan(80);
        assertThat(session.isOpen()).isTrue();
    }
}
