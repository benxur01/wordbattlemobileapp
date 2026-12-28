package uz.wordbattle.admin;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import java.time.Instant;
import java.util.List;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import uz.wordbattle.auth.AdminPasses;
import uz.wordbattle.auth.AuthPrincipal;
import uz.wordbattle.auth.CurrentUser;
import uz.wordbattle.common.ApiException;

/**
 * Getting past the second factor, and setting one up — see {@link
 * AdminSecondFactors}. All but the last route here are the ones an administrator
 * reaches without a pass, being the way to it: {@link AdminAuthFilter} names them.
 */
@RestController
@RequestMapping("/api/admin/second-factor")
class AdminSecondFactorController {

    private final AdminSecondFactors secondFactors;

    AdminSecondFactorController(AdminSecondFactors secondFactors) {
        this.secondFactors = secondFactors;
    }

    /** {@code here} is whether this request was made where one can be set up. */
    public record State(boolean ready, boolean here, int recoveryCodesLeft) {}

    /** A code from the app, or, where that is said, a recovery code. */
    public record CodeRequest(@NotBlank(message = "Kodni kiriting") @Size(max = 64) String code) {}

    /** {@code code} is needed once there is an authenticator to replace. */
    public record SetUpRequest(@Size(max = 64) String code) {}

    public record PassResponse(String pass, Instant expiresAt) {
        static PassResponse of(AdminPasses.Pass pass) {
            return new PassResponse(pass.token(), pass.expiresAt());
        }
    }

    public record ConfirmedResponse(String pass, Instant expiresAt, List<String> recoveryCodes) {}

    public record RecoveryCodesResponse(List<String> recoveryCodes) {}

    @GetMapping
    public State state(@CurrentUser AuthPrincipal principal, HttpServletRequest request) {
        return new State(
                secondFactors.isReady(principal.userId()),
                LocalRequests.isLocal(request),
                secondFactors.recoveryCodesLeft(principal.userId()));
    }

    /** Takes a recovery code as well. */
    @PostMapping("/pass")
    public PassResponse pass(@CurrentUser AuthPrincipal principal, @Valid @RequestBody CodeRequest request) {
        return PassResponse.of(secondFactors.pass(principal.userId(), request.code()));
    }

    /**
     * Only from the machine the server runs on. Whoever has an administrator's
     * password and nothing else would otherwise be the first to set one up, and
     * the panel would be theirs.
     */
    @PostMapping("/set-up")
    public AdminSecondFactors.SetUp setUp(
            @CurrentUser AuthPrincipal principal,
            @Valid @RequestBody(required = false) SetUpRequest body,
            HttpServletRequest request) {
        onlyHere(request);
        return secondFactors.begin(principal.userId(), body == null ? null : body.code());
    }

    @PostMapping("/confirm")
    public ConfirmedResponse confirm(
            @CurrentUser AuthPrincipal principal, @Valid @RequestBody CodeRequest body, HttpServletRequest request) {
        onlyHere(request);
        AdminSecondFactors.Confirmed confirmed = secondFactors.confirm(principal.userId(), body.code());
        return new ConfirmedResponse(
                confirmed.pass().token(), confirmed.pass().expiresAt(), confirmed.recoveryCodes());
    }

    @PostMapping("/recovery-codes")
    public RecoveryCodesResponse renewRecoveryCodes(
            @CurrentUser AuthPrincipal principal, @Valid @RequestBody CodeRequest request) {
        return new RecoveryCodesResponse(secondFactors.renewRecoveryCodes(principal.userId(), request.code()));
    }

    private static void onlyHere(HttpServletRequest request) {
        if (LocalRequests.isLocal(request)) return;
        throw ApiException.forbidden(
                "second_factor_local_only", "Ikki bosqichli kirish faqat server turgan mashinaning o'zida sozlanadi");
    }
}
