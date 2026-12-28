package uz.wordbattle.protection;

import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import tools.jackson.databind.ObjectMapper;
import uz.wordbattle.common.ApiError;

/**
 * A refusal written by a filter. Written rather than thrown, because a filter
 * runs outside the dispatcher and {@code GlobalExceptionHandler} never sees what
 * it raises; the body is the shape every other failure has, so the app reads the
 * message off it the way it reads any other.
 */
public final class Refusals {

    private Refusals() {}

    public static void write(
            HttpServletResponse response, ObjectMapper mapper, HttpStatus status, String code, String message)
            throws IOException {
        response.setStatus(status.value());
        response.setContentType(MediaType.APPLICATION_JSON_VALUE);
        // Made first and then sent: a caller who has hung up meanwhile is an
        // IOException, as Tomcat expects it to be, and not one of Jackson's.
        response.getOutputStream().write(mapper.writeValueAsBytes(ApiError.of(code, message)));
    }
}
