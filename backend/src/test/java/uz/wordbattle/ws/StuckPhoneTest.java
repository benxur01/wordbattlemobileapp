package uz.wordbattle.ws;

import static org.assertj.core.api.Assertions.assertThat;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.Base64;
import java.util.Map;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.client.TestRestTemplate;
import org.springframework.boot.test.web.server.LocalServerPort;

/**
 * A phone that keeps its connection and stops reading from it, played against
 * the real server. How long a write to it may last is decided inside Tomcat, by
 * a setting it reads off the session and says nothing about when it is spelled
 * wrong, so no stand-in for the socket could show that it is in force.
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class StuckPhoneTest {

    @LocalServerPort
    private int port;

    @Autowired
    private ObjectMapper mapper;

    @Autowired
    private SocketRegistry sockets;

    private final TestRestTemplate rest = new TestRestTemplate();

    @Test
    void aPhoneThatStopsReadingIsGivenUpOnWithinSeconds() throws Exception {
        JsonNode login = mapper.readTree(rest.postForObject(
                "http://localhost:" + port + "/api/auth/dev", Map.of("displayName", "Locked phone"), String.class));
        long player = login.path("user").path("id").asLong();

        try (Socket phone = new Socket()) {
            phone.setReceiveBufferSize(4096);
            phone.connect(new InetSocketAddress("localhost", port));
            phone.getOutputStream().write(handshake(login.path("token").asText()));
            for (int attempt = 0; attempt < 100 && !sockets.isConnected(player); attempt++) Thread.sleep(50);
            assertThat(sockets.isConnected(player)).isTrue();

            // Everything the network will hold is filled first, and then one
            // write is left waiting for a phone that is not going to read it.
            // Each frame is waited for: until the connection has been opened they
            // are only left behind its first one, and a pile of them there costs
            // the phone its socket for its size, before any write is stuck.
            String bulk = "x".repeat(64 * 1024);
            long started = System.nanoTime();
            for (int frames = 0; frames < 1000 && sockets.isConnected(player); frames++) {
                sockets.send(player, "bulk", bulk).get(30, TimeUnit.SECONDS);
            }
            Duration taken = Duration.ofNanos(System.nanoTime() - started);

            assertThat(sockets.isConnected(player)).as("the phone was given up on").isFalse();
            assertThat(taken).isBetween(Duration.ofSeconds(4), Duration.ofSeconds(10));
        }
    }

    private byte[] handshake(String token) {
        return ("GET /ws?token=" + token + " HTTP/1.1\r\n"
                        + "Host: localhost:" + port + "\r\n"
                        + "Upgrade: websocket\r\n"
                        + "Connection: Upgrade\r\n"
                        + "Sec-WebSocket-Key: " + Base64.getEncoder().encodeToString(new byte[16]) + "\r\n"
                        + "Sec-WebSocket-Version: 13\r\n\r\n")
                .getBytes(StandardCharsets.US_ASCII);
    }
}
