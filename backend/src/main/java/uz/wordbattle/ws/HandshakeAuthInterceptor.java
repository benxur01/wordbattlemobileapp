package uz.wordbattle.ws;

import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.util.Map;
import org.apache.tomcat.util.http.InvalidParameterException;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.server.ServerHttpRequest;
import org.springframework.http.server.ServerHttpResponse;
import org.springframework.http.server.ServletServerHttpRequest;
import org.springframework.stereotype.Component;
import org.springframework.web.socket.WebSocketHandler;
import org.springframework.web.socket.server.HandshakeInterceptor;
import uz.wordbattle.auth.JwtService;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.protection.ClientAddress;
import uz.wordbattle.protection.HandshakeLimiter;

/**
 * Authenticates the socket during the handshake.
 *
 * <p>The header is preferred: a token in the query string is written to every
 * proxy and load-balancer access log it passes through, and those logs outlive
 * the session. Native clients can set headers on an upgrade, and ours does.
 *
 * <p>The {@code ?token=} form stays supported because a browser cannot set
 * headers on a WebSocket upgrade at all — a web build has no other option. Where
 * there is no web build it can be switched off, and nothing here ever writes the
 * address of a socket down: see {@link GameSocketHandler} for who else would.
 *
 * <p>How often a connection may be opened is asked twice: of the address before
 * the token is looked at, which costs a question to the database, and of the
 * account once it is known.
 */
@Component
public class HandshakeAuthInterceptor implements HandshakeInterceptor {

    public static final String USER_ID = "userId";

    /** The token itself, for the one more look {@link GameSocketHandler} takes at it once the socket is up. */
    static final String TOKEN = "token";

    private final JwtService jwt;
    private final HandshakeLimiter limiter;
    private final boolean tokenInQuery;

    public HandshakeAuthInterceptor(JwtService jwt, HandshakeLimiter limiter, AppProperties props) {
        this.jwt = jwt;
        this.limiter = limiter;
        this.tokenInQuery = props.protection().handshakes().tokenInQuery();
    }

    @Override
    public boolean beforeHandshake(
            ServerHttpRequest request,
            ServerHttpResponse response,
            WebSocketHandler wsHandler,
            Map<String, Object> attributes) {

        if (request instanceof ServletServerHttpRequest servletRequest
                && !limiter.allowAddress(ClientAddress.of(servletRequest.getServletRequest()))) {
            response.setStatusCode(HttpStatus.TOO_MANY_REQUESTS);
            return false;
        }

        String token = bearerToken(request);
        if (tokenInQuery && token == null && request instanceof ServletServerHttpRequest servletRequest) {
            try {
                token = servletRequest.getServletRequest().getParameter("token");
            } catch (InvalidParameterException e) {
                // Of some other parameter. Tomcat gives out none then, and the token is looked for below.
            }
        }
        if (tokenInQuery && token == null) {
            String query = request.getURI().getQuery();
            if (query != null) {
                for (String pair : query.split("&")) {
                    if (pair.startsWith("token=")) {
                        token = URLDecoder.decode(pair.substring("token=".length()), StandardCharsets.UTF_8);
                    }
                }
            }
        }

        Long userId = jwt.userIdFrom(token).orElse(null);
        if (userId == null) return false;
        if (!limiter.allowAccount(userId)) {
            response.setStatusCode(HttpStatus.TOO_MANY_REQUESTS);
            return false;
        }
        attributes.put(USER_ID, userId);
        attributes.put(TOKEN, token);
        return true;
    }

    private String bearerToken(ServerHttpRequest request) {
        String header = request.getHeaders().getFirst(HttpHeaders.AUTHORIZATION);
        return header != null && header.startsWith("Bearer ") ? header.substring("Bearer ".length()) : null;
    }

    @Override
    public void afterHandshake(
            ServerHttpRequest request, ServerHttpResponse response, WebSocketHandler wsHandler, Exception exception) {
        // nothing to do
    }
}
