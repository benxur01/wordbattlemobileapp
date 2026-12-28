package uz.wordbattle.tournament;

import jakarta.persistence.LockModeType;
import java.time.Instant;
import java.util.List;
import java.util.Optional;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

public interface TournamentRepository extends JpaRepository<TournamentEntity, Long> {

    /**
     * Whether a tournament may be named to {@code :viewerId} — the line {@code
     * TournamentService#requireVisible} draws for a single one, where the
     * reasons for it are.
     */
    String SHOWN_TO_VIEWER = """
            (t.visibility = uz.wordbattle.tournament.TournamentEntity.Visibility.PUBLIC
             or t.kind = uz.wordbattle.tournament.TournamentEntity.Kind.GLOBAL
             or t.createdByAdminId = :viewerId
             or :admin = true
             or exists (
                 select p.id from TournamentParticipant p
                 where p.tournamentId = t.id
                   and ((p.userId = :viewerId
                         and p.status <> uz.wordbattle.tournament.TournamentParticipant.Status.DECLINED)
                     or (p.partnerUserId = :viewerId
                         and p.partnerStatus <> uz.wordbattle.tournament.TournamentParticipant.Status.DECLINED))))
            """;

    Page<TournamentEntity> findAllByOrderByIdDesc(Pageable pageable);

    /**
     * The tournament with its row held until the transaction ends. Everything
     * that changes a bracket starts here — see {@code TournamentService#lock}.
     */
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select t from TournamentEntity t where t.id = :id")
    Optional<TournamentEntity> lockById(@Param("id") Long id);

    /**
     * The lobby's "an active tournament exists" discovery banner, bounded so
     * this never scans the whole table — see {@code app_root.dart}'s "take the
     * first" for why a {@code GLOBAL} one, if one is being played, is worth
     * sorting ahead of everything else rather than just the most recent.
     */
    @Query("select t from TournamentEntity t where t.status = uz.wordbattle.tournament.TournamentEntity.Status.IN_PROGRESS and "
            + SHOWN_TO_VIEWER
            + "order by case when t.kind = uz.wordbattle.tournament.TournamentEntity.Kind.GLOBAL then 0 else 1 end, "
            + "t.startedAt desc")
    List<TournamentEntity> findActive(
            @Param("viewerId") Long viewerId, @Param("admin") boolean admin, Pageable pageable);

    /**
     * The browse screen's discoverable list. A tournament that is {@code OPEN}
     * and {@code PRIVATE} is only ever waiting on a guest list — its
     * organizer's, or the ladder's own for a {@code GLOBAL} one — which is
     * meaningless to a stranger scrolling past it, so this is everything else:
     * open to the public, in progress, or finished — of those the viewer may
     * see, so that a private one stays off a stranger's list for good. A Global
     * bracket therefore appears here the moment it starts and not before, which
     * is the moment there is anything to watch.
     */
    @Query("select t from TournamentEntity t where not ("
            + "t.status = uz.wordbattle.tournament.TournamentEntity.Status.OPEN "
            + "and t.visibility = uz.wordbattle.tournament.TournamentEntity.Visibility.PRIVATE) and "
            + SHOWN_TO_VIEWER
            + "order by t.id desc")
    List<TournamentEntity> findBrowsable(
            @Param("viewerId") Long viewerId, @Param("admin") boolean admin, Pageable pageable);

    /**
     * The weekly scheduler's own "don't overlap" guard — one Global tournament
     * of this format open or being played at a time. Asked per format, because
     * the 1v1 bracket and the 2v2 one run their own weeks and neither being
     * live is a reason for the other to skip its own.
     */
    @Query("select count(t) > 0 from TournamentEntity t where t.kind = uz.wordbattle.tournament.TournamentEntity.Kind.GLOBAL "
            + "and t.format = :format "
            + "and t.status in (uz.wordbattle.tournament.TournamentEntity.Status.OPEN, "
            + "uz.wordbattle.tournament.TournamentEntity.Status.IN_PROGRESS)")
    boolean existsActiveGlobal(@Param("format") TournamentEntity.Format format);

    /**
     * Brackets still waiting on their invited players — all the expiry sweep
     * has any business touching. Ids and not tournaments, because each has to
     * be read again under its own lock before anything is done about it, and in
     * one order, so that two sweeps can never hold a row the other is after.
     */
    @Query("select t.id from TournamentEntity t where t.kind = uz.wordbattle.tournament.TournamentEntity.Kind.GLOBAL "
            + "and t.status = uz.wordbattle.tournament.TournamentEntity.Status.OPEN order by t.id")
    List<Long> findOpenGlobalIds();

    /**
     * Unstarted brackets among friends that this player organizes. Not all of
     * them need their organizer: that depends on the seats and is decided under
     * the bracket's lock, by {@code TournamentService#isOrphaned}.
     */
    @Query("""
            select t.id from TournamentEntity t
            where t.status = uz.wordbattle.tournament.TournamentEntity.Status.OPEN
              and t.kind = uz.wordbattle.tournament.TournamentEntity.Kind.FRIEND
              and t.createdByAdminId = :organizerId
            order by t.id
            """)
    List<Long> findOpenOrganizedBy(@Param("organizerId") Long organizerId);

    /** How many brackets among friends this player has that are neither over nor called off. */
    @Query("""
            select count(t) from TournamentEntity t
            where t.kind = uz.wordbattle.tournament.TournamentEntity.Kind.FRIEND
              and t.createdByAdminId = :organizerId
              and t.status in (uz.wordbattle.tournament.TournamentEntity.Status.OPEN,
                               uz.wordbattle.tournament.TournamentEntity.Status.IN_PROGRESS)
            """)
    long countUnfinishedOrganizedBy(@Param("organizerId") Long organizerId);

    /** How many they have opened since then, whatever became of them. */
    @Query("""
            select count(t) from TournamentEntity t
            where t.kind = uz.wordbattle.tournament.TournamentEntity.Kind.FRIEND
              and t.createdByAdminId = :organizerId
              and t.createdAt > :since
            """)
    long countOrganizedSince(@Param("organizerId") Long organizerId, @Param("since") Instant since);

    /** The same as {@link #findOpenOrganizedBy}, for every organizer whose account has been deleted or banned. */
    @Query("""
            select t.id from TournamentEntity t, User u
            where t.status = uz.wordbattle.tournament.TournamentEntity.Status.OPEN
              and t.kind = uz.wordbattle.tournament.TournamentEntity.Kind.FRIEND
              and u.id = t.createdByAdminId
              and (u.deletedAt is not null or u.bannedAt is not null)
            order by t.id
            """)
    List<Long> findOpenOfDepartedOrganizers();
}
