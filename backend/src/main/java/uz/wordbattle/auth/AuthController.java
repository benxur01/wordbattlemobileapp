package uz.wordbattle.auth;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import java.util.function.BooleanSupplier;
import org.springframework.http.HttpStatus;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;
import org.springframework.web.bind.annotation.*;
import uz.wordbattle.common.ApiException;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.user.AccountDeletionService;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserDto;
import uz.wordbattle.user.UserService;

@RestController
@RequestMapping("/api/auth")
public class AuthController {

    private final GoogleAuthService google;
    private final JwtService jwt;
    private final UserService users;
    private final AuthRecoveryService recovery;
    private final AccountDeletionService.SessionEnder sessionEnder;
    private final AppProperties props;
    private final TransactionTemplate transactions;

    public AuthController(
            GoogleAuthService google,
            JwtService jwt,
            UserService users,
            AuthRecoveryService recovery,
            AccountDeletionService.SessionEnder sessionEnder,
            AppProperties props,
            PlatformTransactionManager transactionManager) {
        this.google = google;
        this.jwt = jwt;
        this.users = users;
        this.recovery = recovery;
        this.sessionEnder = sessionEnder;
        this.props = props;
        this.transactions = new TransactionTemplate(transactionManager);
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

    public record RecoveryEmailRequest(@NotBlank @Email @Size(max = 320) String email) {}

    public record RecoveryCodeRequest(@NotBlank @Size(max = 32) String code) {}

    // Unknown addresses intentionally receive the same 204 response as known ones.
    public record PasswordResetRequest(@Size(max = 320) String email) {}

    public record PasswordResetCompleteRequest(
            @NotBlank @Size(max = 320) String email,
            @NotBlank @Size(max = 32) String code,
            @NotBlank @Size(max = 72, message = "Parol 72 belgidan oshmasin") String newPassword) {}

    public record PasswordLoginRequest(
            @NotBlank String nickname,
            @NotBlank @Size(max = 72, message = "Parol 72 belgidan oshmasin") String password) {}

    public record LoginResponse(String token, UserDto user, boolean needsNickname) {}

    public record RegisterResponse(String token, UserDto user, boolean needsNickname, boolean recoveryEmailSent) {}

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
     */
    @PostMapping("/register")
    public RegisterResponse register(@Valid @RequestBody RegisterRequest request) {
        Registration registration = transactions.execute(status -> {
            User user = users.registerWithPassword(
                    request.nickname(), request.password(), request.acceptedTerms());
            return new Registration(response(user), recovery.prepareEmailVerification(user.getId(), request.email()));
        });
        LoginResponse login = registration.login();
        boolean sent = registration.letter().getAsBoolean();
        return new RegisterResponse(login.token(), login.user(), login.needsNickname(), sent);
    }

    /** Signs back in with the nickname and password chosen at {@code /register}. */
    @PostMapping("/login")
    public LoginResponse login(@Valid @RequestBody PasswordLoginRequest request) {
        User user = users.authenticateWithPassword(request.nickname(), request.password());
        return response(user);
    }

    /** Starts verification of an address a signed-in player wants to use for recovery. */
    @PostMapping("/recovery-email/request")
    public RecoveryEmailRequestResult requestRecoveryEmail(
            @CurrentUser AuthPrincipal principal, @Valid @RequestBody RecoveryEmailRequest request) {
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
     */
    @PostMapping("/password-reset/complete")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void completePasswordReset(@Valid @RequestBody PasswordResetCompleteRequest request) {
        sessionEnder.endSessionOf(
                recovery.resetPassword(request.email(), request.code(), request.newPassword()));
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
     */
    @PostMapping("/logout")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void logout(@CurrentUser AuthPrincipal principal) {
        if (principal != null) {
            users.revokeTokens(principal.userId());
            sessionEnder.endSessionOf(principal.userId());
        }
    }

    private LoginResponse response(User user) {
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
                jwt.issue(user.getId(), user.getTokenGeneration()), UserDto.of(user), user.getNickname() == null);
    }
}
