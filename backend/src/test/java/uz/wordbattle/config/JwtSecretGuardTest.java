package uz.wordbattle.config;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatCode;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import org.junit.jupiter.api.Test;

class JwtSecretGuardTest {

    private static final String DEV = "local-dev-secret-that-is-at-least-32-bytes-long-for-hs256!";
    private static final String TEST = "test-secret-that-is-long-enough-for-hs256-signing!!";

    /** The one it looks for has to be the one that ships. */
    @Test
    void theDevelopmentSecretIsTheOneInTheFile() throws IOException {
        assertThat(Files.readString(Path.of("src/main/resources/application-dev.yml"))).contains("secret: " + DEV);
        assertThat(Files.readString(Path.of("src/test/resources/application.yml"))).contains("secret: " + TEST);
    }

    @Test
    void aPublishedSecretSignsNothingOutsideDevelopment() {
        assertThatCode(() -> JwtSecretGuard.verify(DEV, true, false)).doesNotThrowAnyException();
        assertThatThrownBy(() -> JwtSecretGuard.verify(DEV, false, false)).hasMessageContaining("JWT_SECRET");
        assertThatThrownBy(() -> JwtSecretGuard.verify(" " + DEV + " ", false, true)).hasMessageContaining("JWT_SECRET");
        assertThatThrownBy(() -> JwtSecretGuard.verify(DEV, true, true)).hasMessageContaining("JWT_SECRET");
        assertThatThrownBy(() -> JwtSecretGuard.verify(TEST, false, true)).hasMessageContaining("JWT_SECRET");
        assertThatCode(() -> JwtSecretGuard.verify(TEST, false, false)).doesNotThrowAnyException();
        assertThatCode(() -> JwtSecretGuard.verify("z".repeat(48), false, true)).doesNotThrowAnyException();
    }
}
