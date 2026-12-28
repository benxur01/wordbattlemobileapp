package uz.wordbattle.admin;

import jakarta.persistence.*;

/** One code that gets an administrator in without the authenticator app, once. The row goes with its use. */
@Entity
@Table(
        name = "admin_recovery_codes",
        uniqueConstraints = @UniqueConstraint(name = "uq_admin_recovery_code", columnNames = {"user_id", "code_hash"}))
class AdminRecoveryCode {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(name = "user_id", nullable = false)
    private Long userId;

    @Column(name = "code_hash", nullable = false, length = 64)
    private String codeHash;

    protected AdminRecoveryCode() {}

    AdminRecoveryCode(Long userId, String codeHash) {
        this.userId = userId;
        this.codeHash = codeHash;
    }

    Long getId() { return id; }
    String getCodeHash() { return codeHash; }
}
