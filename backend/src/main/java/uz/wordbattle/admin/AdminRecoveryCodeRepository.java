package uz.wordbattle.admin;

import java.util.List;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

interface AdminRecoveryCodeRepository extends JpaRepository<AdminRecoveryCode, Long> {

    List<AdminRecoveryCode> findByUserId(Long userId);

    int countByUserId(Long userId);

    @Modifying
    @Query("delete from AdminRecoveryCode c where c.id = :id")
    void use(@Param("id") Long id);

    @Modifying
    @Query("delete from AdminRecoveryCode c where c.userId = :userId")
    void deleteByUserId(@Param("userId") Long userId);
}
