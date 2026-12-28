package uz.wordbattle.admin;

import jakarta.persistence.*;
import java.time.Instant;
import java.time.temporal.ChronoUnit;

/**
 * The authenticator app of one administrator. Both secrets are encrypted — see
 * {@link AdminSecondFactors} — and the pending one opens nothing until a code of
 * it has been typed in.
 */
@Entity
@Table(name = "admin_second_factors")
class AdminSecondFactor {

    @Id
    @Column(name = "user_id")
    private Long userId;

    @Column(name = "secret", length = 128)
    private String secret;

    /** Names this authenticator among those the account has had: a pass is good for the one it was given under. */
    @Column(name = "confirmed_at")
    private Instant confirmedAt;

    /** Of the last code used. Kept here, so that a restart does not make it good again. */
    @Column(name = "last_step", nullable = false)
    private long lastStep;

    @Column(name = "pending_secret", length = 128)
    private String pendingSecret;

    @Column(name = "pending_at")
    private Instant pendingAt;

    /** See {@link AdminSecondFactorReset}. */
    @Column(name = "reset_done", nullable = false)
    private boolean resetDone;

    protected AdminSecondFactor() {}

    AdminSecondFactor(Long userId) {
        this.userId = userId;
    }

    boolean isReady() { return confirmedAt != null; }
    Long getUserId() { return userId; }
    String getSecret() { return secret; }
    Instant getConfirmedAt() { return confirmedAt; }
    long getLastStep() { return lastStep; }
    String getPendingSecret() { return pendingSecret; }
    Instant getPendingAt() { return pendingAt; }
    boolean isResetDone() { return resetDone; }

    void used(long step) {
        this.lastStep = step;
    }

    void propose(String sealed, Instant now) {
        this.pendingSecret = sealed;
        this.pendingAt = now;
    }

    /** The pending one takes the place of the other. {@code step} is of the code that confirmed it. */
    void confirm(long step, Instant now) {
        this.secret = pendingSecret;
        // As the database gives it back.
        this.confirmedAt = now.truncatedTo(ChronoUnit.MILLIS);
        this.lastStep = step;
        this.pendingSecret = null;
        this.pendingAt = null;
    }

    void reset() {
        this.secret = null;
        this.confirmedAt = null;
        this.lastStep = 0;
        this.pendingSecret = null;
        this.pendingAt = null;
        this.resetDone = true;
    }
}
