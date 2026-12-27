package uz.wordbattle.protection;

import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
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
        mapper.writeValue(response.getOutputStream(), ApiError.of(code, message));
    }
}
