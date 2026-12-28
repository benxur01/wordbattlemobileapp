package uz.wordbattle.tournament;

import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.TreeMap;
import java.util.stream.Collectors;
import java.util.stream.Stream;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Pageable;
import org.springframework.data.domain.Sort;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import uz.wordbattle.admin.AdminAuditService;
import uz.wordbattle.common.ApiException;
import uz.wordbattle.common.Pages;
import uz.wordbattle.common.UzbekDates;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.friend.FriendService;
import uz.wordbattle.match.DuelService;
import uz.wordbattle.match.DuelSession;
import uz.wordbattle.match.LiveDuels;
import uz.wordbattle.match.TeamDuelService;
import uz.wordbattle.match.TeamDuelSession;
import uz.wordbattle.moderation.OffensiveLanguage;
import uz.wordbattle.protection.CleanText;
import uz.wordbattle.protection.PlayLimits;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserDto;
import uz.wordbattle.user.UserRepository;
import uz.wordbattle.user.UserService;
import uz.wordbattle.ws.SocketRegistry;

/**
 * Single-elimination tournaments, curated by the admin panel, by an ordinary
 * player organizing one among their own friends, or — since {@link #join} —
 * by nobody at all: a {@code PUBLIC} tournament lets a stranger seat
 * themselves, no invitation required. No payment anywhere near any of the
 * three — that scope was cut deliberately — and every rule enforced here
 * rather than trusted from the client, the same way {@link DuelService} owns
 * every duel rule.
 *
 * <p>The admin and self-service paths share every rule except who may be
 * invited and who is told about it: the admin path may invite anyone and is
 * logged to {@link AdminAuditService}; the self-service path — {@link
 * #createByUser}, {@link #inviteByUser}, {@link #removeByUser}, {@link
 * #startByUser} — may only invite the organizer's own friends and is not
 * audited, since it is not an admin acting on somebody else's account. {@link #join} is audited by
 * neither, for the same reason: a player joining themselves is not anybody
 * acting on anybody else's account either.
 *
 * <p>A bracket is seeded once — its organizer starting it by hand, the last
 * open seat of a public one being claimed, or a {@code GLOBAL} one reaching
 * its weekly hour — and from then on advances itself:
 * {@link #onDuelFinished} is {@link DuelService}'s hook for a duel tagged as a
 * tournament match, and moves its winner into the next round. A match that is
 * never played does not hold the rest up: it has a deadline from the moment it
 * can be played, and {@link #settleOverdue} decides it without a duel once that
 * has passed, or once somebody in it no longer has an account to play it from.
 *
 * <p>A {@code GLOBAL} tournament has no organizer and no self-join door of its
 * own. Its guest list is the top of the ladder, invited by the system when the
 * bracket opens ({@link #inviteTopRankedSolo}, {@link #inviteTopRankedTeam}),
 * and every seat that comes back a no — refused, or left unanswered past the
 * expiry {@link #expireStaleGlobalInvites} enforces — is offered on down the
 * ladder until somebody takes it. Nobody is watching such a bracket on the
 * server's behalf, which is why refusing a seat has to refill it and why
 * {@link #finalizeOpenGlobal} — the clock, not a person and not the last
 * acceptance — is the only thing that ever starts one.
 *
 * <p>A {@code TEAM} tournament — see {@link TournamentEntity.Format} — seats a
 * pair of players where a {@code SOLO} one seats a player, and changes almost
 * nothing here. Each team's <em>primary</em> member is the id every bracket
 * mechanism in this class and in {@link TournamentBracket} goes on working
 * against unchanged: seeding, pairing, {@link #advance}, {@code findReadyFor}.
 * The teammate is carried beside it and read at exactly four points — who may
 * be invited ({@link #inviteTeam}, {@link #inviteTeamByUser}), how a seat is
 * rated for seeding ({@link #seedRatingOf}), which engine plays a round
 * ({@link #startMatch}), and who is told about it ({@link #notifyMatchReady}
 * and the DTOs it builds).
 * {@link #onTeamDuelFinished} is {@link TeamDuelService}'s hook, and reports a
 * winning team by its primary member so that {@link #advance} never has to
 * know a team was playing at all.
 */
@Service
public class TournamentService {

    private static final Logger log = LoggerFactory.getLogger(TournamentService.class);

    private static final Set<Integer> ALLOWED_SIZES = Set.of(4, 8, 16, 32);

    /** The lobby's discovery banner never scans further back than this. */
    private static final int ACTIVE_LIMIT = 20;

    /** Big enough for a screenful, small enough that a typo cannot ask for the table. */
    private static final int MAX_BROWSE_PAGE_SIZE = 100;

    /** For how long a player who was away is still told that a match of theirs was decided without them. */
    private static final Duration WALKOVER_NEWS = Duration.ofDays(7);

    private final TournamentRepository tournaments;
    private final TournamentParticipantRepository participants;
    private final TournamentMatchRepository matches;
    private final UserRepository users;
    private final UserService userService;
    private final FriendService friends;
    private final SocketRegistry sockets;
    private final AdminAuditService audit;
    private final DuelService duels;
    private final TeamDuelService teamDuels;
    private final LiveDuels live;
    private final AppProperties props;
    private final PlayLimits limits;

    public TournamentService(
            TournamentRepository tournaments,
            TournamentParticipantRepository participants,
            TournamentMatchRepository matches,
            UserRepository users,
            UserService userService,
            FriendService friends,
            SocketRegistry sockets,
            AdminAuditService audit,
            DuelService duels,
            TeamDuelService teamDuels,
            LiveDuels live,
            AppProperties props,
            PlayLimits limits) {
        this.tournaments = tournaments;
        this.participants = participants;
        this.matches = matches;
        this.users = users;
        this.userService = userService;
        this.friends = friends;
        this.sockets = sockets;
        this.audit = audit;
        this.duels = duels;
        this.teamDuels = teamDuels;
        this.live = live;
        this.props = props;
        this.limits = limits;
    }

    // ------------------------------------------------------------- admin: create, invite, start

    @Transactional
    public TournamentEntity create(long adminId, String name, int size) {
        return create(adminId, name, size, TournamentEntity.Format.SOLO);
    }

    /** The same, when the admin asks for a 2v2 bracket instead of the one-player-per-seat default. */
    @Transactional
    public TournamentEntity create(long adminId, String name, int size, TournamentEntity.Format format) {
        TournamentEntity tournament = createEntity(
                adminId, name, size, TournamentEntity.Kind.ADMIN, TournamentEntity.Visibility.PRIVATE, format);
        audit.record(adminId, AdminAuditService.TOURNAMENT_CREATE, null, tournament.getName() + " (" + size + ")");
        return tournament;
    }

    /**
     * The friends-screen "Turnir tashkil qilish" flow — otherwise identical to
     * {@link #create}, minus the audit log. Defaults to {@code PRIVATE}, the
     * same as an admin's, but lets the organizer ask for {@code PUBLIC}
     * instead so a stranger may seat themselves through {@link #join} rather
     * than waiting on an invite.
     */
    @Transactional
    public TournamentEntity createByUser(long userId, String name, int size, TournamentEntity.Visibility visibility) {
        return createByUser(userId, name, size, visibility, TournamentEntity.Format.SOLO);
    }

    /** The same, when the organizer asks for a 2v2 bracket instead of the one-player-per-seat default. */
    @Transactional
    public TournamentEntity createByUser(
            long userId,
            String name,
            int size,
            TournamentEntity.Visibility visibility,
            TournamentEntity.Format format) {
        requireRoomForAnother(userId);
        return createEntity(userId, name, size, TournamentEntity.Kind.FRIEND, visibility, format);
    }

    /**
     * One player's tournaments are rows everybody reads past in the list, and
     * invites on their friends' screens. Three to look after at once, and ten in
     * a day, are more than anybody organizes; an admin's are not counted. With
     * the organizer's own row held, so that ten requests sent together are
     * counted one after another.
     */
    private void requireRoomForAnother(long userId) {
        AppProperties.Protection.Play play = props.protection().play();
        users.lockRow(userId);
        if (play.unfinishedTournaments() > 0
                && tournaments.countUnfinishedOrganizedBy(userId) >= play.unfinishedTournaments()) {
            throw ApiException.conflict(
                    "too_many_tournaments",
                    "Sizda " + play.unfinishedTournaments()
                            + " ta tugamagan turnir bor — avval birini yakunlang yoki bekor qiling");
        }
        if (play.tournamentsPerDay() > 0
                && tournaments.countOrganizedSince(userId, Instant.now().minus(Duration.ofDays(1)))
                        >= play.tournamentsPerDay()) {
            throw ApiException.tooMany(
                    "tournament_limit", "Bugun juda ko'p turnir tashkil qildingiz — ertaga urinib ko'ring");
        }
    }

    /**
     * Parses the create request's {@code visibility} field — {@code "private"}
     * (the default when absent or blank) or {@code "public"} — refusing
     * anything else the same way {@code invalid_size} refuses a bad size.
     */
    public TournamentEntity.Visibility parseVisibility(String raw) {
        if (raw == null || raw.isBlank()) return TournamentEntity.Visibility.PRIVATE;
        try {
            return TournamentEntity.Visibility.valueOf(raw.strip().toUpperCase());
        } catch (IllegalArgumentException e) {
            throw ApiException.badRequest("invalid_visibility", "Ko'rinish private yoki public bo'lishi kerak");
        }
    }

    /** The same for {@code format} — {@code "solo"} when absent or blank, or {@code "team"} for a 2v2 bracket. */
    public TournamentEntity.Format parseFormat(String raw) {
        if (raw == null || raw.isBlank()) return TournamentEntity.Format.SOLO;
        try {
            return TournamentEntity.Format.valueOf(raw.strip().toUpperCase());
        } catch (IllegalArgumentException e) {
            throw ApiException.badRequest("invalid_format", "Format solo yoki team bo'lishi kerak");
        }
    }

    /** {@code GlobalTournamentScheduler}'s own creation path — no organizer to audit, since nobody is acting on anybody's behalf here. */
    @Transactional
    public TournamentEntity createGlobalTournament(int size, double minRating) {
        return tournaments.save(TournamentEntity.global("Global turnir", size, minRating));
    }

    /** The same for the weekly 2v2 bracket, where {@code size} counts teams — twice as many people. */
    @Transactional
    public TournamentEntity createGlobalTeamTournament(int size, double minRating) {
        return tournaments.save(TournamentEntity.globalTeam("Global 2v2 turnir", size, minRating));
    }

    private TournamentEntity createEntity(
            long creatorId,
            String name,
            int size,
            TournamentEntity.Kind kind,
            TournamentEntity.Visibility visibility,
            TournamentEntity.Format format) {
        String trimmed = name == null ? "" : CleanText.of(name);
        if (trimmed.isEmpty()) throw ApiException.badRequest("name_required", "Turnir nomini kiriting");
        if (trimmed.length() > 64) throw ApiException.badRequest("name_too_long", "Ko'pi bilan 64 ta belgi");
        if (OffensiveLanguage.in(trimmed)) {
            throw ApiException.badRequest(
                    "name_offensive", "Turnir nomida odobsiz yoki haqoratli so'z bor, boshqa nom tanlang");
        }
        if (!ALLOWED_SIZES.contains(size)) {
            throw ApiException.badRequest("invalid_size", "O'lcham 4, 8, 16 yoki 32 bo'lishi kerak");
        }
        return tournaments.save(new TournamentEntity(trimmed, size, creatorId, kind, visibility, format));
    }

    /**
     * Refuses anyone but the organizer who created this tournament — the
     * self-service path's only gate the admin path skips. A {@code GLOBAL}
     * tournament has no organizer at all, so this refuses everyone for one —
     * there is nobody it could ever let through. Whoever may not so much as see
     * the tournament is not told that it has an organizer: see {@link
     * #requireVisible}.
     */
    private TournamentEntity requireOrganizer(Optional<TournamentEntity> found, long tournamentId, long userId) {
        TournamentEntity tournament = requireVisible(found, tournamentId, userId);
        if (!isOrganizer(tournament, userId)) {
            throw ApiException.forbidden("not_organizer", "Bu turnirni faqat tashkilotchisi boshqara oladi");
        }
        return tournament;
    }

    private static boolean isOrganizer(TournamentEntity tournament, long userId) {
        return Objects.equals(tournament.getCreatedByAdminId(), userId);
    }

    /**
     * The tournament, for somebody it may be shown to. A public one and a {@code
     * GLOBAL} one are everybody's. A private one is its organizer's, an
     * administrator's, and that of whoever has a seat in it, a team's two each
     * for themselves, whether or not they have answered the invite yet.
     *
     * <p>Not that of somebody who said no, or whose seat was taken back: neither
     * has any part in what follows, and a new invite is all it takes to change
     * that.
     *
     * <p>For everybody else there is no such tournament. Ids are given out one
     * after another, so the answer has to be the one an id nobody has been given
     * yet gets — and take as long: the two questions below are asked about that
     * one as well. {@link TournamentRepository#findBrowsable} and {@code
     * findActive} draw the same line for the lists.
     */
    private TournamentEntity requireVisible(Optional<TournamentEntity> found, long tournamentId, long viewerId) {
        TournamentEntity tournament = found.orElse(null);
        if (tournament != null
                && (tournament.getVisibility() == TournamentEntity.Visibility.PUBLIC
                        || tournament.getKind() == TournamentEntity.Kind.GLOBAL
                        || isOrganizer(tournament, viewerId))) {
            return tournament;
        }
        boolean seated = participants.findSeatOf(tournamentId, viewerId)
                .filter(seat -> seat.answerOf(viewerId) != TournamentParticipant.Status.DECLINED)
                .isPresent();
        boolean admin = users.isAdmin(viewerId);
        if (tournament == null || !(seated || admin)) throw notFound();
        return tournament;
    }

    private static ApiException notFound() {
        return ApiException.notFound("tournament_not_found", "Turnir topilmadi");
    }

    public TournamentEntity require(long id) {
        return tournaments.findById(id).orElseThrow(TournamentService::notFound);
    }

    /**
     * {@link #require}, with the tournament's row held until this transaction
     * commits. Every method that changes a bracket begins with it, so no two of
     * them are ever at work on the same one: two round-1 duels can finish
     * within the same instant and feed the same round-2 match, two teammates
     * can answer one invite together, and two players can be after the very
     * last seat.
     *
     * <p>The database's lock and not one of the server's own, which this used
     * to be. A Java lock is let go when the method returns and the transaction
     * commits after that, so whoever had waited for it was let in to read the
     * rows as they were before the change they had waited for, and wrote them
     * back whole — a final with one finalist, an answer nobody ever gave, one
     * player more than the bracket has room for.
     *
     * <p>It has to come first. A match or a seat already read by this
     * transaction is handed back by Hibernate as it was then, however long the
     * wait for the lock turned out to be.
     */
    private TournamentEntity lock(long id) {
        return tournaments.lockById(id).orElseThrow(TournamentService::notFound);
    }

    /** {@link #lock}, for what only the organizer may do. */
    private TournamentEntity lockAsOrganizer(long id, long userId) {
        return requireOrganizer(tournaments.lockById(id), id, userId);
    }

    /** One match, read under its bracket's {@link #lock}. Empty when there is no such match. */
    private Optional<TournamentMatch> lockMatch(long tournamentMatchId) {
        return matches.findTournamentIdOf(tournamentMatchId).flatMap(tournamentId -> {
            lock(tournamentId);
            return matches.findById(tournamentMatchId);
        });
    }

    public Page<TournamentEntity> list(Pageable pageable) {
        return tournaments.findAllByOrderByIdDesc(pageable);
    }

    public List<TournamentParticipant> participantsOf(long tournamentId) {
        return participants.findByTournamentIdOrderByIdAsc(tournamentId);
    }

    /**
     * Invites a player. Re-invites one who had declined, and does nothing to
     * one who already accepted — inviting twice must not cost them their spot.
     */
    @Transactional
    public void invite(long adminId, long tournamentId, long userId) {
        TournamentEntity tournament = lock(tournamentId);
        TournamentParticipant saved = inviteInternal(tournament, userId);
        if (saved == null) return;
        audit.record(adminId, AdminAuditService.TOURNAMENT_INVITE, userId, tournament.getName());
        sendInvite(tournament, saved, userId);
    }

    /**
     * {@link #invite} for a {@code TEAM} tournament, whose seats are held by
     * two. An admin may pair any two registered players — there is no
     * friendship to check, which is the only thing this does not do that
     * {@link #inviteTeamByUser} does — and each of the two still answers for
     * themselves.
     *
     * <p>Audited once per invited member: the log is read by who was acted on,
     * and this acted on both of them.
     */
    @Transactional
    public void inviteTeam(long adminId, long tournamentId, long primaryUserId, long partnerUserId) {
        TournamentEntity tournament = lock(tournamentId);
        if (tournament.getFormat() != TournamentEntity.Format.TEAM) {
            throw ApiException.badRequest("not_a_team_tournament", "Bu turnirga jamoa taklif qilinmaydi");
        }
        if (primaryUserId == partnerUserId) {
            throw ApiException.badRequest("same_player", "Jamoada ikki xil o'yinchi bo'lishi kerak");
        }
        TournamentParticipant saved = inviteTeamInternal(tournament, primaryUserId, partnerUserId);
        if (saved == null) return;
        audit.record(adminId, AdminAuditService.TOURNAMENT_INVITE, primaryUserId, tournament.getName());
        audit.record(adminId, AdminAuditService.TOURNAMENT_INVITE, partnerUserId, tournament.getName());
        sendInvite(tournament, saved, primaryUserId);
        sendInvite(tournament, saved, partnerUserId);
    }

    /**
     * The friends-screen equivalent of {@link #invite}: only the tournament's
     * own organizer may call it, and only to invite one of their own friends —
     * the abuse guard this path relies on instead of an admin role. See
     * {@link FriendService#areFriends} for what "friend" means here.
     */
    @Transactional
    public void inviteByUser(long organizerId, long tournamentId, long userId) {
        TournamentEntity tournament = lockAsOrganizer(tournamentId, organizerId);
        if (!friends.areFriends(organizerId, userId)) {
            throw ApiException.badRequest("not_friends", "Faqat do'stlaringizni turnirga taklif qila olasiz");
        }
        TournamentParticipant saved = inviteInternal(tournament, userId);
        if (saved == null) return;
        requireNotAskedTooOften(tournamentId, userId);
        sendInvite(tournament, saved, userId);
    }

    /**
     * A player who said no can be asked again, and one who was taken out can be
     * invited back — but not without end: every time is another screen in front
     * of them. An admin's invites go by {@link #invite} and are not counted.
     * Thrown after the seat is written, which goes back along with it.
     */
    private void requireNotAskedTooOften(long tournamentId, long userId) {
        if (!limits.allowTournamentInvite(tournamentId, userId)) {
            throw ApiException.tooMany(
                    "tournament_invite_limit",
                    "Bu o'yinchi shu turnirga bugun yetarlicha taklif qilindi — ertaga urinib ko'ring");
        }
    }

    /**
     * {@link #inviteByUser} for a {@code TEAM} tournament, where a seat is
     * offered to two people at once rather than one. The organizer has to be a
     * friend of both — one friend cannot bring a stranger in behind them — and
     * each of the two answers the invite for themselves; the seat only counts
     * towards the bracket once both have.
     *
     * <p>{@code primaryUserId} is the member the bracket will seed, pair and
     * advance this team by; which of the two it is changes nothing a player can
     * see.
     */
    @Transactional
    public void inviteTeamByUser(long organizerId, long tournamentId, long primaryUserId, long partnerUserId) {
        TournamentEntity tournament = lockAsOrganizer(tournamentId, organizerId);
        if (tournament.getFormat() != TournamentEntity.Format.TEAM) {
            throw ApiException.badRequest("not_a_team_tournament", "Bu turnirga jamoa taklif qilinmaydi");
        }
        if (primaryUserId == partnerUserId) {
            throw ApiException.badRequest("same_player", "Jamoada ikki xil o'yinchi bo'lishi kerak");
        }
        if (!friends.areFriends(organizerId, primaryUserId) || !friends.areFriends(organizerId, partnerUserId)) {
            throw ApiException.badRequest("not_friends", "Faqat do'stlaringizni turnirga taklif qila olasiz");
        }
        TournamentParticipant saved = inviteTeamInternal(tournament, primaryUserId, partnerUserId);
        if (saved == null) return;
        requireNotAskedTooOften(tournamentId, primaryUserId);
        requireNotAskedTooOften(tournamentId, partnerUserId);
        sendInvite(tournament, saved, primaryUserId);
        sendInvite(tournament, saved, partnerUserId);
    }

    /** @return the saved invite, or null when the player had already accepted and there is nothing to (re)send. */
    private TournamentParticipant inviteInternal(TournamentEntity tournament, long userId) {
        if (tournament.getFormat() == TournamentEntity.Format.TEAM) {
            throw ApiException.badRequest("team_invite_required", "Bu turnirga yakka o'yinchi taklif qilinmaydi");
        }
        if (tournament.getStatus() != TournamentEntity.Status.OPEN) {
            throw ApiException.badRequest("tournament_not_open", "Turnir allaqachon boshlangan");
        }
        userService.require(userId);

        TournamentParticipant participant = participants.findByTournamentIdAndUserId(tournament.getId(), userId)
                .orElse(null);
        if (participant != null && participant.getStatus() == TournamentParticipant.Status.ACCEPTED) return null;
        if (participant == null) {
            participant = new TournamentParticipant(tournament.getId(), userId);
        } else {
            participant.reinvite();
        }
        return participants.save(participant);
    }

    /** {@link #inviteInternal} for a whole seat — same re-invite rules, refusing anyone already seated elsewhere in this bracket. */
    private TournamentParticipant inviteTeamInternal(
            TournamentEntity tournament, long primaryUserId, long partnerUserId) {
        if (tournament.getStatus() != TournamentEntity.Status.OPEN) {
            throw ApiException.badRequest("tournament_not_open", "Turnir allaqachon boshlangan");
        }
        userService.require(primaryUserId);
        userService.require(partnerUserId);

        TournamentParticipant seat = participants.findSeatOf(tournament.getId(), primaryUserId).orElse(null);
        TournamentParticipant partnerSeat = participants.findSeatOf(tournament.getId(), partnerUserId).orElse(null);
        if (seat == null && partnerSeat == null) {
            return participants.save(new TournamentParticipant(tournament.getId(), primaryUserId, partnerUserId));
        }

        // Whichever of the two was found already holds a seat: it has to be
        // this very pair's, or one of them is being invited into a second team.
        TournamentParticipant held = seat != null ? seat : partnerSeat;
        if (!held.isHeldBy(primaryUserId, partnerUserId)) {
            throw ApiException.badRequest("already_seated", "Bu o'yinchi turnirda allaqachon qatnashmoqda");
        }
        if (held.fullyAccepted()) return null;
        held.reinvite();
        return participants.save(held);
    }

    /** The push that tells one member of a seat there is an invite waiting for their answer. */
    private void sendInvite(TournamentEntity tournament, TournamentParticipant seat, long recipientId) {
        sockets.send(recipientId, "tournament.invite", inviteView(tournament, seat, recipientId));
    }

    // ------------------------------------------------------- admin and organizer: take a seat back

    /**
     * Takes back the seat {@code userId} holds, as either half of it, in any
     * bracket there is — logged once per player it was taken from, as {@link
     * #inviteTeam} logs the two it was given to.
     */
    @Transactional
    public void remove(long adminId, long tournamentId, long userId) {
        TournamentEntity tournament = lock(tournamentId);
        for (long memberId : takeSeatBack(tournament, adminId, userId)) {
            audit.record(adminId, AdminAuditService.TOURNAMENT_REMOVE, memberId, tournament.getName());
        }
    }

    /**
     * The friends-screen equivalent of {@link #remove} — the organizer only, no
     * audit log. A seat of their own, which they can only have come by through
     * {@link #join} or an admin, is one like any other: giving it up is how they
     * step out of a bracket they go on organizing.
     */
    @Transactional
    public void removeByUser(long organizerId, long tournamentId, long userId) {
        TournamentEntity tournament = lockAsOrganizer(tournamentId, organizerId);
        takeSeatBack(tournament, organizerId, userId);
    }

    /**
     * Frees a seat of a bracket that has not started, whatever its holder had
     * answered. A team's goes whole: the two were seated as a pair, and what is
     * left of one is nothing the bracket has a place for.
     *
     * <p>Nothing of it stays behind, so there is nothing to stop anybody being
     * seated again — the same player, or a teammate beside somebody else, which
     * {@link #inviteTeamInternal} refuses for as long as the old seat is there.
     * Replacing a player is this and an invite.
     *
     * <p>Only a {@code GLOBAL} seat is kept, as one that was turned down. Nobody
     * picks a replacement there: the ladder does, and it passes over whoever is
     * already on the list — see {@link #nextCandidatesFor}. Without the row it
     * would offer the place straight back to the player it was taken from.
     *
     * @return who lost their seat by it: nobody, where it had been given up already.
     */
    private List<Long> takeSeatBack(TournamentEntity tournament, long removerId, long userId) {
        if (tournament.getStatus() != TournamentEntity.Status.OPEN) {
            throw ApiException.badRequest(
                    "tournament_not_open", "Faqat hali boshlanmagan turnirdan o'yinchini chiqarish mumkin");
        }
        TournamentParticipant seat = participants.findSeatOf(tournament.getId(), userId)
                .orElseThrow(() -> ApiException.notFound(
                        "participant_not_found", "Bu o'yinchi turnir ro'yxatida yo'q"));
        List<Long> members = membersOf(seat);
        // Whoever had said no has nothing to be told about, and neither has
        // whoever is doing this to a seat of their own.
        List<Long> losing = members.stream()
                .filter(memberId -> seat.answerOf(memberId) != TournamentParticipant.Status.DECLINED)
                .toList();
        for (long memberId : losing) {
            if (memberId != removerId) tellRemoved(tournament, memberId, removalMessage(tournament, seat, memberId));
        }

        if (tournament.getKind() != TournamentEntity.Kind.GLOBAL) {
            participants.delete(seat);
        } else if (losing.isEmpty()) {
            return List.of();
        } else {
            declineWholeSeat(seat);
            participants.save(seat);
            refillGlobalSeat(tournament);
        }
        notifyOrganizer(tournament.getId());
        return members;
    }

    private static String removalMessage(
            TournamentEntity tournament, TournamentParticipant seat, long memberId) {
        String name = "«" + tournament.getName() + "»";
        if (seat.answerOf(memberId) == TournamentParticipant.Status.INVITED) {
            return name + " turniriga taklif qaytarib olindi";
        }
        return seat.getPartnerUserId() == null
                ? "Siz " + name + " turniri qatnashchilari ro'yxatidan chiqarildingiz"
                : "Jamoangiz " + name + " turniri qatnashchilari ro'yxatidan chiqarildi";
    }

    // ------------------------------------------------------- global: the system's own guest list

    /**
     * Fills a fresh Global bracket's guest list: the {@code size} best-rated
     * players there are, invited the moment it opens. Nobody organizes a Global
     * tournament — {@link #requireOrganizer} refuses everyone for one — so the
     * invites go out from here rather than from a person, which is why this
     * calls {@link #inviteInternal} directly: the friends-only gate lives in
     * {@link #inviteByUser} above it, and there is no friendship to check when
     * the invitation is the ladder's.
     *
     * <p>An invite, not a seat. Each of them still answers for themselves, and
     * whoever says no — or says nothing for long enough — is replaced from
     * further down the ladder: see {@link #decline}.
     */
    @Transactional
    public void inviteTopRankedSolo(TournamentEntity opened) {
        TournamentEntity tournament = lock(opened.getId());
        for (User candidate : users.topEligibleByRating(PageRequest.of(0, tournament.getSize()))) {
            TournamentParticipant saved = inviteInternal(tournament, candidate.getId());
            if (saved != null) sendInvite(tournament, saved, candidate.getId());
        }
    }

    /**
     * The same for a 2v2 bracket, which needs {@code size * 2} people arranged
     * into {@code size} seats. They are paired strongest with weakest — rank 1
     * beside the last of them, rank 2 beside the second to last — so that every
     * seat comes out about as strong as every other. Pairing 1 with 2 instead
     * would stack the whole top of the ladder onto one seat and decide the
     * bracket before a word was played.
     *
     * <p>The stronger half of each pair is its primary member, the id the
     * bracket seeds, pairs and advances the seat by; which one it is changes
     * nothing either of them can see.
     */
    @Transactional
    public void inviteTopRankedTeam(TournamentEntity opened) {
        TournamentEntity tournament = lock(opened.getId());
        List<User> ranked = users.topEligibleByRating(PageRequest.of(0, tournament.getSize() * 2));
        // An odd one out in the middle has nobody to be seated with, and is
        // left uninvited rather than seated alone.
        for (int i = 0; i < ranked.size() / 2; i++) {
            long primaryUserId = ranked.get(i).getId();
            long partnerUserId = ranked.get(ranked.size() - 1 - i).getId();
            TournamentParticipant saved = inviteTeamInternal(tournament, primaryUserId, partnerUserId);
            if (saved == null) continue;
            sendInvite(tournament, saved, primaryUserId);
            sendInvite(tournament, saved, partnerUserId);
        }
    }

    /**
     * Asks the next-strongest player after a Global invite came back a no. A
     * bracket nobody organizes cannot wait for somebody to notice a hole in it,
     * so every refusal cascades: the seat is offered on down the ladder until
     * one of them says yes or the ladder runs out.
     *
     * <p>A {@code SOLO} seat is simply a new invite. A {@code TEAM} seat is
     * repaired in place — see {@link TournamentParticipant#replaceHalf} — so
     * that a teammate who already accepted keeps their acceptance and is not
     * made to answer again for somebody else's change of mind.
     *
     * <p>Callers hold this tournament's {@link #lock}: two refusals landing
     * together must not be offered the same replacement.
     */
    private void backfillGlobalSeat(TournamentEntity tournament, TournamentParticipant seat, long decliningUserId) {
        if (tournament.getKind() != TournamentEntity.Kind.GLOBAL
                || tournament.getStatus() != TournamentEntity.Status.OPEN) {
            return;
        }
        List<Long> next = nextCandidatesFor(tournament, 1);
        // Nobody left to ask: this bracket has already been offered to every
        // player there is. It waits, exactly as it would have waited for the
        // refusal that has just arrived.
        if (next.isEmpty()) return;
        long replacementId = next.get(0);

        if (tournament.getFormat() == TournamentEntity.Format.TEAM) {
            seat.replaceHalf(decliningUserId, replacementId);
            sendInvite(tournament, participants.save(seat), replacementId);
        } else {
            TournamentParticipant saved = inviteInternal(tournament, replacementId);
            if (saved != null) sendInvite(tournament, saved, replacementId);
        }
    }

    /**
     * Offers a whole Global seat on, for one that was taken back rather than
     * refused: to the next player of the ladder, or to the next two together. A
     * team needs both of them, and a ladder with only one left to give waits.
     */
    private void refillGlobalSeat(TournamentEntity tournament) {
        boolean team = tournament.getFormat() == TournamentEntity.Format.TEAM;
        List<Long> next = nextCandidatesFor(tournament, team ? 2 : 1);
        if (next.size() < (team ? 2 : 1)) return;
        TournamentParticipant seat = team
                ? inviteTeamInternal(tournament, next.get(0), next.get(1))
                : inviteInternal(tournament, next.get(0));
        for (long memberId : next) sendInvite(tournament, seat, memberId);
    }

    /** Says no on behalf of somebody who is not going to answer for themselves, and offers their place on. */
    private void passOnGlobalSeat(TournamentEntity tournament, TournamentParticipant seat, long memberId) {
        seat.declineAs(memberId);
        participants.save(seat);
        backfillGlobalSeat(tournament, seat, memberId);
    }

    /**
     * The best-rated players this bracket has not already asked, in any seat, on
     * either side of one, whatever they answered — {@code count} of them, or
     * fewer when the ladder has no more. Reading that many more candidates than
     * there are people in the tournament is enough to find them: there cannot be
     * more names already used than there are used names.
     *
     * <p>A {@code TEAM} seat repaired in place no longer names whoever refused
     * it, so somebody who turned one pairing down may later be offered a seat
     * beside a different partner. That is a different question from the one
     * they answered, and the alternative — a row remembering a refusal — would
     * be a row holding a seat the bracket has already given away.
     */
    private List<Long> nextCandidatesFor(TournamentEntity tournament, int count) {
        Set<Long> used = new HashSet<>();
        for (TournamentParticipant seat : participantsOf(tournament.getId())) {
            used.addAll(membersOf(seat));
        }
        return users.topEligibleByRating(PageRequest.of(0, used.size() + count)).stream()
                .map(User::getId)
                .filter(candidateId -> !used.contains(candidateId))
                .limit(count)
                .toList();
    }

    /**
     * Treats a Global invite nobody ever answered as the no it is in practice.
     * Silence is the common case — a player who has not opened the app since
     * the bracket went out is not going to decline it — and a bracket that
     * waited on one would never fill, so past {@code ttl} the seat is declined
     * on their behalf and cascaded down the ladder exactly as a tapped
     * "Hozir emas" would be.
     *
     * <p>Global only. An admin's or a friend's invite has never expired and
     * still does not: somebody is watching that bracket and can re-invite or
     * cancel it themselves.
     *
     * @return how many unanswered halves were given up on, for the sweep's log.
     */
    @Transactional
    public int expireStaleGlobalInvites(Duration ttl) {
        Instant cutoff = Instant.now().minus(ttl);
        int expired = 0;
        for (long tournamentId : tournaments.findOpenGlobalIds()) {
            TournamentEntity tournament = lock(tournamentId);
            // Its hour can have come round while this waited for the lock, and
            // from then on every invite left has been answered for good.
            if (tournament.getStatus() != TournamentEntity.Status.OPEN) continue;
            for (TournamentParticipant seat : participantsOf(tournamentId)) {
                if (!seat.getInvitedAt().isBefore(cutoff)) continue;
                // Resolved before anything is written: a backfill moves an
                // id out of this seat, and the member still to be looked at
                // would no longer be found in it.
                List<Long> silent = membersOf(seat).stream()
                        .filter(memberId -> seat.answerOf(memberId) == TournamentParticipant.Status.INVITED)
                        .toList();
                for (long memberId : silent) {
                    passOnGlobalSeat(tournament, seat, memberId);
                    expired++;
                }
            }
        }
        return expired;
    }

    /**
     * The week's kickoff, and the only thing that ever starts a Global bracket.
     * It runs at its hour whether or not the bracket filled and whether or not
     * it filled early — one that was full by Tuesday waits here with the rest,
     * because a tournament everybody is invited to has to be at a time
     * everybody can plan around rather than at whatever moment the last invite
     * happened to be answered.
     *
     * <p>Which makes it the end of the collecting too: whoever has accepted by
     * now plays and whoever has not is out. That end has to exist — nobody is
     * watching for the moment a bracket is full enough, and a 32 that only ever
     * gathered eleven would otherwise sit open until the ladder itself ran out
     * of people to ask.
     *
     * <p>So the bracket shrinks to fit rather than waiting or being called off:
     * the largest of {@link #ALLOWED_SIZES} the accepted seats fill, with the
     * overflow above it trimmed weakest-first — a bracket half the size the
     * week hoped for is still a tournament, and the strongest of those who did
     * answer are the ones who get to play it. Only a week that could not raise
     * even the smallest bracket is cancelled outright.
     *
     * <p>Nothing here cascades. Every invite still outstanding is declined
     * because the window has closed, not because a seat has come free, so
     * {@link #backfillGlobalSeat} is deliberately not on this path: there is
     * nobody left who could answer in time.
     *
     * <p>And nothing here throws. A seat whose player has been deleted or
     * banned in the days since they accepted is dropped rather than allowed to
     * fail the bracket — see {@link #stillPlayable} for why this one path
     * swallows what every other one reports.
     *
     * @return the brackets this closed, started or cancelled, for the scheduler's log.
     */
    @Transactional
    public List<TournamentEntity> finalizeOpenGlobal(TournamentEntity.Format format) {
        List<TournamentEntity> finalized = new ArrayList<>();
        for (long tournamentId : tournaments.findOpenGlobalIds()) {
            TournamentEntity tournament = lock(tournamentId);
            if (tournament.getFormat() != format || tournament.getStatus() != TournamentEntity.Status.OPEN) continue;
            finalized.add(finalizeInternal(tournament));
        }
        return finalized;
    }

    private TournamentEntity finalizeInternal(TournamentEntity tournament) {
        for (TournamentParticipant seat : participantsOf(tournament.getId())) {
            if (declineOutstanding(seat)) participants.save(seat);
        }

        List<TournamentParticipant> answered = acceptedSeats(tournament.getId());
        Map<Long, User> byUserId = playersOf(answered);
        List<TournamentParticipant> accepted = new ArrayList<>();
        for (TournamentParticipant seat : answered) {
            if (stillPlayable(seat, byUserId)) {
                accepted.add(seat);
                continue;
            }
            declineWholeSeat(seat);
            participants.save(seat);
        }

        int size = largestBracketFor(accepted.size());
        if (size == 0) return cancelInternal(tournament);

        // Strongest first, the same order the bracket would have seeded them
        // in, so what is trimmed off the end is the weakest of the week.
        List<TournamentParticipant> ordered = accepted.stream()
                .sorted(Comparator
                        .<TournamentParticipant>comparingDouble(seat -> -seedRatingOf(seat, byUserId))
                        .thenComparing(TournamentParticipant::getUserId))
                .toList();
        for (TournamentParticipant trimmed : ordered.subList(size, ordered.size())) {
            declineWholeSeat(trimmed);
            participants.save(trimmed);
        }

        tournament.setSize(size);
        return startInternal(tournaments.save(tournament));
    }

    /** Answers "no" for every half of this seat still sitting on an invite. @return whether anything changed. */
    private static boolean declineOutstanding(TournamentParticipant seat) {
        boolean changed = false;
        for (long memberId : membersOf(seat)) {
            if (seat.answerOf(memberId) != TournamentParticipant.Status.INVITED) continue;
            seat.declineAs(memberId);
            changed = true;
        }
        return changed;
    }

    /** Takes a seat back out of a bracket it had accepted into — both halves of a team's, so the seat stops counting. */
    private static void declineWholeSeat(TournamentParticipant seat) {
        for (long memberId : membersOf(seat)) {
            seat.declineAs(memberId);
        }
    }

    /**
     * Whether the people holding this seat can still be seeded — nobody
     * deleted, nobody banned, the same thing {@link #startInternal} demands.
     * A team's seat needs both of them: one live member is not half a team, it
     * is no team at all.
     *
     * <p>Asked here so that {@link #finalizeInternal} can drop such a seat
     * quietly rather than let {@code startInternal} refuse the whole bracket
     * over it. That refusal is right everywhere else — a player, an organizer
     * or an admin is looking at the screen and can go and fix it — but the
     * Sunday kickoff runs with nobody watching, and a bracket left
     * {@code OPEN} by a thrown error would sit there blocking next week's as
     * well as never playing its own.
     */
    private static boolean stillPlayable(TournamentParticipant seat, Map<Long, User> byUserId) {
        for (long memberId : membersOf(seat)) {
            if (isGone(byUserId.get(memberId))) return false;
        }
        return true;
    }

    /** The biggest bracket {@code accepted} seats can fill, or 0 when there are not enough for even the smallest. */
    private static int largestBracketFor(int accepted) {
        int largest = 0;
        for (int size : ALLOWED_SIZES) {
            if (size <= accepted && size > largest) largest = size;
        }
        return largest;
    }

    private Map<Long, User> playersOf(List<TournamentParticipant> seats) {
        Set<Long> memberIds = seats.stream().flatMap(seat -> membersOf(seat).stream()).collect(Collectors.toSet());
        return users.findAllById(memberIds).stream().collect(Collectors.toMap(User::getId, user -> user));
    }

    /**
     * Seeds the bracket and begins round one. Refuses unless exactly the target
     * number of players has accepted — the organizer decides when that is true
     * and this only checks it, the same division {@code DuelService.start}
     * keeps with its own callers.
     */
    @Transactional
    public TournamentEntity start(long adminId, long tournamentId) {
        TournamentEntity tournament = lock(tournamentId);
        TournamentEntity saved = startInternal(tournament);
        audit.record(adminId, AdminAuditService.TOURNAMENT_START, null, tournament.getName());
        return saved;
    }

    /** The friends-screen equivalent of {@link #start} — the organizer only, no audit log. */
    @Transactional
    public TournamentEntity startByUser(long organizerId, long tournamentId) {
        TournamentEntity tournament = lockAsOrganizer(tournamentId, organizerId);
        return startInternal(tournament);
    }

    private TournamentEntity startInternal(TournamentEntity tournament) {
        long tournamentId = tournament.getId();
        if (tournament.getStatus() != TournamentEntity.Status.OPEN) {
            throw ApiException.conflict("tournament_already_started", "Turnir allaqachon boshlangan");
        }
        List<TournamentParticipant> accepted = acceptedSeats(tournamentId);
        if (accepted.size() != tournament.getSize()) {
            throw ApiException.badRequest(
                    "not_ready", accepted.size() + "/" + tournament.getSize() + " o'yinchi qabul qildi");
        }

        Map<Long, User> byUserId = new HashMap<>();
        for (TournamentParticipant participant : accepted) {
            for (long memberId : membersOf(participant)) {
                User user = users.findById(memberId).orElse(null);
                if (isGone(user)) {
                    throw ApiException.badRequest(
                            "participant_unavailable",
                            "Qatnashchilardan biri endi mavjud emas — qaytadan qabul qilishni so'rang");
                }
                byUserId.put(memberId, user);
            }
        }

        // Highest rating first, ties broken by id so two equal ratings seed the
        // same way every time this runs.
        List<TournamentParticipant> ordered = accepted.stream()
                .sorted(Comparator
                        .<TournamentParticipant>comparingDouble(p -> -seedRatingOf(p, byUserId))
                        .thenComparing(TournamentParticipant::getUserId))
                .toList();
        Map<Integer, TournamentParticipant> seatBySeed = new HashMap<>();
        for (int i = 0; i < ordered.size(); i++) {
            int seed = i + 1;
            ordered.get(i).setSeed(seed);
            seatBySeed.put(seed, ordered.get(i));
        }
        participants.saveAll(ordered);

        int size = tournament.getSize();
        int totalRounds = TournamentBracket.rounds(size);
        List<TournamentMatch> created = new ArrayList<>();
        List<int[]> firstRound = TournamentBracket.firstRoundPairs(size);
        for (int slot = 0; slot < firstRound.size(); slot++) {
            int[] pair = firstRound.get(slot);
            TournamentParticipant one = seatBySeed.get(pair[0]);
            TournamentParticipant two = seatBySeed.get(pair[1]);
            TournamentMatch match = new TournamentMatch(tournamentId, 1, slot);
            match.setPlayerOneUserId(one.getUserId());
            match.setPlayerOnePartnerUserId(one.getPartnerUserId());
            match.setPlayerTwoUserId(two.getUserId());
            match.setPlayerTwoPartnerUserId(two.getPartnerUserId());
            match.waitUntil(deadlineFor(tournament));
            created.add(match);
        }
        for (int round = 2; round <= totalRounds; round++) {
            int matchesInRound = size >> round;
            for (int slot = 0; slot < matchesInRound; slot++) {
                created.add(new TournamentMatch(tournamentId, round, slot));
            }
        }
        matches.saveAll(created);

        tournament.setStatus(TournamentEntity.Status.IN_PROGRESS);
        tournament.setStartedAt(Instant.now());
        TournamentEntity saved = tournaments.save(tournament);

        for (TournamentMatch match : created) {
            if (match.getRound() == 1) notifyMatchReady(saved, match);
        }
        broadcastBracketUpdate(tournamentId);
        return saved;
    }

    /**
     * The seats that count towards filling a bracket. For a {@code SOLO}
     * tournament these are exactly the {@code ACCEPTED} rows; a {@code TEAM}
     * seat needs its second member's own acceptance too, so a team half of
     * which never answered is not one of the {@code size} the bracket waits
     * for.
     */
    private List<TournamentParticipant> acceptedSeats(long tournamentId) {
        return participants.findByTournamentIdAndStatus(tournamentId, TournamentParticipant.Status.ACCEPTED).stream()
                .filter(TournamentParticipant::fullyAccepted)
                .toList();
    }

    /**
     * Refuses one player more than the bracket has seats for. More may be
     * invited than can play — some of them will say no — so it is the answer
     * that has to be turned away, not the invite: a fifth yes to four seats is
     * a count {@link #startInternal} never accepts and nobody can take back.
     */
    private void requireFreeSeat(TournamentEntity tournament) {
        if (acceptedSeats(tournament.getId()).size() >= tournament.getSize()) {
            throw ApiException.conflict("tournament_full", "Turnirda bo'sh joy qolmagan");
        }
    }

    /** Everyone holding this seat: one player, or a team's two. */
    private static List<Long> membersOf(TournamentParticipant seat) {
        return seat.getPartnerUserId() == null
                ? List.of(seat.getUserId())
                : List.of(seat.getUserId(), seat.getPartnerUserId());
    }

    /**
     * What this seat is seeded on: a lone player's own rating, or a team's two
     * averaged — the same "a pair plays as the strength of its middle" the 2v2
     * rating settlement already builds its synthetic opponent from, see {@code
     * TeamMatchResultService}.
     */
    private static double seedRatingOf(TournamentParticipant seat, Map<Long, User> byUserId) {
        double own = byUserId.get(seat.getUserId()).getRating();
        if (seat.getPartnerUserId() == null) return own;
        return (own + byUserId.get(seat.getPartnerUserId()).getRating()) / 2.0;
    }

    // ------------------------------------------------------------------------ public: self-join

    /**
     * A stranger's own way into a {@code PUBLIC} tournament — nobody has to
     * invite them. Joining twice costs nothing, the same way accepting twice
     * does not in {@link #inviteInternal}.
     *
     * <p>Only a self-service bracket its organizer chose to open, these days: a
     * {@code GLOBAL} tournament is {@code PRIVATE} and never reaches the rating
     * floor below, because it invites the top of the ladder itself rather than
     * waiting to be found — see {@link #inviteTopRankedSolo}.
     *
     * <p>The whole thing runs under this tournament's {@link #lock}, the same
     * one {@link #onDuelFinished} takes: two players racing for the last open
     * slot must not both see room and both get seated, which an unguarded
     * check-then-insert would allow. Taking that slot starts the bracket, but
     * one filled by its organizer's invites instead — see {@link #accept} — is
     * full and still open, so having a seat left is checked in its own right.
     *
     * <p>Closed to a {@code TEAM} bracket, whose seats are held by two: there
     * is nobody for a stranger arriving on their own to play alongside, and
     * this is the only way into a tournament that does not name both.
     */
    @Transactional
    public TournamentEntity join(long userId, long tournamentId) {
        User user = userService.require(userId);
        TournamentEntity tournament = requireVisible(tournaments.lockById(tournamentId), tournamentId, userId);
        if (tournament.getStatus() != TournamentEntity.Status.OPEN
                || tournament.getVisibility() != TournamentEntity.Visibility.PUBLIC
                || tournament.getFormat() != TournamentEntity.Format.SOLO) {
            throw ApiException.badRequest("tournament_not_joinable", "Bu turnirga o'zingiz qo'shila olmaysiz");
        }
        if (tournament.getKind() == TournamentEntity.Kind.GLOBAL && user.getRating() < tournament.getMinRating()) {
            throw ApiException.badRequest("rating_too_low", "Reytingingiz bu turnir uchun yetarli emas");
        }

        TournamentParticipant existing =
                participants.findByTournamentIdAndUserId(tournamentId, userId).orElse(null);
        if (existing != null && existing.getStatus() == TournamentParticipant.Status.ACCEPTED) {
            return tournament;
        }
        requireFreeSeat(tournament);
        if (existing == null) {
            participants.save(TournamentParticipant.selfJoined(tournamentId, userId));
        } else {
            existing.accept();
            participants.save(existing);
        }

        long acceptedCount = acceptedSeats(tournamentId).size();
        if (acceptedCount == tournament.getSize()) return startInternal(tournament);
        notifyOrganizer(tournamentId);
        return tournament;
    }

    // ---------------------------------------------------------------------------- admin: cancel

    /**
     * Calls off a tournament that is stuck — a participant who never accepts,
     * one who never starts their ready match — with no way back from it: this
     * is deliberately cancel-only, there is no resuming a cancelled tournament.
     */
    @Transactional
    public TournamentEntity cancel(long adminId, long tournamentId) {
        TournamentEntity tournament = lock(tournamentId);
        TournamentEntity saved = cancelInternal(tournament);
        audit.record(adminId, AdminAuditService.TOURNAMENT_CANCEL, null, tournament.getName());
        return saved;
    }

    /** The friends-screen equivalent of {@link #cancel} — the organizer only, no audit log. */
    @Transactional
    public TournamentEntity cancelByUser(long organizerId, long tournamentId) {
        TournamentEntity tournament = lockAsOrganizer(tournamentId, organizerId);
        return cancelInternal(tournament);
    }

    private TournamentEntity cancelInternal(TournamentEntity tournament) {
        if (tournament.getStatus() == TournamentEntity.Status.COMPLETED
                || tournament.getStatus() == TournamentEntity.Status.CANCELLED) {
            throw ApiException.conflict("tournament_not_active", "Turnir allaqachon tugagan yoki bekor qilingan");
        }
        tournament.setStatus(TournamentEntity.Status.CANCELLED);
        tournament.setFinishedAt(Instant.now());
        TournamentEntity saved = tournaments.save(tournament);

        // Everybody who was asked to play, and whoever organized it. They need not
        // play in it themselves, and one who does is on the list only once.
        Set<Long> recipients = new HashSet<>();
        for (TournamentParticipant participant : participantsOf(tournament.getId())) {
            recipients.addAll(membersOf(participant));
        }
        if (tournament.getCreatedByAdminId() != null) recipients.add(tournament.getCreatedByAdminId());
        Map<String, Object> payload = Map.of("tournamentId", tournament.getId(), "name", tournament.getName());
        for (long recipientId : recipients) sockets.send(recipientId, "tournament.cancelled", payload);
        return saved;
    }

    // ------------------------------------------------------------ participant: accept, decline

    /**
     * Accepting never starts anything, whoever is accepting and however full
     * the bracket now is. An admin's or a friend's waits for its organizer to
     * press start; a {@code GLOBAL} one waits for its hour — see
     * {@link #finalizeOpenGlobal} — because the one tournament everybody is in
     * has to kick off when it said it would and not whenever the last invite
     * happened to be answered.
     *
     * <p>Being invited is not being promised a seat, though: once the bracket
     * has been drawn, or every seat in it taken, there is nothing left here to
     * say yes to.
     */
    @Transactional
    public void accept(long userId, long tournamentId) {
        TournamentParticipant participant = requireAnswerable(tournamentId, userId);
        TournamentEntity tournament = require(tournamentId);
        if (tournament.getStatus() != TournamentEntity.Status.OPEN) {
            throw ApiException.badRequest("tournament_not_open", "Turnir allaqachon boshlangan");
        }
        requireFreeSeat(tournament);
        participant.acceptAs(userId);
        participants.save(participant);
        notifyOrganizer(tournamentId);
    }

    /**
     * "Hozir emas". On a {@code GLOBAL} bracket the seat does not simply go
     * empty: it cascades on down the ladder — see {@link #backfillGlobalSeat} —
     * because there is no organizer to notice the hole and invite somebody into
     * it. Under this tournament's {@link #lock}, so two refusals landing
     * together are not handed the same replacement.
     */
    @Transactional
    public void decline(long userId, long tournamentId) {
        TournamentParticipant participant = requireAnswerable(tournamentId, userId);
        participant.declineAs(userId);
        participants.save(participant);
        backfillGlobalSeat(require(tournamentId), participant, userId);
        notifyOrganizer(tournamentId);
    }

    /**
     * The seat this player may still answer for. In a team's seat each of the
     * two answers for themselves, so what has to be unanswered is this
     * player's own half of it rather than the seat as a whole — for a
     * {@code SOLO} seat the two are the same thing.
     *
     * <p>Read under the bracket's {@link #lock}, because both halves are
     * columns of one row: two teammates answering together would otherwise each
     * write back the other's answer as they had found it. The lock is not asked
     * whether there was anything to hold — somebody naming a tournament that
     * does not exist has no invite to it either, and is told just that.
     */
    private TournamentParticipant requireAnswerable(long tournamentId, long userId) {
        tournaments.lockById(tournamentId);
        TournamentParticipant participant = participants.findSeatOf(tournamentId, userId)
                .orElseThrow(() -> ApiException.notFound("invite_not_found", "Taklif topilmadi"));
        if (require(tournamentId).getStatus() == TournamentEntity.Status.CANCELLED) {
            throw ApiException.conflict("tournament_cancelled", "Turnir bekor qilingan");
        }
        if (participant.answerOf(userId) != TournamentParticipant.Status.INVITED) {
            throw ApiException.conflict("invite_resolved", "Taklif allaqachon hal qilingan");
        }
        return participant;
    }

    // --------------------------------------------------------- participant: start a ready match

    /**
     * The lobby's "Boshlash" button on a ready tournament match. Either player
     * may press it — both already committed to playing by accepting the
     * tournament — and whichever one does starts the duel for both, the same
     * way accepting a friend's challenge needs only the acceptor's tap. In a
     * {@code TEAM} bracket any of the four may press it, and it starts the one
     * 2v2 duel for all of them.
     *
     * <p>But only with every one of them there, and not merely connected: a
     * phone asleep in a pocket is that too, see {@link SocketRegistry#isAtHand}.
     * A duel begun against one is a duel its owner loses, rating included,
     * without having known of it. Somebody who presses this and finds the others missing
     * has come for the match all the same, and that is written down: it is what
     * decides who goes on if the others never do — see {@link #settleOverdue}.
     * Pressing it after the deadline still starts the match, for as long as
     * nothing has been decided yet.
     *
     * <p>Under the bracket's {@link #lock} from beginning to end, duel and all.
     * One of the players can give up the moment the duel is announced, and its
     * result must find the match already marked as being played rather than be
     * written first and marked over.
     */
    @Transactional
    public void startMatch(long userId, long tournamentMatchId) {
        TournamentMatch match = lockMatch(tournamentMatchId).orElseThrow(TournamentService::noSuchMatch);
        if (!match.hasPlayer(userId)) {
            try {
                requireVisible(tournaments.findById(match.getTournamentId()), match.getTournamentId(), userId);
            } catch (ApiException hidden) {
                throw noSuchMatch();
            }
            throw ApiException.badRequest("not_your_match", "Bu turnir jangi sizniki emas");
        }
        TournamentEntity tournament = require(match.getTournamentId());
        if (tournament.getStatus() == TournamentEntity.Status.CANCELLED) {
            sockets.sendError(userId, "tournament_cancelled", "Turnir bekor qilingan");
            return;
        }
        if (match.getStatus() != TournamentMatch.Status.READY) {
            sockets.sendError(userId, "match_not_ready", "Jang hali tayyor emas");
            return;
        }
        Map<Long, User> players = playersIn(match);
        if (sideGone(match, true, players) || sideGone(match, false, players)) {
            walkOver(tournament, match, players);
            broadcastBracketUpdate(tournament.getId());
            return;
        }

        List<Long> offline = membersOf(match).stream().filter(id -> !sockets.isAtHand(id)).toList();
        List<Long> playing = membersOf(match).stream().filter(live::isBusy).toList();
        if (!offline.isEmpty()) {
            cameInVain(match, userId, "opponent_offline", namesOf(offline, players) + " hozir onlayn emas.");
        } else if (!playing.isEmpty()) {
            cameInVain(match, userId, "duel_unavailable", playing.contains(userId)
                    ? "Siz hozir boshqa jangdasiz."
                    : namesOf(playing, players) + " hozir boshqa jangda.");
        } else if (!startDuelFor(tournament, match)) {
            cameInVain(match, userId, "duel_unavailable", "Jang boshlanmadi, birozdan keyin urinib ko'ring.");
        } else {
            match.beginPlay(Instant.now());
            matches.save(match);
            broadcastBracketUpdate(match.getTournamentId());
        }
    }

    private static ApiException noSuchMatch() {
        return ApiException.notFound("match_not_found", "Jang topilmadi");
    }

    /**
     * Notes that this player came for a match that could not begin, and tells
     * them so: who it is waiting for, and until when it will.
     */
    private void cameInVain(TournamentMatch match, long userId, String code, String why) {
        Instant now = Instant.now();
        match.cameFor(userId, now);
        matches.save(match);
        String until = now.isBefore(match.getReadyDeadline())
                ? "jang " + UzbekDates.dayAndTime(match.getReadyDeadline(), props.timeZone()) + " gacha kutadi."
                : "jang muddati tugadi, natijasi hozir belgilanadi.";
        sockets.sendError(userId, code, why + " Kelganingiz belgilab qo'yildi — " + until);
    }

    private static String namesOf(List<Long> memberIds, Map<Long, User> players) {
        return memberIds.stream().map(id -> nameOf(players.get(id))).collect(Collectors.joining(", "));
    }

    private static String nameOf(User user) {
        if (user != null && user.getNickname() != null) return user.getNickname();
        if (user != null && user.getDisplayName() != null) return user.getDisplayName();
        return "O'yinchi";
    }

    /**
     * Hands this round to whichever engine plays it — the 1v1 {@link
     * DuelService} or, for a {@code TEAM} bracket, the 2v2 {@link
     * TeamDuelService}, with each slot's primary member passed first so the
     * winner comes back as an id this bracket already knows.
     *
     * @return false when the engine refused, exactly as it does for a player
     *     who is already playing or banned.
     */
    private boolean startDuelFor(TournamentEntity tournament, TournamentMatch match) {
        boolean playersOwn = tournament.getKind() == TournamentEntity.Kind.FRIEND;
        if (tournament.getFormat() == TournamentEntity.Format.TEAM) {
            TeamDuelSession session = teamDuels.startTournamentMatch(
                    match.getPlayerOneUserId(),
                    match.getPlayerOnePartnerUserId(),
                    match.getPlayerTwoUserId(),
                    match.getPlayerTwoPartnerUserId(),
                    match.getId(),
                    playersOwn);
            return session != null;
        }
        DuelSession session = duels.startTournamentMatch(
                match.getPlayerOneUserId(), match.getPlayerTwoUserId(), match.getId(), playersOwn);
        return session != null;
    }

    // ------------------------------------------------------------------- bracket advancement

    /**
     * {@link DuelService}'s hook: a duel tagged as tournament match {@code
     * tournamentMatchId} has just settled. Records the winner and, unless this
     * was the final, fills the slot it feeds in the next round — pushing a
     * fresh {@code tournament.match_ready} the moment both of that match's
     * slots are filled.
     */
    @Transactional
    public void onDuelFinished(long tournamentMatchId, long winnerUserId, Long matchEntityId) {
        TournamentMatch match = lockMatch(tournamentMatchId).orElse(null);
        // Gone, or already recorded — the second of two racing settlements for
        // the very same match, which cannot happen but is worth refusing calmly
        // rather than corrupting the bracket if it ever did.
        if (match == null || match.getStatus() == TournamentMatch.Status.DONE) return;

        match.setMatchId(matchEntityId);
        advance(match, winnerUserId);
        broadcastBracketUpdate(match.getTournamentId());
    }

    /**
     * {@link TeamDuelService}'s hook, and {@link #onDuelFinished} in every
     * other respect: a 2v2 duel tagged as tournament match {@code
     * tournamentMatchId} has settled, and the team that won it is named by its
     * primary member — the only id this bracket ever knew that team by, which
     * is why {@link #advance} below needs to know nothing about teams at all.
     * The settled duel is recorded in {@code teamMatchId} rather than {@code
     * matchId}: a 2v2 result lives in its own table.
     */
    @Transactional
    public void onTeamDuelFinished(long tournamentMatchId, long winningPrimaryUserId, Long teamMatchEntityId) {
        TournamentMatch match = lockMatch(tournamentMatchId).orElse(null);
        if (match == null || match.getStatus() == TournamentMatch.Status.DONE) return;

        match.setTeamMatchId(teamMatchEntityId);
        advance(match, winningPrimaryUserId);
        broadcastBracketUpdate(match.getTournamentId());
    }

    /**
     * Both engines' hook for a duel that ended with nobody having won it — see
     * {@code DuelService.abort}. There is no result to move anybody on with, so
     * the match goes back to waiting and its players are offered it again; left
     * as being played, it would never be. It waits for a whole deadline once
     * more, and everybody who was in the duel still counts as having come. In a
     * bracket called off in the meantime there is nothing to offer.
     */
    @Transactional
    public void onDuelAborted(long tournamentMatchId) {
        TournamentMatch match = lockMatch(tournamentMatchId).orElse(null);
        if (match == null || match.getStatus() != TournamentMatch.Status.LIVE) return;
        TournamentEntity tournament = require(match.getTournamentId());
        if (tournament.getStatus() != TournamentEntity.Status.IN_PROGRESS) return;

        makeReady(tournament, match);
        broadcastBracketUpdate(match.getTournamentId());
    }

    private void advance(TournamentMatch match, long winnerUserId) {
        match.decide(winnerUserId, Instant.now());
        matches.save(match);
        moveOn(match, winnerUserId);
    }

    /** What a decided match changes in the rest of its bracket. No winner at all is only ever a final's. */
    private void moveOn(TournamentMatch match, Long winnerUserId) {
        TournamentEntity tournament = require(match.getTournamentId());
        // The tournament was called off while this duel was already live — it
        // still had to be allowed to finish for its two players, but nothing
        // about a cancelled bracket ever moves again.
        if (tournament.getStatus() == TournamentEntity.Status.CANCELLED) return;
        if (match.getRound() == tournament.rounds()) {
            tournament.setChampionUserId(winnerUserId);
            tournament.setStatus(TournamentEntity.Status.COMPLETED);
            tournament.setFinishedAt(Instant.now());
            tournaments.save(tournament);
            return;
        }

        int nextRound = match.getRound() + 1;
        int nextSlot = match.getSlot() / 2;
        TournamentMatch next = matches
                .findByTournamentIdAndRoundAndSlot(match.getTournamentId(), nextRound, nextSlot)
                .orElseThrow(() -> new IllegalStateException(
                        "Bracket slot missing: tournament " + match.getTournamentId()
                                + " round " + nextRound + " slot " + nextSlot));
        // Null throughout a SOLO bracket, so this carries a whole team forward
        // without changing anything about how one player is carried forward.
        Long winnerPartnerUserId =
                match.onSlotOne(winnerUserId) ? match.getPlayerOnePartnerUserId() : match.getPlayerTwoPartnerUserId();
        if (match.getSlot() % 2 == 0) {
            next.setPlayerOneUserId(winnerUserId);
            next.setPlayerOnePartnerUserId(winnerPartnerUserId);
        } else {
            next.setPlayerTwoUserId(winnerUserId);
            next.setPlayerTwoPartnerUserId(winnerPartnerUserId);
        }
        matches.save(next);
        if (next.bothSlotsFilled() && next.getStatus() == TournamentMatch.Status.PENDING) makeReady(tournament, next);
    }

    /**
     * Offers a match whose two sides are known to them, until its deadline — or
     * decides it here and now when one of them has gone in the meantime. A side
     * that went out of the game while it was waiting for this round is only
     * found out about when there is somebody for it to lose to.
     */
    private void makeReady(TournamentEntity tournament, TournamentMatch match) {
        match.waitUntil(deadlineFor(tournament));
        matches.save(match);
        Map<Long, User> players = playersIn(match);
        if (sideGone(match, true, players) || sideGone(match, false, players)) {
            walkOver(tournament, match, players);
        } else {
            notifyMatchReady(tournament, match);
        }
    }

    /** How long a match of this bracket may wait, counted from now. */
    private Instant deadlineFor(TournamentEntity tournament) {
        AppProperties.Tournament waits = props.tournament();
        return Instant.now().plus(tournament.getKind() == TournamentEntity.Kind.GLOBAL
                ? waits.global().matchDeadline()
                : waits.matchDeadline());
    }

    // ------------------------------------------------- matches and seats nobody is going to take

    /**
     * Brackets {@link #settleOverdue} has something to do in: a match past its
     * deadline, or one that somebody without an account any more is part of.
     */
    public List<Long> bracketsToSettle() {
        return matches.findTournamentsToSettle(Instant.now());
    }

    /**
     * The same for the brackets still collecting players, where it is a seat
     * that is held by nobody, or the organizer who may have to start it.
     */
    public List<Long> bracketsWithDepartedSeats() {
        return Stream.concat(
                        participants.findOpenTournamentsWithDepartedSeats().stream(),
                        tournaments.findOpenOfDepartedOrganizers().stream())
                .distinct()
                .toList();
    }

    /** Every bracket still going on that this player has a seat in, or has yet to start among friends. */
    public List<Long> activeBracketsOf(long userId) {
        return Stream.concat(
                        participants.findActiveTournamentsOf(userId).stream(),
                        tournaments.findOpenOrganizedBy(userId).stream())
                .distinct()
                .toList();
    }

    /**
     * Does what nobody in this bracket is going to do.
     *
     * <p>A match past its deadline is decided without a duel: the side more of
     * whose members came for it goes on; if as many came on either side, none
     * included, the one rated higher does, and between equal ratings the earlier
     * seed. Nothing about the players themselves changes — no rating, no
     * statistics, no streak, no history — because nothing was played. A match
     * one of whose players is in the middle of a duel elsewhere is left for the
     * next time round: they are at the screen, and may well come when it ends.
     *
     * <p>A match with a deleted or banned account in it is not waited for. The
     * other side goes on at once, deadline or no deadline.
     *
     * <p>And before the bracket has started, a seat held for such an account is
     * given up — see {@link #releaseDepartedSeats} — or, when it is the account
     * the whole bracket waits for, the bracket is called off: see {@link
     * #isOrphaned}.
     *
     * <p>Everything is read again under this bracket's {@link #lock}, whatever
     * the caller had seen to make it ask. A player can press "Boshlash" in the
     * very second the deadline passes, and whichever of the two gets here first
     * settles it: the other finds a match that is being played, or one that has
     * been decided.
     */
    @Transactional
    public void settleOverdue(long tournamentId) {
        TournamentEntity tournament = lock(tournamentId);
        if (tournament.getStatus() == TournamentEntity.Status.OPEN) {
            if (isOrphaned(tournament)) {
                cancelInternal(tournament);
                log.info("Tournament {} cancelled: its organizer is gone", tournamentId);
            } else {
                releaseDepartedSeats(tournament);
            }
            return;
        }
        if (tournament.getStatus() != TournamentEntity.Status.IN_PROGRESS) return;

        boolean settled = false;
        Instant now = Instant.now();
        // One pass is enough: a match filled by one of these is a later one in
        // this order, with a deadline of its own ahead of it, and one with
        // nobody left on a side is decided as it is filled.
        for (TournamentMatch match : matches.findByTournamentIdOrderByRoundAscSlotAsc(tournamentId)) {
            if (match.getStatus() != TournamentMatch.Status.READY) continue;
            Map<Long, User> players = playersIn(match);
            boolean gone = sideGone(match, true, players) || sideGone(match, false, players);
            if (!gone && (now.isBefore(match.getReadyDeadline()) || membersOf(match).stream().anyMatch(live::isBusy))) {
                continue;
            }
            walkOver(tournament, match, players);
            settled = true;
        }
        if (settled) broadcastBracketUpdate(tournamentId);
    }

    /**
     * Whether an unstarted bracket has lost the only person who could start it.
     * That is one among friends — any admin can run another admin's — which will
     * not start by itself, and {@link #join} is the only thing that starts one
     * so: with a stranger who takes the last seat. A private bracket lets no
     * stranger in, nor does a team's. And a public one has a last seat to take
     * only until its invites have filled it: from then on it is waiting for its
     * organizer like the others. A seat that is about to be given up because its
     * own player is gone counts as free.
     */
    private boolean isOrphaned(TournamentEntity tournament) {
        if (tournament.getKind() != TournamentEntity.Kind.FRIEND
                || !isGone(users.findById(tournament.getCreatedByAdminId()).orElse(null))) {
            return false;
        }
        if (tournament.getVisibility() == TournamentEntity.Visibility.PRIVATE
                || tournament.getFormat() == TournamentEntity.Format.TEAM) {
            return true;
        }
        List<TournamentParticipant> accepted = acceptedSeats(tournament.getId());
        Map<Long, User> players = playersOf(accepted);
        return accepted.stream().filter(seat -> stillPlayable(seat, players)).count() >= tournament.getSize();
    }

    /**
     * Gives up the seats of an unstarted bracket that are held for an account
     * that is gone. In a {@code GLOBAL} one the ladder fills the place, as it
     * does for any other refusal. In one that somebody organizes the seat is
     * removed, so that they can offer it to somebody else — a team's along with
     * the teammate, who is told and can be invited again beside another player.
     */
    private void releaseDepartedSeats(TournamentEntity tournament) {
        List<TournamentParticipant> seats = participantsOf(tournament.getId());
        Map<Long, User> byUserId = playersOf(seats);
        boolean released = false;
        for (TournamentParticipant seat : seats) {
            List<Long> departed = membersOf(seat).stream().filter(id -> isGone(byUserId.get(id))).toList();
            if (departed.isEmpty()) continue;
            if (tournament.getKind() == TournamentEntity.Kind.GLOBAL) {
                for (long memberId : departed) {
                    if (seat.answerOf(memberId) == TournamentParticipant.Status.DECLINED) continue;
                    passOnGlobalSeat(tournament, seat, memberId);
                    released = true;
                }
            } else {
                participants.delete(seat);
                for (long memberId : membersOf(seat)) {
                    if (departed.contains(memberId)) continue;
                    tellRemoved(tournament, memberId, "Sherigingiz endi o'yinda yo'q — «" + tournament.getName()
                            + "» turniridagi joyingiz bo'shatildi");
                }
                released = true;
            }
        }
        if (released) notifyOrganizer(tournament.getId());
    }

    /** Tells somebody that a bracket which has not started no longer keeps a seat for them. */
    private void tellRemoved(TournamentEntity tournament, long memberId, String message) {
        sockets.send(memberId, "tournament.removed", Map.of(
                "tournamentId", tournament.getId(), "name", tournament.getName(), "message", message));
    }

    /** Whether there is still an account here to play from. */
    private static boolean isGone(User user) {
        return user == null || user.isDeleted() || user.isBanned();
    }

    /** Whether this side can no longer play at all, which for a team is as soon as one of its two cannot. */
    private static boolean sideGone(TournamentMatch match, boolean slotOne, Map<Long, User> players) {
        return membersOf(match).stream()
                .filter(id -> match.onSlotOne(id) == slotOne)
                .anyMatch(id -> isGone(players.get(id)));
    }

    /**
     * Decides a match without a duel, tells its players, and moves the winner
     * on. With neither side left to play it the same rule still names one: the
     * bracket needs somebody in the next round for the side waiting there to go
     * past, and it is only a final that ends with no winner.
     */
    private void walkOver(TournamentEntity tournament, TournamentMatch match, Map<Long, User> players) {
        boolean oneGone = sideGone(match, true, players);
        boolean twoGone = sideGone(match, false, players);
        boolean oneWins = oneGone == twoGone ? oneIsAhead(match, players) : twoGone;
        Long winnerUserId = oneWins ? match.getPlayerOneUserId() : match.getPlayerTwoUserId();
        if (oneGone && twoGone && match.getRound() == tournament.rounds()) winnerUserId = null;

        match.decideWithoutPlay(winnerUserId, Instant.now());
        matches.save(match);
        log.info(
                "Tournament {} match {} decided without a duel ({}): winner {}, arrivals {}:{}",
                tournament.getId(), match.getId(), walkoverReason(match, players), winnerUserId,
                match.arrivalsOnSlotOne(), match.arrivalsOnSlotTwo());
        // Before the winner's next match is announced: "you are through" has to
        // come ahead of "here is who you play".
        for (long memberId : membersOf(match)) {
            sockets.send(memberId, "tournament.match_walkover", walkoverView(tournament, match, memberId, players));
        }
        moveOn(match, winnerUserId);
    }

    /** Which side a match goes to when it is not played: more arrivals, then the higher rating, then the earlier seed. */
    private boolean oneIsAhead(TournamentMatch match, Map<Long, User> players) {
        int arrivals = Integer.compare(match.arrivalsOnSlotOne(), match.arrivalsOnSlotTwo());
        if (arrivals != 0) return arrivals > 0;
        int rating = Double.compare(ratingOfSide(match, true, players), ratingOfSide(match, false, players));
        if (rating != 0) return rating > 0;
        int seed = Integer.compare(
                seedOf(match.getTournamentId(), match.getPlayerOneUserId()),
                seedOf(match.getTournamentId(), match.getPlayerTwoUserId()));
        if (seed != 0) return seed < 0;
        return match.getPlayerOneUserId() < match.getPlayerTwoUserId();
    }

    private static double ratingOfSide(TournamentMatch match, boolean slotOne, Map<Long, User> players) {
        return membersOf(match).stream()
                .filter(id -> match.onSlotOne(id) == slotOne && players.containsKey(id))
                .mapToDouble(id -> players.get(id).getRating())
                .sum();
    }

    private int seedOf(long tournamentId, long userId) {
        return participants.findSeatOf(tournamentId, userId)
                .map(TournamentParticipant::getSeed)
                .orElse(Integer.MAX_VALUE);
    }

    // --------------------------------------------------------------------------- socket, reads

    /** Everyone this match is between: two players, or a {@code TEAM} bracket's four. */
    private static List<Long> membersOf(TournamentMatch match) {
        return Stream.of(
                        match.getPlayerOneUserId(),
                        match.getPlayerOnePartnerUserId(),
                        match.getPlayerTwoUserId(),
                        match.getPlayerTwoPartnerUserId())
                .filter(Objects::nonNull)
                .toList();
    }

    /** The accounts behind this match as they are now, deleted and banned ones among them. */
    private Map<Long, User> playersIn(TournamentMatch match) {
        return users.findAllById(membersOf(match)).stream().collect(Collectors.toMap(User::getId, user -> user));
    }

    private void notifyMatchReady(TournamentEntity tournament, TournamentMatch match) {
        if (!match.bothSlotsFilled()) return;
        List<Long> members = membersOf(match);
        Map<Long, UserDto> byId = userService.allByIds(members).stream()
                .collect(Collectors.toMap(User::getId, UserDto::of));
        for (long memberId : members) {
            sockets.send(memberId, "tournament.match_ready", matchPrompt(tournament, match, memberId, byId));
        }
    }

    private TournamentMatchPromptDto matchPrompt(TournamentEntity tournament, TournamentMatch match, long viewerId) {
        Map<Long, UserDto> byId = userService.allByIds(membersOf(match)).stream()
                .collect(Collectors.toMap(User::getId, UserDto::of));
        return matchPrompt(tournament, match, viewerId, byId);
    }

    /**
     * The prompt as one of the match's players sees it: their own side's other
     * member as {@code partner}, and the other side's two as {@code opponent}
     * and {@code opponentPartner}. In a {@code SOLO} bracket both partner
     * fields resolve to null and this is the two-person prompt it always was.
     */
    private TournamentMatchPromptDto matchPrompt(
            TournamentEntity tournament, TournamentMatch match, long viewerId, Map<Long, UserDto> byId) {
        boolean onSlotOne = match.onSlotOne(viewerId);
        Long partnerId = onSlotOne
                ? otherMember(match.getPlayerOneUserId(), match.getPlayerOnePartnerUserId(), viewerId)
                : otherMember(match.getPlayerTwoUserId(), match.getPlayerTwoPartnerUserId(), viewerId);
        Long opponentId = onSlotOne ? match.getPlayerTwoUserId() : match.getPlayerOneUserId();
        Long opponentPartnerId =
                onSlotOne ? match.getPlayerTwoPartnerUserId() : match.getPlayerOnePartnerUserId();
        return new TournamentMatchPromptDto(
                match.getId(),
                tournament.getId(),
                tournament.getName(),
                match.getRound(),
                tournament.rounds(),
                dtoOf(byId, opponentId),
                tournament.getFormat().name().toLowerCase(),
                dtoOf(byId, partnerId),
                dtoOf(byId, opponentPartnerId),
                match.getReadyDeadline(),
                match.isWalkover());
    }

    /** A match that was decided without a duel, as {@code viewerId} — who was to play it — is told about it. */
    private TournamentWalkoverDto walkoverView(
            TournamentEntity tournament, TournamentMatch match, long viewerId, Map<Long, User> players) {
        Map<Long, UserDto> byId = players.values().stream()
                .filter(user -> !user.isDeleted())
                .collect(Collectors.toMap(User::getId, UserDto::of));
        Long winnerUserId = match.getWinnerUserId();
        return TournamentWalkoverDto.of(
                matchPrompt(tournament, match, viewerId, byId),
                winnerUserId,
                winnerUserId != null && match.onSlotOne(winnerUserId) == match.onSlotOne(viewerId),
                walkoverReason(match, players));
    }

    /** What decided a match that was not played — one of the reasons {@link TournamentWalkoverDto} lists. */
    private static String walkoverReason(TournamentMatch match, Map<Long, User> players) {
        Long winnerUserId = match.getWinnerUserId();
        if (winnerUserId == null || sideGone(match, !match.onSlotOne(winnerUserId), players)) {
            return TournamentWalkoverDto.UNAVAILABLE;
        }
        return match.arrivalsOnSlotOne() == match.arrivalsOnSlotTwo()
                ? TournamentWalkoverDto.RATING
                : TournamentWalkoverDto.NO_SHOW;
    }

    /** Whichever of a slot's two members is not {@code viewerId} — null in a {@code SOLO} bracket, where there is only one. */
    private static Long otherMember(Long primaryUserId, Long partnerUserId, long viewerId) {
        return primaryUserId != null && primaryUserId == viewerId ? partnerUserId : primaryUserId;
    }

    private static UserDto dtoOf(Map<Long, UserDto> byId, Long userId) {
        return userId == null ? null : byId.get(userId);
    }

    /**
     * Tells every accepted participant and the human organizer that the
     * bracket moved, so an open bracket or setup screen updates itself instead
     * of waiting for the player to leave and come back. The frame carries only
     * the id — the client already knows how to fetch the detail behind it over
     * REST. Other spectators still reopen the screen to see changes, the same
     * "no push once the socket has closed" limit every other realtime frame
     * in this server has.
     */
    private void broadcastBracketUpdate(long tournamentId) {
        Map<String, Object> payload = Map.of("tournamentId", tournamentId);
        Set<Long> recipients = new HashSet<>();
        for (TournamentParticipant participant : acceptedSeats(tournamentId)) {
            recipients.addAll(membersOf(participant));
        }
        tournaments.findById(tournamentId)
                .map(TournamentEntity::getCreatedByAdminId)
                .ifPresent(recipients::add);
        for (long recipientId : recipients) sockets.send(recipientId, "tournament.bracket_update", payload);
    }

    /** Keeps a human organizer's setup screen in sync with roster changes. */
    private void notifyOrganizer(long tournamentId) {
        tournaments.findById(tournamentId)
                .map(TournamentEntity::getCreatedByAdminId)
                .ifPresent(organizerId -> sockets.send(
                        organizerId,
                        "tournament.bracket_update",
                        Map.of("tournamentId", tournamentId)));
    }

    /** The invite as {@code recipientId} — either half of a team's seat — sees it: their own answer, and whoever they would be playing alongside. */
    private TournamentInviteDto inviteView(
            TournamentEntity tournament, TournamentParticipant participant, long recipientId) {
        Long teammateId = otherMember(participant.getUserId(), participant.getPartnerUserId(), recipientId);
        UserDto teammate = teammateId == null
                ? null
                : userService.allByIds(Set.of(teammateId)).stream().findFirst().map(UserDto::of).orElse(null);
        return new TournamentInviteDto(
                tournament.getId(), tournament.getName(), tournament.getSize(),
                participant.answerOf(recipientId).name().toLowerCase(), organizerOf(tournament),
                tournament.getFormat().name().toLowerCase(), teammate,
                tournament.getKind().name().toLowerCase());
    }

    /** Null if the organizer's account has since been deleted, or if there never was one — see {@link UserService#allByIds}. */
    private UserDto organizerOf(TournamentEntity tournament) {
        if (tournament.getCreatedByAdminId() == null) return null;
        return userService.allByIds(Set.of(tournament.getCreatedByAdminId())).stream()
                .findFirst()
                .map(UserDto::of)
                .orElse(null);
    }

    /**
     * Everything a reconnecting socket owes this player: invites nobody has
     * answered yet, matches that were decided without them, and matches ready to
     * start. There is no push notification for a player who was never connected
     * to receive one — see the README's "Hali yo'q" — so this is what stands in
     * for it the moment they come back.
     *
     * @param since when they were last here. A match decided before that they
     *     were told of then, and one from longer ago than {@link #WALKOVER_NEWS}
     *     is not news to anybody. Null for an account that has never been here.
     */
    public void sendPendingNoticesTo(long userId, Instant since) {
        for (TournamentParticipant invite : participants.findPendingInvitesFor(userId)) {
            TournamentEntity tournament = tournaments.findById(invite.getTournamentId()).orElse(null);
            if (tournament == null || tournament.getStatus() != TournamentEntity.Status.OPEN) continue;
            sockets.send(userId, "tournament.invite", inviteView(tournament, invite, userId));
        }
        if (since != null) {
            Instant oldest = Instant.now().minus(WALKOVER_NEWS);
            for (TournamentMatch match : matches.findWalkoversOf(userId, since.isAfter(oldest) ? since : oldest)) {
                TournamentEntity tournament = tournaments.findById(match.getTournamentId()).orElse(null);
                if (tournament == null) continue;
                sockets.send(
                        userId,
                        "tournament.match_walkover",
                        walkoverView(tournament, match, userId, playersIn(match)));
            }
        }
        for (TournamentMatch match : matches.findReadyFor(userId)) {
            TournamentEntity tournament = tournaments.findById(match.getTournamentId()).orElse(null);
            if (tournament == null) continue;
            sockets.send(userId, "tournament.match_ready", matchPrompt(tournament, match, userId));
        }
    }

    /** Every tournament this player has ever been invited to that is still open, and every match ready for them. */
    public Mine mine(long userId) {
        List<TournamentInviteDto> invites = new ArrayList<>();
        for (TournamentParticipant invite : participants.findPendingInvitesFor(userId)) {
            TournamentEntity tournament = tournaments.findById(invite.getTournamentId()).orElse(null);
            if (tournament == null || tournament.getStatus() != TournamentEntity.Status.OPEN) continue;
            invites.add(inviteView(tournament, invite, userId));
        }
        List<TournamentMatchPromptDto> ready = new ArrayList<>();
        for (TournamentMatch match : matches.findReadyFor(userId)) {
            TournamentEntity tournament = tournaments.findById(match.getTournamentId()).orElse(null);
            if (tournament == null) continue;
            ready.add(matchPrompt(tournament, match, userId));
        }
        return new Mine(invites, ready);
    }

    public record Mine(List<TournamentInviteDto> invites, List<TournamentMatchPromptDto> readyMatches) {}

    /**
     * What is being played that this player may see — the opt-in spectator entry
     * point. Bounded to the most recent handful.
     */
    public List<TournamentSummaryDto> active(long viewerId) {
        return tournaments.findActive(viewerId, users.isAdmin(viewerId), PageRequest.of(0, ACTIVE_LIMIT)).stream()
                .map(this::summaryOf)
                .toList();
    }

    /**
     * The browse screen's discoverable list — see {@link
     * TournamentRepository#findBrowsable} for exactly which tournaments that
     * is.
     */
    public List<TournamentSummaryDto> browse(long viewerId, int page, int size) {
        PageRequest pageRequest = Pages.of(page, size, MAX_BROWSE_PAGE_SIZE, Sort.unsorted());
        return tournaments.findBrowsable(viewerId, users.isAdmin(viewerId), pageRequest).stream()
                .map(this::summaryOf)
                .toList();
    }

    /** The row every write below hands back — including the accepted headcount a "12/32" reads off of. */
    public TournamentSummaryDto summaryOf(TournamentEntity tournament) {
        int acceptedCount = acceptedSeats(tournament.getId()).size();
        return new TournamentSummaryDto(
                tournament.getId(),
                tournament.getName(),
                tournament.getSize(),
                tournament.getStatus().name().toLowerCase(),
                tournament.getVisibility().name().toLowerCase(),
                tournament.getKind().name().toLowerCase(),
                acceptedCount,
                tournament.getMinRating(),
                tournament.getFormat().name().toLowerCase());
    }

    /**
     * The full bracket, for whoever may see it. A public or a Global one is
     * meant to be watched and open to any signed-in player, not only to those
     * who play in it; for a private one see {@link #requireVisible}.
     */
    public TournamentDetailDto detail(long tournamentId, long viewerId) {
        return detailOf(requireVisible(tournaments.findById(tournamentId), tournamentId, viewerId));
    }

    /** The same with nobody to ask about: for the admin panel, whose routes have asked already. */
    public TournamentDetailDto detail(long tournamentId) {
        return detailOf(require(tournamentId));
    }

    private TournamentDetailDto detailOf(TournamentEntity tournament) {
        long tournamentId = tournament.getId();
        List<TournamentMatch> all = matches.findByTournamentIdOrderByRoundAscSlotAsc(tournamentId);

        Set<Long> ids = new HashSet<>();
        if (tournament.getCreatedByAdminId() != null) ids.add(tournament.getCreatedByAdminId());
        for (TournamentMatch match : all) {
            ids.addAll(membersOf(match));
        }
        Map<Long, UserDto> byId =
                userService.allByIds(ids).stream().collect(Collectors.toMap(User::getId, UserDto::of));

        Map<Integer, List<TournamentDetailDto.MatchView>> byRound = new TreeMap<>();
        for (TournamentMatch match : all) {
            TournamentDetailDto.MatchView view = new TournamentDetailDto.MatchView(
                    match.getSlot(),
                    match.getId(),
                    dtoOf(byId, match.getPlayerOneUserId()),
                    dtoOf(byId, match.getPlayerTwoUserId()),
                    match.getWinnerUserId(),
                    match.getStatus().name().toLowerCase(),
                    dtoOf(byId, match.getPlayerOnePartnerUserId()),
                    dtoOf(byId, match.getPlayerTwoPartnerUserId()),
                    match.getReadyDeadline(),
                    match.isWalkover());
            byRound.computeIfAbsent(match.getRound(), r -> new ArrayList<>()).add(view);
        }
        List<TournamentDetailDto.RoundView> rounds = byRound.entrySet().stream()
                .map(e -> new TournamentDetailDto.RoundView(e.getKey(), e.getValue()))
                .toList();

        UserDto champion = dtoOf(byId, tournament.getChampionUserId());
        UserDto championPartner = dtoOf(byId, championPartnerIdOf(tournament, all));
        UserDto organizer = dtoOf(byId, tournament.getCreatedByAdminId());

        return new TournamentDetailDto(
                tournament.getId(),
                tournament.getName(),
                tournament.getSize(),
                tournament.getStatus().name().toLowerCase(),
                tournament.rounds(),
                rounds,
                champion,
                organizer,
                tournament.getVisibility().name().toLowerCase(),
                tournament.getKind().name().toLowerCase(),
                tournament.getMinRating(),
                tournament.getFormat().name().toLowerCase(),
                championPartner);
    }

    /**
     * The champion's teammate, read off the final rather than stored: the
     * bracket already records both members of the slot that won it, and there
     * is no second champion column that could disagree with them. Null unless
     * a {@code TEAM} tournament has been decided.
     */
    private static Long championPartnerIdOf(TournamentEntity tournament, List<TournamentMatch> all) {
        Long championUserId = tournament.getChampionUserId();
        if (championUserId == null) return null;
        for (TournamentMatch match : all) {
            if (match.getRound() != tournament.rounds()) continue;
            return match.onSlotOne(championUserId)
                    ? match.getPlayerOnePartnerUserId()
                    : match.getPlayerTwoPartnerUserId();
        }
        return null;
    }

    /**
     * Every seat and how it was answered, for the organizer's own setup screen.
     */
    public List<TournamentParticipantDto> participantViews(long tournamentId, long viewerId) {
        requireOrganizer(tournaments.findById(tournamentId), tournamentId, viewerId);
        return participantViewsInternal(tournamentId);
    }

    /** Package-private read helper for trusted callers and tournament service tests. */
    List<TournamentParticipantDto> participantViews(long tournamentId) {
        require(tournamentId);
        return participantViewsInternal(tournamentId);
    }

    private List<TournamentParticipantDto> participantViewsInternal(long tournamentId) {
        List<TournamentParticipant> rows = participantsOf(tournamentId);
        Map<Long, UserDto> byId = userService
                .allByIds(rows.stream().flatMap(p -> membersOf(p).stream()).collect(Collectors.toSet()))
                .stream()
                .collect(Collectors.toMap(User::getId, UserDto::of));
        return rows.stream()
                .map(p -> new TournamentParticipantDto(
                        p.getUserId(),
                        byId.get(p.getUserId()),
                        p.getStatus().name().toLowerCase(),
                        p.getSeed(),
                        p.getPartnerUserId(),
                        dtoOf(byId, p.getPartnerUserId()),
                        p.getPartnerStatus() == null ? null : p.getPartnerStatus().name().toLowerCase()))
                .toList();
    }
}
