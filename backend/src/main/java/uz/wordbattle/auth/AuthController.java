package uz.wordbattle.auth;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import java.time.Duration;
import java.util.Optional;
import java.util.function.BooleanSupplier;
import java.util.function.Supplier;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.web.bind.annotation.*;
import uz.wordbattle.common.ApiException;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.protection.ClientAddress;
import uz.wordbattle.protection.KeyedWindows;
import uz.wordbattle.user.AccountDeletionService;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserDto;
import uz.wordbattle.user.UserService;

@RestController
@RequestMapping("/api/auth")
public class AuthController {

    private final GoogleAuthService google;
    private final JwtService jwt;
    private final DeviceTokens devices;
    private final UserService users;
    private final AuthRecoveryService recovery;
    private final PasswordAttempts attempts;
    private final PasswordConfirmation confirmation;
    private final AccountDeletionService.SessionEnder sessionEnder;
    private final AppProperties props;
    private final TransactionTemplate transactions;

    /** Accounts opened with a password, by the address they were opened from. */
    private final KeyedWindows<String> registrations;

    public AuthController(
            GoogleAuthService google,
            JwtService jwt,
            DeviceTokens devices,
            UserService users,
            AuthRecoveryService recovery,
            PasswordAttempts attempts,
            PasswordConfirmation confirmation,
            AccountDeletionService.SessionEnder sessionEnder,
            AppProperties props,
            PlatformTransactionManager transactionManager) {
        this.google = google;
        this.jwt = jwt;
        this.devices = devices;
        this.users = users;
        this.recovery = recovery;
        this.attempts = attempts;
        this.confirmation = confirmation;
        this.sessionEnder = sessionEnder;
        this.props = props;
        this.transactions = new TransactionTemplate(transactionManager);
        this.registrations = new KeyedWindows<>(
                props.protection().signIn().registrationsPerAddressPerHour(), Duration.ofHours(1), 100_000);
    }

    /**
     * {@code acceptedTerms} is whether the player has accepted the terms of use
     * and the privacy policy. It decides whether an account may be opened for
     * them, here and in {@link RegisterRequest}, and left out it means no.
     */
    public record GoogleLoginRequest(@NotBlank String idToken, boolean acceptedTerms) {}

    public record DevLoginRequest(String displayName) {}

    public record RegisterRequest(
            @NotBlank String nickname,
            @NotBlank @Email @Size(max = 320) String email,
            @NotBlank @Size(max = 72, message = "Parol 72 belgidan oshmasin") String password,
            boolean acceptedTerms) {}

    /** {@code currentPassword} is the one the account has now — see {@link PasswordConfirmation}. */
    public record RecoveryEmailRequest(@NotBlank @Email @Size(max = 320) String email, String currentPassword) {}

    public record RecoveryCodeRequest(@NotBlank @Size(max = 32) String code) {}

    // Unknown addresses intentionally receive the same 204 response as known ones.
    public record PasswordResetRequest(@Size(max = 320) String email) {}

    public record PasswordResetCompleteRequest(
            @NotBlank @Size(max = 320) String email,
            @NotBlank @Size(max = 32) String code,
            @NotBlank @Size(max = 72, message = "Parol 72 belgidan oshmasin") String newPassword,
            boolean rememberDevice) {}

    /**
     * {@code deviceToken} is the one this phone was given for the account when it
     * last signed in. With a bad one the sign-in is what it is without any, and
     * nothing in the answer says so.
     */
    public record PasswordLoginRequest(
            @NotBlank String nickname,
            @NotBlank @Size(max = 72, message = "Parol 72 belgidan oshmasin") String password,
            String deviceToken) {}

    /** {@code deviceToken} is for the next sign-in, and is to be kept past this session: see {@link DeviceTokens}. */
    public record LoginResponse(String token, UserDto user, boolean needsNickname, String deviceToken) {

        static LoginResponse of(User user, JwtService jwt, DeviceTokens devices) {
            // A banned player is turned away here rather than handed a token that
            // authenticates nobody. The generation a token is measured against is
            // read only for a row that is neither deleted nor banned, so signing in
            // would otherwise succeed and every request after it fail with a 401 —
            // which the app answers by sending the player back to sign in again.
            if (user.isBanned()) {
                throw ApiException.forbidden("account_banned", "Akkaunt bloklangan");
            }
            // The generation comes off the row that was just read rather than being
            // looked up again: a token stamped with anything else would be refused
            // by the very next request, and the row in hand is the truth.
            return new LoginResponse(
                    jwt.issue(user.getId(), user.getTokenGeneration()),
                    UserDto.own(user),
                    user.getNickname() == null,
                    devices.issue(user));
        }
    }

    public record RegisterResponse(
            String token, UserDto user, boolean needsNickname, boolean recoveryEmailSent, String deviceToken) {}

    /**
     * Google login: the client forwards the idToken Google Sign-In gave it,
     * and the server checks it against Google's public keys.
     *
     * <p>Nobody can tell beforehand whether this is a first visit, the app
     * included. A stranger who has not accepted the terms is answered {@code
     * terms_required} and nothing is opened; the same token, sent again with
     * their yes, opens the account.
     */
    @PostMapping("/google")
    public LoginResponse googleLogin(@Valid @RequestBody GoogleLoginRequest request) {
        GoogleAuthService.GoogleUser googleUser = google.verify(request.idToken());
        User user = users.findOrCreateByGoogleSubject(
                googleUser.subject(), googleUser.displayName(), request.acceptedTerms());
        return response(user);
    }

    /**
     * Development shortcut so the app and the tests can be exercised without
     * Google credentials. Every call mints a fresh throwaway account — it
     * carries no provider identity, so it can never be handed to a real player
     * signing in with Google. Disabled unless
     * {@code wordbattle.dev-login-enabled} is true.
     */
    @PostMapping("/dev")
    public LoginResponse devLogin(@RequestBody DevLoginRequest request) {
        if (!props.devLoginEnabled()) {
            throw ApiException.unauthorized("dev_login_disabled", "Dev login o'chirilgan");
        }
        String name = request.displayName() != null && !request.displayName().isBlank()
                ? request.displayName()
                : "dev_" + System.nanoTime() % 1_000_000_000L;
        return response(users.createDevUser(name));
    }

    /** What {@link #register} has once the account is committed: the sign-in, and the letter still to send. */
    private record Registration(LoginResponse login, BooleanSupplier letter) {}

    /**
     * Instagram-style sign-up: the player picks the nickname and password
     * themselves, rather than the two-step Google flow that hands the app a
     * displayName first and asks for a nickname after.
     *
     * <p>The account and its first verification code are one transaction, so an
     * address that belongs to somebody else takes the new account back with it.
     * The letter is sent after that transaction and not in it — see {@link
     * AuthRecoveryService#prepareEmailVerification}.
     *
     * <p>One address may open only so many in an hour, whatever becomes of them.
     * Only those that were opened count, so that a class trying out names that
     * are taken does not run out of tries.
     */
    @PostMapping("/register")
    public RegisterResponse register(@Valid @RequestBody RegisterRequest request, HttpServletRequest from) {
        String address = ClientAddress.of(from);
        if (!registrations.tryTake(address)) {
            throw ApiException.tooMany(
                    "too_many_registrations",
                    "Bu tarmoqdan juda ko'p akkaunt ochildi — bir soatdan keyin urinib ko'ring");
        }
        Registration registration;
        try {
            registration = transactions.execute(status -> {
                User user = users.registerWithPassword(
                        request.nickname(), request.password(), request.acceptedTerms());
                return new Registration(
                        response(user), recovery.prepareEmailVerification(user.getId(), request.email()));
            });
        } catch (RuntimeException e) {
            registrations.giveBack(address);
            throw e;
        }
        LoginResponse login = registration.login();
        boolean sent = registration.letter().getAsBoolean();
        return new RegisterResponse(login.token(), login.user(), login.needsNickname(), sent, login.deviceToken());
    }

    /**
     * Signs back in with the nickname and password chosen at {@code /register}.
     * What a wrong password is counted against depends on whether this phone has
     * been signed in to that very account before: see {@link PasswordAttempts}.
     */
    @PostMapping("/login")
    public LoginResponse login(@Valid @RequestBody PasswordLoginRequest request) {
        Supplier<User> attempt = () -> users.authenticateWithPassword(request.nickname(), request.password());
        User user = devices.read(request.deviceToken())
                .filter(device -> users.isCalled(device.userId(), request.nickname()))
                .map(device -> attempts.onDevice(device, "invalid_credentials", attempt))
                .orElseGet(() -> attempts.onNickname(request.nickname(), "invalid_credentials", attempt));
        return response(user);
    }

    /**
     * Starts verification of an address a signed-in player wants to use for
     * recovery. That address is the way to a new password, so being signed in is
     * not enough to name it: see {@link PasswordConfirmation}.
     */
    @PostMapping("/recovery-email/request")
    public RecoveryEmailRequestResult requestRecoveryEmail(
            @CurrentUser AuthPrincipal principal, @Valid @RequestBody RecoveryEmailRequest request) {
        User user = users.require(principal.userId());
        if (user.getPasswordHash() != null) confirmation.require(user, request.currentPassword());
        return new RecoveryEmailRequestResult(
                recovery.requestEmailVerification(principal.userId(), request.email()));
    }

    public record RecoveryEmailRequestResult(boolean sent) {}

    /** Confirms ownership of the pending recovery address. */
    @PostMapping("/recovery-email/verify")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void verifyRecoveryEmail(
            @CurrentUser AuthPrincipal principal, @Valid @RequestBody RecoveryCodeRequest request) {
        recovery.verifyRecoveryEmail(principal.userId(), request.code());
    }

    @GetMapping("/recovery-email/status")
    public AuthRecoveryService.RecoveryEmailStatus recoveryEmailStatus(@CurrentUser AuthPrincipal principal) {
        return recovery.recoveryEmailStatus(principal.userId());
    }

    /** Reports only global mail readiness; the result never depends on account existence. */
    @PostMapping("/password-reset/request")
    public PasswordResetRequestResult requestPasswordReset(@Valid @RequestBody PasswordResetRequest request) {
        return new PasswordResetRequestResult(recovery.requestPasswordReset(request.email()));
    }

    public record PasswordResetRequestResult(boolean deliveryAvailable) {}

    /**
     * The new password kills every token the account had, and with them every
     * way back in. The socket that is already in has to be closed as well: its
     * token was read once, when it opened, and somebody the player is taking the
     * account back from would otherwise go on playing on it.
     *
     * <p>An app that asks to be remembered is told whose password it was and given
     * a device token for it. The sign-in comes next, and whoever kept the owner
     * from it before the reset may be at it still. Nobody else gets an answer.
     */
    @PostMapping("/password-reset/complete")
    public ResponseEntity<PasswordResetResult> completePasswordReset(@Valid @RequestBody PasswordResetCompleteRequest request) {
        Long userId = attempts.onEmail(
                request.email(),
                "invalid_recovery_code",
                () -> recovery.resetPassword(request.email(), request.code(), request.newPassword()));
        // Whoever was guessing at the old password was guessing at nothing now,
        // and is not to keep the owner from using the new one.
        User user = users.require(userId);
        attempts.forgive(user.getNickname());
        sessionEnder.endSessionOf(userId);
        if (!request.rememberDevice()) return ResponseEntity.noContent().build();
        return ResponseEntity.ok(new PasswordResetResult(userId, user.getNickname(), devices.issue(user)));
    }

    public record PasswordResetResult(Long userId, String nickname, String deviceToken) {}

    @Scheduled(fixedDelay = 10 * 60 * 1000L)
    void forgetIdleAddresses() {
        registrations.sweep();
    }

    /**
     * Signs the player out on the server, not only on the phone. Before this
     * existed "Chiqish" forgot the token locally and the server went on
     * honouring it for the rest of its 30-day life, so a copy of it — off an
     * old device backup, out of a proxy log, from a phone that changed hands —
     * still had the whole account.
     *
     * <p>It ends every session of the account rather than only the one that
     * called: the counter behind it belongs to the account. For a game people
     * play on one phone that is the safer reading of "sign me out" anyway, and
     * the alternative — remembering every token separately — is a stored row
     * per sign-in for a difference nobody here would notice.
     *
     * <p>Answers 204 even to a caller with no usable token, and says nothing
     * about which it was. The app calls this on its way out and signs out
     * locally whatever comes back; a 401 would only put an error in front of
     * somebody who is already leaving, and a token the server would not have
     * honoured has nothing to revoke.
     *
     * <p>The account's socket goes with its tokens, and after them, so that
     * nothing which finds itself disconnected can come back on the old one. A
     * duel in progress is given up there and then: signing out is leaving, and
     * the grace a dropped connection gets is for somebody who means to return.
     *
     * <p>The device tokens end with the sessions, on a phone that was lost among
     * them. The one signing out is where the player will most likely sign in
     * again, so if it shows its own it is answered with the next — see {@link
     * DeviceTokens#renew}.
     */
    @PostMapping("/logout")
    public ResponseEntity<LogoutResult> logout(
            @CurrentUser AuthPrincipal principal, @RequestBody(required = false) LogoutRequest request) {
        if (principal == null) return ResponseEntity.noContent().build();
        Optional<DeviceTokens.Device> device = devices.read(request == null ? null : request.deviceToken())
                .filter(its -> its.userId() == principal.userId());
        users.revokeTokens(principal.userId());
        sessionEnder.endSessionOf(principal.userId());
        return device.flatMap(devices::renew)
                .map(token -> ResponseEntity.ok(new LogoutResult(token)))
                .orElseGet(() -> ResponseEntity.noContent().build());
    }

    public record LogoutRequest(String deviceToken) {}

    public record LogoutResult(String deviceToken) {}

    private LoginResponse response(User user) {
        return LoginResponse.of(user, jwt, devices);
    }
}
