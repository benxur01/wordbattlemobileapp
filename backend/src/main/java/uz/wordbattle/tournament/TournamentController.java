package uz.wordbattle.tournament;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotNull;
import java.util.List;
import org.springframework.web.bind.annotation.*;
import uz.wordbattle.auth.AuthPrincipal;
import uz.wordbattle.auth.CurrentUser;

/**
 * The participant-facing side of a tournament: discovering one exists,
 * reading its bracket, answering an invite, joining a public one outright, and
 * — since {@code TournamentService#createByUser} — organizing one of your own
 * among friends instead of waiting for an admin to run one.
 *
 * <p>The bracket of a public or a Global tournament — {@link #detail} — is open
 * to any signed-in player rather than only its participants: it is meant to be
 * watched by whoever wants to look, opt-in and never forced on anyone. A private
 * one is there for its own people alone, and on every route here anybody else
 * gets the answer of an id that does not exist: see {@code
 * TournamentService#requireVisible}.
 */
@RestController
@RequestMapping("/api/tournaments")
public class TournamentController {

    private static final int DEFAULT_BROWSE_PAGE_SIZE = 20;

    private final TournamentService tournaments;

    public TournamentController(TournamentService tournaments) {
        this.tournaments = tournaments;
    }

    /** The browse screen's discoverable list — see {@code TournamentService#browse} for what it does and does not show. */
    @GetMapping
    public List<TournamentSummaryDto> browse(
            @CurrentUser AuthPrincipal principal,
            @RequestParam(value = "page", defaultValue = "0") int page,
            @RequestParam(value = "size", defaultValue = "" + DEFAULT_BROWSE_PAGE_SIZE) int size) {
        return tournaments.browse(principal.userId(), page, size);
    }

    /** The lobby's spectator discovery card: every tournament being played that this player may see. */
    @GetMapping("/active")
    public List<TournamentSummaryDto> active(@CurrentUser AuthPrincipal principal) {
        return tournaments.active(principal.userId());
    }

    /** The whole bracket — see the class note on who may read this. */
    @GetMapping("/{id}")
    public TournamentDetailDto detail(@CurrentUser AuthPrincipal principal, @PathVariable("id") long id) {
        return tournaments.detail(id, principal.userId());
    }

    /** Invites nobody has answered yet, and matches ready to start — the REST fallback to the live socket push. */
    @GetMapping("/mine")
    public TournamentService.Mine mine(@CurrentUser AuthPrincipal principal) {
        return tournaments.mine(principal.userId());
    }

    @PostMapping("/{id}/accept")
    public void accept(@CurrentUser AuthPrincipal principal, @PathVariable("id") long id) {
        tournaments.accept(principal.userId(), id);
    }

    @PostMapping("/{id}/decline")
    public void decline(@CurrentUser AuthPrincipal principal, @PathVariable("id") long id) {
        tournaments.decline(principal.userId(), id);
    }

    /** A stranger's own way into a public or global tournament — see {@code TournamentService#join}. */
    @PostMapping("/{id}/join")
    public TournamentSummaryDto join(@CurrentUser AuthPrincipal principal, @PathVariable("id") long id) {
        return tournaments.summaryOf(tournaments.join(principal.userId(), id));
    }

    // ----------------------------------------------------- self-service: organize among friends

    /**
     * {@code visibility} is {@code "private"} (the default, absent or blank) or
     * {@code "public"} — see {@code TournamentService#parseVisibility} — and
     * {@code format} is {@code "solo"} (the same default) or {@code "team"} for
     * a 2v2 bracket, where {@code size} counts teams rather than players.
     */
    public record CreateRequest(String name, int size, String visibility, String format) {}

    public record InviteRequest(@NotNull(message = "Foydalanuvchi ko'rsatilmagan") Long userId) {}

    /** {@code userId} is the team's primary member and {@code partnerUserId} the teammate — see {@code TournamentService#inviteTeamByUser}. */
    public record InviteTeamRequest(
            @NotNull(message = "Foydalanuvchi ko'rsatilmagan") Long userId,
            @NotNull(message = "Foydalanuvchi ko'rsatilmagan") Long partnerUserId) {}

    /** {@code userId} is whoever holds the seat — in a team's, either of the two. */
    public record RemoveRequest(@NotNull(message = "Foydalanuvchi ko'rsatilmagan") Long userId) {}

    /** The friends screen's "Turnir tashkil qilish" — any signed-in player, no admin role needed. */
    @PostMapping
    public TournamentSummaryDto create(@CurrentUser AuthPrincipal principal, @RequestBody CreateRequest request) {
        TournamentEntity.Visibility visibility = tournaments.parseVisibility(request.visibility());
        TournamentEntity.Format format = tournaments.parseFormat(request.format());
        TournamentEntity created = tournaments.createByUser(
                principal.userId(), request.name(), request.size(), visibility, format);
        return tournaments.summaryOf(created);
    }

    /** Every invited player and how they answered — the organizer's own setup screen. */
    @GetMapping("/{id}/participants")
    public List<TournamentParticipantDto> participants(
            @CurrentUser AuthPrincipal principal, @PathVariable("id") long id) {
        return tournaments.participantViews(id, principal.userId());
    }

    /** Restricted to the organizer's own friends — see {@code TournamentService#inviteByUser}. */
    @PostMapping("/{id}/invite")
    public void invite(
            @CurrentUser AuthPrincipal principal,
            @PathVariable("id") long id,
            @Valid @RequestBody InviteRequest request) {
        tournaments.inviteByUser(principal.userId(), id, request.userId());
    }

    /** The same for a {@code team} tournament, whose seats take two — and where the organizer must be a friend of both. */
    @PostMapping("/{id}/invite-team")
    public void inviteTeam(
            @CurrentUser AuthPrincipal principal,
            @PathVariable("id") long id,
            @Valid @RequestBody InviteTeamRequest request) {
        tournaments.inviteTeamByUser(principal.userId(), id, request.userId(), request.partnerUserId());
    }

    /** Takes a seat back before the start, a team's whole — see {@code TournamentService#removeByUser}. */
    @PostMapping("/{id}/remove")
    public void remove(
            @CurrentUser AuthPrincipal principal,
            @PathVariable("id") long id,
            @Valid @RequestBody RemoveRequest request) {
        tournaments.removeByUser(principal.userId(), id, request.userId());
    }

    @PostMapping("/{id}/start")
    public TournamentSummaryDto start(@CurrentUser AuthPrincipal principal, @PathVariable("id") long id) {
        return tournaments.summaryOf(tournaments.startByUser(principal.userId(), id));
    }

    @PostMapping("/{id}/cancel")
    public TournamentSummaryDto cancel(@CurrentUser AuthPrincipal principal, @PathVariable("id") long id) {
        return tournaments.summaryOf(tournaments.cancelByUser(principal.userId(), id));
    }
}
