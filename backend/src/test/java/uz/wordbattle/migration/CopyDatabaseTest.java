package uz.wordbattle.migration;

import static org.assertj.core.api.Assertions.assertThat;

import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.security.CodeSource;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import org.flywaydb.core.Flyway;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

/**
 * deploy/render/CopyDatabase.java, which every player's account goes through
 * once and every backup is made with. Started as its scripts start it, a program
 * of its own, on databases made up here.
 */
class CopyDatabaseTest {

    private static final String OWNER = "copy_game";
    private static final String PASSWORD = "nusxa-uchun-parol-'\"$";
    private static final String SOURCE = "copy_source";

    /** What a careless copy would change: a tab, a line's end, `\N`, quotes, signs beyond 16 bits. */
    private static final String AWKWARD = "emoji 🏆👩‍👩‍👧, o‘g‘il\tтаб\n\\N \\. '\"\\ \r oxiri ";

    private record Finished(int code, String said) {}

    @BeforeAll
    static void fillTheSource() throws Exception {
        try (Connection connection = open(MigrationDatabase.jdbcUrl(), MigrationDatabase.username(), MigrationDatabase.password());
                Statement statement = connection.createStatement()) {
            statement.execute("create role " + OWNER + " login createdb password '" + PASSWORD.replace("'", "''") + "'");
            statement.execute("create database " + SOURCE + " owner " + OWNER);
        }
        migrate(SOURCE, "public");
        try (Connection connection = open(SOURCE);
                Statement statement = connection.createStatement()) {
            try (PreparedStatement user = connection.prepareStatement(
                    "insert into users (nickname, display_name, city, rating, created_at, last_played_on, last_seen_at,"
                            + " rating_period_at) values (?, ?, ?, ?, ?::timestamptz, ?::date, now(), now())")) {
                for (Object[] row : new Object[][] {
                    {"aziza", AWKWARD, null, 1200.1, "2026-01-01 00:00:00.123456+05", "2026-12-31"},
                    // A number whose shortest spelling is all of its digits, and an hour that is another day elsewhere.
                    {"Bekzod_1", "", "", 1499.9999999999998, "1999-12-31 23:59:59.999999+00", null},
                    {null, "\\N", "Toshkent", 1e-300, "2026-06-15 04:59:59+05", "0001-01-01"},
                }) {
                    for (int i = 0; i < row.length; i++) user.setObject(i + 1, row[i]);
                    user.execute();
                }
            }
            statement.execute("insert into friendships (user_id, friend_id) values (1, 2), (2, 1)");
            statement.execute("insert into practice_words (word, ipa, meaning) values ('apple', '/ˈæpəl/', 'olma')");
            // Ids that have been given out and taken back are not given out again.
            statement.execute("select setval('matches_id_seq', 4711)");
            statement.execute("select setval('users_id_seq', 90)");
        }
    }

    /** The move as the guide has it: the server has been started on the new database, and stopped. */
    @Test
    void movesThePlayersIntoADatabaseTheServerHasMade() throws Exception {
        createDatabase("copy_moved");
        migrate("copy_moved", "wordbattle");
        run("copy_moved", "insert into wordbattle.practice_words (word, ipa, meaning) values ('pear', '-', 'nok')");

        Finished moved = copy(SOURCE, "public", "copy_moved", "wordbattle");

        assertThat(moved.code).as(moved.said).isZero();
        assertSame(SOURCE, "public", "copy_moved", "wordbattle");
        assertThat(ask("copy_moved", "select display_name from wordbattle.users where id = 1")).containsExactly(AWKWARD);
        assertThat(ask("copy_moved", "select nextval('wordbattle.matches_id_seq')")).containsExactly("4712");
        assertThat(moved.said).doesNotContain(PASSWORD).doesNotContain("aziza").contains("farq yo'q");

        // And never again over the players who are there now.
        Finished again = copy(SOURCE, "public", "copy_moved", "wordbattle");
        assertThat(again.code).isEqualTo(1);
        assertThat(again.said).contains("bo'sh emas");
        assertSame(SOURCE, "public", "copy_moved", "wordbattle");
    }

    /** A backup and back: a database that is made for it, twice over, and what Flyway thinks of the last. */
    @Test
    void makesTheDatabaseWhereThereIsNone() throws Exception {
        Finished backup = copy(SOURCE, "public", "copy_backup", "wordbattle", "--create");
        assertThat(backup.code).as(backup.said).isZero();
        Finished restored = copy("copy_backup", "wordbattle", "copy_restored", "public", "--create");
        assertThat(restored.code).as(restored.said).isZero();

        assertSame(SOURCE, "public", "copy_backup", "wordbattle");
        assertSame(SOURCE, "public", "copy_restored", "public");
        assertThat(ask("copy_restored", "select nextval('users_id_seq')")).containsExactly("91");
        assertThat(flyway("copy_restored", "public").validateWithResult().validationSuccessful).isTrue();
        assertThat(flyway("copy_restored", "public").migrate().migrationsExecuted).isZero();
        assertThat(flyway("copy_backup", "wordbattle").migrate().migrationsExecuted).isZero();
    }

    @Test
    void refusesADatabaseOfAnotherVersion() throws Exception {
        createDatabase("copy_older");
        Flyway.configure()
                .dataSource(url("copy_older"), OWNER, PASSWORD)
                .defaultSchema("public")
                .target("23")
                .load()
                .migrate();

        Finished refused = copy(SOURCE, "public", "copy_older", "public");

        assertThat(refused.code).isEqualTo(1);
        assertThat(refused.said).contains("manba V24, nishon V23");
        assertThat(ask("copy_older", "select count(*) from users")).containsExactly("0");
    }

    /** Whatever goes wrong halfway, nothing has come over. */
    @Test
    void leavesNothingBehindWhenItFails() throws Exception {
        createDatabase("copy_failing");
        migrate("copy_failing", "wordbattle");
        run("copy_failing", "alter table wordbattle.friendships add constraint nobody check (user_id < 0)");

        Finished failed = copy(SOURCE, "public", "copy_failing", "wordbattle");

        assertThat(failed.code).isEqualTo(1);
        assertThat(failed.said).contains("Hech narsa ko'chirilmadi").doesNotContain("aziza").doesNotContain("Failing row");
        assertThat(ask("copy_failing", "select count(*) from wordbattle.users")).containsExactly("0");
    }

    @Test
    void refusesToShowSupabasesPublicOrToTrustWhoeverAnswers() throws Exception {
        String pooler = "jdbc:postgresql://aws-0-eu-central-1.pooler.supabase.com:5432/postgres";

        assertThat(start(url(SOURCE), "public", pooler, "wordbattle").said).contains("sslmode=verify-full");
        assertThat(start(url(SOURCE), "public", pooler + "?sslmode=verify-full&sslrootcert=/none", "public").said)
                .contains("public bo'lmasin");
    }

    // --------------------------------------------------------------- helpers

    private static Finished copy(String from, String fromSchema, String to, String toSchema, String... options)
            throws Exception {
        return start(url(from), fromSchema, url(to), toSchema, options);
    }

    private static Finished start(String from, String fromSchema, String to, String toSchema, String... options)
            throws Exception {
        CodeSource driver = Class.forName("org.postgresql.Driver").getProtectionDomain().getCodeSource();
        List<String> command = new ArrayList<>(List.of(
                Path.of(System.getProperty("java.home"), "bin", "java").toString(),
                "-cp",
                Path.of(driver.getLocation().toURI()).toString(),
                "deploy/render/CopyDatabase.java",
                "--backend",
                "."));
        command.addAll(List.of(options));
        ProcessBuilder program = new ProcessBuilder(command).redirectErrorStream(true);
        program.environment().putAll(Map.of(
                "FROM_URL", from, "FROM_USER", OWNER, "FROM_PASSWORD", PASSWORD, "FROM_SCHEMA", fromSchema,
                "TO_URL", to, "TO_USER", OWNER, "TO_PASSWORD", PASSWORD, "TO_SCHEMA", toSchema));
        Process running = program.start();
        String said = new String(running.getInputStream().readAllBytes(), StandardCharsets.UTF_8);
        return new Finished(running.waitFor(), said);
    }

    /** Asked in another way than the program itself asks: row by row, as text. */
    private static void assertSame(String one, String oneSchema, String other, String otherSchema) throws SQLException {
        List<String> tables = ask(one, "select table_name from information_schema.tables where table_schema = '"
                + oneSchema + "' and table_name <> 'flyway_schema_history'");
        assertThat(tables).hasSize(22);
        for (String table : tables) {
            String rows = "select t::text from %s." + table + " t order by 1";
            assertThat(ask(other, rows.formatted(otherSchema))).as(table).isEqualTo(ask(one, rows.formatted(oneSchema)));
        }
    }

    private static void createDatabase(String name) throws SQLException {
        try (Connection connection = open("postgres");
                Statement statement = connection.createStatement()) {
            statement.execute("create database " + name);
        }
    }

    private static void migrate(String database, String schema) {
        flyway(database, schema).migrate();
    }

    private static Flyway flyway(String database, String schema) {
        return Flyway.configure()
                .dataSource(url(database), OWNER, PASSWORD)
                .defaultSchema(schema)
                .load();
    }

    private static void run(String database, String sql) throws SQLException {
        try (Connection connection = open(database);
                Statement statement = connection.createStatement()) {
            statement.execute(sql);
        }
    }

    private static List<String> ask(String database, String sql) throws SQLException {
        try (Connection connection = open(database);
                Statement statement = connection.createStatement();
                ResultSet row = statement.executeQuery(sql)) {
            List<String> answers = new ArrayList<>();
            while (row.next()) answers.add(row.getString(1));
            return answers;
        }
    }

    private static Connection open(String database) throws SQLException {
        return open(url(database), OWNER, PASSWORD);
    }

    private static Connection open(String url, String user, String password) throws SQLException {
        return DriverManager.getConnection(url, user, password);
    }

    private static String url(String database) {
        return MigrationDatabase.jdbcUrl().replaceFirst("(jdbc:postgresql://[^/]+/).*", "$1" + database);
    }
}
