package uz.wordbattle.match;

import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Random;
import java.util.concurrent.ThreadLocalRandom;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import jakarta.annotation.PreDestroy;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.context.annotation.Lazy;
import org.springframework.dao.ConcurrencyFailureException;
import org.springframework.stereotype.Service;
import uz.wordbattle.config.AppProperties;
import uz.wordbattle.dictionary.DictionaryService;
import uz.wordbattle.friend.FriendService;
import uz.wordbattle.friend.PresenceService;
import uz.wordbattle.match.MatchEntity.EndReason;
import uz.wordbattle.match.TeamDuelMessages.TeamChainEntry;
import uz.wordbattle.match.TeamDuelMessages.TeamSpectateChainEntry;
import uz.wordbattle.moderation.BlockService;
import uz.wordbattle.moderation.PaceService;
import uz.wordbattle.moderation.OffensiveLanguage;
import uz.wordbattle.protection.CleanText;
import uz.wordbattle.tournament.TournamentService;
import uz.wordbattle.user.User;
import uz.wordbattle.user.UserDto;
import uz.wordbattle.user.UserService;
import uz.wordbattle.ws.SocketRegistry;

/**
 * Runs live 2v2 duels — the four-participant counterpart to {@link DuelService},
 * built the same way but never sharing a registry or a scheduler with it:
 * nothing in this class can change how a 1v1 duel behaves once it is running.
 * What the two do share is {@link LiveDuels}, the door both kinds of duel come
 * in by, because a player can only be on one board at a time whichever kind it
 * is.
 *
 * <p>Turn order is the fixed rotation {@link TeamDuelSession} carries —
 * team-A-member-one, team-B-member-one, team-A-member-two, team-B-member-two —
 * and whichever of the two teams a losing turn belongs to is the team that
 * loses the whole duel, not just the one player who timed out, ran out of
 * moves or quit. There is no bot opponent for this mode and therefore no
 * bot-fallback path: {@link TeamMatchmakingService} only ever pairs two real
 * teams, and this class is never asked to start a duel any other way.
 */
@Service
public class TeamDuelService {

    private static final Logger log = LoggerFactory.getLogger(TeamDuelService.class);

    /** Same opening words {@link DuelService} seeds a chain with. */
    private static final List<String> SEED_WORDS =
            List.of("battle", "silver", "planet", "candle", "forest", "market", "window", "garden");

    /**
     * How long the result of a duel that ended while a player was away is kept
     * for their return — see {@link DuelService}'s field of the same name for
     * why this window and not a shorter or longer one.
     */
    private static final Duration MISSED_FINISH_TTL = Duration.ofMinutes(2);

    private record MissedFinish(TeamDuelMessages.TeamFinished frame, Instant at) {}

    /** The four players' profiles as they stood when the duel started. */
    private record Roster(UserDto teamAOne, UserDto teamATwo, UserDto teamBOne, UserDto teamBTwo) {}

    /** Same retry budget {@link DuelService#recordResult} gives a settlement the database refused. */
    private static final int SETTLE_ATTEMPTS = 8;

    private static final long SETTLEMENT_WAIT_SECONDS = 5;

    private final Map<String, TeamDuelSession> duels = new ConcurrentHashMap<>();
    private final Map<String, Roster> duelPlayers = new ConcurrentHashMap<>();
    private final Map<Long, String> teamDuelByPlayer = new ConcurrentHashMap<>();
    private final Map<Long, ScheduledFuture<?>> pendingForfeits = new ConcurrentHashMap<>();
    private final Map<Long, MissedFinish> missedFinishes = new ConcurrentHashMap<>();

    /** Whose result is still being written down or sent — see {@code DuelService.resultsUnderWay}. */
    private final Map<Long, String> resultsUnderWay = new ConcurrentHashMap<>();

    /**
     * Which team duels were started as a tournament match, keyed by duel id —
     * {@code DuelService}'s map of the same name, for the same single reader:
     * {@link #settle} tells {@link TournamentService} to advance the bracket,
     * and an ordinary 2v2 duel never has to know this exists.
     */
    private final Map<String, Long> tournamentMatchByDuel = new ConcurrentHashMap<>();

    /**
     * Who is watching each live team duel, keyed by duel id — and the reverse
     * lookup, so a spectator's own disconnect can find their entry without a
     * scan. The 2v2 copy of {@code DuelService}'s two maps of the same names,
     * and just as separate from the player registries above: neither is touched
     * by {@link #start} or {@link #deregister}.
     */
    private final Map<String, Set<Long>> spectatorsByDuelId = new ConcurrentHashMap<>();

    private final Map<Long, String> spectatingDuelByUser = new ConcurrentHashMap<>();

    /**
     * A pool of its own rather than {@code DuelService}'s: a burst of 2v2
     * settlements must not delay a 1v1 turn timer, or the other way round, and
     * the two engines otherwise share nothing that would make borrowing one
     * pool for both worthwhile.
     */
    private final ScheduledExecutorService scheduler = Executors.newScheduledThreadPool(
            Math.max(2, Runtime.getRuntime().availableProcessors() / 2), runnable -> {
                Thread thread = new Thread(runnable, "team-duel-timer");
                thread.setDaemon(true);
                return thread;
            });
    private final Random random = new Random();

    private final AppProperties props;
    private final DictionaryService dictionary;
    private final SocketRegistry sockets;
    private final UserService users;
    private final PresenceService presence;
    private final TeamMatchResultService results;
    private final FriendService friends;
    private final LiveDuels live;
    private final TournamentService tournaments;
    private final BlockService blocks;
    private final RatedDuels ratedDuels;
    private final PaceService pace;

    /**
     * {@code tournaments} is {@code @Lazy} for exactly the reason {@code
     * DuelService}'s field of the same name is: {@link TournamentService}
     * starts a {@code TEAM} tournament's match through this class, so a
     * straight constructor cycle between the two beans would refuse to come up
     * at all. The proxy defers resolving the real bean until {@link #settle}
     * first reaches for it, by which time both are fully constructed.
     */
    public TeamDuelService(
            AppProperties props,
            DictionaryService dictionary,
            SocketRegistry sockets,
            UserService users,
            PresenceService presence,
            TeamMatchResultService results,
            FriendService friends,
            LiveDuels live,
            @Lazy TournamentService tournaments,
            BlockService blocks,
            RatedDuels ratedDuels,
            PaceService pace) {
        this.props = props;
        this.dictionary = dictionary;
        this.sockets = sockets;
        this.users = users;
        this.presence = presence;
        this.results = results;
        this.friends = friends;
        this.live = live;
        this.tournaments = tournaments;
        this.blocks = blocks;
        this.ratedDuels = ratedDuels;
        this.pace = pace;
        live.addEngine(this::isPlaying);
    }

    /** Ends every live 2v2 duel unrated on shutdown — see {@code DuelService.shutdown}. */
    @PreDestroy
    void shutdown() {
        for (TeamDuelSession session : List.copyOf(duels.values())) {
            synchronized (session) {
                if (!session.finished()) abort(session);
            }
        }
        scheduler.shutdown();
        try {
            if (!scheduler.awaitTermination(5, TimeUnit.SECONDS)) scheduler.shutdownNow();
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            scheduler.shutdownNow();
        }
    }

    // ---------------------------------------------------------------- start

    /**
     * Starts a 2v2 duel between two already-matched teams. Null if any of the
     * four is already playing (either mode) or banned — the same backstop
     * {@code DuelService.start} is, for the same race between a team being
     * paired twice.
     */
    public TeamDuelSession start(
            long teamAMemberOne, long teamAMemberTwo, long teamBMemberOne, long teamBMemberTwo) {
        // The queue finds a team by its rating, and does not mind who is in it.
        DuelOrigin origin = friends.anyAcross(
                        List.of(teamAMemberOne, teamAMemberTwo), List.of(teamBMemberOne, teamBMemberTwo))
                ? DuelOrigin.FRIENDS
                : DuelOrigin.DRAWN;
        return start(teamAMemberOne, teamAMemberTwo, teamBMemberOne, teamBMemberTwo, null, origin);
    }

    /** {@code tournamentMatchId} is null for every duel but a tournament's — see {@code DuelService.start}. */
    private TeamDuelSession start(
            long teamAMemberOne,
            long teamAMemberTwo,
            long teamBMemberOne,
            long teamBMemberTwo,
            Long tournamentMatchId,
            DuelOrigin origin) {
        String seed = SEED_WORDS.get(ThreadLocalRandom.current().nextInt(SEED_WORDS.size()));
        TeamDuelSession session = new TeamDuelSession(
                UUID.randomUUID().toString(),
                teamAMemberOne, teamAMemberTwo, teamBMemberOne, teamBMemberTwo,
                seed, props.duel().rareLetters());

        User a1 = users.require(teamAMemberOne);
        User a2 = users.require(teamAMemberTwo);
        User b1 = users.require(teamBMemberOne);
        User b2 = users.require(teamBMemberTwo);
        if (a1.isBanned() || a2.isBanned() || b1.isBanned() || b2.isBanned()) {
            log.warn("Refusing team duel {} vs {}: a player is banned", teamA(session), teamB(session));
            return null;
        }

        Roster roster = new Roster(UserDto.of(a1), UserDto.of(a2), UserDto.of(b1), UserDto.of(b2));
        RatedDuels.Tally today = ratedDuels.tally(teamA(session), teamB(session), session.startedAt(), origin);
        session.setOrigin(origin);

        boolean registered = live.register(session.order(), () -> {
            // Ahead of everything else, as in DuelService.start.
            if (!today.claim(session.id())) session.playUnrated();
            duels.put(session.id(), session);
            duelPlayers.put(session.id(), roster);
            if (tournamentMatchId != null) tournamentMatchByDuel.put(session.id(), tournamentMatchId);
            for (long playerId : session.order()) {
                teamDuelByPlayer.put(playerId, session.id());
                presence.battleStarted(playerId);
                missedFinishes.remove(playerId);
            }
        });
        if (!registered) {
            log.warn("Refusing team duel {} vs {}: already playing", teamA(session), teamB(session));
            return null;
        }

        for (long playerId : session.order()) {
            announce(session, playerId);
        }

        synchronized (session) {
            armTurnTimer(session);
        }
        log.info(
                "Team duel {} started: {} vs {}{}",
                session.id(), teamA(session), teamB(session), session.rated() ? "" : " (unrated)");
        return session;
    }

    /**
     * Starts a 2v2 duel for a tournament round and tags it, so that
     * {@link #settle} reports its result back to {@link TournamentService}
     * instead of only to the four players — {@code
     * DuelService.startTournamentMatch} with two people on each side.
     *
     * <p>Member <em>one</em> of each side is that team's primary member: the id
     * the bracket seeded, paired and will advance the winning team by, and the
     * one reported back as the winner. Null under the same conditions
     * {@link #start} is: any of the four already playing, or banned.
     *
     * @param playersOwn whether a player made that tournament, as in {@code
     *     DuelService.startTournamentMatch}.
     */
    public TeamDuelSession startTournamentMatch(
            long teamAMemberOne,
            long teamAMemberTwo,
            long teamBMemberOne,
            long teamBMemberTwo,
            long tournamentMatchId,
            boolean playersOwn) {
        return start(
                teamAMemberOne, teamAMemberTwo, teamBMemberOne, teamBMemberTwo, tournamentMatchId,
                playersOwn ? DuelOrigin.PLAYERS_TOURNAMENT : DuelOrigin.DRAWN);
    }

    private List<Long> teamA(TeamDuelSession session) {
        return session.teamA();
    }

    private List<Long> teamB(TeamDuelSession session) {
        return session.teamB();
    }

    private void announce(TeamDuelSession session, long playerId) {
        sockets.send(playerId, "team_duel.match_found", new TeamDuelMessages.TeamMatchFound(
                session.id(),
                partnerFor(session, playerId),
                opponentOneFor(session, playerId),
                opponentTwoFor(session, playerId),
                session.rated(),
                session.turn() == playerId,
                session.turn(),
                session.chain().get(0).word(),
                String.valueOf(session.requiredLetter()),
                substitutedFrom(session),
                props.duel().turnSeconds(),
                chainFor(session, playerId)));
    }

    private UserDto partnerFor(TeamDuelSession session, long playerId) {
        return userDtoOf(session, session.partnerOf(playerId));
    }

    private UserDto opponentOneFor(TeamDuelSession session, long playerId) {
        return userDtoOf(session, session.opposingTeamOf(playerId).get(0));
    }

    private UserDto opponentTwoFor(TeamDuelSession session, long playerId) {
        return userDtoOf(session, session.opposingTeamOf(playerId).get(1));
    }

    /** Null only for a duel that is over and has been reported — see {@link #settle}. */
    private UserDto userDtoOf(TeamDuelSession session, long playerId) {
        Roster roster = duelPlayers.get(session.id());
        if (roster == null) return null;
        List<Long> teamA = session.teamA();
        if (playerId == teamA.get(0)) return roster.teamAOne();
        if (playerId == teamA.get(1)) return roster.teamATwo();
        List<Long> teamB = session.teamB();
        if (playerId == teamB.get(0)) return roster.teamBOne();
        return roster.teamBTwo();
    }

    private String substitutedFrom(TeamDuelSession session) {
        Character skipped = session.substitutedFrom();
        return skipped == null ? null : String.valueOf(skipped);
    }

    // --------------------------------------------------------------- moves

    /** A player's word — validated exactly as {@code DuelService.submit} validates one. */
    public void submit(long playerId, String rawWord) {
        TeamDuelSession session = teamDuelOf(playerId).orElse(null);
        if (session == null || session.finished()) {
            sockets.sendError(playerId, "no_duel", "Faol jang topilmadi");
            return;
        }
        synchronized (session) {
            if (session.finished()) return;
            if (session.turn() != playerId) {
                reject(playerId, "not_your_turn", "Hozir raqibning navbati");
                return;
            }

            String word = rawWord == null ? "" : rawWord.trim().toLowerCase();
            String problem = validate(session, word);
            if (problem != null) {
                reject(playerId, problem, messageFor(problem, session));
                return;
            }

            int spentMs = (int) Duration.between(session.turnStartedAt(), Instant.now()).toMillis();
            session.addWord(word, playerId, spentMs);

            // Reaching the target number of words wins the duel for the
            // player's whole team, not just for them.
            if (session.wordsBy(playerId) >= props.duel().wordsToWin()) {
                finish(session, session.isTeamA(playerId), EndReason.WORDS_LIMIT);
                return;
            }

            session.passTurnTo(session.next(playerId));
            broadcastState(session);
            armTurnTimer(session);
        }
    }

    /** Quitting, backing out of the duel screen, or losing the connection. */
    public void forfeit(long playerId) {
        forfeitFor(playerId);
    }

    /** Mirrors {@code DuelService.forfeitAndAwaitSettlement} — see there for why account deletion waits. */
    public void forfeitAndAwaitSettlement(long playerId) {
        Future<?> settlement = forfeitFor(playerId);
        if (settlement == null) return;
        try {
            settlement.get(SETTLEMENT_WAIT_SECONDS, TimeUnit.SECONDS);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        } catch (ExecutionException | TimeoutException e) {
            log.warn("Settlement for {} did not land within {}s", playerId, SETTLEMENT_WAIT_SECONDS);
        }
    }

    private Future<?> forfeitFor(long playerId) {
        TeamDuelSession session = teamDuelOf(playerId).orElse(null);
        if (session == null) return null;
        synchronized (session) {
            if (session.finished()) return null;
            // The forfeiting player's own team loses; the other wins.
            return finish(session, !session.isTeamA(playerId), EndReason.FORFEIT);
        }
    }

    /** Same validation {@code DuelService.validate} runs — the word-chain rules do not change per mode. */
    private String validate(TeamDuelSession session, String word) {
        if (word.isEmpty()) return "empty";
        if (word.length() > props.limits().maxWordLength()) return "too_long";
        if (!word.chars().allMatch(c -> c >= 'a' && c <= 'z')) return "letters_only";
        if (word.length() < props.duel().minWordLength()) return "too_short";
        if (word.charAt(0) != session.requiredLetter()) return "wrong_letter";
        if (session.alreadyUsed(word)) return "already_used";
        if (!dictionary.isValid(word)) return "not_a_word";
        return null;
    }

    private String messageFor(String code, TeamDuelSession session) {
        return switch (code) {
            case "letters_only" -> "Faqat ingliz harflari";
            case "too_long" -> "Bunday uzun so'z yo'q";
            case "too_short" -> "Kamida " + props.duel().minWordLength() + " ta harf";
            case "wrong_letter" -> "«" + Character.toUpperCase(session.requiredLetter()) + "» harfi bilan boshlanishi kerak";
            case "already_used" -> "Bu so'z zanjirda bor";
            case "not_a_word" -> "Bu so'z ingliz lug'atida yo'q";
            case "not_your_turn" -> "Hozir raqibning navbati";
            default -> "So'z qabul qilinmadi";
        };
    }

    private void reject(long playerId, String code, String message) {
        sockets.send(playerId, "team_duel.rejected", new DuelMessages.Rejected(code, message));
    }

    // --------------------------------------------------------------- social

    /** Same limits {@code DuelService}'s own social frames are held to. */
    private static final Duration SOCIAL_THROTTLE = Duration.ofMillis(400);

    private static final int CHAT_MAX_LENGTH = 200;

    private static final Set<String> ALLOWED_REACTIONS = Set.of("🔥", "😂", "👏", "😮", "🤝", "😢");

    /** One bucket for chat and reactions alike — see {@code DuelService.lastSocialAt}. */
    private final Map<Long, Instant> lastSocialAt = new ConcurrentHashMap<>();

    /**
     * A free-text message for the other three, validated exactly as
     * {@code DuelService.sendChat} validates a 1v1 one and just as ephemeral.
     * The sender is named in the frame because a recipient has three people it
     * could have come from, where a 1v1 recipient has only ever had one.
     */
    public void sendChat(long playerId, String rawText) {
        TeamDuelSession session = teamDuelOf(playerId).orElse(null);
        if (session == null || session.finished()) {
            sockets.sendError(playerId, "no_duel", "Faol jang topilmadi");
            return;
        }

        String trimmed = rawText == null ? "" : CleanText.of(rawText);
        if (trimmed.isEmpty()) {
            sockets.sendError(playerId, "empty_message", "Bo'sh xabar yuborib bo'lmaydi");
            return;
        }
        if (trimmed.length() > CHAT_MAX_LENGTH) {
            sockets.sendError(playerId, "message_too_long", "Xabar juda uzun (200 belgigacha)");
            return;
        }
        if (!allowSocialFrame(playerId)) return;
        if (OffensiveLanguage.in(trimmed)) {
            sockets.sendError(playerId, "message_offensive", DuelService.OFFENSIVE_MESSAGE);
            return;
        }

        broadcastToOthers(session, playerId, "team_duel.chat", Map.of("playerId", playerId, "text", trimmed));
    }

    /** A reaction from the fixed emoji set, shown to the other three. */
    public void sendReaction(long playerId, String emoji) {
        TeamDuelSession session = teamDuelOf(playerId).orElse(null);
        if (session == null || session.finished()) {
            sockets.sendError(playerId, "no_duel", "Faol jang topilmadi");
            return;
        }
        if (emoji == null || !ALLOWED_REACTIONS.contains(emoji)) {
            sockets.sendError(playerId, "invalid_reaction", "Noma'lum reaksiya");
            return;
        }
        if (!allowSocialFrame(playerId)) return;

        broadcastToOthers(session, playerId, "team_duel.reaction", Map.of("playerId", playerId, "emoji", emoji));
    }

    /**
     * Everyone in the duel but the sender, who already knows what they sent,
     * and anyone a block stands between the sender and — skipped as quietly as
     * {@code DuelService} drops a 1v1 frame, and for the same reason. The rest
     * of the four still get it: one player's block is not the others' business.
     */
    private void broadcastToOthers(TeamDuelSession session, long senderId, String type, Object payload) {
        List<Long> others = session.order().stream().filter(id -> id != senderId).toList();
        Set<Long> silenced = blocks.blockedAmong(senderId, others);
        for (long recipientId : others) {
            if (silenced.contains(recipientId)) continue;
            sockets.send(recipientId, type, payload);
        }
    }

    /** Mirrors {@code DuelService.allowSocialFrame} — same window, same per-player bucket. */
    private boolean allowSocialFrame(long playerId) {
        Instant now = Instant.now();
        Instant last = lastSocialAt.get(playerId);
        if (last != null && Duration.between(last, now).compareTo(SOCIAL_THROTTLE) < 0) {
            sockets.sendError(playerId, "too_fast", "Sekinroq");
            return false;
        }
        lastSocialAt.put(playerId, now);
        return true;
    }

    // ------------------------------------------------------------ spectate

    /**
     * Starts watching a friend's live 2v2 duel — {@code DuelService.spectate}
     * with four people on the board instead of two: read-only, and pushed a
     * {@code team_duel.spectate_state} frame on every move for as long as the
     * duel runs. Its own frame type rather than the 1v1 one, because a
     * spectator of a team duel has four participants to be shown, not two.
     *
     * <p>The friends-only gate is the same one widened to the roster: being a
     * friend of any one of the four is enough. Whoever asked reached this
     * through one friend's name, but all four play the one board, and there is
     * nothing on it the other three could keep from somebody the fourth has
     * already let watch. Nothing but a block: see {@link
     * #friendOfAnyParticipant}.
     *
     * <p>Watching somebody else drops whatever this caller was already
     * watching first, exactly as the 1v1 side does.
     */
    public void spectate(long callerId, long targetUserId) {
        if (callerId == targetUserId) {
            sockets.sendError(callerId, "self_spectate", "O'zingizni tomosha qila olmaysiz");
            return;
        }
        // As the 1v1 path does, and against both boards: whichever kind of duel
        // the caller is in, its frames and the watched one's would arrive
        // interleaved on their single socket.
        if (live.isBusy(callerId)) {
            sockets.sendError(callerId, "already_in_duel", "Jang paytida tomosha qilib bo'lmaydi");
            return;
        }
        // Cheap first, as the 1v1 path does: no duel lookup is worth doing for
        // someone who is not even flagged as fighting.
        if (!presence.isInBattle(targetUserId)) {
            sockets.sendError(callerId, "not_in_duel", "Do'stingiz hozir jangda emas");
            return;
        }
        TeamDuelSession session = teamDuelOf(targetUserId).orElse(null);
        if (session == null) {
            sockets.sendError(callerId, "not_in_duel", "Do'stingiz hozir jangda emas");
            return;
        }
        // After the duel is in hand rather than before it, unlike the 1v1 path:
        // the gate is against the whole roster, and there is no roster to read
        // until the session has been found.
        if (!friendOfAnyParticipant(callerId, session)) {
            sockets.sendError(callerId, "not_friends", "Avval do'st bo'lish kerak");
            return;
        }

        stopSpectating(callerId);

        TeamDuelMessages.TeamSpectateState state;
        synchronized (session) {
            // The lookup above and this lock are not one step, so the duel can
            // have finished in between — the same gap sendState guards against
            // for a reconnecting player.
            if (session.finished()) {
                sockets.sendError(callerId, "not_in_duel", "Do'stingiz hozir jangda emas");
                return;
            }
            spectatorsByDuelId.computeIfAbsent(session.id(), id -> ConcurrentHashMap.newKeySet()).add(callerId);
            spectatingDuelByUser.put(callerId, session.id());
            state = spectateState(session);
        }
        sockets.send(callerId, "team_duel.spectate_state", state);
    }

    /**
     * A friend of one of the four, with no block between the caller and any of
     * them. The friend and whoever placed the block can be two different people,
     * and a mutual friend must not be the way round it. Which of the two was
     * missing is not said: a blocked player hears what a stranger does, as they
     * do on the 1v1 path.
     */
    private boolean friendOfAnyParticipant(long callerId, TeamDuelSession session) {
        if (blocks.blockedAcross(List.of(callerId), session.order())) return false;
        for (long playerId : session.order()) {
            if (friends.areFriends(callerId, playerId)) return true;
        }
        return false;
    }

    /** Stops watching whatever team duel this caller was spectating, if any. */
    public void stopSpectating(long callerId) {
        String duelId = spectatingDuelByUser.remove(callerId);
        if (duelId == null) return;
        Set<Long> spectators = spectatorsByDuelId.get(duelId);
        if (spectators == null) return;
        spectators.remove(callerId);
        if (spectators.isEmpty()) spectatorsByDuelId.remove(duelId, spectators);
    }

    /** {@code DuelService.endSpectatingBetween}, for a board of four: any one of them is enough. */
    public void endSpectatingBetween(long one, long two) {
        endSpectatingOf(one, two);
        endSpectatingOf(two, one);
    }

    private void endSpectatingOf(long spectatorId, long playerId) {
        String duelId = spectatingDuelByUser.get(spectatorId);
        if (duelId == null || !duelId.equals(teamDuelByPlayer.get(playerId))) return;
        stopSpectating(spectatorId);
        sockets.send(spectatorId, "team_duel.spectate_ended", Map.of("reason", "stopped"));
    }

    /** Every spectator still watching, pushed the board the four players just saw change. */
    private void broadcastToSpectators(TeamDuelSession session) {
        Set<Long> spectatorIds = spectatorsByDuelId.get(session.id());
        if (spectatorIds == null || spectatorIds.isEmpty()) return;
        TeamDuelMessages.TeamSpectateState state;
        synchronized (session) {
            if (session.finished()) return;
            state = spectateState(session);
        }
        for (Long spectatorId : spectatorIds) {
            sockets.send(spectatorId, "team_duel.spectate_state", state);
        }
    }

    /** Tells every spectator the duel they were watching is over, and drops them. */
    private void endSpectating(TeamDuelSession session, String reason) {
        Set<Long> spectatorIds = spectatorsByDuelId.remove(session.id());
        if (spectatorIds == null) return;
        for (Long spectatorId : spectatorIds) {
            spectatingDuelByUser.remove(spectatorId, session.id());
            sockets.send(spectatorId, "team_duel.spectate_ended", Map.of("reason", reason));
        }
    }

    /** Callers hold the session's monitor. */
    private TeamDuelMessages.TeamSpectateState spectateState(TeamDuelSession session) {
        Roster roster = duelPlayers.get(session.id());
        List<Long> teamA = session.teamA();
        List<Long> teamB = session.teamB();
        int elapsed = (int) Duration.between(session.turnStartedAt(), Instant.now()).toMillis();
        int timeLeft = Math.max(0, props.duel().turnSeconds() * 1000 - elapsed);
        List<TeamSpectateChainEntry> chain = new ArrayList<>();
        for (DuelSession.ChainWord word : session.chain()) {
            chain.add(new TeamSpectateChainEntry(word.word(), word.playerId(), word.spentMs()));
        }
        return new TeamDuelMessages.TeamSpectateState(
                session.id(),
                roster == null ? null : roster.teamAOne(),
                roster == null ? null : roster.teamATwo(),
                roster == null ? null : roster.teamBOne(),
                roster == null ? null : roster.teamBTwo(),
                chain,
                session.turn(),
                String.valueOf(session.requiredLetter()),
                substitutedFrom(session),
                timeLeft,
                props.duel().turnSeconds(),
                session.wordsBy(teamA.get(0)),
                session.wordsBy(teamA.get(1)),
                session.wordsBy(teamB.get(0)),
                session.wordsBy(teamB.get(1)));
    }

    // ---------------------------------------------------------- disconnects

    /** Mirrors {@code DuelService.connectionLost} — same grace window, same reason for it. */
    public void connectionLost(long playerId) {
        if (teamDuelOf(playerId).isEmpty()) return;
        ScheduledFuture<?> previous = pendingForfeits.put(
                playerId,
                scheduler.schedule(
                        () -> forfeitIfStillAway(playerId), DuelService.DISCONNECT_GRACE_SECONDS, TimeUnit.SECONDS));
        if (previous != null) previous.cancel(false);
    }

    public void connectionRestored(long playerId) {
        ScheduledFuture<?> pending = pendingForfeits.remove(playerId);
        if (pending != null) pending.cancel(false);
    }

    private void forfeitIfStillAway(long playerId) {
        pendingForfeits.remove(playerId);
        if (sockets.isConnected(playerId)) return;
        log.info("Player {} stayed away for {}s, forfeiting their team", playerId, DuelService.DISCONNECT_GRACE_SECONDS);
        forfeit(playerId);
    }

    /** Mirrors {@code DuelService.sendMissedFinish} — called on reconnect when there is no live duel. */
    public void sendMissedFinish(long playerId) {
        MissedFinish missed = missedFinishes.remove(playerId);
        if (missed == null || missed.at().isBefore(Instant.now().minus(MISSED_FINISH_TTL))) return;
        if (live.isBusy(playerId)) return;
        resultsUnderWay.put(playerId, missed.frame().duelId());
        sockets.send(playerId, "team_duel.finished", missed.frame()).thenAccept(went -> {
            if (!went) missedFinishes.putIfAbsent(playerId, missed);
            resultsUnderWay.remove(playerId, missed.frame().duelId());
        });
    }

    /** Mirrors {@code DuelService.resultFollows}, for the result of a 2v2 duel. */
    public boolean resultFollows(long playerId) {
        if (live.isBusy(playerId)) return false;
        if (resultsUnderWay.containsKey(playerId)) return true;
        MissedFinish missed = missedFinishes.get(playerId);
        return missed != null && !missed.at().isBefore(Instant.now().minus(MISSED_FINISH_TTL));
    }

    private void rememberMissedFinish(long playerId, TeamDuelMessages.TeamFinished frame) {
        Instant now = Instant.now();
        missedFinishes.values().removeIf(missed -> missed.at().isBefore(now.minus(MISSED_FINISH_TTL)));
        missedFinishes.put(playerId, new MissedFinish(frame, now));
    }

    // --------------------------------------------------------------- timers

    private void armTurnTimer(TeamDuelSession session) {
        long millis = props.duel().turnSeconds() * 1000L;
        long armedForTurn = session.turnNumber();
        session.setTurnTimer(
                scheduler.schedule(() -> onTurnExpired(session, armedForTurn), millis, TimeUnit.MILLISECONDS));
    }

    /** Times out whoever is sitting on the turn — see {@code DuelService.onTurnExpired} for the race this guards. */
    void onTurnExpired(TeamDuelSession session, long armedForTurn) {
        synchronized (session) {
            if (session.finished()) return;
            if (session.turnNumber() != armedForTurn) return;
            long loser = session.turn();
            finish(session, !session.isTeamA(loser), EndReason.TIMEOUT);
        }
    }

    // -------------------------------------------------------------- finish

    /** @return the settlement scheduled for it, or null if the duel had already ended. */
    private Future<?> finish(TeamDuelSession session, boolean teamAWon, EndReason reason) {
        if (!session.finish()) return null;
        // Before the registries let go of it — see DuelService.finish.
        for (long playerId : session.order()) resultsUnderWay.put(playerId, session.id());
        deregister(session);
        endSpectating(session, "finished");
        return scheduler.submit(() -> settle(session, teamAWon, reason));
    }

    private void settle(TeamDuelSession session, boolean teamAWon, EndReason reason) {
        TeamMatchResultService.Outcome outcome = recordResult(session, teamAWon, reason);
        // Unreachable — recordResult answers with an unrecorded outcome rather
        // than null on every path — and kept because DuelService.settle keeps
        // it: what is downstream of here is four finish frames, and a null
        // outcome would turn a duel that is merely unsettled into four players
        // left on a screen that never moves again.
        if (outcome == null) {
            outcome = TeamMatchResultService.Outcome.unrecorded();
        }

        // Read and cleared here, before any of the four is told, exactly where
        // DuelService.settle does the same for a 1v1 tournament match — and
        // reported as the winning team's primary member, the only id the
        // bracket knows that team by.
        Long tournamentMatchId = tournamentMatchByDuel.remove(session.id());
        if (tournamentMatchId != null) {
            long winningPrimaryUserId = (teamAWon ? session.teamA() : session.teamB()).get(0);
            try {
                tournaments.onTeamDuelFinished(tournamentMatchId, winningPrimaryUserId, outcome.matchId());
            } catch (RuntimeException e) {
                log.error("Tournament match {} could not be advanced from team duel {}",
                        tournamentMatchId, session.id(), e);
            }
        }

        try {
            for (long playerId : session.order()) {
                notifyFinish(session, playerId, teamAWon, reason, outcome);
            }
        } catch (RuntimeException e) {
            log.error("Team duel {} could not be reported to its players", session.id(), e);
            for (long playerId : session.order()) resultsUnderWay.remove(playerId, session.id());
        }
        // Not with the other registries, which let go of a duel as it ends: each
        // of the four has just been told who the other three were.
        duelPlayers.remove(session.id());
        log.info("Team duel {} finished: teamAWon={} reason={}", session.id(), teamAWon, reason);

        // Last, as in DuelService.settle.
        if (session.rated()) pace.lookAtTeams(outcome.matchId(), session.order(), session.chain());
    }

    /**
     * Tried again after every kind of lost race, as {@code
     * DuelService.recordResult} does it — deadlocks included, which four rows
     * are likelier to end in than two.
     */
    private TeamMatchResultService.Outcome recordResult(TeamDuelSession session, boolean teamAWon, EndReason reason) {
        for (int attempt = 1; attempt <= SETTLE_ATTEMPTS; attempt++) {
            try {
                return results.record(session, teamAWon, reason);
            } catch (ConcurrencyFailureException e) {
                log.warn("Team duel {} settlement lost a race for a player's row (attempt {} of {})",
                        session.id(), attempt, SETTLE_ATTEMPTS);
                pauseBeforeRetry(attempt);
            } catch (RuntimeException e) {
                log.error("Team duel {} could not be settled", session.id(), e);
                return TeamMatchResultService.Outcome.unrecorded();
            }
        }
        log.error("Team duel {} gave up settling after {} attempts", session.id(), SETTLE_ATTEMPTS);
        return TeamMatchResultService.Outcome.unrecorded();
    }

    private void pauseBeforeRetry(int attempt) {
        try {
            Thread.sleep(attempt * (5L + ThreadLocalRandom.current().nextInt(20)));
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }

    /** Ends every live duel unrated — used only when the server itself is going away. */
    private void abort(TeamDuelSession session) {
        if (!session.finish()) return;
        deregister(session);
        duelPlayers.remove(session.id());
        endSpectating(session, "aborted");
        for (long playerId : session.order()) {
            sockets.send(playerId, "team_duel.aborted", Map.of(
                    "duelId", session.id(),
                    "message", "Server qayta ishga tushmoqda — jang bekor qilindi"));
        }
        log.info("Team duel {} aborted (shutdown)", session.id());

        // Off this duel's monitor, as DuelService.abort does it.
        Long tournamentMatchId = tournamentMatchByDuel.remove(session.id());
        if (tournamentMatchId != null) scheduler.submit(() -> handBackTournamentMatch(session, tournamentMatchId));
    }

    /** Best effort, with the next start behind it — see {@code DuelService}'s method of the same name. */
    private void handBackTournamentMatch(TeamDuelSession session, long tournamentMatchId) {
        try {
            tournaments.onDuelAborted(tournamentMatchId);
        } catch (RuntimeException e) {
            log.warn("Tournament match {} of aborted team duel {} is left to the next start: {}",
                    tournamentMatchId, session.id(), e.toString());
        }
    }

    private void deregister(TeamDuelSession session) {
        duels.remove(session.id(), session);
        for (long playerId : session.order()) {
            lastSocialAt.remove(playerId);
            if (teamDuelByPlayer.remove(playerId, session.id())) {
                presence.battleEnded(playerId);
            }
        }
    }

    private void notifyFinish(
            TeamDuelSession session, long playerId, boolean teamAWon, EndReason reason,
            TeamMatchResultService.Outcome outcome) {

        // A player who has already moved on to a new duel, of either kind, must
        // not be told this one's result on their live socket — see
        // DuelService.notifyFinish for the reconnect race this guards against.
        if (live.isBusy(playerId)) {
            log.info("Team duel {} result withheld from {}: they are already in another one", session.id(), playerId);
            resultsUnderWay.remove(playerId, session.id());
            return;
        }

        TeamMatchResultService.PlayerResult result = outcome.forPlayer(playerId);
        boolean won = teamAWon == session.isTeamA(playerId);

        String stuckLetter = null;
        List<String> hints = List.of();
        if (!won) {
            char letter = session.requiredLetter();
            stuckLetter = String.valueOf(Character.toUpperCase(letter));
            hints = dictionary.hints(letter, session.used(), 3);
        }

        TeamDuelMessages.TeamFinished frame = new TeamDuelMessages.TeamFinished(
                session.id(),
                won ? "win" : "lose",
                reason.name().toLowerCase(),
                session.rated(),
                result.delta(),
                result.ratingBefore(),
                result.ratingAfter(),
                session.chainLength(),
                session.wordsBy(playerId),
                session.averageMsOf(playerId),
                result.newWords(),
                result.streakDays(),
                stuckLetter,
                hints,
                partnerFor(session, playerId),
                opponentOneFor(session, playerId),
                opponentTwoFor(session, playerId));

        deliverFinish(playerId, frame);
    }

    private void deliverFinish(long playerId, TeamDuelMessages.TeamFinished frame) {
        sockets.send(playerId, "team_duel.finished", frame).thenAccept(went -> {
            if (!went) rememberMissedFinish(playerId, frame);
            resultsUnderWay.remove(playerId, frame.duelId());
            if (went) return;
            if (sockets.isConnected(playerId) && !live.isBusy(playerId)) sendMissedFinish(playerId);
        });
    }

    // ---------------------------------------------------------------- state

    private void broadcastState(TeamDuelSession session) {
        for (long playerId : session.order()) {
            sendState(session, playerId);
        }
        broadcastToSpectators(session);
    }

    /** Mirrors {@code DuelService.sendState} — callable from any thread, silent for an already-finished duel. */
    public void sendState(TeamDuelSession session, long playerId) {
        TeamDuelMessages.TeamDuelState state;
        synchronized (session) {
            if (session.finished()) return;

            int elapsed = (int) Duration.between(session.turnStartedAt(), Instant.now()).toMillis();
            int timeLeft = Math.max(0, props.duel().turnSeconds() * 1000 - elapsed);
            long partner = session.partnerOf(playerId);
            long opponentOne = session.opposingTeamOf(playerId).get(0);
            long opponentTwo = session.opposingTeamOf(playerId).get(1);

            state = new TeamDuelMessages.TeamDuelState(
                    session.id(),
                    partnerFor(session, playerId),
                    opponentOneFor(session, playerId),
                    opponentTwoFor(session, playerId),
                    session.rated(),
                    chainFor(session, playerId),
                    session.turn() == playerId,
                    session.turn(),
                    String.valueOf(session.requiredLetter()),
                    substitutedFrom(session),
                    timeLeft,
                    props.duel().turnSeconds(),
                    session.wordsBy(playerId),
                    session.wordsBy(partner),
                    session.wordsBy(opponentOne),
                    session.wordsBy(opponentTwo));
        }
        sockets.send(playerId, "team_duel.update", state);
    }

    private List<TeamChainEntry> chainFor(TeamDuelSession session, long playerId) {
        long partner = session.partnerOf(playerId);
        List<TeamChainEntry> out = new ArrayList<>();
        for (DuelSession.ChainWord word : session.chain()) {
            out.add(new TeamChainEntry(
                    word.word(), word.playerId(), word.playerId() == playerId, word.playerId() == partner, word.spentMs()));
        }
        return out;
    }

    public Optional<TeamDuelSession> teamDuelOf(long playerId) {
        String id = teamDuelByPlayer.get(playerId);
        return id == null ? Optional.empty() : Optional.ofNullable(duels.get(id));
    }

    public boolean isPlaying(long playerId) {
        return teamDuelOf(playerId).isPresent();
    }
}
