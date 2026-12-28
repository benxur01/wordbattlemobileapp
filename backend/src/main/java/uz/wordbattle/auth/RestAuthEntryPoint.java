package uz.wordbattle.auth;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import org.springframework.http.HttpStatus;
import org.springframework.security.core.AuthenticationException;
import org.springframework.security.web.AuthenticationEntryPoint;
import org.springframework.stereotype.Component;
import tools.jackson.databind.ObjectMapper;
import uz.wordbattle.protection.Refusals;

/**
 * Without this Spring answers a missing token with 403, which tells a mobile
 * client "you may not" rather than "log in again". 401 is what the app watches
 * for to send the player back to onboarding.
 */
@Component
public class RestAuthEntryPoint implements AuthenticationEntryPoint {

    private final ObjectMapper mapper;

    public RestAuthEntryPoint(ObjectMapper mapper) {
        this.mapper = mapper;
    }

    @Override
    public void commence(
            HttpServletRequest request, HttpServletResponse response, AuthenticationException authException)
            throws IOException {
        Refusals.write(response, mapper, HttpStatus.UNAUTHORIZED, "unauthorized", "Avtorizatsiya talab qilinadi");
    }
}
