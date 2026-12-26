package uz.wordbattle.user;

import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.util.Collection;
import java.util.List;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.data.domain.PageRequest;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionTemplate;
import uz.wordbattle.common.ApiException;
import uz.wordbattle.common.UzbekDates;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.moderation.OffensiveLanguage;

@Service
public class UserService {

    private static final int MIN_PASSWORD_LENGTH = 6;
    /** BCrypt processes at most 72 UTF-8 bytes; reject longer inputs before hashing. */
    private static final int MAX_PASSWORD_BYTES = 72;

    /** What an account is called until it has a nickname, when the name it came with cannot be shown. */
    private static final String NEUTRAL_NAME = "player";

    /** How long a nickname an admin gave stays, before the player may choose again. */
    private static final Duration REPLACED_NICKNAME_STAYS = Duration.ofDays(30);

    private final UserRepository users;
    private final AppProperties props;
    private final PasswordEncoder passwordEncoder;
    private final TransactionTemplate transactions;

    public UserService(
            UserRepository users,
            AppProperties props,
            PasswordEncoder passwordEncoder,
            PlatformTransactionManager transactionManager) {
        this.users = users;
        this.props = props;
        this.passwordEncoder = passwordEncoder;
        this.transactions = new TransactionTemplate(transactionManager);
    }

    /**
     * Signs a Google account in, opening it on the first visit — which takes
     * {@code acceptedTerms}, and is the only time it is looked at. Whoever
     * already has an account signs in as they always did.
     *
     * <p>The name is the one the player goes by at Google, and nobody here agreed
     * to read it. One with something offensive in it is left behind, not refused:
     * the account opens under {@link #NEUTRAL_NAME}, and a nickname is asked for
     * next in any case.
     *
     * <p>Two first sign-ins of one account can arrive together — a double tap,
     * a retry over a slow connection — and both find nobody. The unique index
     * lets one of them open it. The other's insert is refused, which finishes
     * its transaction along with it, so it is looked up again outside: by then
     * the account is there, and it is the one this player asked for.
     */
    public User findOrCreateByGoogleSubject(String googleSubject, String displayName, boolean acceptedTerms) {
        try {
            return transactions.execute(status -> users.findByGoogleSubject(googleSubject)
                    .orElseGet(() -> {
                        requireTerms(acceptedTerms);
                        String shown = OffensiveLanguage.in(displayName) ? NEUTRAL_NAME : displayName;
                        return users.save(User.withGoogle(googleSubject, shown, Instant.now()));
                    }));
        } catch (DataIntegrityViolationException e) {
            return users.findByGoogleSubject(googleSubject).orElseThrow(() -> e);
        }
    }

    /**
     * No account is opened for somebody who has not accepted what it is offered
     * under. The app asks; a request that says nothing of it — one from a
     * version that never asked, for instance — has not accepted anything.
     */
    private static void requireTerms(boolean accepted) {
        if (!accepted) {
            throw ApiException.badRequest(
                    "terms_required",
                    "Akkaunt ochish uchun foydalanish shartlari va maxfiylik siyosatiga rozilik bering");
        }
    }

    /** Backs {@code /api/auth/dev}: a fresh account with no provider behind it. */
    @Transactional
    public User createDevUser(String displayName) {
        return users.save(User.withoutProvider(displayName));
    }

    /**
     * A live player. A deleted account is gone as far as everything the game
     * does is concerned — including the token it left behind, which stops
     * working here rather than resolving to an empty shell.
     */
    public User require(Long id) {
        if (id == null) throw ApiException.notFound("user_not_found", "Foydalanuvchi topilmadi");
        return users.findById(id)
                .filter(user -> !user.isDeleted())
                .orElseThrow(() -> ApiException.notFound("user_not_found", "Foydalanuvchi topilmadi"));
    }

    /**
     * Bulk lookup for the callers that would otherwise loop over {@link #require}
     * — and, like it, live players only. A deleted account keeps its row, so
     * without this filter it came back as a nameless shell that every caller had
     * to recognise for itself; missing is the one state they all already handle.
     */
    public List<User> allByIds(Collection<Long> ids) {
        return ids.isEmpty()
                ? List.of()
                : users.findAllById(ids).stream().filter(user -> !user.isDeleted()).toList();
    }

    public boolean nicknameTaken(String nickname) {
        return users.nicknameTaken(NicknamePolicy.normalise(nickname));
    }

    public List<String> suggestions(String nickname) {
        return NicknamePolicy.suggestions(nickname, this::nicknameTaken);
    }

    /**
     * The format check every path that assigns a nickname shares — claiming
     * one on the second onboarding screen and choosing one at password
     * registration fail on the same rules with the same message.
     */
    private String validatedNickname(String rawNickname) {
        NicknamePolicy.Result result = NicknamePolicy.validate(rawNickname);
        if (result != NicknamePolicy.Result.OK) {
            throw ApiException.badRequest("nickname_invalid", NicknamePolicy.messageFor(result));
        }
        return NicknamePolicy.normalise(rawNickname);
    }

    /**
     * Claims a nickname for the player — unless the one they have was given to
     * them by an admin not long ago, see {@link #replaceNickname}.
     */
    @Transactional
    public User claimNickname(Long userId, String rawNickname) {
        User user = require(userId);
        Instant lockedUntil = user.getNicknameLockedUntil();
        if (lockedUntil != null && Instant.now().isBefore(lockedUntil)) {
            throw ApiException.forbidden(
                    "nickname_locked",
                    "Taxallusingizni administrator almashtirgan, uni "
                            + UzbekDates.day(lockedUntil, props.timeZone()) + "dan keyin o'zgartira olasiz");
        }
        return giveNickname(user, rawNickname, null);
    }

    /**
     * An admin's nickname in the place of the player's own, by the same rules.
     * It stays for a while: a player who could put the old name straight back
     * would have been renamed for nothing. Somebody who had no nickname yet has
     * had nothing taken from them, and still chooses freely.
     */
    @Transactional
    public User replaceNickname(Long userId, String rawNickname) {
        User user = require(userId);
        Instant lockedUntil = user.getNickname() == null ? null : Instant.now().plus(REPLACED_NICKNAME_STAYS);
        return giveNickname(user, rawNickname, lockedUntil);
    }

    /**
     * The unique index is the real arbiter — two players sending the same name
     * at the same moment both pass the "is it free" check, and the loser gets a
     * conflict here.
     */
    private User giveNickname(User user, String rawNickname, Instant lockedUntil) {
        String nickname = validatedNickname(rawNickname);
        if (users.nicknameTaken(nickname)) {
            throw ApiException.conflict("nickname_taken", "Bu taxallus band");
        }
        user.setNickname(nickname);
        user.setNicknameLockedUntil(lockedUntil);
        try {
            return users.saveAndFlush(user);
        } catch (DataIntegrityViolationException e) {
            throw ApiException.conflict("nickname_taken", "Bu taxallus band");
        }
    }

    /**
     * Instagram-style sign-up: the nickname doubles as the login name, chosen
     * and claimed in the same step instead of over two onboarding screens the
     * way Google accounts do it. The unique index is still the real arbiter,
     * same as {@link #giveNickname} — a name taken between the check above
     * and the insert lands here as the same conflict.
     */
    @Transactional
    public User registerWithPassword(String rawNickname, String rawPassword, boolean acceptedTerms) {
        requireTerms(acceptedTerms);
        String nickname = validatedNickname(rawNickname);
        validatePassword(rawPassword);
        if (users.nicknameTaken(nickname)) {
            throw ApiException.conflict("nickname_taken", "Bu taxallus band");
        }
        String hash = passwordEncoder.encode(rawPassword);
        try {
            return users.saveAndFlush(User.withPassword(nickname, hash, Instant.now()));
        } catch (DataIntegrityViolationException e) {
            throw ApiException.conflict("nickname_taken", "Bu taxallus band");
        }
    }

    /** Replaces a forgotten password and ends every session issued before it. */
    @Transactional
    public void changePassword(Long userId, String rawPassword) {
        validatePassword(rawPassword);
        User user = require(userId);
        user.setPasswordHash(passwordEncoder.encode(rawPassword));
        users.saveAndFlush(user);
        users.revokeTokensOf(userId);
    }

    /**
     * Whether a password may be used at all, as the {@code 400} the app shows
     * when it may not. Open to a caller that has to know before it does anything
     * else — see {@code AuthRecoveryService.resetPassword}.
     */
    public void validatePassword(String rawPassword) {
        if (rawPassword == null || rawPassword.trim().length() < MIN_PASSWORD_LENGTH) {
            throw ApiException.badRequest("password_too_short", "Parol kamida 6 ta belgidan iborat bo'lishi kerak");
        }
        if (passwordBytes(rawPassword) > MAX_PASSWORD_BYTES) {
            throw ApiException.badRequest("password_too_long", "Parol hajmi 72 baytdan oshmasin");
        }
        if (!hasLetterAndDigit(rawPassword)) {
            throw ApiException.badRequest(
                    "password_too_simple", "Parolda kamida bitta harf va bitta raqam bo'lishi kerak");
        }
    }

    /**
     * The whole of the strength rule: one letter and one digit somewhere in the
     * password. Six characters on their own let {@code 111111} and {@code
     * aaaaaa} through, and those are not hypothetical — they are the first
     * lines of every guessing list there is, so the length was a rule an
     * attacker never had to work around.
     *
     * <p>Nothing more than that, deliberately. Symbols and mixed case buy very
     * little against a server that already refuses to be guessed at more than
     * ten times a minute — see {@link uz.wordbattle.auth.AuthRateLimiter} — and
     * they cost every player on a phone keyboard a trip to the symbol pane at
     * the exact moment they are deciding whether to bother signing up at all.
     *
     * <p>{@link Character#isLetter} rather than {@code a-z}: the players this
     * game is for write in two alphabets, and a password in Cyrillic is a
     * password.
     */
    private static boolean hasLetterAndDigit(String password) {
        boolean letter = false;
        boolean digit = false;
        for (int i = 0; i < password.length(); i++) {
            char c = password.charAt(i);
            letter |= Character.isLetter(c);
            digit |= Character.isDigit(c);
        }
        return letter && digit;
    }

    /**
     * The password counterpart to {@link #findOrCreateByGoogleSubject}: looks
     * the nickname up and checks the password against it in one generic
     * failure. "No such nickname" and "wrong password" answer identically —
     * telling them apart would let a caller learn which nicknames exist
     * without ever guessing a password.
     */
    @Transactional
    public User authenticateWithPassword(String rawNickname, String rawPassword) {
        if (rawPassword == null || passwordBytes(rawPassword) > MAX_PASSWORD_BYTES) {
            throw ApiException.unauthorized("invalid_credentials", "Login yoki parol xato");
        }
        User user = users.findByNicknameIgnoreCase(NicknamePolicy.normalise(rawNickname)).orElse(null);
        if (user == null || user.getPasswordHash() == null || !passwordEncoder.matches(rawPassword, user.getPasswordHash())) {
            throw ApiException.unauthorized("invalid_credentials", "Login yoki parol xato");
        }
        return user;
    }

    private static int passwordBytes(String password) {
        return password.getBytes(StandardCharsets.UTF_8).length;
    }

    @Transactional
    public User updateCity(Long userId, String city) {
        User user = require(userId);
        user.setCity(city == null || city.isBlank() ? null : city.trim());
        return user;
    }

    public List<User> search(String query, Long excludeUserId, int limit) {
        String q = NicknamePolicy.normalise(query);
        if (q.isEmpty()) return List.of();
        // `%` and `_` are LIKE wildcards: unescaped, a search for "%" matched
        // every player on the server.
        String pattern = q.replace("!", "!!").replace("%", "!%").replace("_", "!_");
        return users.searchByNicknamePrefix(pattern, excludeUserId, PageRequest.of(0, Math.max(1, Math.min(limit, 50))))
                .stream()
                .filter(u -> !u.getId().equals(excludeUserId))
                .toList();
    }

    public long rankOf(User user) {
        return users.rankOf(user.getRating());
    }

    /**
     * Daily streak bookkeeping: playing again the next calendar day extends it,
     * a gap resets it to one. Called once per finished match.
     *
     * <p>"Day" means a local calendar day. Counting in UTC would end a player's
     * streak at 05:00 their time, which is neither what the screen promises nor
     * what anyone would expect.
     */
    @Transactional
    public void touchStreak(User user, Instant playedAt) {
        LocalDate today = playedAt.atZone(props.timeZone()).toLocalDate();
        LocalDate last = user.getLastPlayedOn();
        if (last == null || last.isBefore(today.minusDays(1))) {
            user.setStreakDays(1);
        } else if (last.equals(today.minusDays(1))) {
            user.setStreakDays(user.getStreakDays() + 1);
        }
        user.setLastPlayedOn(today);
    }

    @Transactional
    public void markSeen(Long userId) {
        markSeen(userId, Instant.now());
    }

    /**
     * Notes when the player was last there. A connection says so, and signing in
     * does not: what they have missed is counted from here when they come back —
     * see {@code TournamentService.sendPendingNoticesTo} — and somebody who has
     * to sign in first has missed it all the same.
     */
    @Transactional
    public void markSeen(Long userId, Instant at) {
        users.touchLastSeen(userId, at);
    }

    /**
     * Signs the account out everywhere: every token already issued for it
     * carries the old generation and authenticates nobody from the moment this
     * commits. Backs {@code /api/auth/logout}.
     */
    @Transactional
    public void revokeTokens(Long userId) {
        users.revokeTokensOf(userId);
    }
}
