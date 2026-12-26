package uz.wordbattle.tournament;

import jakarta.persistence.*;
import java.time.Instant;
import org.hibernate.annotations.ColumnDefault;

/**
 * One slot of one round of a bracket. Every match of every round is created up
 * front when the tournament starts — see {@link TournamentService#start} —
 * so the whole shape of the bracket is known immediately; only the player
 * slots of rounds after the first start out empty.
 *
 * <p>A {@code TEAM} tournament's match carries a second id per slot —
 * {@link #playerOnePartnerUserId} and {@link #playerTwoPartnerUserId} — beside
 * the primary member every bracket mechanism here already keys on. They are
 * null throughout a {@code SOLO} bracket, and read only where a team differs
 * from a player: starting the 2v2 duel, and telling all four people about it.
 *
 * <p>A match waits for its players only so long. {@link #readyDeadline} is when
 * that ends, the four {@code ...CameAt} columns say who of them turned up
 * before it, and {@link #walkover} marks a match that was decided from those
 * instead of from a duel — see {@link TournamentService#settleOverdue}.
 */
@Entity
@Table(name = "tournament_matches")
public class TournamentMatch {

    public enum Status {
        /** Waiting for one or both players to be decided by an earlier round. */
        PENDING,
        /** Both players are known; nobody has started the duel yet. */
        READY,
        /** The tagged duel is under way. */
        LIVE,
        /**
         * Decided, by a duel or without one, and {@link #winnerUserId} is set —
         * but for a final neither side of which is left to win it.
         */
        DONE
    }

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(name = "tournament_id", nullable = false)
    private Long tournamentId;

    /** 1-based: round 1 is the first round, the highest round number is the final. */
    @Column(name = "round", nullable = false)
    private int round;

    /** 0-based position within the round. */
    @Column(name = "slot", nullable = false)
    private int slot;

    @Column(name = "player_one_user_id")
    private Long playerOneUserId;

    /** Team one's second member — set only in a {@code TEAM} tournament. */
    @Column(name = "player_one_partner_user_id")
    private Long playerOnePartnerUserId;

    @Column(name = "player_two_user_id")
    private Long playerTwoUserId;

    /** Team two's second member — set only in a {@code TEAM} tournament. */
    @Column(name = "player_two_partner_user_id")
    private Long playerTwoPartnerUserId;

    @Column(name = "winner_user_id")
    private Long winnerUserId;

    /** The settled 1v1 duel this match was played as, once there is one. Never set for a {@code TEAM} match. */
    @Column(name = "match_id")
    private Long matchId;

    /** {@link #matchId}'s counterpart for a {@code TEAM} match: the settled 2v2 duel behind it. */
    @Column(name = "team_match_id")
    private Long teamMatchId;

    @Enumerated(EnumType.STRING)
    @Column(name = "status", nullable = false, length = 16)
    private Status status;

    /** Until when this match waits to be played. Set while it is {@code READY} and null otherwise. */
    @Column(name = "ready_deadline")
    private Instant readyDeadline;

    /**
     * When each of the players first came to play this match — asked for it to
     * start, or was in its duel. Null for one who has not. They outlive a
     * return to {@code READY}: a restart in the middle of a duel does not undo
     * anybody's having been there.
     */
    @Column(name = "player_one_came_at")
    private Instant playerOneCameAt;

    @Column(name = "player_one_partner_came_at")
    private Instant playerOnePartnerCameAt;

    @Column(name = "player_two_came_at")
    private Instant playerTwoCameAt;

    @Column(name = "player_two_partner_came_at")
    private Instant playerTwoPartnerCameAt;

    /** When the winner was settled, however they were. */
    @Column(name = "decided_at")
    private Instant decidedAt;

    /** Decided without a duel: nobody's rating, statistics or history moved for it. */
    @ColumnDefault("false")
    @Column(name = "walkover", nullable = false)
    private boolean walkover;

    protected TournamentMatch() {}

    public TournamentMatch(Long tournamentId, int round, int slot) {
        this.tournamentId = tournamentId;
        this.round = round;
        this.slot = slot;
        this.status = Status.PENDING;
    }

    public Long getId() { return id; }
    public Long getTournamentId() { return tournamentId; }
    public int getRound() { return round; }
    public int getSlot() { return slot; }
    public Long getPlayerOneUserId() { return playerOneUserId; }
    public void setPlayerOneUserId(Long playerOneUserId) { this.playerOneUserId = playerOneUserId; }
    public Long getPlayerOnePartnerUserId() { return playerOnePartnerUserId; }
    public void setPlayerOnePartnerUserId(Long playerOnePartnerUserId) { this.playerOnePartnerUserId = playerOnePartnerUserId; }
    public Long getPlayerTwoUserId() { return playerTwoUserId; }
    public void setPlayerTwoUserId(Long playerTwoUserId) { this.playerTwoUserId = playerTwoUserId; }
    public Long getPlayerTwoPartnerUserId() { return playerTwoPartnerUserId; }
    public void setPlayerTwoPartnerUserId(Long playerTwoPartnerUserId) { this.playerTwoPartnerUserId = playerTwoPartnerUserId; }
    public Long getWinnerUserId() { return winnerUserId; }
    public Long getMatchId() { return matchId; }
    public void setMatchId(Long matchId) { this.matchId = matchId; }
    public Long getTeamMatchId() { return teamMatchId; }
    public void setTeamMatchId(Long teamMatchId) { this.teamMatchId = teamMatchId; }
    public Status getStatus() { return status; }
    public Instant getReadyDeadline() { return readyDeadline; }
    public Instant getDecidedAt() { return decidedAt; }
    public boolean isWalkover() { return walkover; }

    /** Theirs to play from now until {@code deadline}. Whoever has come for it already still has. */
    public void waitUntil(Instant deadline) {
        this.status = Status.READY;
        this.readyDeadline = deadline;
    }

    /** Takes note that {@code memberId} came for this match. Their first time is the one that is kept. */
    public void cameFor(long memberId, Instant at) {
        if (isPlayer(playerOneUserId, memberId)) {
            if (playerOneCameAt == null) this.playerOneCameAt = at;
        } else if (isPlayer(playerOnePartnerUserId, memberId)) {
            if (playerOnePartnerCameAt == null) this.playerOnePartnerCameAt = at;
        } else if (isPlayer(playerTwoUserId, memberId)) {
            if (playerTwoCameAt == null) this.playerTwoCameAt = at;
        } else if (isPlayer(playerTwoPartnerUserId, memberId)) {
            if (playerTwoPartnerCameAt == null) this.playerTwoPartnerCameAt = at;
        }
    }

    /** How many of one side's members have come for this match. */
    public int arrivalsOnSlotOne() {
        return (playerOneCameAt == null ? 0 : 1) + (playerOnePartnerCameAt == null ? 0 : 1);
    }

    public int arrivalsOnSlotTwo() {
        return (playerTwoCameAt == null ? 0 : 1) + (playerTwoPartnerCameAt == null ? 0 : 1);
    }

    /** Its duel is under way, and everybody in it was there to be put in it. */
    public void beginPlay(Instant at) {
        if (playerOneUserId != null) cameFor(playerOneUserId, at);
        if (playerOnePartnerUserId != null) cameFor(playerOnePartnerUserId, at);
        if (playerTwoUserId != null) cameFor(playerTwoUserId, at);
        if (playerTwoPartnerUserId != null) cameFor(playerTwoPartnerUserId, at);
        this.status = Status.LIVE;
        this.readyDeadline = null;
    }

    /** Won by the side {@code winnerUserId} leads. */
    public void decide(Long winnerUserId, Instant at) {
        this.winnerUserId = winnerUserId;
        this.status = Status.DONE;
        this.readyDeadline = null;
        this.decidedAt = at;
    }

    /** {@link #decide}, for a match nobody had to play — or, with a null winner, that nobody was left to win. */
    public void decideWithoutPlay(Long winnerUserId, Instant at) {
        decide(winnerUserId, at);
        this.walkover = true;
    }

    public boolean bothSlotsFilled() {
        return playerOneUserId != null && playerTwoUserId != null;
    }

    public boolean hasPlayer(long userId) {
        return onSlotOne(userId)
                || isPlayer(playerTwoUserId, userId)
                || isPlayer(playerTwoPartnerUserId, userId);
    }

    /** Whether {@code userId} plays this match on the first slot's side — their own team, or their own self in a {@code SOLO} bracket. */
    public boolean onSlotOne(long userId) {
        return isPlayer(playerOneUserId, userId) || isPlayer(playerOnePartnerUserId, userId);
    }

    private static boolean isPlayer(Long seated, long userId) {
        return seated != null && seated == userId;
    }
}
