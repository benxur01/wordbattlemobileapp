package uz.wordbattle.protection;

import jakarta.servlet.http.HttpServletRequest;
import java.net.Inet6Address;
import java.net.InetAddress;
import java.net.UnknownHostException;
import java.util.HexFormat;

/**
 * Whose allowance a request is taken out of, as far as its address can say.
 *
 * <p>{@code X-Forwarded-For} is deliberately not read here: with nothing in
 * front of the server the header could only arrive from the caller, and honouring
 * it would hand every caller a fresh allowance per attempt by writing a new
 * address on each one.
 *
 * <p>A reverse proxy in front turns that around — without the header every
 * player in the world shares a single allowance belonging to the proxy. That
 * case is handled one layer down rather than here, by {@code
 * server.forward-headers-strategy=native} (see application.yml): Tomcat's {@code
 * RemoteIpValve} rewrites the remote address from the header before any filter
 * runs, and only when the request's peer is a trusted proxy — which is why the
 * API port then has to be reachable through the proxy alone. The default, {@code
 * none}, leaves the header unread, and this sees the TCP peer.
 *
 * <p>Of an IPv6 address only the first 64 bits count. The rest is the
 * customer's own to choose: one line at home has as many addresses as it likes,
 * and would have had a new allowance with every one of them.
 */
public final class ClientAddress {

    private static final int NETWORK_BYTES = 8;

    private ClientAddress() {}

    public static String of(HttpServletRequest request) {
        return keyOf(request.getRemoteAddr());
    }

    static String keyOf(String address) {
        if (address == null) return "";
        // A colon is in every IPv6 address and in no host name, so this never
        // becomes a question to a name server.
        if (address.indexOf(':') < 0) return address;
        try {
            InetAddress parsed = InetAddress.getByName(address);
            return parsed instanceof Inet6Address
                    ? HexFormat.of().formatHex(parsed.getAddress(), 0, NETWORK_BYTES)
                    // An IPv4 address written as an IPv6 one is still that address.
                    : parsed.getHostAddress();
        } catch (UnknownHostException e) {
            return address;
        }
    }
}
