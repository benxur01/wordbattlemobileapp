package uz.wordbattle.admin;

import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import java.io.IOException;
import java.net.InetAddress;
import java.net.UnknownHostException;
import java.util.Collections;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import org.apache.catalina.connector.Request;
import org.apache.catalina.connector.Response;
import org.apache.catalina.valves.ValveBase;
import org.springframework.boot.web.embedded.tomcat.TomcatServletWebServerFactory;
import org.springframework.boot.web.server.WebServerFactoryCustomizer;
import org.springframework.core.Ordered;
import org.springframework.stereotype.Component;
import uz.wordbattle.config.AppProperties;

/**
 * Whether a request was made on the machine the server runs on, for {@code
 * wordbattle.admin.local-only}.
 *
 * <p>The connection alone does not tell: a tunnel or a proxy on the same machine
 * connects from it as well, with a stranger at its other end. What does is
 * everything together —
 *
 * <ul>
 *   <li>the connection comes from the machine itself;
 *   <li>nothing in the request says that it has been passed on. A proxy adds
 *       that by itself, Cloudflare several times over;
 *   <li>and the address that was asked for is the machine's own name for itself,
 *       which a site in the operator's own browser cannot arrange either.
 * </ul>
 *
 * <p>Each of the three can only turn a request away, so there is nothing a caller
 * could add that would let one in: what they would have to do is take out what
 * the proxy writes behind them. Whatever is not recognised is refused. The one
 * thing this cannot see is a tunnel that passes bytes and not requests ({@code
 * ssh -R}, for instance), since it leaves no trace in them: such a tunnel must
 * not lead to this port.
 *
 * <p>All of it is looked at before anything else in Tomcat, because Tomcat's own
 * {@code RemoteIpValve} — there with {@code FORWARD_HEADERS_STRATEGY=native} —
 * puts the address a proxy names in the place of the connection's, and takes
 * {@code X-Forwarded-For} out of the request again. What was found is left on the
 * request, and a request with nothing left on it is not a local one.
 */
@Component
class LocalRequests implements WebServerFactoryCustomizer<TomcatServletWebServerFactory>, Ordered {

    private static final String LOCAL = LocalRequests.class.getName();

    private static final Set<String> SIGNS_OF_A_PROXY =
            Set.of("forwarded", "via", "x-real-ip", "true-client-ip", "x-client-ip", "x-cluster-client-ip", "cdn-loop");

    /** Of Cloudflare, of every proxy that follows the custom, and of the tunnels people try things out with. */
    private static final List<String> PREFIXES_OF_A_PROXY = List.of("cf-", "x-forwarded-", "x-original-", "ngrok-");

    private static final Set<String> OWN_NAMES = Set.of("localhost", "127.0.0.1", "::1", "[::1]", "0:0:0:0:0:0:0:1");

    private final boolean localOnly;

    LocalRequests(AppProperties props) {
        this.localOnly = props.admin().localOnly();
    }

    /** What the valve below found. */
    static boolean isLocal(HttpServletRequest request) {
        return Boolean.TRUE.equals(request.getAttribute(LOCAL));
    }

    /** Ahead of Spring Boot's own, which is the one that adds {@code RemoteIpValve}. */
    @Override
    public int getOrder() {
        return -1;
    }

    @Override
    public void customize(TomcatServletWebServerFactory tomcat) {
        if (!localOnly) return;
        tomcat.addEngineValves(new ValveBase(true) {
            @Override
            public void invoke(Request request, Response response) throws IOException, ServletException {
                request.setAttribute(LOCAL, looksLocal(request));
                getNext().invoke(request, response);
            }
        });
    }

    static boolean looksLocal(HttpServletRequest request) {
        for (String header : Collections.list(request.getHeaderNames())) {
            String name = header.toLowerCase(Locale.ROOT);
            if (SIGNS_OF_A_PROXY.contains(name)) return false;
            if (PREFIXES_OF_A_PROXY.stream().anyMatch(name::startsWith)) return false;
        }
        String host = request.getServerName();
        return host != null
                && OWN_NAMES.contains(host.toLowerCase(Locale.ROOT))
                && isThisMachine(request.getRemoteAddr());
    }

    private static boolean isThisMachine(String address) {
        // Only what is an address already, so that no name is ever looked up.
        if (address == null || !address.matches("[0-9.]+|[0-9A-Fa-f:.%]+")) return false;
        try {
            return InetAddress.getByName(address).isLoopbackAddress();
        } catch (UnknownHostException e) {
            return false;
        }
    }
}
