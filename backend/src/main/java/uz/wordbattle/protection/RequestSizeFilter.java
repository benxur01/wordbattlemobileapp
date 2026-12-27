package uz.wordbattle.protection;

import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ReadListener;
import jakarta.servlet.ServletException;
import jakarta.servlet.ServletInputStream;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletRequestWrapper;
import jakarta.servlet.http.HttpServletResponse;
import java.io.BufferedReader;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.nio.charset.Charset;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.Locale;
import org.springframework.core.Ordered;
import org.springframework.core.annotation.Order;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.lang.NonNull;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;
import uz.wordbattle.common.ApiException;
import uz.wordbattle.config.AppProperties;

/**
 * The first thing any request meets: how much of it there may be.
 *
 * <p>Nothing used to say. Tomcat holds a form to two megabytes and leaves every
 * other body alone, and Jackson reads whatever it is given, so forty sign-ins at
 * once with twenty megabytes in each were enough to kill the server — from
 * somebody with no account, on routes no limit was in front of.
 *
 * <p>A body that says how long it is is refused before any of it is read. One
 * that does not, being sent in chunks, is counted as it is read, and is read
 * only when somebody asks for it: a request that has no business here, or comes
 * too often, is turned away with its body still outside. The time is limited
 * along with the length, or a caller could keep a thread for a day by sending a
 * byte of its 32 kilobytes now and then.
 *
 * <p>The API speaks JSON, so a form or a file is refused outright rather than
 * held to rules of its own. And a zero byte in an address is refused here for
 * the whole of the API: nothing a player types has one, and PostgreSQL takes it
 * in no text — see {@link BrokenText} for the same thing in a body.
 */
@Component
@Order(Ordered.HIGHEST_PRECEDENCE)
public class RequestSizeFilter extends OncePerRequestFilter {

    private final long maxBody;
    private final Duration timeout;
    private final ObjectMapper mapper;

    public RequestSizeFilter(AppProperties props, ObjectMapper mapper) {
        this.maxBody = props.protection().requests().maxBody().toBytes();
        this.timeout = props.protection().requests().bodyTimeout();
        this.mapper = mapper;
    }

    @Override
    protected void doFilterInternal(
            @NonNull HttpServletRequest request,
            @NonNull HttpServletResponse response,
            @NonNull FilterChain chain)
            throws ServletException, IOException {
        if (hasZeroByte(request.getRequestURI()) || hasZeroByte(request.getQueryString())) {
            Refusals.write(response, mapper, HttpStatus.BAD_REQUEST, "bad_request", "So'rov noto'g'ri");
            return;
        }
        long declared = request.getContentLengthLong();
        if (maxBody > 0 && declared > maxBody) {
            // What is on its way is not worth waiting for either.
            response.setHeader(HttpHeaders.CONNECTION, "close");
            ApiException refusal = tooLarge();
            Refusals.write(response, mapper, refusal.status(), refusal.code(), refusal.getMessage());
            return;
        }
        boolean hasBody = declared > 0 || request.getHeader(HttpHeaders.TRANSFER_ENCODING) != null;
        if (hasBody && isForm(request.getContentType())) {
            Refusals.write(
                    response,
                    mapper,
                    HttpStatus.UNSUPPORTED_MEDIA_TYPE,
                    "unsupported_media_type",
                    "So'rov formati qo'llab-quvvatlanmaydi");
            return;
        }
        chain.doFilter(hasBody && maxBody > 0 ? new LimitedRequest(request) : request, response);
    }

    /** Escaped, which is the only way there is one: Tomcat itself refuses it as it is. */
    private static boolean hasZeroByte(String address) {
        return address != null && address.contains("%00");
    }

    private static boolean isForm(String contentType) {
        if (contentType == null) return false;
        String type = contentType.strip().toLowerCase(Locale.ROOT);
        return type.startsWith("application/x-www-form-urlencoded") || type.startsWith("multipart/");
    }

    private static ApiException tooLarge() {
        return new ApiException(HttpStatus.PAYLOAD_TOO_LARGE, "payload_too_large", "So'rov hajmi juda katta");
    }

    /** Raised out of {@link #getInputStream}, which is asked for inside the dispatcher: the answer is written there. */
    private final class LimitedRequest extends HttpServletRequestWrapper {

        private byte[] body;

        LimitedRequest(HttpServletRequest request) {
            super(request);
        }

        @Override
        public ServletInputStream getInputStream() throws IOException {
            if (body == null) body = readWhole(super.getInputStream());
            return new BufferedBody(body);
        }

        @Override
        public BufferedReader getReader() throws IOException {
            Charset charset = getCharacterEncoding() == null
                    ? StandardCharsets.UTF_8
                    : Charset.forName(getCharacterEncoding());
            return new BufferedReader(new InputStreamReader(getInputStream(), charset));
        }

        private byte[] readWhole(InputStream in) throws IOException {
            long startedAt = System.nanoTime();
            ByteArrayOutputStream whole = new ByteArrayOutputStream(1024);
            byte[] piece = new byte[4096];
            for (int read = in.read(piece); read >= 0; read = in.read(piece)) {
                if (whole.size() + read > maxBody) throw tooLarge();
                whole.write(piece, 0, read);
                if (System.nanoTime() - startedAt > timeout.toNanos()) {
                    throw new ApiException(
                            HttpStatus.REQUEST_TIMEOUT, "request_timeout", "So'rov juda sekin yuborildi");
                }
            }
            return whole.toByteArray();
        }
    }

    private static final class BufferedBody extends ServletInputStream {

        private final ByteArrayInputStream body;

        BufferedBody(byte[] body) {
            this.body = new ByteArrayInputStream(body);
        }

        @Override
        public int read() {
            return body.read();
        }

        @Override
        public int read(@NonNull byte[] into, int offset, int length) {
            return body.read(into, offset, length);
        }

        @Override
        public boolean isFinished() {
            return body.available() == 0;
        }

        @Override
        public boolean isReady() {
            return true;
        }

        @Override
        public void setReadListener(ReadListener listener) {
            throw new UnsupportedOperationException("The body has been read already");
        }
    }
}
