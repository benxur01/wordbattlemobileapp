package uz.wordbattle.auth;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Size;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import uz.wordbattle.common.ApiException;
import uz.wordbattle.user.AccountDeletionService;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserService;

/** A signed-in player changing the password they know for another. */
@RestController
@RequestMapping("/api/users/me/password")
public class PasswordController {

    private final UserService users;
    private final PasswordConfirmation confirmation;
    private final JwtService jwt;
    private final DeviceTokens devices;
    private final AccountDeletionService.SessionEnder sessionEnder;

    public PasswordController(
            UserService users,
            PasswordConfirmation confirmation,
            JwtService jwt,
            DeviceTokens devices,
            AccountDeletionService.SessionEnder sessionEnder) {
        this.users = users;
        this.confirmation = confirmation;
        this.jwt = jwt;
        this.devices = devices;
        this.sessionEnder = sessionEnder;
    }

    public record ChangePasswordRequest(
            String currentPassword,
            @Size(max = 72, message = "Parol 72 belgidan oshmasin") String newPassword) {}

    /**
     * Every session of the account ends with the old password, the one that
     * asked among them, and the answer is a new one for the device that did: the
     * reason to change a password is often that somebody else is in.
     */
    @PutMapping
    public AuthController.LoginResponse change(
            @CurrentUser AuthPrincipal principal, @Valid @RequestBody ChangePasswordRequest request) {
        User user = users.require(principal.userId());
        if (user.getPasswordHash() == null) {
            throw ApiException.badRequest("no_password", "Bu akkaunt Google orqali kiradi, unda parol yo'q");
        }
        confirmation.require(user, request.currentPassword());
        users.validatePassword(request.newPassword(), user.getNickname());
        users.changePassword(user.getId(), request.newPassword());
        // Read once the change is in, with the generation it has begun: a token
        // of this one outlives the sessions that are ended next.
        AuthController.LoginResponse signedIn =
                AuthController.LoginResponse.of(users.require(user.getId()), jwt, devices);
        sessionEnder.endSessionOf(user.getId());
        return signedIn;
    }
}
