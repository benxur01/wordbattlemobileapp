package uz.wordbattle.config;

import java.util.Arrays;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.flywaydb.core.api.configuration.FluentConfiguration;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.flyway.autoconfigure.FlywayConfigurationCustomizer;
import org.springframework.stereotype.Component;

/**
 * Refuses to put the players into a Supabase database in the two ways that leave
 * them lying open, neither of which would show in anything.
 *
 * <p>Supabase hands out what is in the schema {@code public} over the web, to
 * whoever has the project's publishable key, and that key is meant to be
 * published. A table made in its dashboard is locked there; one made by a
 * migration is not. So the tables belong in a schema of their own ({@code
 * DB_SCHEMA}), which the web side is not told of and has no right to.
 *
 * <p>And the connection goes over the public internet. {@code sslmode=require}
 * hides it from somebody who listens, but takes the word of whoever answers, and
 * the first thing said to them is the password. {@code verify-full} checks the
 * certificate against the one downloaded from the dashboard.
 *
 * <p>For every profile: a laptop pointed at that database is as good a way to
 * make the mistake as the server is.
 *
 * <p>A customizer of Flyway only so that Spring makes this one before it makes
 * Flyway. The guards beside it may look on after the tables have been made, and
 * this one is about where they are made.
 */
@Component
public class SupabaseDatabaseGuard implements FlywayConfigurationCustomizer {

    private static final Pattern URL = Pattern.compile("jdbc:postgresql://([^/?]*)[^?]*(?:\\?(.*))?", Pattern.DOTALL);

    /** Its pooler hands a connection to somebody else after every transaction, the schema set on it included. */
    private static final String TRANSACTION_POOLER = ":6543";

    public SupabaseDatabaseGuard(
            @Value("${spring.datasource.url:}") String url,
            @Value("${spring.datasource.hikari.schema:}") String schema) {
        verify(url, schema);
    }

    @Override
    public void customize(FluentConfiguration configuration) {
        // Being made in time was all.
    }

    static void verify(String url, String schema) {
        Matcher parts = URL.matcher(url == null ? "" : url.trim());
        if (!parts.matches()) return;
        String hosts = parts.group(1).toLowerCase(Locale.ROOT);
        if (Arrays.stream(hosts.split(",")).noneMatch(SupabaseDatabaseGuard::isSupabase)) return;

        if (schema == null || schema.isBlank() || "public".equalsIgnoreCase(schema.trim())) {
            throw new IllegalStateException(
                    "DB_SCHEMA berilmagan yoki public. Supabase public sxemasidagi jadvallarni internetga (Data API) "
                            + "ochib qo'yadi — hamma akkauntni istalgan odam o'qiy olardi. Bering:  DB_SCHEMA=wordbattle");
        }
        if (Arrays.stream((parts.group(2) == null ? "" : parts.group(2)).split("&"))
                .noneMatch("sslmode=verify-full"::equals)) {
            throw new IllegalStateException(
                    "DB_URL da sslmode=verify-full yo'q — server baza paroli va o'yinchilar ma'lumotini kimga "
                            + "berayotganini tekshirmaydi. Qo'shing:  "
                            + "?sslmode=verify-full&sslrootcert=<Supabase'dan yuklangan sertifikat yo'li>");
        }
        if (hosts.contains(TRANSACTION_POOLER)) {
            throw new IllegalStateException(
                    "DB_URL da 6543-port (transaction pooler) — server u bilan ishlay olmaydi. "
                            + "«Session pooler» manzilini oling: porti 5432.");
        }
    }

    private static boolean isSupabase(String host) {
        return host.replaceFirst(":\\d+$", "").matches(".*\\.supabase\\.(com|co)");
    }
}
