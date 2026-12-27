package uz.wordbattle.auth;

import jakarta.annotation.PreDestroy;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.time.Duration;
import java.time.Instant;
import java.util.HexFormat;
import java.util.Locale;
import java.util.concurrent.Executor;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.function.BooleanSupplier;
import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.NestedExceptionUtils;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.mail.SimpleMailMessage;
import org.springframework.mail.javamail.JavaMailSender;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.transaction.support.TransactionTemplate;
import uz.wordbattle.common.ApiException;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserRepository;
import uz.wordbattle.user.UserService;

/**
 * Verified-email challenges for account recovery. Codes are short-lived, single-use and bound to the server secret.
 *
 * <p>Writing a code and mailing it are two steps, and the second is never taken
 * inside a transaction. A mail server has the better part of fifteen seconds of
 * timeouts to spend, an open transaction holds a database connection for all of
 * them, and the pool has twenty — a mail server that stopped answering could
 * have taken the duels down with it. So everything below that ends in a letter
 * commits first and sends after; see {@link #prepareEmailVerification}.
 *
 * <p>What a stranger asks for is done in the background from beginning to end.
 * The answer to a password reset never said whether the address belongs to an
 * account, but the time it took did: a code written and a letter sent for one
 * that does, and nothing at all for one that does not.
 */
@Service
public class AuthRecoveryService {

    private static final Logger log = LoggerFactory.getLogger(AuthRecoveryService.class);
    private static final String VERIFY_EMAIL = "verify_email";
    private static final String RESET_PASSWORD = "reset_password";
    private static final Duration CODE_LIFETIME = Duration.ofMinutes(10);
    private static final Duration RESEND_DELAY = Duration.ofSeconds(60);
    private static final int MAX_ATTEMPTS = 5;
    private static final SecureRandom RANDOM = new SecureRandom();

    private final AuthRecoveryCodeRepository codes;
    private final UserRepository users;
    private final UserService userService;
    private final ObjectProvider<JavaMailSender> mailSenders;
    private final byte[] secret;
    private final String from;
    private final String mailHost;
    private final TransactionTemplate transactions;
    private final MailAllowance allowance;
    private final String contactEmail;
    private final Executor background;

    @Autowired
    public AuthRecoveryService(
            AuthRecoveryCodeRepository codes,
            UserRepository users,
            UserService userService,
            ObjectProvider<JavaMailSender> mailSenders,
            @Value("${wordbattle.jwt.secret:}") String secret,
            @Value("${wordbattle.recovery.from:}") String from,
            @Value("${spring.mail.host:}") String mailHost,
            PlatformTransactionManager transactionManager,
            MailAllowance allowance,
            AppProperties props) {
        this(
                codes,
                users,
                userService,
                mailSenders,
                secret,
                from,
                mailHost,
                transactionManager,
                allowance,
                props.legal().contactEmail(),
                letterWriters());
    }

    /** Test seam: where the work of {@link #requestPasswordReset} is done. */
    AuthRecoveryService(
            AuthRecoveryCodeRepository codes,
            UserRepository users,
            UserService userService,
            ObjectProvider<JavaMailSender> mailSenders,
            String secret,
            String from,
            String mailHost,
            PlatformTransactionManager transactionManager,
            MailAllowance allowance,
            String contactEmail,
            Executor background) {
        this.codes = codes;
        this.users = users;
        this.userService = userService;
        this.mailSenders = mailSenders;
        this.secret = secret.getBytes(StandardCharsets.UTF_8);
        this.from = from;
        this.mailHost = mailHost;
        this.transactions = new TransactionTemplate(transactionManager);
        this.allowance = allowance;
        this.contactEmail = contactEmail;
        this.background = background;
    }

    /** Two, with a queue that ends: past it a request is dropped, and asked for again by whoever meant it. */
    private static ExecutorService letterWriters() {
        ThreadPoolExecutor writers = new ThreadPoolExecutor(
                2, 2, 30, TimeUnit.SECONDS, new LinkedBlockingQueue<>(500), runnable -> {
                    Thread thread = new Thread(runnable, "recovery-mail");
                    thread.setDaemon(true);
                    return thread;
                });
        writers.allowCoreThreadTimeOut(true);
        return writers;
    }

    @PreDestroy
    void finishLetters() throws InterruptedException {
        if (background instanceof ExecutorService writers) {
            writers.shutdown();
            writers.awaitTermination(5, TimeUnit.SECONDS);
        }
    }

    /** Returns false when SMTP is not configured, so a local account can still be created and secured later. */
    public boolean requestEmailVerification(Long userId, String rawEmail) {
        // Said here, where somebody is waiting for a letter of their own. An
        // account being opened is opened without one instead.
        if (mailConfigured() && !allowance.hasRoom(normaliseEmail(rawEmail))) {
            throw ApiException.tooMany(
                    "recovery_code_limit", "Bu manzilga yetarlicha kod yuborildi — keyinroq urinib ko'ring");
        }
        return transactions.execute(status -> prepareEmailVerification(userId, rawEmail)).getAsBoolean();
    }

    /**
     * Everything {@link #requestEmailVerification} writes and nothing it sends.
     * What comes back is the sending, to be asked for once the transaction this
     * ran in has committed; it answers whether the letter went.
     *
     * <p>Apart only for registration, which needs the first half inside the
     * transaction that makes the account — an address that turns out to be
     * somebody else's has to take the new account back with it — and the second
     * half outside it like everybody else.
     */
    @Transactional
    public BooleanSupplier prepareEmailVerification(Long userId, String rawEmail) {
        User user = userService.require(userId);
        if (user.getPasswordHash() == null) {
            throw ApiException.badRequest(
                    "password_recovery_unavailable", "Parol bilan kiradigan akkauntlarda email tiklash ishlaydi");
        }
        String email = normaliseEmail(rawEmail);
        if (user.hasVerifiedRecoveryEmail() && email.equalsIgnoreCase(user.getRecoveryEmail())) return () -> true;
        if (users.recoveryEmailUsedByAnother(email, userId)) {
            throw ApiException.conflict("recovery_email_used", "Bu email boshqa akkauntga bog'langan");
        }
        user.setPendingRecoveryEmail(email);
        users.save(user);
        if (!mailConfigured()) return () -> false;
        return newCode(user, VERIFY_EMAIL, email,
                "Word Battle email tasdiqlash kodi", "Email manzilingizni tasdiqlash uchun ushbu kodni kiriting:");
    }

    @Transactional(noRollbackFor = ApiException.class)
    public void verifyRecoveryEmail(Long userId, String rawCode) {
        AuthRecoveryCode challenge = requireValidCode(userId, VERIFY_EMAIL, rawCode);
        User user = userService.require(userId);
        if (!challenge.getEmail().equalsIgnoreCase(user.getPendingRecoveryEmail())) {
            codes.delete(challenge);
            throw invalidCode();
        }
        if (users.recoveryEmailUsedByAnother(challenge.getEmail(), userId)) {
            codes.delete(challenge);
            throw ApiException.conflict("recovery_email_used", "Bu email boshqa akkauntga bog'langan");
        }
        String previous = user.hasVerifiedRecoveryEmail() ? user.getRecoveryEmail() : null;
        user.setRecoveryEmail(challenge.getEmail(), Instant.now());
        user.setPendingRecoveryEmail(null);
        users.saveAndFlush(user);
        codes.delete(challenge);
        if (previous != null && !previous.equalsIgnoreCase(challenge.getEmail())) {
            tellOfTheChange(previous, user.getNickname());
        }
    }

    /**
     * To the address that has just stopped being the way back into the account:
     * if it was not the owner who moved it, this is the only word of it they get.
     * Not held to {@link MailAllowance}, or whoever is taking the account could
     * use that up first; there is one for every change, and no more changes than
     * there are codes typed in.
     */
    private void tellOfTheChange(String previous, String nickname) {
        if (!mailConfigured()) return;
        SimpleMailMessage message = new SimpleMailMessage();
        message.setFrom(from);
        message.setTo(previous);
        message.setSubject("Word Battle tiklash emaili almashtirildi");
        message.setText("«" + nickname + "» akkauntining parolni tiklash emaili boshqa manzilga almashtirildi. "
                + "Endi kodlar bu manzilga kelmaydi.\n\nBuni siz qilmagan bo'lsangiz, darhol " + contactEmail
                + " manziliga yozing.");
        Runnable letter = () -> inBackground(() -> {
            try {
                mailSenders.getObject().send(message);
            } catch (RuntimeException e) {
                logUnsent(e);
            }
        });
        if (TransactionSynchronizationManager.isSynchronizationActive()) {
            TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
                @Override
                public void afterCommit() {
                    letter.run();
                }
            });
        } else {
            letter.run();
        }
    }

    private void inBackground(Runnable work) {
        try {
            background.execute(work);
        } catch (RejectedExecutionException e) {
            log.debug("A recovery letter was dropped: too many are waiting");
        }
    }

    /** Sends only for an existing, verified password account; the result reports SMTP configuration only. */
    public boolean requestPasswordReset(String rawEmail) {
        if (!mailConfigured()) return false;
        String email = normaliseEmail(rawEmail);
        inBackground(() -> sendResetCode(email));
        // This flag describes global SMTP configuration only, never whether the
        // submitted address belongs to an account. The client can avoid showing
        // a dead code-entry form in development without exposing account state.
        return true;
    }

    private void sendResetCode(String email) {
        try {
            BooleanSupplier letter = transactions.execute(status -> users
                    .findByRecoveryEmailIgnoreCaseAndRecoveryEmailVerifiedAtIsNotNull(email)
                    .filter(user -> user.getPasswordHash() != null && !user.isDeleted() && !user.isBanned())
                    .map(user -> newCode(user, RESET_PASSWORD, email,
                            "Word Battle parolni tiklash kodi", "Parolni yangilash uchun ushbu kodni kiriting:"))
                    .orElse(null));
            if (letter != null) letter.getAsBoolean();
        } catch (ApiException ignored) {
            // The anonymous request always has the same response for a missing
            // address, a cooldown and a successful email delivery.
        } catch (RuntimeException e) {
            log.warn("A password reset could not be prepared: {}", e.getClass().getSimpleName());
        }
    }

    /**
     * Sets a new password against a code, and says whose it was: the sockets that
     * account still has open are the caller's to close once this has committed.
     *
     * <p>The password is judged before anything else is looked at. Judged where
     * it used to be, inside {@code changePassword}, a weak one was refused by an
     * exception that crossed a second transactional method and condemned the
     * transaction this one was still holding, so the player was told the server
     * had failed. First is also the one place where the refusal costs the code
     * nothing and reads the same whether or not the address belongs to anybody.
     */
    @Transactional(noRollbackFor = ApiException.class)
    public Long resetPassword(String rawEmail, String rawCode, String newPassword) {
        userService.validatePassword(newPassword);
        String email = normaliseEmail(rawEmail);
        User user = users.findByRecoveryEmailIgnoreCaseAndRecoveryEmailVerifiedAtIsNotNull(email)
                .filter(candidate -> candidate.getPasswordHash() != null && !candidate.isDeleted() && !candidate.isBanned())
                .orElseThrow(() -> invalidCode());
        AuthRecoveryCode challenge = requireValidCode(user.getId(), RESET_PASSWORD, rawCode);
        if (!challenge.getEmail().equalsIgnoreCase(email)) throw invalidCode();
        // Not until the code has proven whose account it is, since the answer
        // says what the nickname is. Refused, it leaves the code to be used.
        userService.validatePassword(newPassword, user.getNickname());
        userService.changePassword(user.getId(), newPassword);
        codes.delete(challenge);
        codes.deleteByUserIdAndPurpose(user.getId(), VERIFY_EMAIL);
        return user.getId();
    }

    @Transactional(readOnly = true)
    public RecoveryEmailStatus recoveryEmailStatus(Long userId) {
        User user = userService.require(userId);
        Instant now = Instant.now();
        int resendAfterSeconds = codes.findByUserIdAndPurpose(userId, VERIFY_EMAIL)
                .map(challenge -> Math.max(0, (int) Math.ceil(
                        Duration.between(now, challenge.getCreatedAt().plus(RESEND_DELAY)).toMillis() / 1000.0)))
                .orElse(0);
        return new RecoveryEmailStatus(user.getPasswordHash() != null,
                user.hasVerifiedRecoveryEmail(), mask(user.getRecoveryEmail()), user.getPendingRecoveryEmail(),
                resendAfterSeconds);
    }

    public record RecoveryEmailStatus(
            boolean passwordResetAvailable,
            boolean verified,
            String maskedEmail,
            String pendingEmail,
            int verificationResendAfterSeconds) {}

    /** Removes expired challenge rows so their email addresses are not retained after they stop being useful. */
    @Scheduled(fixedDelay = 60 * 60 * 1000L)
    @Transactional
    public void removeExpiredCodes() {
        codes.deleteByExpiresAtBefore(Instant.now());
    }

    /**
     * A code request is throttled per account and purpose as well as by the
     * pre-auth IP limiter. Writes the code and hands back the sending of it, for
     * after the commit.
     *
     * <p>The row is locked while its age is read, so that requests arriving
     * together are held to the cooldown one after another instead of all finding
     * it over.
     */
    private BooleanSupplier newCode(User user, String purpose, String email, String subject, String intro) {
        Instant now = Instant.now();
        AuthRecoveryCode old = codes.lockByUserAndPurpose(user.getId(), purpose).orElse(null);
        if (old != null && old.getCreatedAt().plus(RESEND_DELAY).isAfter(now)) throw tooSoon();

        String value = String.format(Locale.ROOT, "%08d", RANDOM.nextInt(100_000_000));
        String hash = codeHash(user.getId(), purpose, email, value);
        AuthRecoveryCode challenge;
        if (old == null) {
            challenge = new AuthRecoveryCode(user.getId(), purpose, email, hash, now, now.plus(CODE_LIFETIME));
        } else {
            old.replace(email, hash, now, now.plus(CODE_LIFETIME));
            challenge = old;
        }
        try {
            codes.saveAndFlush(challenge);
        } catch (DataIntegrityViolationException e) {
            // Two first requests at once: neither found a row to lock, and the
            // other one's is in. It was written this very moment.
            throw tooSoon();
        }

        SimpleMailMessage message = new SimpleMailMessage();
        message.setFrom(from);
        message.setTo(email);
        message.setSubject(subject);
        message.setText(intro + "\n\n" + value + "\n\nKod 10 daqiqada eskiradi. Agar bu so'rovni siz yubormagan bo'lsangiz, xatni e'tiborsiz qoldiring.");
        Long userId = user.getId();
        return () -> send(message, userId, purpose, hash);
    }

    private boolean send(SimpleMailMessage message, Long userId, String purpose, String hash) {
        String email = message.getTo()[0];
        if (!allowance.tryTake(email)) {
            forgetCode(userId, purpose, hash);
            return false;
        }
        try {
            mailSenders.getObject().send(message);
            return true;
        } catch (Exception e) {
            logUnsent(e);
            allowance.giveBack(email);
            forgetCode(userId, purpose, hash);
            return false;
        }
    }

    /**
     * What kind of failure, and not what it said: a mail server refuses an
     * address by quoting it, and this line is kept.
     */
    private static void logUnsent(Exception e) {
        log.warn("Could not send a recovery email; check the SMTP configuration: {} ({})",
                e.getClass().getSimpleName(),
                NestedExceptionUtils.getMostSpecificCause(e).getClass().getSimpleName());
    }

    /**
     * Nobody has to wait out the cooldown of a letter that never left. Only while
     * the row still holds that letter's code, though: it was not locked while the
     * mail server was making up its mind.
     */
    private void forgetCode(Long userId, String purpose, String hash) {
        transactions.executeWithoutResult(status -> codes.lockByUserAndPurpose(userId, purpose)
                .filter(challenge -> challenge.getCodeHash().equals(hash))
                .ifPresent(codes::delete));
    }

    private AuthRecoveryCode requireValidCode(Long userId, String purpose, String rawCode) {
        AuthRecoveryCode challenge = codes.lockByUserAndPurpose(userId, purpose).orElseThrow(this::invalidCode);
        Instant now = Instant.now();
        if (!challenge.getExpiresAt().isAfter(now)) {
            codes.delete(challenge);
            throw invalidCode();
        }
        // Spent, and kept until it expires. The cooldown on the next letter is
        // measured from this row, so deleting it at the fifth wrong code let
        // whoever typed them have another letter sent at once, and another after
        // that — to an address that need not be their own.
        if (challenge.getAttempts() >= MAX_ATTEMPTS) throw invalidCode();
        String code = rawCode == null ? "" : rawCode.trim();
        String actual = codeHash(userId, purpose, challenge.getEmail(), code);
        if (!MessageDigest.isEqual(challenge.getCodeHash().getBytes(StandardCharsets.US_ASCII),
                actual.getBytes(StandardCharsets.US_ASCII))) {
            challenge.incrementAttempts();
            codes.save(challenge);
            throw invalidCode();
        }
        return challenge;
    }

    private String codeHash(Long userId, String purpose, String email, String code) {
        try {
            Mac mac = Mac.getInstance("HmacSHA256");
            mac.init(new SecretKeySpec(secret, "HmacSHA256"));
            byte[] value = (userId + ":" + purpose + ":" + email + ":" + code).getBytes(StandardCharsets.UTF_8);
            return HexFormat.of().formatHex(mac.doFinal(value));
        } catch (java.security.GeneralSecurityException e) {
            throw new IllegalStateException("HMAC is unavailable", e);
        }
    }

    private static String normaliseEmail(String rawEmail) {
        return rawEmail == null ? "" : rawEmail.trim().toLowerCase(Locale.ROOT);
    }

    private static String mask(String email) {
        if (email == null || email.isBlank()) return null;
        int at = email.indexOf('@');
        if (at <= 0) return "••••";
        String local = email.substring(0, at);
        // By whole characters: half of one cannot be written into an answer.
        String shown = local.substring(0, local.offsetByCodePoints(0, local.codePointCount(0, at) < 3 ? 1 : 2));
        return shown + "•••" + email.substring(at);
    }

    private boolean mailConfigured() {
        return mailHost != null && !mailHost.isBlank() && mailSenders.getIfAvailable() != null && from != null && !from.isBlank();
    }

    private ApiException tooSoon() {
        return new ApiException(org.springframework.http.HttpStatus.TOO_MANY_REQUESTS,
                "recovery_code_wait", "Yangi kod so'rashdan oldin biroz kuting");
    }

    private ApiException invalidCode() {
        return ApiException.badRequest("invalid_recovery_code", "Kod noto'g'ri yoki muddati tugagan");
    }
}
