package uz.wordbattle.admin;

import java.time.Instant;
import java.util.Optional;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

interface AdminSecondFactorRepository extends JpaRepository<AdminSecondFactor, Long> {

    /** All a request to the panel needs to know. Empty for whoever has not set one up. */
    @Query("select f.confirmedAt from AdminSecondFactor f where f.userId = :userId and f.confirmedAt is not null")
    Optional<Instant> confirmedAt(@Param("userId") Long userId);

    @Modifying
    @Query("delete from AdminSecondFactor f where f.userId = :userId")
    void deleteByUserId(@Param("userId") Long userId);

    /** @param userId whose is to be left as it is; no account's number for nobody's */
    @Modifying
    @Query("update AdminSecondFactor f set f.resetDone = false where f.resetDone = true and f.userId <> :userId")
    void forgetResetsExcept(@Param("userId") long userId);
}
