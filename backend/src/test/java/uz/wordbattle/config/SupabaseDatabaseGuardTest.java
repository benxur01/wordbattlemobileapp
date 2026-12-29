package uz.wordbattle.config;

import static org.assertj.core.api.Assertions.assertThatCode;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.NullSource;
import org.junit.jupiter.params.provider.ValueSource;

class SupabaseDatabaseGuardTest {

    private static final String POOLER = "jdbc:postgresql://aws-0-eu-central-1.pooler.supabase.com:5432/postgres";
    private static final String CHECKED = "?sslmode=verify-full&sslrootcert=/etc/secrets/supabase.crt";

    @ParameterizedTest
    @NullSource
    @ValueSource(strings = {"", " ", "public", "PUBLIC"})
    void refusesTheSchemaTheWebCanRead(String schema) {
        assertThatThrownBy(() -> SupabaseDatabaseGuard.verify(POOLER + CHECKED, schema))
                .isInstanceOf(IllegalStateException.class)
                .hasMessageContaining("DB_SCHEMA=wordbattle");
    }

    @ParameterizedTest
    @ValueSource(
            strings = {
                "",
                "?sslmode=require",
                "?sslmode=verify-ca&sslrootcert=/etc/secrets/supabase.crt",
                "?sslrootcert=/etc/secrets/supabase.crt",
                "?application_name=sslmode=verify-full",
                "?sslmode=verify-full-not"
            })
    void refusesAConnectionThatChecksNobody(String parameters) {
        assertThatThrownBy(() -> SupabaseDatabaseGuard.verify(POOLER + parameters, "wordbattle"))
                .isInstanceOf(IllegalStateException.class)
                .hasMessageContaining("sslmode=verify-full");
    }

    @Test
    void refusesThePoolerThatForgetsTheSchema() {
        assertThatThrownBy(() -> SupabaseDatabaseGuard.verify(POOLER.replace("5432", "6543") + CHECKED, "wordbattle"))
                .isInstanceOf(IllegalStateException.class)
                .hasMessageContaining("Session pooler");
    }

    @Test
    void knowsSupabaseHoweverItIsWritten() {
        for (String host : new String[] {
            "db.abcdefgh.supabase.co", "AWS-0-EU-CENTRAL-1.POOLER.SUPABASE.COM", "10.0.0.1:5432,db.abcdefgh.supabase.co:5432"
        }) {
            assertThatThrownBy(() -> SupabaseDatabaseGuard.verify("jdbc:postgresql://" + host + "/postgres", "public"))
                    .as(host)
                    .isInstanceOf(IllegalStateException.class);
        }
    }

    @Test
    void acceptsItSetUpAsTheGuideSays() {
        assertThatCode(() -> SupabaseDatabaseGuard.verify(POOLER + CHECKED, "wordbattle")).doesNotThrowAnyException();
    }

    @ParameterizedTest
    @NullSource
    @ValueSource(
            strings = {
                "jdbc:postgresql://localhost:5432/wordbattle",
                "jdbc:postgresql://db:5432/wordbattle",
                "jdbc:postgresql://supabase.com.example.org/wordbattle",
                "jdbc:h2:mem:wordbattle;MODE=PostgreSQL"
            })
    void leavesEveryOtherDatabaseAlone(String url) {
        assertThatCode(() -> SupabaseDatabaseGuard.verify(url, "public")).doesNotThrowAnyException();
    }
}
