package uz.wordbattle.ws;

import com.fasterxml.jackson.annotation.JsonInclude;
import java.time.Instant;
import java.util.List;
import uz.wordbattle.user.UserDto;

/**
 * What a player is in the middle of, as the server has it: the part of {@code
 * hello} an app that has been away puts itself right by.
 *
 * <p>Duels, teams and queues are kept in memory. They are gone after a restart,
 * and a team is gone as soon as one of its two loses their connection. The app
 * keeps a picture of its own of all of them, and is told only of changes to
 * them: when there was nobody left to announce one, it went on showing the board
 * of a duel, or the partner of a team, that had long stopped existing.
 *
 * <p>So what is not there is said as plainly as what is. Every field is always
 * written, and null means there is no such thing — unlike everywhere else in
 * the protocol, where a null is left out.
 *
 * @param duelId the 1v1 duel they are in; {@code duel.update} follows with its board
 * @param teamDuelId the 2v2 one, likewise with {@code team_duel.update}
 * @param queue their search for a 1v1 opponent
 * @param missedResult that they are in no duel, but the result of the last one
 *     has not reached them and is about to
 */
@JsonInclude(JsonInclude.Include.ALWAYS)
record LiveState(String duelId, String teamDuelId, Team team, Queue queue, boolean missedResult) {

    static final String FORMED = "formed";
    static final String QUEUED = "queued";
    static final String PLAYING = "playing";

    /**
     * @param members both of them, whoever invited the other first
     * @param state {@link #FORMED}, {@link #QUEUED} or {@link #PLAYING}
     * @param queuedSince since when the team has been looking for another; null unless it is
     */
    @JsonInclude(JsonInclude.Include.ALWAYS)
    record Team(long teamId, List<UserDto> members, String state, Instant queuedSince) {}

    record Queue(Instant since) {}
}
