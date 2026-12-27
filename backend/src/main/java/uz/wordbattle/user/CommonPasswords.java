package uz.wordbattle.user;

import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;
import java.util.Locale;
import java.util.Set;
import java.util.stream.Collectors;
import org.springframework.core.io.ClassPathResource;

/**
 * The passwords everybody has, out of {@code auth/common-passwords.txt}. Ten
 * guesses are all an account may be tried with in a quarter of an hour, and
 * these are the ten — so what is on the list matters more than how long it is.
 */
final class CommonPasswords {

    private static final Set<String> ALL = load("auth/common-passwords.txt");

    private CommonPasswords() {}

    /** In any case: a capital at the beginning is the second guess and not a secret. */
    static boolean contain(String password) {
        return ALL.contains(password.strip().toLowerCase(Locale.ROOT));
    }

    private static Set<String> load(String path) {
        try (InputStream in = new ClassPathResource(path).getInputStream();
                BufferedReader lines = new BufferedReader(new InputStreamReader(in, StandardCharsets.UTF_8))) {
            return lines.lines()
                    .map(String::strip)
                    .filter(line -> !line.isEmpty() && !line.startsWith("#"))
                    .collect(Collectors.toUnmodifiableSet());
        } catch (IOException e) {
            throw new UncheckedIOException(e);
        }
    }
}
