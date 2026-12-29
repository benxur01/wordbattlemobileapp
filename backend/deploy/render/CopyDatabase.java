import java.io.BufferedReader;
import java.io.Console;
import java.io.IOException;
import java.io.StringReader;
import java.math.BigInteger;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Properties;
import java.util.Set;
import java.util.TreeMap;
import java.util.TreeSet;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.stream.Collectors;
import java.util.stream.Stream;
import java.util.zip.CRC32;
import org.postgresql.PGConnection;
import org.postgresql.copy.CopyIn;
import org.postgresql.copy.CopyManager;
import org.postgresql.copy.CopyOut;

/**
 * Copies everything the game keeps from one PostgreSQL into another: to move the
 * players to a new hosting, to take a backup, and to put one back. Started by
 * copy-database.sh and backup.sh beside it, which find Java and the driver.
 *
 * <p>Both sides are named by the environment: FROM_URL, FROM_USER, FROM_SCHEMA
 * and FROM_PASSWORD, and the same with TO_. A password that is not there is asked
 * for. None is taken as an argument, where every program on the computer could
 * read it, and none is ever printed.
 *
 * <p>The source is read in one transaction that sees it as it was at one moment
 * and cannot change it. The target is written in one as well: at the end of it
 * every table has been read back and compared, and until then nothing in there
 * counts. A target with players in it is refused.
 *
 * <p>The target has its tables already, from the server's own start, or it is
 * empty and the migrations of this repository make them here. Either way both
 * sides have to be at the same one. A server that starts on the copy afterwards
 * finds what Flyway would have left it.
 *
 * <p>pg_dump would do, and it does on the VPS. Here there is none.
 */
public class CopyDatabase {

    private static final String HISTORY = "flyway_schema_history";

    /** Filled by the server at every start, and so the one table that may have rows in a new database. */
    private static final String SEEDED = "practice_words";

    /** What Flyway makes for itself. */
    private static final String HISTORY_TABLE =
            """
            create table flyway_schema_history (
                installed_rank integer not null constraint flyway_schema_history_pk primary key,
                version varchar(50),
                description varchar(200) not null,
                type varchar(20) not null,
                script varchar(1000) not null,
                checksum integer,
                installed_by varchar(100) not null,
                installed_on timestamp not null default now(),
                execution_time integer not null,
                success boolean not null);
            create index flyway_schema_history_s_idx on flyway_schema_history (success);
            """;

    private static final Path MIGRATIONS = Path.of("src", "main", "resources", "db", "migration");

    /** Something the owner has to put right, told without a stack trace. */
    private static final class Refused extends RuntimeException {
        Refused(String message) {
            super(message);
        }
    }

    private record Migration(String version, Integer checksum, String script) {}

    private record Side(String name, String url, String user, String password, String schema) {}

    private record Contents(long rows, String checksum) {}

    public static void main(String[] args) {
        try {
            run(new ArrayList<>(List.of(args)));
        } catch (Refused e) {
            System.err.println("Xato: " + e.getMessage());
            System.exit(1);
        } catch (SQLException e) {
            System.err.println("Baza xatosi: " + firstLineOf(e) + "\nHech narsa ko'chirilmadi.");
            System.exit(1);
        } catch (Exception e) {
            System.err.println("Kutilmagan xato: " + e + "\nHech narsa ko'chirilmadi.");
            System.exit(1);
        }
    }

    private static void run(List<String> options) throws Exception {
        boolean create = options.remove("--create");
        Path backend = Path.of("backend");
        if (options.size() == 2 && options.getFirst().equals("--backend")) {
            backend = Path.of(options.get(1));
        } else if (!options.isEmpty()) {
            throw new Refused("noma'lum: " + String.join(" ", options));
        }
        Side from = side("FROM", "Manba");
        Side to = side("TO", "Nishon");
        if (from.url.equals(to.url) && from.schema.equals(to.schema)) {
            throw new Refused("manba va nishon bitta baza");
        }

        try (Connection source = connect(from)) {
            source.setTransactionIsolation(Connection.TRANSACTION_REPEATABLE_READ);
            source.setReadOnly(true);
            begin(source, from.schema);
            List<Migration> migrations = migrationsOf(source, from.schema);
            if (migrations.isEmpty()) {
                throw new Refused("manbada (" + from.schema + " sxemasi) o'yin jadvallari yo'q");
            }
            warnOfOthers(source);

            if (create) createDatabase(to);
            try (Connection target = connect(to)) {
                try {
                    copy(source, from, target, to, migrations, backend);
                    target.commit();
                } catch (Exception e) {
                    target.rollback();
                    throw e;
                }
            }
            source.rollback();
        }
        System.out.println("Tayyor: hamma jadval solishtirildi, farq yo'q.");
    }

    private static void copy(
            Connection source, Side from, Connection target, Side to, List<Migration> migrations, Path backend)
            throws Exception {
        begin(target, to.schema);
        Set<String> there = tablesOf(target, to.schema);
        if (there.isEmpty()) {
            build(source, target, to.schema, migrations, backend);
        } else {
            requireNobodyIn(target, there);
            List<Migration> own = migrationsOf(target, to.schema);
            if (!versions(own).equals(versions(migrations))) {
                throw new Refused("ikki baza har xil migratsiyada: manba V" + last(migrations) + ", nishon V" + last(own)
                        + ". Ikkalasini ham serverning bitta versiyasi ishga tushirgan bo'lsin.");
            }
        }

        Map<String, List<String>> columns = columnsOf(source, from.schema);
        if (!columns.equals(columnsOf(target, to.schema))) {
            throw new Refused("ikki bazaning jadvallari bir xil emas: " + difference(columns, columnsOf(target, to.schema)));
        }

        List<String> order = parentsFirst(source, from.schema, columns.keySet());
        for (String table : order.reversed()) execute(target, "delete from " + quoted(table));

        System.out.printf("%-26s %10s%n", "Jadval", "Qator");
        Map<String, Contents> sent = new LinkedHashMap<>();
        for (String table : order) sent.put(table, send(source, target, table, columns.get(table)));
        copySequences(source, from.schema, target, to.schema);

        for (String table : order) {
            Contents arrived = read(target, table, columns.get(table));
            if (!arrived.equals(sent.get(table))) {
                throw new Refused(table + " jadvali nishonda boshqacha chiqdi (" + sent.get(table).rows + " va "
                        + arrived.rows + " qator). Hech narsa ko'chirilmadi.");
            }
            System.out.printf("%-26s %10d  %s%n", table, arrived.rows, arrived.checksum);
        }
    }

    // ---------------------------------------------------------------- the two sides

    private static Side side(String prefix, String name) {
        String url = setting(prefix + "_URL", null);
        if (!url.startsWith("jdbc:postgresql://")) throw new Refused(prefix + "_URL jdbc:postgresql:// bilan boshlansin");
        if (url.matches("(?i).*[?&](password|user)=.*")) {
            throw new Refused(prefix + "_URL ichida login yoki parol bo'lmasin");
        }
        String user = setting(prefix + "_USER", null);
        String schema = setting(prefix + "_SCHEMA", "public");
        // As the server itself has it: SupabaseDatabaseGuard.
        if (url.matches("(?i)jdbc:postgresql://[^/?]*\\.supabase\\.(com|co)([:/?].*)?")) {
            if (!url.matches(".*[?&]sslmode=verify-full(&.*)?")) {
                throw new Refused(prefix + "_URL da sslmode=verify-full va sslrootcert yo'q");
            }
            if (schema.equalsIgnoreCase("public")) {
                throw new Refused(prefix + "_SCHEMA public bo'lmasin: Supabase uni internetga ochib qo'yadi");
            }
        }
        String password = System.getenv(prefix + "_PASSWORD");
        if (password == null) {
            Console console = System.console();
            char[] typed = console == null ? null : console.readPassword("%s paroli (%s, ko'rinmaydi): ", name, user);
            if (typed == null) throw new Refused(prefix + "_PASSWORD berilmagan, so'raydigan joy ham yo'q");
            password = new String(typed);
        }
        return new Side(name, url, user, password, schema);
    }

    private static String setting(String name, String otherwise) {
        String value = System.getenv(name);
        if (value != null && !value.isBlank()) return value.trim();
        if (otherwise == null) throw new Refused(name + " berilmagan");
        return otherwise;
    }

    private static Connection connect(Side side) throws SQLException {
        return connect(side, side.url);
    }

    private static Connection connect(Side side, String url) throws SQLException {
        Properties properties = new Properties();
        properties.setProperty("user", side.user);
        properties.setProperty("password", side.password);
        properties.setProperty("ApplicationName", "wordbattle-copy");
        try {
            return DriverManager.getConnection(url, properties);
        } catch (SQLException e) {
            throw new Refused(side.name + " bazaga ulanib bo'lmadi: " + firstLineOf(e));
        }
    }

    /** Text has to come out the same on both sides, whatever either is set to. */
    private static void begin(Connection connection, String schema) throws SQLException {
        connection.setAutoCommit(false);
        connection.setSchema(schema);
        for (String setting : List.of(
                "timezone = 'UTC'", "datestyle = 'ISO'", "intervalstyle = 'postgres'", "extra_float_digits = 3",
                "bytea_output = 'hex'", "statement_timeout = 0", "idle_in_transaction_session_timeout = 0")) {
            execute(connection, "set local " + setting);
        }
    }

    private static void createDatabase(Side to) throws SQLException {
        Matcher url = Pattern.compile("(jdbc:postgresql://[^/]+/)([a-z0-9_]+)(\\?.*)?").matcher(to.url);
        if (!url.matches()) throw new Refused("TO_URL da yangi bazaning nomi yo'q (kichik harf, raqam va _)");
        try (Connection postgres = connect(to, url.group(1) + "postgres" + Objects.toString(url.group(3), ""))) {
            execute(postgres, "create database " + quoted(url.group(2)) + " encoding 'UTF8' template template0");
        }
    }

    /** What they write from now on is not in the copy. */
    private static void warnOfOthers(Connection source) throws SQLException {
        long others = number(
                source,
                "select count(*) from pg_stat_activity where datname = current_database() and pid <> pg_backend_pid()"
                        + " and usename = current_user and application_name like '%JDBC%'");
        if (others > 0) {
            System.out.println("DIQQAT: manba bazaga server ulanib turgan ko'rinadi. Zaxira uchun bu zararsiz. "
                    + "Ko'chirayotgan bo'lsangiz, avval serverni to'xtating: keyingi o'zgarishlar nusxaga tushmaydi.");
        }
    }

    private static void requireNobodyIn(Connection target, Set<String> tables) throws SQLException {
        for (String table : tables) {
            if (table.equals(HISTORY) || table.equals(SEEDED)) continue;
            if (number(target, "select count(*) from (select 1 from " + quoted(table) + " limit 1) one") > 0) {
                throw new Refused("nishon bo'sh emas (" + table + " da qatorlar bor). Ustidan hech qachon yozilmaydi.");
            }
        }
    }

    // ---------------------------------------------------------------- the tables

    private static List<Migration> migrationsOf(Connection connection, String schema) throws SQLException {
        List<Migration> migrations = new ArrayList<>();
        if (!tablesOf(connection, schema).contains(HISTORY)) return migrations;
        // One without a number is Flyway's note that it has made the schema.
        try (Statement statement = connection.createStatement();
                ResultSet row = statement.executeQuery("select version, checksum, script, success from " + HISTORY
                        + " where version is not null order by installed_rank")) {
            while (row.next()) {
                if (!row.getBoolean(4)) throw new Refused("tugamagan migratsiya bor: V" + row.getString(1));
                migrations.add(new Migration(row.getString(1), (Integer) row.getObject(2), row.getString(3)));
            }
        }
        return migrations;
    }

    private static List<String> versions(List<Migration> migrations) {
        return migrations.stream().map(m -> m.version + ":" + m.checksum).toList();
    }

    private static String last(List<Migration> migrations) {
        return migrations.isEmpty() ? "0" : migrations.getLast().version;
    }

    /** The tables, made the way the source's were: by the same files, which is checked. */
    private static void build(
            Connection source, Connection target, String schema, List<Migration> migrations, Path backend)
            throws Exception {
        Path folder = backend.resolve(MIGRATIONS);
        execute(target, "create schema if not exists " + quoted(schema));
        execute(target, HISTORY_TABLE);
        for (Migration migration : migrations) {
            Path file = folder.resolve(migration.script);
            if (!Files.isRegularFile(file)) {
                throw new Refused("bu repoda " + migration.script + " yo'q. Avval: git pull");
            }
            String sql = Files.readString(file);
            if (migration.checksum == null || checksumOf(sql) != migration.checksum) {
                throw new Refused(migration.script + " bu repoda manbani yaratgan faylning o'zi emas");
            }
            execute(target, sql);
        }
        send(source, target, HISTORY, columnsOf(target, schema, true).get(HISTORY), " where version is not null");
        System.out.println("Jadvallar yaratildi: V" + last(migrations));
    }

    /** Flyway's: of the lines, without what ends them. */
    private static int checksumOf(String sql) throws IOException {
        CRC32 crc = new CRC32();
        BufferedReader lines = new BufferedReader(new StringReader(sql));
        for (String line = lines.readLine(); line != null; line = lines.readLine()) {
            crc.update(line.getBytes(StandardCharsets.UTF_8));
        }
        return (int) crc.getValue();
    }

    private static Set<String> tablesOf(Connection connection, String schema) throws SQLException {
        return new TreeSet<>(columnsOf(connection, schema, true).keySet());
    }

    private static Map<String, List<String>> columnsOf(Connection connection, String schema) throws SQLException {
        return columnsOf(connection, schema, false);
    }

    /** By table, each column with its type: all there is but what the database works out by itself. */
    private static Map<String, List<String>> columnsOf(Connection connection, String schema, boolean withHistory)
            throws SQLException {
        Map<String, List<String>> columns = new TreeMap<>();
        try (PreparedStatement query = connection.prepareStatement(
                """
                select c.relname, a.attname, format_type(a.atttypid, a.atttypmod)
                from pg_class c
                join pg_namespace n on n.oid = c.relnamespace
                join pg_attribute a on a.attrelid = c.oid
                where n.nspname = ? and c.relkind in ('r', 'p') and a.attnum > 0
                  and not a.attisdropped and a.attgenerated = ''
                order by c.relname, a.attname
                """)) {
            query.setString(1, schema);
            try (ResultSet row = query.executeQuery()) {
                while (row.next()) {
                    if (!withHistory && row.getString(1).equals(HISTORY)) continue;
                    columns.computeIfAbsent(row.getString(1), table -> new ArrayList<>())
                            .add(row.getString(2) + " " + row.getString(3));
                }
            }
        }
        return columns;
    }

    private static String difference(Map<String, List<String>> one, Map<String, List<String>> other) {
        return Stream.concat(one.keySet().stream(), other.keySet().stream())
                .distinct()
                .filter(table -> !Objects.equals(one.get(table), other.get(table)))
                .collect(Collectors.joining(", "));
    }

    /** So that no row arrives before the one it points at. */
    private static List<String> parentsFirst(Connection connection, String schema, Set<String> tables)
            throws SQLException {
        Map<String, Set<String>> waitsFor = new TreeMap<>();
        tables.forEach(table -> waitsFor.put(table, new TreeSet<>()));
        try (PreparedStatement query = connection.prepareStatement(
                """
                select child.relname, parent.relname
                from pg_constraint f
                join pg_class child on child.oid = f.conrelid
                join pg_class parent on parent.oid = f.confrelid
                join pg_namespace n on n.oid = child.relnamespace
                where f.contype = 'f' and n.nspname = ?
                """)) {
            query.setString(1, schema);
            try (ResultSet row = query.executeQuery()) {
                while (row.next()) waitsFor.get(row.getString(1)).add(row.getString(2));
            }
        }
        Set<String> order = new LinkedHashSet<>();
        while (order.size() < tables.size()) {
            List<String> next = waitsFor.entrySet().stream()
                    .filter(entry -> !order.contains(entry.getKey()) && order.containsAll(entry.getValue()))
                    .map(Map.Entry::getKey)
                    .toList();
            if (next.isEmpty()) throw new Refused("jadvallar bir-biriga aylana bo'lib bog'langan, tartib topilmadi");
            order.addAll(next);
        }
        return List.copyOf(order);
    }

    // ---------------------------------------------------------------- the rows

    private static Contents send(Connection source, Connection target, String table, List<String> columns)
            throws Exception {
        return send(source, target, table, columns, "");
    }

    /** As PostgreSQL itself writes them out and reads them in, so that no value is ever anything else in between. */
    private static Contents send(
            Connection source, Connection target, String table, List<String> columns, String which) throws Exception {
        CopyIn into = copyManager(target).copyIn("copy " + quoted(table) + " (" + names(columns) + ") from stdin");
        try {
            Contents contents = read(source, table, columns, which, row -> into.writeToCopy(row, 0, row.length));
            into.endCopy();
            return contents;
        } finally {
            if (into.isActive()) into.cancelCopy();
        }
    }

    private static Contents read(Connection connection, String table, List<String> columns) throws Exception {
        return read(connection, table, columns, "", row -> {});
    }

    private interface Sink {
        void take(byte[] row) throws SQLException;
    }

    private static Contents read(
            Connection connection, String table, List<String> columns, String which, Sink sink) throws Exception {
        MessageDigest digest = MessageDigest.getInstance("SHA-256");
        // By the whole row, as bytes: two databases need not agree on the alphabet.
        CopyOut out = copyManager(connection)
                .copyOut("copy (select " + names(columns) + " from " + quoted(table) + " t" + which
                        + " order by t::text collate \"C\") to stdout");
        long rows = 0;
        for (byte[] row = out.readFromCopy(); row != null; row = out.readFromCopy()) {
            digest.update(row);
            sink.take(row);
            rows++;
        }
        return new Contents(rows, String.format("%064x", new BigInteger(1, digest.digest())).substring(0, 16));
    }

    private static CopyManager copyManager(Connection connection) throws SQLException {
        return connection.unwrap(PGConnection.class).getCopyAPI();
    }

    private static String names(List<String> columns) {
        return columns.stream()
                .map(column -> quoted(column.substring(0, column.indexOf(' '))))
                .collect(Collectors.joining(", "));
    }

    /** Where the ids go on from. Not a part of any transaction, so a copy that failed may leave them ahead. */
    private static void copySequences(Connection source, String from, Connection target, String to)
            throws SQLException {
        List<String> names = sequencesOf(source, from);
        if (!names.equals(sequencesOf(target, to))) throw new Refused("ikki bazaning sanoqchilari (sequence) bir xil emas");
        for (String name : names) {
            try (Statement statement = source.createStatement();
                    ResultSet row = statement.executeQuery("select last_value, is_called from " + quoted(name));
                    PreparedStatement set = target.prepareStatement("select setval(?::regclass, ?, ?)")) {
                row.next();
                set.setString(1, quoted(to) + "." + quoted(name));
                set.setLong(2, row.getLong(1));
                set.setBoolean(3, row.getBoolean(2));
                set.executeQuery().close();
            }
        }
    }

    private static List<String> sequencesOf(Connection connection, String schema) throws SQLException {
        List<String> names = new ArrayList<>();
        try (PreparedStatement query = connection.prepareStatement(
                "select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace"
                        + " where c.relkind = 'S' and n.nspname = ? order by c.relname collate \"C\"")) {
            query.setString(1, schema);
            try (ResultSet row = query.executeQuery()) {
                while (row.next()) names.add(row.getString(1));
            }
        }
        return names;
    }

    // ---------------------------------------------------------------- small things

    private static void execute(Connection connection, String sql) throws SQLException {
        try (Statement statement = connection.createStatement()) {
            statement.execute(sql);
        }
    }

    private static long number(Connection connection, String sql) throws SQLException {
        try (Statement statement = connection.createStatement();
                ResultSet row = statement.executeQuery(sql)) {
            row.next();
            return row.getLong(1);
        }
    }

    private static String quoted(String name) {
        return '"' + name.replace("\"", "\"\"") + '"';
    }

    /** The rest may quote a row, and a row is somebody's. */
    private static String firstLineOf(SQLException e) {
        return Arrays.stream(Objects.toString(e.getMessage(), e.toString()).split("\n")).findFirst().orElse("");
    }
}
