package uz.wordbattle.migration;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.BDDMockito.given;
import static org.mockito.BDDMockito.willAnswer;
import static org.mockito.Mockito.mock;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.Socket;
import java.net.SocketTimeoutException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.WebSocket;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeSet;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import java.util.regex.MatchResult;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.http.HttpHeaders;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;
import uz.wordbattle.admin.PanelSession;
import uz.wordbattle.match.DuelMessages;
import uz.wordbattle.match.TeamDuelMessages;
import uz.wordbattle.tournament.TournamentInviteDto;
import uz.wordbattle.tournament.TournamentMatchPromptDto;
import uz.wordbattle.tournament.TournamentWalkoverDto;
import uz.wordbattle.user.UserDto;
import uz.wordbattle.ws.SocketRegistry;

/**
 * What goes over the wire, to the letter: the apps that read it are on people's
 * phones already and cannot be changed along with the server. The files in
 * {@code src/test/resources/contract} were written down from the server on Spring
 * Boot 3.5 and Jackson 2, and hold what it answered, what it took, and which
 * spelling of an address it let in — not what anybody thinks it should.
 *
 * <p>So one that differs is not to be written down anew. What is known to be
 * different, and to matter to no app, is in {@link #SINCE_THEN} with the reason;
 * what the server said this time is left in {@code target/contract}.
 *
 * <p>Read as text and sent as bytes, with no JSON library and no HTTP client in
 * between: either would hide the very differences this is about. What cannot be
 * the same twice — an id, a time, a token — is replaced by the name of what it is.
 */
@SpringBootTest(
        webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
        properties = {
            "spring.config.location=file:src/main/resources/application.yml",
            // Everything here is asked by one address, and most of it by one player.
            "wordbattle.auth.attempt-burst=10000",
            "wordbattle.protection.requests.per-account-burst=10000",
            "wordbattle.protection.requests.per-address-burst=10000",
            "wordbattle.protection.sign-in.failures-per-account=0",
            "wordbattle.protection.play.game-burst=10000",
            "wordbattle.app-links.sha256-fingerprints=AA:BB",
        })
class WireContractTest {

    private static final Path WRITTEN_DOWN = Path.of("src/test/resources/contract");
    private static final Path THIS_TIME = Path.of("target/contract");

    /** What the server makes with {@code Map.of}, which has another order in every run: put in that of the alphabet. */
    private static final Pattern MADE_OF_A_MAP = Pattern.compile(
            "\\{((?:\"(?:code|message|status|id|\\w*Seconds|minWordLength|wordsToWin|ratedDuelsPerPairPerDay)\":(?:\"[^\"]*\"|\\d+),?){2,})}");

    private static final Map<Pattern, String> NEVER_THE_SAME = new LinkedHashMap<>();

    static {
        NEVER_THE_SAME.put(Pattern.compile("\"eyJ[\\w-]+\\.[\\w-]+\\.[\\w-]+\""), "\"<session>\"");
        NEVER_THE_SAME.put(Pattern.compile("\"\\d{4}-\\d\\d-\\d\\dT\\d\\d:\\d\\d:\\d\\d(\\.\\d{3,9})?Z\""), "\"<instant>\"");
        // What Spring Boot's own page of an error has, and only that one.
        NEVER_THE_SAME.put(Pattern.compile("\"\\d{4}-\\d\\d-\\d\\dT\\d\\d:\\d\\d:\\d\\d\\.\\d{3}\\+00:00\""), "\"<a time with +00:00>\"");
        NEVER_THE_SAME.put(Pattern.compile("(\"(?:deviceToken|pass)\":)\"[\\w.-]{40,}\""), "$1\"<token>\"");
        NEVER_THE_SAME.put(Pattern.compile("(\"(?:id|\\w*Id)\":)\\d{1,8}(?=[,}])"), "$1<id>");
        NEVER_THE_SAME.put(Pattern.compile("(\"(?:totalUsers|bannedUsers|battlesToday|botBattles|humanBattles|total"
                + "|totalPages|globalRank|rank|onlineCount)\":)\\d+"), "$1<n>");
        // Another word every day.
        NEVER_THE_SAME.put(Pattern.compile("(\"prompt(?:Word|Ipa|Meaning)\":)\"[^\"]*\""), "$1\"<today's>\"");
        NEVER_THE_SAME.put(Pattern.compile("(\"targetCount\":\\d+,\"hints\":)\\[[^]]*]"), "$1[<today's>]");
    }

    /**
     * What the server on Spring Boot 4.2 answers otherwise, all of it to requests
     * the app does not make. On the left is what is written down, on the right what
     * is expected in its place.
     */
    private static final Map<String, String> SINCE_THEN = new LinkedHashMap<>();

    static {
        // The same refusal as any other request Spring Security's firewall turns away. It was an empty one.
        SINCE_THEN.put("(?m)^((?:TRACE|FOO|get|Get) .*\n  )400( \\| without the usual headers(?: \\| allow: [A-Z, ]+)?) \\| content-length: 0$", "$1401 unauthorized$2");
        // A browser is still told that nothing is allowed, by there being no word of what is.
        SINCE_THEN.put("403 Invalid CORS request \\| vary: Access-Control-Request-Headers \\| vary: Access-Control-Request-Method \\| vary: Origin",
                "200 | allow: DELETE, GET, HEAD, OPTIONS, PATCH, POST, PUT, TRACE | content-length: 0");
        SINCE_THEN.put(" \\| vary: origin,access-control-request-method,access-control-request-headers", "");
        SINCE_THEN.put("( \\| accept-patch: )", "$1 | accept-query: ");
        // Spring Security's own sign-out page, which leads nowhere here.
        SINCE_THEN.put("location: http://localhost/login", "location: /login");
        SINCE_THEN.put("<a time with \\+00:00>", "<instant>");
        // Tomcat 11 no longer leaves out the parameter it cannot read, or the hundred and first.
        SINCE_THEN.put("(?m)^((?:too many parameters|GET /api/users/search\\?(?:q=%ff|q=a&(?:b=%zz|%zz=b|=b|limit=%zz)) .*)\n  )200 \\[]", "$1400 bad_request");
        // Two of one name in an object with a single field, and a type that is none: both were a 500.
        SINCE_THEN.put("(\"city\":\"f\",\"city\":\"g\"}\nHTTP/1.1 )500(.*)\n.*", "$1200$2\n{\"id\":<id>,\"nickname\":\"wire_input\","
                + "\"displayName\":\"wire_input\",\"initial\":\"W\",\"city\":\"g\",\"rating\":400,\"streakDays\":0,\"provisional\":true}");
        String wrongType = "$1415 content-type: application/json\n{\"code\":\"unsupported_media_type\","
                + "\"message\":\"So'rov formati qo'llab-quvvatlanmaydi\",\"timestamp\":\"<instant>\"}";
        SINCE_THEN.put("(\\[Content-Type: \\*/\\*].*\nHTTP/1.1 )500.*\n.*", wrongType);
        // A parameter of a type has a value, or it is no type.
        SINCE_THEN.put("(\\[Content-Type: application/json;foo].*\nHTTP/1.1 )200.*\n.*", wrongType);
        SINCE_THEN.put("(\\[Accept: application/json;foo].*\nHTTP/1.1 )200.*\n.*", "$1406\n");
    }

    @DynamicPropertySource
    static void useMigratedPostgres(DynamicPropertyRegistry registry) {
        registry.add("spring.datasource.url", MigrationDatabase::jdbcUrl);
        registry.add("spring.datasource.username", MigrationDatabase::username);
        registry.add("spring.datasource.password", MigrationDatabase::password);
        registry.add("wordbattle.jwt.secret", () -> "k".repeat(48));
    }

    @LocalServerPort
    private int port;

    @Autowired
    private JdbcTemplate jdbc;

    @Autowired
    private SocketRegistry sockets;

    @Autowired
    private PanelSession panel;

    private final StringBuilder said = new StringBuilder();

    // ------------------------------------------------------------- what it answers

    @Test
    void whatTheServerAnswers() throws Exception {
        String lola = tokenIn(tell("POST", "/api/auth/register", null, registration("wire_lola")));
        String karim = tokenIn(tell("POST", "/api/auth/register", null, registration("wire_karim")));
        long lolaId = idOf("wire_lola");
        long karimId = idOf("wire_karim");
        tell("POST", "/api/auth/register", null, registration("wire_lola"));
        tell("POST", "/api/auth/login", null, "{\"nickname\":\"wire_lola\",\"password\":\"sinov-parol-1\"}");
        tell("POST", "/api/auth/login", null, "{\"nickname\":\"wire_lola\",\"password\":\"boshqa-parol\"}");
        tell("POST", "/api/auth/register", null, "{\"nickname\":\"\",\"email\":\"a@b.uz\",\"password\":\"sinov-parol-1\"}");
        tell("POST", "/api/auth/google", null, "{\"idToken\":\"yolg'on\"}");
        tell("GET", "/api/auth/recovery-email/status", lola, null);
        tell("POST", "/api/auth/password-reset/request", null, "{\"email\":\"hech-kim@example.test\"}");

        tell("GET", "/api/users/me", lola, null);
        tell("PUT", "/api/users/me/city", lola, "{\"city\":\"Farg‘ona — 😀 \\\"/\\\" <b>\"}");
        tell("PUT", "/api/users/me/city", lola, "{\"city\":null}");
        tell("GET", "/api/users/nickname/check?value=wire_yangi", lola, null);
        tell("GET", "/api/users/nickname/check?value=ab", lola, null);
        tell("GET", "/api/users/search?q=wire_kar", lola, null);
        tell("POST", "/api/users/me/favorites", lola, "{\"word\":\"river\",\"ipa\":\"ˈrɪvə\",\"meaning\":\"daryo\"}");
        tell("GET", "/api/users/me/favorites", lola, null);
        tell("DELETE", "/api/users/me/favorites/river", lola, null);
        tell("GET", "/api/users/me/favorites", lola, null);

        tell("POST", "/api/friends/requests", lola, "{\"userId\":" + karimId + "}");
        tell("GET", "/api/friends/requests/count", karim, null);
        String request = tell("GET", "/api/friends/requests", karim, null);
        tell("POST", "/api/friends/requests/" + firstId(request) + "/accept", karim, null);
        tell("GET", "/api/friends", lola, null);
        tell("GET", "/api/friends/" + karimId + "/head-to-head", lola, null);

        long match = playedMatch(lolaId, karimId);
        tell("GET", "/api/matches", lola, null);
        tell("GET", "/api/matches/" + match, lola, null);
        tell("GET", "/api/matches/" + match, karim, null);
        tell("GET", "/api/friends/" + karimId + "/head-to-head", lola, null);
        tell("GET", "/api/users/me/profile", lola, null);
        tell("GET", "/api/users/" + karimId + "/profile", lola, null);
        tell("GET", "/api/leaderboard/friends", lola, null);

        tell("GET", "/api/themes", lola, null);
        tell("GET", "/api/practice/check?word=river&requiredLetter=r", lola, null);
        tell("GET", "/api/practice/check?word=apple&requiredLetter=r", lola, null);
        tell("GET", "/api/practice/drills?offset=1", lola, null);

        String created = tell("POST", "/api/tournaments", lola, "{\"name\":\"Kubok\",\"size\":4}");
        String tournament = "/api/tournaments/" + firstId(created);
        tell("GET", "/api/tournaments/mine", lola, null);
        tell("GET", tournament, lola, null);
        tell("POST", tournament + "/invite", lola, "{\"userId\":" + karimId + "}");
        tell("GET", "/api/tournaments/mine", karim, null);
        tell("GET", tournament + "/participants", lola, null);
        tell("POST", tournament + "/invite", lola, "{\"userId\":null}");
        tell("POST", tournament + "/start", lola, null);
        tell("POST", tournament + "/cancel", lola, null);
        String teams = tell(
                "POST", "/api/tournaments", lola, "{\"name\":\"Jamoalar\",\"size\":4,\"visibility\":\"public\",\"format\":\"team\"}");
        tell("GET", "/api/tournaments/" + firstId(teams), karim, null);

        tell("POST", "/api/users/" + lolaId + "/report", karim, "{\"reason\":\"other\",\"details\":\"sabab\",\"context\":\"profile\"}");
        tell("POST", "/api/users/" + lolaId + "/block", karim, null);
        tell("GET", "/api/users/me/blocks", karim, null);
        tell("DELETE", "/api/users/" + lolaId + "/block", karim, null);

        String admin = admin("wire_admin");
        tell("GET", "/api/admin/second-factor", admin, null);
        tell("GET", "/api/admin/users?q=wire_lola", admin, null);
        tell("GET", "/api/admin/users/" + lolaId, admin, null);
        tell("GET", "/api/admin/matches?size=1", admin, null);
        tell("GET", "/api/admin/reports?size=1", admin, null);
        tell("GET", "/api/admin/metrics", admin, null);
        tell("GET", "/api/admin/pace", admin, null);
        tell("POST", "/api/admin/users/" + karimId + "/ban", admin, null);
        tell("GET", "/api/users/me", karim, null);
        tell("POST", "/api/admin/users/" + karimId + "/unban", admin, null);
        tell("GET", "/api/admin/audit-log?size=2", admin, null);
        String bracket = tell("POST", "/api/admin/tournaments", admin, "{\"name\":\"Reyting\",\"size\":4,\"minRating\":350.5}");
        tell("GET", "/api/admin/tournaments/" + firstId(bracket), admin, null);

        tell("POST", "/api/auth/logout", lola, null);
        tell("GET", "/api/users/me", lola, null);
        String again = tokenIn(ask("POST", "/api/auth/login", null,
                "{\"nickname\":\"wire_karim\",\"password\":\"sinov-parol-1\"}").body());
        tell("DELETE", "/api/users/me", again, null);
        tell("GET", "/api/users/me", again, null);

        tell("GET", "/.well-known/assetlinks.json", null, null);
        tell("GET", "/actuator/health/liveness", null, null);
        tell("GET", "/actuator/health/readiness", null, null);
        tell("GET", "/actuator/info", null, null);

        assertAsWrittenDown("answers.txt");
    }

    // ---------------------------------------------------------------- what it takes

    @Test
    void whatTheServerTakes() throws Exception {
        String token = tokenIn(ask("POST", "/api/auth/register", null, registration("wire_input")).body());

        // A boolean nobody sent, or sent as something else. No account comes of
        // any of these: the password is too short, and it is looked at last.
        for (String terms : List.of("", ",\"acceptedTerms\":null", ",\"acceptedTerms\":true", ",\"acceptedTerms\":false",
                ",\"acceptedTerms\":\"true\"", ",\"acceptedTerms\":\"TRUE\"", ",\"acceptedTerms\":\"yes\"",
                ",\"acceptedTerms\":\"\"", ",\"acceptedTerms\":\" \"", ",\"acceptedTerms\":1", ",\"acceptedTerms\":0",
                ",\"acceptedTerms\":1.0", ",\"acceptedTerms\":[]", ",\"acceptedTerms\":[true]", ",\"acceptedTerms\":{}")) {
            tell("POST", "/api/auth/register", null,
                    "{\"nickname\":\"wire_x\",\"email\":\"x@example.test\",\"password\":\"q\"" + terms + "}");
        }
        for (String remember : List.of("", ",\"rememberDevice\":null", ",\"rememberDevice\":\"true\"", ",\"rememberDevice\":2")) {
            tell("POST", "/api/auth/password-reset/complete", null,
                    "{\"email\":\"x@example.test\",\"code\":\"1\",\"newPassword\":\"sinov-parol-1\"" + remember + "}");
        }

        // A number, where nobody has the id that is asked for, and where it is a size.
        for (String number : List.of("9000000000", "\"9000000000\"", "\" 9000000000 \"", "9000000000.0", "9000000000.7",
                "\"9000000000.7\"", "9e9", "null", "\"\"", "\" \"", "\"null\"", "\"abc\"", "true", "[9000000000]", "{}",
                "99999999999999999999", "-1", "0x10", "010", "+1", "NaN", "1.", ".5")) {
            tell("POST", "/api/friends/requests", token, "{\"userId\":" + number + "}");
        }
        for (String size : List.of("3", "\"3\"", "3.0", "3.9", "\"3.9\"", "null", "\"\"", "true", "3000000000", "\"abc\"")) {
            tell("POST", "/api/tournaments", token, "{\"name\":\"Hajm\",\"size\":" + size + "}");
        }
        tell("POST", "/api/tournaments", token, "{\"name\":\"Hajm\"}");

        // Text that was sent as something else.
        for (String city : List.of("\"Buxoro\"", "7", "7.50", "1e3", "true", "null", "\"\"", "[]", "{}", "[\"a\"]")) {
            tell("PUT", "/api/users/me/city", token, "{\"city\":" + city + "}");
        }

        // The document as a whole.
        for (String document : List.of("{}", "null", "[]", "\"\"", "\"a\"", "7", "true", "", " ", "{", "{\"city\":\"a\"",
                "{\"city\":\"a\"}}", "{\"city\":\"b\"} {\"city\":\"c\"}", "{\"city\":\"d\"} x", "{\"city\":\"e\"}\n\n",
                "{\"city\":\"f\",\"city\":\"g\"}", "{\"city\":\"h\",\"boshqa\":{\"a\":[1,null]}}", "{\"City\":\"i\"}",
                "{'city':'j'}", "{city:\"k\"}", "{\"city\":\"l\",}", "/* m */{\"city\":\"m\"}", "{\"city\":\"n\nn\"}",
                "{\"city\":\"\\q\"}", "\uFEFF{\"city\":\"o\"}", "[{\"city\":\"p\"}]", "{\"city\":\"\\u0000\"}",
                "{\"city\":\"\\ud83d\"}")) {
            tell("PUT", "/api/users/me/city", token, document);
        }

        // What it was said to be, and what was asked for in return.
        for (String type : List.of("application/json", "application/json;charset=utf-8", "application/json;charset=ISO-8859-1",
                "application/json; charset=\"UTF-8\"", "APPLICATION/JSON", "application/vnd.api+json", "application/cbor",
                "text/plain", "text/json", "application/xml", "application/x-www-form-urlencoded", "*/*", "json", "",
                "application/json;foo", "application/json;charset=yoq")) {
            tell("PUT", "/api/users/me/city", token, "{\"city\":\"Navoiy\"}", "Content-Type: " + type);
        }
        tellWithout("Content-Type", "PUT", "/api/users/me/city", token, "{\"city\":\"Navoiy\"}");
        for (String accept : List.of("application/json", "*/*", "", "text/html", "application/xml", "text/html,*/*;q=0.1",
                "application/cbor", "application/*+json", "buzuq", "application/json;foo", "application/json;q=2")) {
            tell("GET", "/api/users/me", token, null, "Accept: " + accept);
        }

        assertAsWrittenDown("input.txt");
    }

    // ---------------------------------------------------------- which door is open

    /** Every spelling of an address, with the headers of each answer. */
    @Test
    void whichDoorIsOpen() throws Exception {
        String player = tokenIn(ask("POST", "/api/auth/register", null, registration("wire_doors")).body());
        String admin = admin("wire_boss");
        String adminAlone = admin.substring(0, admin.indexOf('\n'));

        List<String> paths = List.of(
                "/", "/api", "/api/", "/api/yoq", "/error", "/login", "/logout", "/favicon.ico", "/index.html",
                "/api/users/me", "/api/users/me/", "/api/users//me", "//api/users/me", "/api//users/me", "/api/users/me;a=b",
                "/api/users;a/me", "/api/users/./me", "/api/users/../users/me", "/api/users/%6de", "/api/users%2Fme",
                "/api/users/me%2F", "/api/users%5Cme", "/api\\users\\me", "/api/users/%2e%2e/users/me", "/api/users/me%00",
                "/api/users/me%0a", "/api/users/me%", "/api/users/me%zz", "/api/users/me%25", "/api/users/me%3Bx",
                "/API/users/me", "/api/users/me.json", "/api/users/me?a=%zz", "/api/users/me?a=%ff", "/api/users/me#a",
                "/api/users/me?a={b}", "/api/users/{a}", "/api/users/me|", "/api/users/me\"", "/api/users/%F0%9F%98%80",
                "/api/users/%ff", "/api/users/abc/profile", "/api/users/0/profile", "/api/users/%30/profile",
                "/api/admin", "/api/admin/", "/api/admin/metrics", "/api/admin/metrics/", "/api/%61dmin/metrics",
                "/api/admin%2Fmetrics", "/api/admin//metrics", "//api/admin/metrics", "/api/admin;a/metrics",
                "/api/admin/metrics;a", "/api/ADMIN/metrics", "/api/administrators", "/api/admin/second-factor",
                "/api/admin/second-factor/", "/api/admin/yoq", "/api/x/../admin/metrics",
                "/api/auth/yoq", "/api/auth/recovery-email/status", "/api/auth/recovery-email", "/api/auth/recovery-emai%6c/status",
                "/api/auth/recovery-email/status/", "/actuator", "/actuator/", "/actuator/health", "/actuator/health/",
                "/actuator/health/yoq", "/actuator/health/liveness", "/actuator/healt%68", "/actuator/info", "/actuator/env",
                "/actuator/heapdump", "/actuator/loggers", "/ws", "/ws/", "/ws/yoq", "/.well-known/assetlinks.json",
                "/.well-known/yoq", "/.well-known/assetlinks.json/", "/privacy/", "/privac%79", "/t/0", "/t/abc", "/t/0/", "/t/0/1", "/t/");
        for (String path : paths) {
            door("GET", path, null);
            door("GET", path, player);
            if (path.toLowerCase().contains("dmin")) {
                door("GET", path, adminAlone);
                door("GET", path, admin);
            }
        }
        // The last of them deletes the player's account.
        for (String method : List.of("HEAD", "OPTIONS", "POST", "PUT", "PATCH", "TRACE", "FOO", "get", "Get", "CONNECT", "DELETE")) {
            for (String path : List.of("/api/users/me", "/privacy", "/actuator/health/liveness", "/api/admin/metrics", "/ws",
                    "/api/auth/login", "/t/0")) {
                door(method, path, null);
                door(method, path, player);
            }
        }
        String another = tokenIn(ask("POST", "/api/auth/register", null, registration("wire_gate")).body());
        for (String authorization : List.of("", "Bearer", "Bearer ", "Bearer  a", "Bearer a.b.c", "bearer " + another,
                "Basic YTpi", another, "Bearer " + another + " ", "Bearer " + another.substring(0, another.length() - 3) + "abc",
                // Said to be signed with nothing at all.
                "Bearer eyJhbGciOiJub25lIn0.eyJzdWIiOiIxIiwiZ2VuIjowLCJpc3MiOiJ3b3JkYmF0dGxlIiwiZXhwIjo5OTk5OTk5OTk5fQ.")) {
            tell("GET", "/api/users/me", null, null, "Authorization: " + authorization);
        }
        // There is no web build, and so no origin but its own.
        for (String path : List.of("/api/users/me", "/api/auth/login", "/privacy", "/ws")) {
            door("OPTIONS", path, null, "Origin: https://yomon.example", "Access-Control-Request-Method: POST",
                    "Access-Control-Request-Headers: authorization");
            door("GET", path, another, "Origin: https://yomon.example");
        }

        // Requests Tomcat has something to say about before anybody else.
        raw("no host", "GET /api/users/me HTTP/1.1\r\nConnection: close\r\n\r\n");
        raw("two hosts", "GET /actuator/info HTTP/1.1\r\nHost: a\r\nHost: b\r\nConnection: close\r\n\r\n");
        raw("a host that is none", "GET /actuator/info HTTP/1.1\r\nHost: a b\r\nConnection: close\r\n\r\n");
        raw("http/1.0", "GET /actuator/health/liveness HTTP/1.0\r\n\r\n");
        raw("http/3.0", "GET /actuator/health/liveness HTTP/3.0\r\nHost: localhost\r\n\r\n");
        raw("not http", "salom\r\n\r\n");
        raw("a long header", "GET /actuator/info HTTP/1.1\r\nHost: localhost\r\nX-A: " + "a".repeat(9000) + "\r\n\r\n");
        raw("a header with no name", "GET /actuator/info HTTP/1.1\r\nHost: localhost\r\n: a\r\nConnection: close\r\n\r\n");
        raw("a folded header", "GET /actuator/info HTTP/1.1\r\nHost: localhost\r\nX-A: a\r\n b\r\nConnection: close\r\n\r\n");
        raw("a length that is none", "POST /api/auth/login HTTP/1.1\r\nHost: localhost\r\nContent-Length: a\r\n\r\n");
        raw("a length below zero", "POST /api/auth/login HTTP/1.1\r\nHost: localhost\r\nContent-Length: -1\r\n\r\n");
        raw("a length and chunks", "POST /api/auth/login HTTP/1.1\r\nHost: localhost\r\nContent-Type: application/json\r\n"
                + "Content-Length: 4\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\n0\r\n\r\n");
        raw("chunks that are none", "POST /api/auth/login HTTP/1.1\r\nHost: localhost\r\nContent-Type: application/json\r\n"
                + "Transfer-Encoding: chunked\r\nConnection: close\r\n\r\nzz\r\n\r\n");
        raw("an encoding nobody has", "POST /api/auth/login HTTP/1.1\r\nHost: localhost\r\nTransfer-Encoding: a\r\nConnection: close\r\n\r\n");
        raw("a body that is too long", "POST /api/auth/login HTTP/1.1\r\nHost: localhost\r\nContent-Type: application/json\r\n"
                + "Content-Length: 40000\r\n\r\n");
        raw("a body that is waited for", "POST /api/auth/login HTTP/1.1\r\nHost: localhost\r\nContent-Type: application/json\r\n"
                + "Content-Length: 30\r\nExpect: 100-continue\r\nConnection: close\r\n\r\n{\"nickname\":\"a\",\"password\":\"\"}");
        raw("too many parameters", "GET /api/users/search?q=a" + "&a=b".repeat(200) + " HTTP/1.1\r\nHost: localhost\r\n"
                + "Authorization: Bearer " + another + "\r\nConnection: close\r\n\r\n");
        for (String query : List.of("q=%zz", "q=%", "q=%ff", "q=a&b=%zz", "q=a&%zz=b", "q=a&=b", "q=a&&", "q=a&q=b", "q=a&limit=%zz", "limit=1",
                "q=a+b%20c", "q=%D0%B0", "q=a;limit=1", "q=a%26limit=1", "q=a&limit=1&limit=2")) {
            door("GET", "/api/users/search?" + query, another);
        }
        raw("a socket by its address, beside something else", "GET /ws?a=%zz&token=" + another + "&b=%ff HTTP/1.1\r\nHost: localhost\r\n"
                + "Connection: Upgrade\r\nUpgrade: websocket\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n\r\n");
        for (String upgrade : List.of("", "Origin: http://localhost:" + port, "Origin: https://yomon.example", "Origin: null")) {
            for (String token : List.of("", another)) {
                raw("a socket" + (upgrade.isEmpty() ? "" : ", " + upgrade.replace(":" + port, "")) + (token.isEmpty() ? "" : ", signed in"),
                        "GET /ws HTTP/1.1\r\nHost: localhost:" + port + "\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n"
                                + "Sec-WebSocket-Version: 13\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n"
                                + (token.isEmpty() ? "" : "Authorization: Bearer " + token + "\r\n")
                                + (upgrade.isEmpty() ? "" : upgrade + "\r\n") + "\r\n");
            }
        }
        raw("a socket of another version", "GET /ws HTTP/1.1\r\nHost: localhost\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n"
                + "Sec-WebSocket-Version: 7\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nAuthorization: Bearer " + another + "\r\n\r\n");
        raw("a socket by its address", "GET /ws?token=" + another + " HTTP/1.1\r\nHost: localhost\r\nConnection: Upgrade\r\n"
                + "Upgrade: websocket\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n\r\n");
        raw("a socket with compression", "GET /ws HTTP/1.1\r\nHost: localhost\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n"
                + "Sec-WebSocket-Version: 13\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n"
                + "Sec-WebSocket-Extensions: permessage-deflate; client_max_window_bits\r\nAuthorization: Bearer " + another + "\r\n\r\n");

        assertAsWrittenDown("doors.txt");
    }

    // ------------------------------------------------------------------ the frames

    /** Every frame there is, twice where a part of it can be missing. */
    @Test
    void everyFrameTheServerSends() throws Exception {
        long me = 9_000_000_001L;
        List<String> sent = Collections.synchronizedList(new ArrayList<>());
        WebSocketSession phone = mock(WebSocketSession.class);
        given(phone.isOpen()).willReturn(true);
        willAnswer(call -> sent.add(((TextMessage) call.getArgument(0)).getPayload())).given(phone).sendMessage(any());
        sockets.register(me, phone);

        UserDto one = new UserDto(1L, "lola", "Lola K.", "L", "Farg‘ona", 1512, 3, false);
        UserDto two = new UserDto(2L, null, "O'yinchi", "😀", null, 400, 0, true);
        Instant at = Instant.parse("2026-01-02T03:04:05Z");
        Instant finer = Instant.parse("2026-01-02T03:04:05.060708Z");
        List<DuelMessages.ChainEntry> chain = List.of(
                new DuelMessages.ChainEntry("river", true, 1234), new DuelMessages.ChainEntry("rocket", false, 0));
        List<TeamDuelMessages.TeamChainEntry> teamChain =
                List.of(new TeamDuelMessages.TeamChainEntry("river", 3_000_000_000L, false, true, 1234));

        send(me, "pong", Map.of());
        send(me, "error", Map.of("code", "bad_frame"));
        send(me, "session.replaced", Map.of("message", "Hisobingiz boshqa qurilmada ochildi"));
        for (String queue : List.of("queue.joined", "team.queue.joined")) send(me, queue, Map.of("since", at.toString()));
        for (String queue : List.of("queue.left", "team.queue.left")) send(me, queue, Map.of());
        for (String invite : List.of("invite", "team_invite")) {
            send(me, invite + ".sent", Map.of("to", one));
            send(me, invite + ".incoming", Map.of("from", two));
            send(me, invite + ".incoming", Map.of("expiresInSeconds", 12));
            for (String end : List.of(".declined", ".expired")) send(me, invite + end, Map.of("inviteId", "a-b-c"));
        }
        send(me, "team.formed", Map.of("partner", one));
        send(me, "team.formed", Map.of("teamId", 7L));
        send(me, "team.disbanded", Map.of("reason", "cancelled"));

        send(me, "match.found", new DuelMessages.MatchFound("d", one, true, "Hayvonlar", true, "tax", "a", "x", 15, chain));
        send(me, "match.found", new DuelMessages.MatchFound("d", two, false, null, false, "river", "r", null, 15, List.of()));
        send(me, "duel.update", new DuelMessages.DuelState(
                "d", one, true, "Hayvonlar", chain, true, "a", "x", "rare_letter", 14_321, 15, 4, 5, true));
        send(me, "duel.update", new DuelMessages.DuelState(
                "d", two, false, null, List.of(), false, "r", null, null, 0, 15, 0, 0, false));
        for (String duel : List.of("duel", "team_duel")) {
            send(me, duel + ".rejected", new DuelMessages.Rejected("not_a_word", "Bunday so'z yo'q"));
            send(me, duel + ".chat", Map.of("text", "Salom \"/\\ <b> \u2028 é 😀"));
            send(me, duel + ".reaction", Map.of("emoji", "🔥"));
            send(me, duel + ".spectate_ended", Map.of("reason", "stopped"));
            send(me, duel + ".aborted", Map.of("message", "Jang bekor qilindi"));
        }
        send(me, "duel.power_up", new DuelMessages.PowerUpUsed("hint", List.of("river")));
        send(me, "duel.power_up", new DuelMessages.PowerUpUsed("skip", List.of()));
        send(me, "duel.spectate_state", new DuelMessages.SpectateState(
                "d", one, two, List.of(new DuelMessages.SpectateChainEntry("river", 1, 5)), 2, "a", "x", 1, 15, 4, 5));
        send(me, "duel.spectate_state", new DuelMessages.SpectateState("d", one, two, List.of(), 2, "r", null, 1, 15, 0, 0));
        send(me, "duel.finished", new DuelMessages.Finished(
                "d", 2, true, "win", "words_limit", true, -12, 1512, 1500, 17, 9, 3210, 2, 3, "x", List.of("xenon")));
        send(me, "duel.finished", new DuelMessages.Finished(
                "d", 2, false, "loss", "timeout", false, 0, 400, 400, 0, 0, 0, 0, 0, null, List.of()));

        send(me, "team_duel.match_found", new TeamDuelMessages.TeamMatchFound(
                "t", one, two, one, true, false, 2, "tax", "a", "x", 15, teamChain));
        send(me, "team_duel.match_found", new TeamDuelMessages.TeamMatchFound(
                "t", one, two, one, false, true, 1, "river", "r", null, 15, List.of()));
        send(me, "team_duel.update", new TeamDuelMessages.TeamDuelState(
                "t", one, two, one, true, teamChain, false, 2, "a", "x", 14_321, 15, 1, 2, 3, 4));
        send(me, "team_duel.update", new TeamDuelMessages.TeamDuelState(
                "t", one, two, one, false, List.of(), true, 1, "r", null, 0, 15, 0, 0, 0, 0));
        send(me, "team_duel.spectate_state", new TeamDuelMessages.TeamSpectateState(
                "t", one, two, one, two, List.of(new TeamDuelMessages.TeamSpectateChainEntry("river", 1, 5)), 2, "a", null, 1, 15,
                1, 2, 3, 4));
        send(me, "team_duel.finished", new TeamDuelMessages.TeamFinished(
                "t", "win", "words_limit", true, 12, 1500, 1512, 17, 9, 3210, 2, 3, "x", List.of("xenon"), one, two, one));
        send(me, "team_duel.finished", new TeamDuelMessages.TeamFinished(
                "t", "loss", "forfeit", false, 0, 400, 400, 0, 0, 0, 0, 0, null, List.of(), one, two, one));

        TournamentMatchPromptDto prompt = new TournamentMatchPromptDto(5L, 6L, "Kubok", 1, 2, one, "solo", null, null, at, false);
        send(me, "tournament.invite", new TournamentInviteDto(6L, "Kubok", 4, "invited", one, "solo", null, "friend"));
        send(me, "tournament.invite", new TournamentInviteDto(6L, "Kubok", 4, "accepted", null, "team", two, "global"));
        send(me, "tournament.match_ready", prompt);
        send(me, "tournament.match_ready", new TournamentMatchPromptDto(5L, 6L, "Kubok", 2, 2, one, "team", two, one, finer, true));
        send(me, "tournament.match_ready", new TournamentMatchPromptDto(5L, 6L, "Kubok", 2, 2, null, "solo", null, null, null, false));
        send(me, "tournament.match_walkover", new TournamentWalkoverDto(prompt, 1L, true, "no_show", "Raqibingiz jangga kelmadi"));
        send(me, "tournament.match_walkover", new TournamentWalkoverDto(prompt, null, false, "rating", "Jang o'ynalmadi"));
        send(me, "tournament.bracket_update", Map.of("tournamentId", 6L));
        send(me, "tournament.cancelled", Map.of("name", "Kubok"));
        send(me, "tournament.removed", Map.of("message", "Turnirdan chiqarildingiz"));
        sockets.disconnect(me);

        // One field each, in whatever order the two of them come.
        for (String frame : sent) said.append(typeFirst(frame)).append('\n');

        // And those a connection begins with, off a real one.
        String token = tokenIn(ask("POST", "/api/auth/register", null, registration("wire_frames")).body());
        ask("POST", "/api/auth/register", null, registration("wire_friend"));
        long friend = idOf("wire_friend");
        long id = idOf("wire_frames");
        jdbc.update("insert into friendships (user_id, friend_id) values (?, ?), (?, ?)", id, friend, friend, id);
        try (Phone real = new Phone(token)) {
            said.append(typeFirst(real.next())).append('\n');
            for (String frame : List.of("{\"type\":\"ping\"}", "{\"type\":\"ping\",\"payload\":{\"away\":true}}",
                    "{\"payload\":null,\"type\":\"ping\",\"boshqa\":[1]}", "{\"type\":\"ping\"} x", "{\"type\":\"ping\"}{}",
                    "{\"type\":\"ping\",\"type\":\"boshqa\"}", "{\"type\":null}", "{}", "null", "[]", "\"ping\"", "", " ", "{",
                    "{\"type\":7}", "{\"type\":7.50}", "{\"type\":true}", "{\"type\":{}}", "{\"type\":[\"ping\"]}", "{\"type\":\"PING\"}",
                    "{\"type\":\"\\ud83d\"}", "{\"type\":\"a\\u0000\"}", "{\"type\":\"" + "😀".repeat(40) + "\"}",
                    "{\"type\":\"queue.leave\",\"payload\":7}", "{\"type\":\"duel.submit\",\"payload\":{\"word\":{}}}",
                    "{\"type\":\"duel.power_up\",\"payload\":{\"type\":7}}")) {
                answersUntilMarked(real, frame, frame);
                Thread.sleep(120);
            }
            // An id, however it is written: a friend's is told from nobody's by the answer.
            for (String number : List.of("<friend>", "\"<friend>\"", "<friend>.7", "\"<friend>.7\"", "<friend>e0", "\" <friend> \"",
                    "[<friend>]", "null", "\"\"", "\"abc\"", "true", "{}", "1e400", "99999999999999999999999", "-9223372036854775808")) {
                String asked = "{\"type\":\"invite.send\",\"payload\":{\"userId\":" + number + "}}";
                answersUntilMarked(real, asked, asked.replace("<friend>", String.valueOf(friend)));
                Thread.sleep(120);
            }
            for (String rating : List.of("612", "\"612\"", "612.6", "\"612.6\"", "\"NaN\"", "null", "true", "{}", "\"\"", "\"abc\"", "1e400",
                    "-1e400", "99999999999999999999999")) {
                real.say("{\"type\":\"queue.bot\",\"payload\":{\"rating\":" + rating + "}}");
                String found = real.next();
                Matcher shown = Pattern.compile("\"rating\":(-?[\\d.]+)").matcher(found);
                said.append("> queue.bot ").append(rating).append('\n').append(shown.find() ? shown.group() : found).append('\n');
                real.say("{\"type\":\"duel.forfeit\"}");
                while (!real.next().contains("\"duel.finished\"")) Thread.onSpinWait();
                Thread.sleep(120);
            }
        }
        assertAsWrittenDown("frames.txt");
    }

    private void send(long userId, String type, Object payload) {
        assertThat(sockets.send(userId, type, payload)).isCompletedWithValue(true);
    }

    /** Behind every frame goes one that is always answered alike, and shows where the answers to the other end. */
    private void answersUntilMarked(Phone phone, String shown, String frame) throws Exception {
        phone.say(frame);
        phone.say("{\"type\":\"belgi\"}");
        said.append("> ").append(shown).append('\n');
        for (String answer = phone.next(); !answer.contains("turi: belgi\""); answer = phone.next()) {
            said.append(typeFirst(answer)).append('\n');
        }
    }

    /** {@code type} and {@code payload} are in a {@code Map.of} too. */
    private static String typeFirst(String frame) {
        if (frame.startsWith("{\"type\":")) return frame;
        int type = frame.lastIndexOf(",\"type\":");
        assertThat(type).as(frame).isPositive();
        return "{" + frame.substring(type + 1, frame.length() - 1) + "," + frame.substring(1, type) + "}";
    }

    private final class Phone implements WebSocket.Listener, AutoCloseable {

        private final BlockingQueue<String> frames = new LinkedBlockingQueue<>();
        private final StringBuilder part = new StringBuilder();
        private final WebSocket socket;

        Phone(String token) throws Exception {
            socket = HttpClient.newHttpClient()
                    .newWebSocketBuilder()
                    .header("Authorization", "Bearer " + token)
                    .buildAsync(URI.create("ws://localhost:" + port + "/ws"), this)
                    .get(5, TimeUnit.SECONDS);
        }

        @Override
        public CompletionStage<?> onText(WebSocket socket, CharSequence data, boolean last) {
            part.append(data);
            if (last) {
                frames.add(part.toString());
                part.setLength(0);
            }
            socket.request(1);
            return null;
        }

        void say(String frame) throws Exception {
            socket.sendText(frame, true).get(5, TimeUnit.SECONDS);
        }

        String next() throws Exception {
            String frame = frames.poll(10, TimeUnit.SECONDS);
            assertThat(frame).as("a frame").isNotNull();
            return frame;
        }

        @Override
        public void close() {
            socket.abort();
        }
    }

    // -------------------------------------------------------------------- helpers

    private record Answer(String status, List<String> headers, String body) {}

    private static String registration(String nickname) {
        return "{\"nickname\":\"" + nickname + "\",\"email\":\"" + nickname
                + "@example.test\",\"password\":\"sinov-parol-1\",\"acceptedTerms\":true}";
    }

    /** The session, and the pass that goes beside it. */
    private String admin(String nickname) throws Exception {
        String token = tokenIn(ask("POST", "/api/auth/register", null, registration(nickname)).body());
        jdbc.update("update users set is_admin = true where nickname = ?", nickname);
        HttpHeaders headers = panel.of(token);
        String pass = headers.getFirst("X-Admin-Pass");
        assertThat(pass).isNotBlank();
        return token + "\n" + pass;
    }

    private long idOf(String nickname) {
        return jdbc.queryForObject("select id from users where nickname = ?", Long.class, nickname);
    }

    private long playedMatch(long one, long two) {
        Long id = jdbc.queryForObject(
                "insert into matches (player_one_id, player_two_id, bot_opponent, winner_id, end_reason, chain_length,"
                        + " player_one_rating_before, player_one_rating_after, player_two_rating_before, player_two_rating_after,"
                        + " started_at, finished_at) values (?, ?, false, ?, 'WORDS_LIMIT', 2, 400, 412.5, 400, 387.5,"
                        + " now() - interval '1 minute', now()) returning id",
                Long.class, one, two, one);
        jdbc.update("insert into match_words (match_id, user_id, position, word, spent_ms) values (?, ?, 0, 'river', 1500),"
                + " (?, ?, 1, 'rocket', 0)", id, one, id, two);
        jdbc.update("insert into rating_history (user_id, rating, recorded_at) values (?, 412.5, now())", one);
        return id;
    }

    private static String tokenIn(String body) {
        Matcher token = Pattern.compile("\"token\":\"([^\"]+)\"").matcher(body);
        assertThat(token.find()).as(body).isTrue();
        return token.group(1);
    }

    private static String firstId(String body) {
        Matcher id = Pattern.compile("\"id\":(\\d+)").matcher(body);
        assertThat(id.find()).as(body).isTrue();
        return id.group(1);
    }

    /** Asks, and writes down the question with the answer: status, type and body. */
    private String tell(String method, String path, String token, String body, String... headers) throws Exception {
        Answer answer = ask(method, path, token, body, headers);
        said.append("> ").append(method).append(' ').append(path.replaceAll("/\\d+", "/<id>"));
        for (String header : headers) said.append(" [").append(header.replaceAll("eyJ[\\w.-]{60,}", "<session>")).append(']');
        if (body != null) said.append(' ').append(body.replace("\n", "\\n").replace("\uFEFF", "<BOM>"));
        said.append('\n').append(answer.status());
        answer.headers().stream().filter(header -> header.startsWith("content-type")).forEach(h -> said.append(' ').append(h));
        said.append('\n').append(answer.body()).append('\n');
        return answer.body();
    }

    private void tellWithout(String header, String method, String path, String token, String body) throws Exception {
        tell(method, path, token, body, "-" + header);
    }

    /** The same with every header, for the answers where those are the point. */
    private void door(String method, String path, String token, String... headers) throws Exception {
        Answer answer = ask(method, path, token, null, headers);
        said.append(method).append(' ').append(path);
        for (String header : headers) said.append(" [").append(header).append(']');
        said.append(token == null ? "" : token.contains("\n") ? " (an administrator)" : " (signed in)").append('\n');
        write(answer);
    }

    private void raw(String what, String request) throws Exception {
        said.append(what).append('\n');
        write(exchange(request, false));
    }

    /** On one line, since there are hundreds: a refusal by its code, and what every answer has not at all. */
    private void write(Answer answer) {
        List<String> usual = List.of("cache-control: no-cache, no-store, max-age=0, must-revalidate", "expires: 0",
                "pragma: no-cache", "x-content-type-options: nosniff", "x-frame-options: DENY", "x-xss-protection: 0");
        List<String> headers = new ArrayList<>(new TreeSet<>(answer.headers()));
        boolean asUsual = headers.removeAll(usual) && headers.size() + usual.size() == new TreeSet<>(answer.headers()).size();
        String body = answer.body();
        Matcher refusal = Pattern.compile("\\{\"code\":\"(\\w+)\",\"message\":\"[^\"]+\",\"timestamp\":\"[^\"]+\"}").matcher(body);
        said.append("  ").append(answer.status().replace("HTTP/1.1 ", ""));
        said.append(refusal.matches() ? " " + refusal.group(1) : body.isEmpty() ? "" : " " + shown(body));
        if (!asUsual) said.append(" | without the usual headers");
        headers.stream()
                .filter(header -> !header.equals("connection: close") && !header.equals("content-type: application/json"))
                .forEach(header -> said.append(" | ").append(header));
        said.append('\n');
    }

    private static String shown(String body) {
        if (body.startsWith("{\"_links\"")) {
            return "links to " + new TreeSet<>(Pattern.compile("http[^\"]*").matcher(body).results().map(MatchResult::group).toList());
        }
        return body.length() > 300 ? "a page: " + body.replaceAll("(?s).*<title>(.*?)</title>.*", "$1") : body;
    }

    private Answer ask(String method, String path, String token, String body, String... headers) throws Exception {
        StringBuilder request = new StringBuilder(method).append(' ').append(path).append(" HTTP/1.1\r\nHost: localhost\r\n");
        boolean typed = false;
        for (String header : headers) {
            if (header.startsWith("-")) {
                typed = true;
                continue;
            }
            typed |= header.startsWith("Content-Type");
            request.append(header).append("\r\n");
        }
        if (token != null) {
            String[] sessionAndPass = token.split("\n");
            request.append("Authorization: Bearer ").append(sessionAndPass[0]).append("\r\n");
            if (sessionAndPass.length > 1) request.append("X-Admin-Pass: ").append(sessionAndPass[1]).append("\r\n");
        }
        if (body != null) {
            if (!typed) request.append("Content-Type: application/json\r\n");
            request.append("Content-Length: ").append(body.getBytes(StandardCharsets.UTF_8).length).append("\r\n");
        }
        request.append("Connection: close\r\n\r\n");
        if (body != null) request.append(body);
        return exchange(request.toString(), "HEAD".equals(method));
    }

    private Answer exchange(String request, boolean head) throws IOException {
        byte[] whole;
        try (Socket socket = new Socket("127.0.0.1", port)) {
            // One that is not asked to be closed may be left open, and then says no more.
            socket.setSoTimeout(request.contains("Connection: close") ? 10_000 : 1500);
            socket.getOutputStream().write(request.getBytes(StandardCharsets.UTF_8));
            whole = readAll(socket.getInputStream());
        }
        String answer = new String(whole, StandardCharsets.UTF_8);
        String goOn = "HTTP/1.1 100 \r\n\r\n";
        boolean waited = answer.startsWith(goOn);
        if (waited) answer = answer.substring(goOn.length());
        int end = answer.indexOf("\r\n\r\n");
        if (end < 0) return new Answer("(nothing)", List.of(), answer);
        List<String> lines = new ArrayList<>(List.of(answer.substring(0, end).split("\r\n")));
        String status = (waited ? "100, then " : "") + lines.removeFirst().strip();
        String body = answer.substring(end + 4);
        boolean chunked = lines.stream().anyMatch(line -> line.toLowerCase().startsWith("transfer-encoding: chunked"));
        if (chunked && !head) body = unchunked(body);
        // The rest of what a socket sends, once it is one, is another test's.
        if (status.contains(" 101")) body = "";
        List<String> headers = lines.stream()
                .map(line -> line.substring(0, line.indexOf(':')).toLowerCase() + line.substring(line.indexOf(':')))
                .filter(line -> !line.startsWith("date:"))
                // How a body is wrapped is between HTTP and whoever unwraps it.
                .filter(line -> !line.startsWith("transfer-encoding:") && !line.equals("vary: accept-encoding"))
                .filter(line -> !line.startsWith("content-length:") || line.endsWith(" 0"))
                .map(line -> line.startsWith("vary:") ? line.replace(",accept-encoding", "") : line)
                // Out of a set, in whatever order that has.
                .map(line -> line.startsWith("allow:")
                        ? "allow: " + String.join(", ", new TreeSet<>(List.of(line.substring(7).split(", *"))))
                        : line)
                .toList();
        return new Answer(status, headers, body);
    }

    private static byte[] readAll(InputStream in) throws IOException {
        ByteArrayOutputStream whole = new ByteArrayOutputStream();
        byte[] piece = new byte[8192];
        try {
            for (int read = in.read(piece); read >= 0; read = in.read(piece)) whole.write(piece, 0, read);
        } catch (SocketTimeoutException e) {
            // Left open by the server, and all there is has been read.
        } catch (IOException e) {
            if (whole.size() == 0) throw e;
        }
        return whole.toByteArray();
    }

    private static String unchunked(String body) {
        StringBuilder whole = new StringBuilder();
        byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
        for (int at = 0; at < bytes.length; ) {
            int line = at;
            while (bytes[line] != '\r') line++;
            int length = Integer.parseInt(new String(bytes, at, line - at, StandardCharsets.US_ASCII), 16);
            if (length == 0) break;
            whole.append(new String(bytes, line + 2, length, StandardCharsets.UTF_8));
            at = line + 2 + length + 2;
        }
        return whole.toString();
    }

    private void assertAsWrittenDown(String file) throws IOException {
        String now = said.toString();
        Matcher map = MADE_OF_A_MAP.matcher(now);
        now = map.replaceAll(found -> Matcher.quoteReplacement(
                "{" + String.join(",", new TreeSet<>(List.of(found.group(1).split(",(?=\"\\w+\":)")))) + "}"));
        for (Map.Entry<Pattern, String> changing : NEVER_THE_SAME.entrySet()) {
            now = changing.getKey().matcher(now).replaceAll(changing.getValue());
        }
        Files.createDirectories(THIS_TIME);
        Files.writeString(THIS_TIME.resolve(file), now);
        String expected = Files.readString(WRITTEN_DOWN.resolve(file));
        for (Map.Entry<String, String> known : SINCE_THEN.entrySet()) {
            expected = expected.replaceAll(known.getKey(), known.getValue());
        }
        assertThat(now)
                .as("What the server said this time is in %s", THIS_TIME.resolve(file))
                .isEqualTo(expected);
    }
}
