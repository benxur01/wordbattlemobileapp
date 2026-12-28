package uz.wordbattle.moderation;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.function.IntUnaryOperator;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.support.TransactionTemplate;
import uz.wordbattle.admin.PanelSession;
import uz.wordbattle.auth.JwtService;
import uz.wordbattle.match.DuelService;
import uz.wordbattle.match.DuelSession;
import uz.wordbattle.match.TeamDuelService;
import uz.wordbattle.match.TeamDuelSession;
import uz.wordbattle.user.AccountDeletionService;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserRepository;
import uz.wordbattle.ws.OnlinePlayers;
import uz.wordbattle.ws.SocketRegistry;

/**
 * From a duel to the administrators' list. The duels are the server's own, and
 * only the time each word took is made up: a clock that has to be waited for
 * would make this the slowest test there is. Which times are a person's is {@link
 * PaceTest}'s.
 */
@SpringBootTest
@AutoConfigureMockMvc
class NoticedPaceTest {

    /** Nine words of all lengths, and how long each took. */
    private static final int[] LETTERS = {5, 4, 6, 3, 7, 5, 4, 8, 5};

    private static final IntUnaryOperator PROGRAM = word -> 90 + 13 * (word % 4);
    private static final IntUnaryOperator PERSON = word -> new int[] {2100, 3900, 1500, 6200, 2800, 1900, 9400, 3300, 2500}[word];
    /** Quicker than most people ever are, and still one of them. */
    private static final IntUnaryOperator QUICK = word -> 420 + LETTERS[word] * 95 + new int[] {0, 300, 90, 10, 450, 160, 40, 220, 700}[word];

    @Autowired
    private PanelSession panel;

    @Autowired
    private MockMvc mvc;

    @Autowired
    private ObjectMapper mapper;

    @Autowired
    private DuelService duels;

    @Autowired
    private TeamDuelService teamDuels;

    @Autowired
    private PaceService pace;

    @Autowired
    private PaceSignRepository signs;

    @Autowired
    private AccountDeletionService deletion;

    @Autowired
    private UserRepository users;

    @Autowired
    private JwtService jwt;

    @Autowired
    private JdbcTemplate jdbc;

    @Autowired
    private TransactionTemplate transactions;

    @Autowired
    private SocketRegistry sockets;

    private static final AtomicInteger names = new AtomicInteger();
    private static final AtomicInteger words = new AtomicInteger();

    private OnlinePlayers online;

    @BeforeEach
    void startWithNothingNoticed() {
        online = new OnlinePlayers(sockets);
        jdbc.update("delete from pace_signs");
        jdbc.update("delete from pace_reviews");
    }

    @AfterEach
    void goOffline() {
        online.disconnectAll();
    }

    // ------------------------------------------------------------------- shown

    @Test
    void aProgramIsShownWithTheFiguresAndTheDuels() throws Exception {
        long program = player();
        long rival = player();
        long another = player();
        double ratingBefore = ratingOf(program);
        for (int i = 0; i < 2; i++) play(program, PROGRAM, rival, PERSON);
        play(program, PROGRAM, another, QUICK);
        assertThat(list().path("players")).as("three are not enough").isEmpty();
        play(program, PROGRAM, another, QUICK);

        JsonNode list = list();

        assertThat(list.path("players")).as("and neither of those they played").hasSize(1);
        JsonNode shown = list.path("players").get(0);
        assertThat(shown.path("userId").asLong()).isEqualTo(program);
        assertThat(shown.path("nickname").asText()).isEqualTo(nicknameOf(program));
        assertThat(shown.path("judgedDuels").asInt()).isEqualTo(4);
        assertThat(shown.path("duels")).hasSize(4);
        JsonNode last = shown.path("duels").get(0);
        assertThat(last.path("others").get(0).asText()).isEqualTo(nicknameOf(another));
        assertThat(last.path("team").asBoolean(true)).isFalse();
        assertThat(last.path("words").asInt()).isEqualTo(9);
        assertThat(last.path("fastWords").asInt()).isEqualTo(9);
        assertThat(last.path("fast").asBoolean()).isTrue();
        assertThat(last.path("msPerLetter").asInt()).isBetween(10, 30);
        assertThat(last.path("averageMs").asInt()).isBetween(90, 130);
        assertThat(list.path("limits").path("machineMsPerLetter").asInt()).isEqualTo(80);
        assertThat(list.path("limits").path("steadySpreadPercent").asInt()).isEqualTo(5);
        assertThat(list.path("limits").path("windowDays").asInt()).isEqualTo(30);

        // It is for a person to judge: the duels counted as they always do.
        assertThat(ratingOf(program)).isLessThan(ratingBefore);
        assertThat(users.findById(program).orElseThrow().isBanned()).isFalse();
    }

    @Test
    void aProgramWithAPauseOfItsOwnIsShownToo() throws Exception {
        long program = player();
        for (int i = 0; i < 4; i++) play(program, word -> 2_400 + 15 * (word % 3), player(), PERSON);

        JsonNode duel = list().path("players").get(0).path("duels").get(0);

        assertThat(duel.path("steady").asBoolean()).isTrue();
        assertThat(duel.path("fast").asBoolean()).isFalse();
        assertThat(duel.path("spreadPercent").asInt()).isLessThanOrEqualTo(1);
    }

    @Test
    void itIsNoticedInA2v2DuelAsWell() throws Exception {
        long program = player();
        List<Long> others = List.of(player(), player(), player());
        for (int i = 0; i < 2; i++) playInTeams(program, others);
        List<Long> next = List.of(player(), player(), player());
        for (int i = 0; i < 2; i++) playInTeams(program, next);

        JsonNode players = list().path("players");

        assertThat(players).hasSize(1);
        assertThat(players.get(0).path("userId").asLong()).isEqualTo(program);
        assertThat(players.get(0).path("judgedDuels").asInt()).isEqualTo(4);
        JsonNode duel = players.get(0).path("duels").get(0);
        assertThat(duel.path("team").asBoolean()).isTrue();
        assertThat(duel.path("others")).hasSize(3);
    }

    // --------------------------------------------------------------- not shown

    @Test
    void quickPeopleAreNot() throws Exception {
        long quick = player();
        for (int i = 0; i < 6; i++) play(quick, QUICK, player(), PERSON);

        assertThat(list().path("players")).isEmpty();
        assertThat(signs.count()).as("and nothing is stored about them").isZero();
    }

    @Test
    void norIsSomebodyForAFewDuelsAmongMany() throws Exception {
        long lucky = player();
        for (int i = 0; i < 4; i++) play(lucky, PROGRAM, player(), PERSON);
        for (int i = 0; i < 12; i++) play(lucky, PERSON, player(), PERSON);
        assertThat(list().path("players")).as("a quarter of them").hasSize(1);

        play(lucky, PERSON, player(), PERSON);

        assertThat(list().path("players")).as("less than that").isEmpty();
    }

    @Test
    void duelsThatAreNotRatedOrTooShortAreNotLookedAt() throws Exception {
        long one = player();
        long two = player();
        for (int i = 0; i < 6; i++) play(one, PROGRAM, two, PERSON);
        assertThat(signs.count()).as("the rated ones of six").isEqualTo(3);
        for (int i = 0; i < 4; i++) {
            DuelSession bot = duels.startAgainstBot(one);
            answer(bot, one, PROGRAM, 9);
            duels.forfeitAndAwaitSettlement(one);
        }
        for (int i = 0; i < 4; i++) {
            DuelSession brief = duels.start(one, player());
            answer(brief, one, PROGRAM, 5);
            duels.forfeitAndAwaitSettlement(one);
        }

        assertThat(signs.count()).isEqualTo(3);
        assertThat(list().path("players")).isEmpty();
    }

    // -------------------------------------------------------------- looked at

    @Test
    void onceLookedAtAPlayerComesBackOnlyForWhatIsNew() throws Exception {
        long program = player();
        for (int i = 0; i < 4; i++) play(program, PROGRAM, player(), PERSON);
        String admin = admin();
        assertThat(list(admin).path("players")).hasSize(1);

        for (int i = 0; i < 2; i++) {
            mvc.perform(post("/api/admin/pace/" + program + "/review").headers(panel.of(admin)))
                    .andExpect(status().isNoContent());
        }

        assertThat(list(admin).path("players")).isEmpty();
        assertThat(jdbc.queryForList(
                        "select detail from admin_audit_log where action = 'pace_review' and target_user_id = ?",
                        String.class,
                        program))
                .as("once, however often it is pressed")
                .containsExactly("4/4 jang");
        for (int i = 0; i < 3; i++) play(program, PROGRAM, player(), PERSON);
        assertThat(list(admin).path("players")).isEmpty();
        play(program, PROGRAM, player(), PERSON);
        JsonNode again = list(admin).path("players").get(0);
        assertThat(again.path("duels")).hasSize(4);
        assertThat(again.path("judgedDuels").asInt()).isEqualTo(4);
    }

    @Test
    void itIsNobodysButTheAdministrators() throws Exception {
        long player = player();
        String token = tokenOf(player);
        mvc.perform(get("/api/admin/pace").header("Authorization", "Bearer " + token))
                .andExpect(status().isForbidden())
                .andExpect(jsonPath("$.code").value("forbidden"));
        mvc.perform(post("/api/admin/pace/" + player + "/review").header("Authorization", "Bearer " + token))
                .andExpect(status().isForbidden());
        mvc.perform(get("/api/admin/pace")).andExpect(status().isUnauthorized());
    }

    // ------------------------------------------------------------- forgotten

    @Test
    void itGoesWithTheAccount() throws Exception {
        long program = player();
        for (int i = 0; i < 4; i++) play(program, PROGRAM, player(), PERSON);
        pace.review(userOf(admin()), program);
        assertThat(countOf("pace_signs", program)).isEqualTo(4);
        assertThat(countOf("pace_reviews", program)).isEqualTo(1);

        deletion.delete(program);

        assertThat(countOf("pace_signs", program)).isZero();
        assertThat(countOf("pace_reviews", program)).isZero();
    }

    @Test
    void andAfterAMonth() throws Exception {
        long program = player();
        for (int i = 0; i < 5; i++) play(program, PROGRAM, player(), PERSON);
        long left = player();
        play(left, PROGRAM, player(), PERSON);
        age("pace_signs", "played_at", program, Duration.ofDays(29));
        pace.forgetOld();
        assertThat(countOf("pace_signs", program)).isEqualTo(5);

        age("pace_signs", "played_at", program, Duration.ofDays(31));
        assertThat(list().path("players")).as("not even before it is cleared away").isEmpty();
        // Written down by a duel that was still being settled as the account went.
        jdbc.update("update users set deleted_at = now() where id = ?", left);
        pace.forgetOld();

        assertThat(countOf("pace_signs", program)).isZero();
        assertThat(countOf("pace_signs", left)).isZero();
    }

    // --------------------------------------------------------------- helpers

    /** A rated duel both answer nine times in, but for the last word: the first of them gives it up. */
    private void play(long one, IntUnaryOperator pace, long two, IntUnaryOperator other) {
        DuelSession duel = duels.start(one, two);
        assertThat(duel).isNotNull();
        answer(duel, one, pace, 9);
        answer(duel, two, other, 8);
        duels.forfeitAndAwaitSettlement(one);
    }

    private void answer(DuelSession duel, long player, IntUnaryOperator pace, int count) {
        synchronized (duel) {
            for (int i = 0; i < count; i++) duel.addWord(word(LETTERS[i]), player, pace.applyAsInt(i));
        }
    }

    private void playInTeams(long program, List<Long> others) {
        TeamDuelSession duel = teamDuels.start(program, others.get(0), others.get(1), others.get(2));
        assertThat(duel).isNotNull();
        synchronized (duel) {
            for (int i = 0; i < 9; i++) duel.addWord(word(LETTERS[i]), program, PROGRAM.applyAsInt(i));
            for (long player : others) {
                for (int i = 0; i < 7; i++) duel.addWord(word(LETTERS[i]), player, PERSON.applyAsInt(i));
            }
        }
        teamDuels.forfeitAndAwaitSettlement(program);
    }

    /** One nobody has used yet. What it says is nothing to anybody here. */
    private static String word(int letters) {
        StringBuilder word = new StringBuilder();
        for (int n = words.incrementAndGet(); word.length() < letters; n /= 26) word.append((char) ('a' + n % 26));
        return word.toString();
    }

    private long player() {
        User user = User.withoutProvider("O'yinchi");
        user.setNickname("tezkor_" + names.incrementAndGet());
        long id = users.save(user).getId();
        online.connect(id);
        return id;
    }

    private String admin() {
        long id = player();
        transactions.executeWithoutResult(status -> assertThat(users.grantAdmin(id)).isEqualTo(1));
        return tokenOf(id);
    }

    private String tokenOf(long id) {
        return jwt.issue(id, users.currentFor(id).orElseThrow());
    }

    private long userOf(String token) {
        return jwt.userIdFrom(token).orElseThrow();
    }

    private JsonNode list() throws Exception {
        return list(admin());
    }

    private JsonNode list(String admin) throws Exception {
        return mapper.readTree(mvc.perform(get("/api/admin/pace").headers(panel.of(admin)))
                .andExpect(status().isOk())
                .andReturn()
                .getResponse()
                .getContentAsString());
    }

    private double ratingOf(long id) {
        return users.findById(id).orElseThrow().getRating();
    }

    private String nicknameOf(long id) {
        return users.findById(id).orElseThrow().getNickname();
    }

    private int countOf(String table, long userId) {
        return jdbc.queryForObject("select count(*) from " + table + " where user_id = ?", Integer.class, userId);
    }

    private void age(String table, String column, long userId, Duration by) {
        jdbc.update("update " + table + " set " + column + " = ? where user_id = ?",
                java.sql.Timestamp.from(Instant.now().minus(by)), userId);
    }
}
