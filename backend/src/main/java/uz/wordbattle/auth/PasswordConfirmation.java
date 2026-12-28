package uz.wordbattle.auth;

import org.springframework.stereotype.Component;
import uz.wordbattle.common.ApiException;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserService;

/**
 * The password, asked for again before something that would give the account
 * away for good. A token says that a phone was signed in at some time; whoever
 * has a copy of one could have moved the recovery email to their own and then
 * reset the password with it, and the owner would have had no way back.
 */
@Component
public class PasswordConfirmation {

    private final UserService users;
    private final PasswordAttempts attempts;

    public PasswordConfirmation(UserService users, PasswordAttempts attempts) {
        this.users = users;
        this.attempts = attempts;
    }

    /** Wrong ones count at the sign-in too, and a stranger's failures there do not count here: see {@link PasswordAttempts}. */
    public void require(User user, String currentPassword) {
        if (currentPassword == null || currentPassword.isEmpty()) {
            throw ApiException.badRequest("password_required", "Joriy parolingizni kiriting");
        }
        attempts.whileSignedIn(user.getId(), user.getNickname(), "wrong_password", () -> {
            if (!users.passwordMatches(user, currentPassword)) {
                throw ApiException.badRequest("wrong_password", "Joriy parol noto'g'ri");
            }
            return null;
        });
    }
}
