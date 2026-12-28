package uz.wordbattle.admin;

import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.HexFormat;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.function.Function;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;
import uz.wordbattle.auth.AdminPasses;
import uz.wordbattle.common.ApiException;
import uz.wordbattle.protection.KeyedBuckets;
import uz.wordbattle.user.UserRepository;

/**
 * The second thing the panel asks an administrator for: a code from an
 * authenticator app, or one of the recovery codes for when the app is lost. For
 * one that is right it gives an {@link AdminPasses admin pass}, and {@link
 * AdminAuthFilter} opens nothing without it.
 *
 * <p>Everything that reads a code and then acts on it does so holding the row of
 * its user, so that one code sent twice at the same moment is taken once.
 *
 * <p>Neither the secret nor any code is ever logged or put into the audit log.
 */
@Service
public class AdminSecondFactors {

    private static final Logger log = LoggerFactory.getLogger(AdminSecondFactors.class);

    /** Wrong codes for one account: so many at once, and another every ten minutes. Some 150 a day, of a million. */
    private static final int WRONG_CODES = 5;

    private static final Duration WRONG_CODE_EVERY = Duration.ofMinutes(10);

    /** What a guess is refused with, and the only refusals that count as one. */
    private static final Set<String> WRONG = Set.of("wrong_code", "code_used");

    /** From the secret being shown to the first code of it. */
    private static final Duration TIME_TO_CONFIRM = Duration.ofMinutes(15);

    private static final int RECOVERY_CODES = 8;

    /** Eighty bits, sixteen letters: too many to find one from its hash. */
    private static final int RECOVERY_CODE_BYTES = 10;

    private final AdminSecondFactorRepository factors;
    private final AdminRecoveryCodeRepository recoveryCodes;
    private final SealedSecrets sealed;
    private final AdminPasses passes;
    private final UserRepository users;
    private final AdminAuditService audit;
    private final TransactionTemplate transactions;
    private final SecureRandom random = new SecureRandom();

    private final KeyedBuckets<Long> attempts =
            new KeyedBuckets<>(1.0 / WRONG_CODE_EVERY.toSeconds(), WRONG_CODES, 1000);

    /** Wrong codes the log has not been told of yet, by account: an administrator's every one, so there are few. */
    private final Map<Long, Integer> unrecorded = new ConcurrentHashMap<>();

    public AdminSecondFactors(
            AdminSecondFactorRepository factors,
            AdminRecoveryCodeRepository recoveryCodes,
            SealedSecrets sealed,
            AdminPasses passes,
            UserRepository users,
            AdminAuditService audit,
            PlatformTransactionManager transactionManager) {
        this.factors = factors;
        this.recoveryCodes = recoveryCodes;
        this.sealed = sealed;
        this.passes = passes;
        this.users = users;
        this.audit = audit;
        this.transactions = new TransactionTemplate(transactionManager);
    }

    /** {@code secret} in groups of four, to be typed in, and {@code link} with the same in it. Shown once. */
    public record SetUp(String secret, String link) {}

    /** The codes are shown once: the database has only their hashes. */
    public record Confirmed(AdminPasses.Pass pass, List<String> recoveryCodes) {}

    enum Reset { REMOVED, NOTHING_THERE, DONE_BEFORE, NO_SUCH_USER }

    boolean isReady(long userId) {
        return factors.confirmedAt(userId).isPresent();
    }

    int recoveryCodesLeft(long userId) {
        return recoveryCodes.countByUserId(userId);
    }

    /** Whether {@code pass} was given to this account for a code of the authenticator it has now. */
    boolean isOpenedBy(long userId, String pass) {
        // Without one there is nothing to ask the database.
        if (pass == null) return false;
        return factors.confirmedAt(userId)
                .filter(confirmedAt -> passes.opens(pass, userId, confirmedAt.toEpochMilli()))
                .isPresent();
    }

    /** @param typed a code from the app or a recovery code, however it is spaced */
    AdminPasses.Pass pass(long userId, String typed) {
        return judged(userId, factor -> {
            if (!factor.isReady()) {
                throw ApiException.conflict("second_factor_not_set_up", "Ikki bosqichli kirish hali sozlanmagan");
            }
            judge(factor, typed);
            return passOf(factor);
        });
    }

    /**
     * Makes a secret and shows it. One that is there already goes on being the
     * one in use until the new one is confirmed, and is not replaced without a
     * code of its own: whoever has the password alone would otherwise put theirs
     * in its place.
     *
     * @param typed a code from the app that is there or a recovery code; not
     *     looked at while there is none
     */
    SetUp begin(long userId, String typed) {
        return judged(userId, factor -> {
            if (factor.isReady()) {
                if (typed == null || typed.isBlank()) {
                    throw ApiException.badRequest(
                            "second_factor_code_required", "Avval hozirgi ilovadagi kodni yoki zaxira kodni kiriting");
                }
                judge(factor, typed);
            }
            byte[] secret = Totp.newSecret(random);
            factor.propose(sealed.seal(userId, secret), Instant.now());
            factors.save(factor);
            String account = users.findById(userId).map(AdminController::nameOf).orElse("#" + userId);
            return new SetUp(grouped(Totp.base32(secret), " "), Totp.link(secret, account));
        });
    }

    /** The first code of the new app. From here on it is the one that counts, with recovery codes of its own. */
    Confirmed confirm(long userId, String typed) {
        Confirmed confirmed = judged(userId, factor -> {
            Instant now = Instant.now();
            if (factor.getPendingSecret() == null || now.isAfter(factor.getPendingAt().plus(TIME_TO_CONFIRM))) {
                throw ApiException.conflict("second_factor_no_set_up", "Sozlash vaqti o'tgan — boshidan boshlang");
            }
            long step = Totp.stepOf(sealed.open(userId, factor.getPendingSecret()), plain(typed), now)
                    .orElseThrow(AdminSecondFactors::wrongCode);
            boolean replaced = factor.isReady();
            factor.confirm(step, now);
            List<String> codes = freshRecoveryCodes(userId);
            audit.record(
                    userId,
                    AdminAuditService.SECOND_FACTOR_SET_UP,
                    null,
                    replaced ? "avvalgi ilova o'rniga" : null);
            return new Confirmed(passOf(factor), codes);
        });
        log.info("Admin {} set up a second factor", userId);
        return confirmed;
    }

    /** New recovery codes in the place of whatever is left. For a code from the app, and not for one of them. */
    List<String> renewRecoveryCodes(long userId, String typed) {
        return judged(userId, factor -> {
            if (!factor.isReady()) {
                throw ApiException.conflict("second_factor_not_set_up", "Ikki bosqichli kirish hali sozlanmagan");
            }
            judgeAppCode(factor, plain(typed));
            List<String> codes = freshRecoveryCodes(userId);
            audit.record(userId, AdminAuditService.SECOND_FACTOR_CODES_RENEWED, null, null);
            return codes;
        });
    }

    /** With the account. In the caller's transaction. */
    public void forget(long userId) {
        recoveryCodes.deleteByUserId(userId);
        factors.deleteByUserId(userId);
    }

    /** Takes it away, once: see {@link AdminSecondFactorReset}. */
    Reset reset(long userId) {
        return transactions.execute(status -> {
            if (users.lockRow(userId).isEmpty()) return Reset.NO_SUCH_USER;
            AdminSecondFactor factor = factors.findById(userId).orElseGet(() -> new AdminSecondFactor(userId));
            if (factor.isResetDone()) return Reset.DONE_BEFORE;
            boolean ready = factor.isReady();
            factor.reset();
            factors.save(factor);
            recoveryCodes.deleteByUserId(userId);
            if (!ready) return Reset.NOTHING_THERE;
            audit.record(
                    userId, AdminAuditService.SECOND_FACTOR_REMOVED, userId, "ADMIN_SECOND_FACTOR_RESET_USER_ID orqali");
            return Reset.REMOVED;
        });
    }

    void forgetResetsExcept(long userId) {
        transactions.executeWithoutResult(status -> factors.forgetResetsExcept(userId));
    }

    // -------------------------------------------------------------- judging

    /**
     * An attempt is taken out of the allowance before it is judged and put back
     * unless it was wrong, as {@code PasswordAttempts} does it and for the same
     * reason. The allowance is of this and nothing else: whoever uses it up keeps
     * nobody from signing in to the game.
     */
    private <T> T judged(long userId, Function<AdminSecondFactor, T> attempt) {
        if (!attempts.tryTake(userId)) {
            throw ApiException.tooMany(
                    "too_many_attempts", "Juda ko'p noto'g'ri kod — o'n daqiqadan keyin urinib ko'ring");
        }
        boolean wrong = false;
        try {
            return transactions.execute(status -> {
                users.lockRow(userId);
                return attempt.apply(factors.findById(userId).orElseGet(() -> new AdminSecondFactor(userId)));
            });
        } catch (ApiException e) {
            wrong = WRONG.contains(e.code());
            throw e;
        } finally {
            if (wrong) {
                noteWrongCode(userId);
            } else {
                attempts.giveBack(userId);
            }
        }
    }

    /** A line in the log for every few, however slowly they come: one that comes slowly is no typing mistake. */
    private void noteWrongCode(long userId) {
        if (unrecorded.merge(userId, 1, Integer::sum) < WRONG_CODES) return;
        unrecorded.remove(userId);
        log.warn("Admin {}: {} wrong second factor codes", userId, WRONG_CODES);
        audit.record(
                userId, AdminAuditService.SECOND_FACTOR_WRONG_CODES, null, WRONG_CODES + " marta noto'g'ri kod kiritildi");
    }

    private void judge(AdminSecondFactor factor, String typed) {
        String code = plain(typed);
        if (code.matches("[0-9]{6}")) {
            judgeAppCode(factor, code);
        } else {
            useRecoveryCode(factor.getUserId(), code);
        }
    }

    private void judgeAppCode(AdminSecondFactor factor, String code) {
        long step = Totp.stepOf(sealed.open(factor.getUserId(), factor.getSecret()), code, Instant.now())
                .orElseThrow(AdminSecondFactors::wrongCode);
        if (step <= factor.getLastStep()) {
            throw ApiException.badRequest("code_used", "Bu kod ishlatib bo'lingan — ilovada yangisi chiqishini kuting");
        }
        factor.used(step);
    }

    private void useRecoveryCode(long userId, String code) {
        byte[] hash = hashOf(userId, code).getBytes(StandardCharsets.US_ASCII);
        AdminRecoveryCode found = null;
        for (AdminRecoveryCode one : recoveryCodes.findByUserId(userId)) {
            if (MessageDigest.isEqual(hash, one.getCodeHash().getBytes(StandardCharsets.US_ASCII))) found = one;
        }
        if (found == null) throw wrongCode();
        recoveryCodes.use(found.getId());
        audit.record(
                userId,
                AdminAuditService.SECOND_FACTOR_RECOVERY_USED,
                null,
                "yana " + recoveryCodes.countByUserId(userId) + " ta qoldi");
        log.info("Admin {} used a recovery code", userId);
    }

    private static ApiException wrongCode() {
        return ApiException.badRequest("wrong_code", "Kod noto'g'ri yoki vaqti o'tgan");
    }

    // -------------------------------------------------------------- helpers

    private AdminPasses.Pass passOf(AdminSecondFactor factor) {
        return passes.issue(factor.getUserId(), factor.getConfirmedAt().toEpochMilli());
    }

    private List<String> freshRecoveryCodes(long userId) {
        recoveryCodes.deleteByUserId(userId);
        List<String> codes = new ArrayList<>();
        for (int i = 0; i < RECOVERY_CODES; i++) {
            byte[] bytes = new byte[RECOVERY_CODE_BYTES];
            random.nextBytes(bytes);
            String code = Totp.base32(bytes);
            recoveryCodes.save(new AdminRecoveryCode(userId, hashOf(userId, code)));
            codes.add(grouped(code, "-"));
        }
        return codes;
    }

    /**
     * Without a key, unlike the codes sent by email: those are six digits, and
     * these too long to be guessed from a hash. So they still work after {@code
     * JWT_SECRET} has changed, when the app's codes do not.
     */
    private static String hashOf(long userId, String code) {
        try {
            return HexFormat.of()
                    .formatHex(MessageDigest.getInstance("SHA-256")
                            .digest((userId + ":" + code).getBytes(StandardCharsets.UTF_8)));
        } catch (GeneralSecurityException e) {
            throw new IllegalStateException(e);
        }
    }

    /** As it was made, whatever was typed or pasted between the letters. */
    private static String plain(String typed) {
        return typed.replaceAll("[\\s-]", "").toUpperCase(Locale.ROOT);
    }

    private static String grouped(String text, String between) {
        return String.join(between, text.split("(?<=\\G.{4})"));
    }

    @Scheduled(fixedDelay = 10 * 60 * 1000L)
    void forgetIdle() {
        attempts.sweep();
    }
}
