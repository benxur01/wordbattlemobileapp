package uz.wordbattle.match;

import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.HashSet;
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
import uz.wordbattle.dictionary.WordTheme;
import uz.wordbattle.friend.FriendService;
import uz.wordbattle.friend.PresenceService;
import uz.wordbattle.match.DuelMessages.ChainEntry;
import uz.wordbattle.match.MatchEntity.EndReason;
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
 * Runs live duels: turn timers, word validation, bot replies and the finish
 * bookkeeping (rating, stats, persistence).
 *
 * <p>All rules are enforced here rather than in the app. A tampered client can
 * send anything it likes; the worst it achieves is a rejection.
 */
@Service
public class DuelService {

    private static final Logger log = LoggerFactory.getLogger(DuelService.class);

    /** Words the chain can open with — always common, always 5+ letters. */
    private static final List<String> SEED_WORDS =
            List.of("battle", "silver", "planet", "candle", "forest", "market", "window", "garden");

    /**
     * How long a player may be off the socket before the duel is handed to
     * their opponent. The app reconnects on its own after 1s, then 2s, 4s, 8s,
     * 15s — so it is back by the 1s, 3s or 7s mark unless the network really is
     * gone, and ten seconds covers all three of those attempts. A WiFi-to-
     * cellular handoff, a lift or a locked screen therefore costs nothing,
     * while somebody who actually walked away still loses in about the time the
     * turn timer would have taken care of them anyway.
     *
     * <p>Package-private: the socket tests time themselves off it.
     */
    static final long DISCONNECT_GRACE_SECONDS = 10;

    /**
     * How long the result of a duel that ended while the player was away is
     * kept for them: long enough for the reconnect backoff to run its course,
     * short enough that somebody returning much later is not dragged onto the
     * result screen of a duel they have long forgotten.
     */
    private static final Duration MISSED_FINISH_TTL = Duration.ofMinutes(2);

    /** A finish frame its owner was offline to receive. */
    private record MissedFinish(DuelMessages.Finished frame, Instant at) {}

    /**
     * Both sides of a duel as their profiles stood when it started.
     *
     * <p>Every state frame names the opponent — see {@link DuelMessages.DuelState}
     * — and reading that name from the database per frame would put a query
     * inside the duel's monitor, the one lock every move and every turn timer
     * has to take. A duel's players cannot change while it runs, so the two
     * lookups the announcement already does are kept and reused instead.
     */
    private record Players(UserDto one, UserDto two) {}

    /**
     * How many times a settlement the database refused is tried again. One that
     * loses the race for a player's row is rolled back whole, so another attempt
     * costs one more transaction and nothing else, and a player has at most a
     * duel or two settling at any moment — running out of attempts means
     * something other than ordinary contention is wrong, and is logged as such.
     */
    private static final int SETTLE_ATTEMPTS = 8;

    /**
     * How long {@link #forfeitAndAwaitSettlement} waits for the result to reach
     * the database. Only a request that ends an account's sessions waits at all
     * — a deletion, a ban, a sign-out, a password reset — and it holds a request
     * thread while it does, so the cap is short: past it the request goes ahead
     * regardless, which is the same outcome as before the wait existed.
     */
    private static final long SETTLEMENT_WAIT_SECONDS = 5;

    private final Map<String, DuelSession> duels = new ConcurrentHashMap<>();
    private final Map<String, Players> duelPlayers = new ConcurrentHashMap<>();
    private final Map<Long, String> duelByPlayer = new ConcurrentHashMap<>();
    private final Map<Long, ScheduledFuture<?>> pendingForfeits = new ConcurrentHashMap<>();
    private final Map<Long, MissedFinish> missedFinishes = new ConcurrentHashMap<>();

    /**
     * Whose result is still being written down or sent, with the duel it is of:
     * from the moment the duel ends until its frame has gone or is on the shelf
     * above. Kept for {@link #resultFollows} alone.
     */
    private final Map<Long, String> resultsUnderWay = new ConcurrentHashMap<>();

    /**
     * When a player last sent a chat message or a reaction — the two share one
     * bucket, since both are social noise rather than a move, and a player
     * alternating between them to dodge a per-type limit should be caught the
     * same as one spamming a single kind. Left unkeyed entries are harmless:
     * they are overwritten by that player's next duel, the same tradeoff this
     * class already makes for {@link #missedFinishes} and the rest.
     */
    private final Map<Long, Instant> lastSocialAt = new ConcurrentHashMap<>();

    /**
     * Which duels were started as a tournament match, keyed by duel id. Read
     * once, when the duel is over — in {@link #settle}, to tell {@link
     * TournamentService} to advance the bracket, or in {@link #abort}, to tell
     * it there is nobody to advance — and nowhere else, so an ordinary duel
     * never has to know this exists.
     */
    private final Map<String, Long> tournamentMatchByDuel = new ConcurrentHashMap<>();

    /**
     * Who is watching each live duel, keyed by duel id — and the reverse
     * lookup, so a spectator's own disconnect (or a switch to watching someone
     * else) can find their entry without a scan. A spectator is not a player:
     * neither map is touched by {@link #start} or {@link #deregister}'s player
     * bookkeeping, only by {@link #spectate}, {@link #stopSpectating} and the
     * two places a duel actually ends.
     */
    private final Map<String, Set<Long>> spectatorsByDuelId = new ConcurrentHashMap<>();

    private final Map<Long, String> spectatingDuelByUser = new ConcurrentHashMap<>();

    /**
     * Turn timers, bot moves and the settlement of finished duels all run here.
     * Two threads used to serve every concurrent duel on the server, so one
     * slow finish (a database transaction) delayed unrelated turn timers; the
     * pool now scales with the machine and never drops below four.
     */
    private final ScheduledExecutorService scheduler = Executors.newScheduledThreadPool(
            Math.max(4, Runtime.getRuntime().availableProcessors()), runnable -> {
                Thread thread = new Thread(runnable, "duel-timer");
                thread.setDaemon(true);
                return thread;
            });
    private final Random random = new Random();

    private final AppProperties props;
    private final DictionaryService dictionary;
    private final SocketRegistry sockets;
    private final UserService users;
    private final PresenceService presence;
    private final MatchResultService results;
    private final TournamentService tournaments;
    private final FriendService friends;
    private final BlockService blocks;
    private final LiveDuels live;
    private final RatedDuels ratedDuels;
    private final PaceService pace;

    /**
     * {@code tournaments} is {@code @Lazy}: {@link TournamentService} starts a
     * tournament match through this class, so a straight constructor cycle
     * between the two beans would refuse to come up at all. The proxy defers
     * resolving the real bean until {@link #settle} first reaches for it, by
     * which time both are fully constructed.
     */
    public DuelService(
            AppProperties props,
            DictionaryService dictionary,
            SocketRegistry sockets,
            UserService users,
            PresenceService presence,
            MatchResultService results,
            @Lazy TournamentService tournaments,
            FriendService friends,
            BlockService blocks,
            LiveDuels live,
            RatedDuels ratedDuels,
            PaceService pace) {
        this.props = props;
        this.dictionary = dictionary;
        this.sockets = sockets;
        this.users = users;
        this.presence = presence;
        this.results = results;
        this.tournaments = tournaments;
        this.friends = friends;
        this.blocks = blocks;
        this.live = live;
        this.ratedDuels = ratedDuels;
        this.pace = pace;
        live.addEngine(this::isPlaying);
    }

    /**
     * A restart used to leave every live duel unfinished: no result was written
     * and no player was told anything, so both sides sat on a duel screen until
     * they gave up. Shutting down now ends them the only fair way — nobody
     * wins, no rating moves — and lets the queued settlements drain before the
     * pool closes.
     */
    @PreDestroy
    void shutdown() {
        for (DuelSession session : List.copyOf(duels.values())) {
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
     * The weakest and strongest bot a player may ask for. Round numbers either
     * side of where accounts actually sit — a new one starts at 400 — with room
     * below for somebody who wants an easy game and enough above that the
     * hardest setting is a genuine one. Nothing else in the game caps a rating,
     * so these are the picker's range and the server's own clamp both.
     */
    public static final double MIN_BOT_RATING = 200;

    public static final double MAX_BOT_RATING = 2000;

    /** Starts a human-vs-human duel and tells both sides. Null if either is busy. */
    public DuelSession start(long playerOne, long playerTwo) {
        return start(playerOne, playerTwo, false, null, null, null, DuelOrigin.DRAWN);
    }

    /**
     * The same between two friends, one of whom asked the other. It counts for
     * rating only so many times a day for either of them, whoever they play —
     * see {@link RatedDuels}.
     */
    public DuelSession startInvited(long playerOne, long playerTwo) {
        return start(playerOne, playerTwo, false, null, null, null, DuelOrigin.FRIENDS);
    }

    /**
     * Starts a duel against the bot (unrated), rated a little above the player
     * themselves — see {@code wordbattle.matchmaking.bot-rating-offset}.
     */
    public DuelSession startAgainstBot(long player) {
        return start(player, DuelSession.BOT_ID, true, null, null, null, DuelOrigin.DRAWN);
    }

    /**
     * The same duel, at a strength the player picked instead of one derived
     * from their own rating, and — when they asked for one — inside a single
     * theme. Clamped here rather than trusted: the choice arrives from a
     * client, and a rating outside the range the picker offers would only feed
     * {@code DictionaryService.Band} a number nobody meant.
     *
     * <p>{@code theme} is null for the full dictionary, which is what the
     * picker starts on and what every other route into a duel plays with.
     */
    public DuelSession startAgainstChosenBot(long player, double botRating, WordTheme theme) {
        // Not a number is what a frame can say too, and no clamp takes hold of it.
        double clamped =
                Double.isNaN(botRating) ? MIN_BOT_RATING : Math.clamp(botRating, MIN_BOT_RATING, MAX_BOT_RATING);
        return start(player, DuelSession.BOT_ID, true, clamped, theme, null, DuelOrigin.DRAWN);
    }

    /**
     * Starts a duel for a tournament round and tags it, so that {@link #settle}
     * reports its result back to {@link TournamentService} instead of only to
     * the two players. Null under the same conditions {@link #start} is: either
     * player already playing, or banned.
     *
     * @param playersOwn whether a player made that tournament: such duels count
     *     for rating only so many times a day, see {@link RatedDuels}.
     */
    public DuelSession startTournamentMatch(
            long playerOne, long playerTwo, long tournamentMatchId, boolean playersOwn) {
        return start(
                playerOne, playerTwo, false, null, null, tournamentMatchId,
                playersOwn ? DuelOrigin.PLAYERS_TOURNAMENT : DuelOrigin.DRAWN);
    }

    /**
     * Refuses rather than starting a second duel for someone already playing.
     * Callers check first; this is the backstop for the race between an invite
     * being accepted and the same player being paired by matchmaking. Two live
     * duels for one player corrupts both, because a player maps to exactly one
     * duel and whichever ends first would clear the other's registration.
     *
     * <p>Looking and registering are one indivisible step here, because apart
     * they are no backstop at all: two friends accepting the same player's
     * challenges in the same instant each looked, each saw nobody playing, and
     * each started a duel. Only the last one registered was ever seen by the
     * player they share — the other ran its turn timer out unwatched and
     * charged them for losing a duel they were never shown. That step is
     * {@link LiveDuels#register}, taken in turn with the 2v2 engine: a player
     * in a team duel is every bit as busy. Duels start rarely, so a lock held
     * across a handful of map writes costs nothing; the announcement stays
     * outside, and so does the database read behind it.
     *
     * <p>{@code chosenBotRating} is the strength a player asked for, and null
     * everywhere else: a fallback bot is rated off the human it was given to,
     * and a human duel has no bot to rate at all. {@code theme} is null for
     * every duel but a themed bot practice, and {@code tournamentMatchId} for
     * every duel but a tournament's. That one is registered with the duel
     * rather than after it, because a player can give up the moment they are
     * told of it: a result settled before the tag was there never reached the
     * bracket at all.
     */
    private DuelSession start(
            long playerOne,
            long playerTwo,
            boolean bot,
            Double chosenBotRating,
            WordTheme theme,
            Long tournamentMatchId,
            DuelOrigin origin) {
        // The database calls on this path — this and the tally below — are made
        // before the lock: that one is shared by every duel start on the server,
        // and a slow query underneath it would stall all of them. Registering the
        // result has to happen inside, because a duel that is in duelByPlayer
        // can already be asked for its state by a reconnecting player.
        User userOne = users.require(playerOne);
        User userTwo = bot ? null : users.require(playerTwo);

        // A banned account plays nobody, whichever route asked. Banning closes
        // the socket and every way into a duel needs one, so this is the
        // backstop for the frame that was already in flight when the ban landed
        // — without it, an account its owner has just lost could still be
        // dragged through a rated duel by an invite accepted a moment too
        // early. Read off rows this method has already loaded, so the guard
        // costs the duel path no query of its own.
        if (userOne.isBanned() || (userTwo != null && userTwo.isBanned())) {
            log.warn("Refusing duel {} vs {}: a player is banned", playerOne, playerTwo);
            return null;
        }

        // Off the row this method already holds rather than a second read, and
        // above the player rather than level with them — see the offset's own
        // note in application.yml.
        double botRating = !bot
                ? 0
                : chosenBotRating != null
                        ? chosenBotRating
                        : userOne.getRating() + props.matchmaking().botRatingOffset();

        String seed = SEED_WORDS.get(ThreadLocalRandom.current().nextInt(SEED_WORDS.size()));
        DuelSession session = new DuelSession(
                UUID.randomUUID().toString(),
                playerOne,
                playerTwo,
                bot,
                botRating,
                theme,
                seed,
                rareLettersFor(theme));

        Players players = new Players(UserDto.of(userOne), bot ? botProfile(botRating) : UserDto.of(userTwo));
        RatedDuels.Tally today =
                bot ? null : ratedDuels.tally(List.of(playerOne), List.of(playerTwo), session.startedAt(), origin);
        session.setOrigin(origin);

        boolean registered = live.register(bot ? List.of(playerOne) : List.of(playerOne, playerTwo), () -> {
            // First of all, because from the next line on it can be asked about.
            if (!bot && !today.claim(session.id())) session.playUnrated();
            duels.put(session.id(), session);
            duelPlayers.put(session.id(), players);
            if (tournamentMatchId != null) tournamentMatchByDuel.put(session.id(), tournamentMatchId);
            duelByPlayer.put(playerOne, session.id());
            presence.battleStarted(playerOne);
            // A new duel supersedes any result still waiting to be collected.
            missedFinishes.remove(playerOne);
            if (!bot) {
                duelByPlayer.put(playerTwo, session.id());
                presence.battleStarted(playerTwo);
                missedFinishes.remove(playerTwo);
            }
        });
        if (!registered) {
            log.warn("Refusing duel {} vs {}: already playing", playerOne, playerTwo);
            return null;
        }

        announce(session, playerOne);
        if (!bot) announce(session, playerTwo);

        // Under the session's monitor, like the other two places a timer is
        // armed. The duel went into the registries above, so the first player's
        // word can already be on its way in, and two threads writing that field
        // between them could lose the live timer and leave the turn to run
        // forever.
        synchronized (session) {
            armTurnTimer(session);
        }
        log.info(
                "Duel {} started: {} vs {}{}",
                session.id(), playerOne, playerTwo, bot ? " (bot)" : session.rated() ? "" : " (unrated)");
        return session;
    }

    /**
     * The letters this duel's chain may not be left standing on: the two the
     * whole dictionary is thin on, and — inside a theme — whatever that theme
     * has no answers for either. Both are dead ends of the same kind, so they
     * are handed to the same rule rather than given one of their own; see
     * {@link DuelSession#requiredLetter()}.
     */
    private Set<Character> rareLettersFor(WordTheme theme) {
        if (theme == null) return props.duel().rareLetters();
        Set<Character> letters = new HashSet<>(props.duel().rareLetters());
        letters.addAll(dictionary.thinLetters(theme));
        return letters;
    }

    private void announce(DuelSession session, long playerId) {
        sockets.send(playerId, "match.found", new DuelMessages.MatchFound(
                session.id(),
                opponentFor(session, playerId),
                session.rated(),
                themeName(session),
                session.turn() == playerId,
                session.chain().get(0).word(),
                String.valueOf(session.requiredLetter()),
                substitutedFrom(session),
                props.duel().turnSeconds(),
                chainFor(session, playerId)));
    }

    /**
     * Who {@code playerId} is playing, from the snapshot the duel started with.
     * Null only for a duel already taken out of the registries, which no frame
     * is built for — see {@link #sendState}.
     */
    private UserDto opponentFor(DuelSession session, long playerId) {
        Players players = duelPlayers.get(session.id());
        if (players == null) return null;
        return playerId == session.playerOne() ? players.two() : players.one();
    }

    /**
     * The theme's name as the frames carry it, or null for a duel played
     * against the whole dictionary — which is what a client reads as "no theme
     * here", since a null field is left out of the frame entirely.
     *
     * <p>The name rather than the id: the app draws it as it stands, the same
     * way it draws every other Uzbek string this server sends.
     */
    private String themeName(DuelSession session) {
        return session.theme() == null ? null : session.theme().label();
    }

    /** The skipped letter as the frames carry it, or null when there was none. */
    private String substitutedFrom(DuelSession session) {
        Character skipped = session.substitutedFrom();
        return skipped == null ? null : String.valueOf(skipped);
    }

    /**
     * Why the chain stepped over that letter, for the note the board draws —
     * the game's own rare-letter rule, or the player spending their skip. Null
     * whenever nothing was stepped over at all.
     */
    private String substitutionReason(DuelSession session) {
        if (session.substitutedFrom() == null) return null;
        return session.letterWasSkipped() ? "power_up" : "rare_letter";
    }

    private UserDto botProfile(double rating) {
        // Never provisional: the bot's rating is picked, not earned, so there is
        // no uncertainty about it to warn anyone off.
        return new UserDto(DuelSession.BOT_ID, "wordbot", "Word Bot", "W", null, (int) Math.round(rating), 0, false);
    }

    // --------------------------------------------------------------- moves

    /** A player's word. Invalid words are rejected without losing the turn. */
    public void submit(long playerId, String rawWord) {
        DuelSession session = duelOf(playerId).orElse(null);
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

            // Reaching the target number of words wins the duel outright.
            if (session.wordsBy(playerId) >= props.duel().wordsToWin()) {
                finish(session, playerId, EndReason.WORDS_LIMIT);
                return;
            }

            long opponent = session.opponentOf(playerId);
            session.passTurnTo(opponent);
            broadcastState(session);
            armTurnTimer(session);

            if (session.botOpponent()) scheduleBotMove(session);
        }
    }

    /** Quitting, backing out of the duel screen, or losing the connection. */
    public void forfeit(long playerId) {
        forfeitFor(playerId);
    }

    /**
     * Forfeits and waits for the result to reach the database. Everything that
     * ends an account's sessions comes through here, and one of those callers
     * needs the wait: the transaction deleting an account erases this player's
     * rows moments later, and a settlement still in flight would put a
     * rating-history row and their learned words straight back in behind it.
     * Waiting makes the order certain instead of leaving it to two threads.
     */
    public void forfeitAndAwaitSettlement(long playerId) {
        Future<?> settlement = forfeitFor(playerId);
        if (settlement == null) return;
        try {
            settlement.get(SETTLEMENT_WAIT_SECONDS, TimeUnit.SECONDS);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        } catch (ExecutionException | TimeoutException e) {
            // Whatever went wrong has been logged where it happened, and the
            // player must not be blocked from deleting or leaving their account
            // over it.
            log.warn("Settlement for {} did not land within {}s", playerId, SETTLEMENT_WAIT_SECONDS);
        }
    }

    /** @return the settlement now in flight, or null if there was no live duel. */
    private Future<?> forfeitFor(long playerId) {
        DuelSession session = duelOf(playerId).orElse(null);
        if (session == null) return null;
        synchronized (session) {
            if (session.finished()) return null;
            return finish(session, session.opponentOf(playerId), EndReason.FORFEIT);
        }
    }

    private String validate(DuelSession session, String word) {
        if (word.isEmpty()) return "empty";
        // Checked before the character scan so a client cannot make the server
        // walk a megabyte of text per frame.
        if (word.length() > props.limits().maxWordLength()) return "too_long";
        if (!word.chars().allMatch(c -> c >= 'a' && c <= 'z')) return "letters_only";
        if (word.length() < props.duel().minWordLength()) return "too_short";
        if (word.charAt(0) != session.requiredLetter()) return "wrong_letter";
        if (session.alreadyUsed(word)) return "already_used";
        // A themed duel asks the narrower question instead of both: every
        // theme's list is a subset of the dictionary, so a word inside the
        // theme is a word the dictionary already vouched for.
        if (session.theme() != null) {
            return dictionary.isInTheme(session.theme(), word) ? null : "off_theme";
        }
        if (!dictionary.isValid(word)) return "not_a_word";
        return null;
    }

    private String messageFor(String code, DuelSession session) {
        return switch (code) {
            case "letters_only" -> "Faqat ingliz harflari";
            case "too_long" -> "Bunday uzun so'z yo'q";
            case "too_short" -> "Kamida " + props.duel().minWordLength() + " ta harf";
            case "wrong_letter" -> "«" + Character.toUpperCase(session.requiredLetter()) + "» harfi bilan boshlanishi kerak";
            case "already_used" -> "Bu so'z zanjirda bor";
            case "not_a_word" -> "Bu so'z ingliz lug'atida yo'q";
            // Named rather than left at "not a word": the word may be a perfect
            // one, and the player has to hear that it is the theme refusing it.
            case "off_theme" -> "«" + themeName(session) + "» mavzusida bunday so'z yo'q";
            case "not_your_turn" -> "Hozir raqibning navbati";
            default -> "So'z qabul qilinmadi";
        };
    }

    private void reject(long playerId, String code, String message) {
        sockets.send(playerId, "duel.rejected", new DuelMessages.Rejected(code, message));
    }

    // ------------------------------------------------------------ power-ups

    /**
     * What {@link PowerUp#ADD_TIME} is worth: ten seconds on a fifteen-second
     * turn. Long enough to be worth the one charge there is — three or four
     * would be spent by the time the button had been found — and short of the
     * turn's own length, which would hand the player a second turn rather than
     * more of this one.
     */
    private static final int ADD_TIME_MS = 10_000;

    /** Words {@link PowerUp#HINT} offers, as the lose screen offers three. */
    private static final int HINT_WORDS = 3;

    /**
     * Spends one of the player's four charges — see {@link PowerUp}.
     *
     * <p>Every condition is checked here rather than trusted to the app, which
     * is the rule this whole class is written to: a tampered client can ask for
     * anything and the worst it gets is a refusal. A duel against another person
     * refuses outright, whatever the frame says, because a power-up in a rated
     * duel is not a feature with a bug in it — it is one player playing a
     * different game from the other.
     *
     * <p>All four are the player's own turn only. Two of them plainly cannot be
     * anything else, the clock and the letter both being the turn's; the hint is
     * for the letter that is being answered now; and pressure is aimed at the
     * bot's reply to the word about to be played, which is scheduled the moment
     * that word arrives.
     */
    public void usePowerUp(long playerId, String type) {
        PowerUp powerUp = PowerUp.of(type);
        if (powerUp == null) {
            sockets.sendError(playerId, "unknown_power_up", "Noma'lum kuchaytirgich");
            return;
        }
        DuelSession session = duelOf(playerId).orElse(null);
        if (session == null || session.finished()) {
            sockets.sendError(playerId, "no_duel", "Faol jang topilmadi");
            return;
        }
        synchronized (session) {
            if (session.finished()) return;
            if (!session.botOpponent()) {
                sockets.sendError(playerId, "not_a_bot_duel", "Kuchaytirgichlar faqat bot bilan mashqda ishlaydi");
                return;
            }
            if (session.turn() != playerId) {
                sockets.sendError(playerId, "not_your_turn", "Hozir raqibning navbati");
                return;
            }
            if (!session.spendPowerUp(powerUp)) {
                sockets.sendError(playerId, "power_up_spent", "Bu kuchaytirgich allaqachon ishlatilgan");
                return;
            }

            List<String> words = List.of();
            switch (powerUp) {
                case ADD_TIME -> {
                    session.extendTurn(ADD_TIME_MS);
                    // The pending expiry is for a turn that is now longer, and
                    // cancelling it is best-effort: extendTurn moves the turn
                    // number so that one, if it is already running, turns itself
                    // away when it reaches the monitor this thread is holding.
                    armTurnTimer(session);
                    broadcastState(session);
                }
                case SKIP_LETTER -> {
                    session.skipLetter();
                    broadcastState(session);
                }
                case HINT -> words = hintsFor(session);
                case PRESSURE -> session.pressureBot();
            }
            sockets.send(playerId, "duel.power_up", new DuelMessages.PowerUpUsed(powerUp.id(), words));
        }
    }

    /**
     * Words that would answer the letter the chain is on — from inside the theme
     * when there is one, or the suggestions would be words this very duel has
     * been refusing all along. The lose screen's hint and {@link PowerUp#HINT}
     * ask the same question, so they ask it in the same place.
     */
    private List<String> hintsFor(DuelSession session) {
        char letter = session.requiredLetter();
        return session.theme() == null
                ? dictionary.hints(letter, session.used(), HINT_WORDS)
                : dictionary.hints(session.theme(), letter, session.used(), HINT_WORDS);
    }

    // --------------------------------------------------------------- social

    /** How often a player may send a chat message or a reaction. */
    private static final Duration SOCIAL_THROTTLE = Duration.ofMillis(400);

    private static final int CHAT_MAX_LENGTH = 200;

    static final String OFFENSIVE_MESSAGE = "Xabarda odobsiz yoki haqoratli so'z bor, u yuborilmadi";

    /** The only reactions a player can send — fixed, not free-form. */
    private static final Set<String> ALLOWED_REACTIONS = Set.of("🔥", "😂", "👏", "😮", "🤝", "😢");

    /**
     * A free-text message for the opponent only — never the sender, who already
     * knows what they typed. Ephemeral like the rest of a duel: nothing here is
     * ever written to the database, and what {@link OffensiveLanguage} refuses is
     * not written to the log either. The words the duel is played with are not
     * chat, and are asked nothing but whether they are words.
     */
    public void sendChat(long playerId, String rawText) {
        DuelSession session = duelOf(playerId).orElse(null);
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
            sockets.sendError(playerId, "message_offensive", OFFENSIVE_MESSAGE);
            return;
        }

        long opponent = session.opponentOf(playerId);
        if (silencedBetween(playerId, opponent)) return;
        sockets.send(opponent, "duel.chat", Map.of("text", trimmed));
    }

    /** A reaction from the fixed emoji set, shown to the opponent only. */
    public void sendReaction(long playerId, String emoji) {
        DuelSession session = duelOf(playerId).orElse(null);
        if (session == null || session.finished()) {
            sockets.sendError(playerId, "no_duel", "Faol jang topilmadi");
            return;
        }
        if (emoji == null || !ALLOWED_REACTIONS.contains(emoji)) {
            sockets.sendError(playerId, "invalid_reaction", "Noma'lum reaksiya");
            return;
        }
        if (!allowSocialFrame(playerId)) return;

        long opponent = session.opponentOf(playerId);
        if (silencedBetween(playerId, opponent)) return;
        sockets.send(opponent, "duel.reaction", Map.of("emoji", emoji));
    }

    /**
     * Whether a block stands between the two, in which case nothing social
     * passes between them for the rest of the duel. The frame is dropped
     * quietly rather than refused: a refusal would tell a blocked sender that
     * they had been blocked. A bot has no account to block or be blocked by.
     */
    private boolean silencedBetween(long senderId, long recipientId) {
        return recipientId != DuelSession.BOT_ID && blocks.blockedEitherWay(senderId, recipientId);
    }

    /**
     * {@code true} once every {@link #SOCIAL_THROTTLE}, per player. A throttled
     * attempt tells the sender and leaves the stored instant alone, so it costs
     * nothing toward the next window.
     */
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
     * Starts watching a friend's live duel — read-only, and pushed the same
     * {@code duel.spectate_state} frame every player's own state is rebuilt
     * from, only naming both sides instead of speaking of "mine". Whoever
     * calls this already knows who they want to watch, not which duel it is:
     * that is looked up here, from {@link #duelOf}, the same lookup every
     * other "is this player playing" question in this class already answers
     * with.
     *
     * <p>Watching somebody else drops whatever this caller was already
     * watching first, so a spectator is never left in two duels' sets at
     * once with only the last one ever hearing from them again.
     */
    public void spectate(long callerId, long targetUserId) {
        if (callerId == targetUserId) {
            sockets.sendError(callerId, "self_spectate", "O'zingizni tomosha qila olmaysiz");
            return;
        }
        // A player mid-duel is the wrong side of this socket to be watching
        // another one: their own duel's frames and the friend's would arrive
        // interleaved on the one connection, and the turn timer runs whether or
        // not they are looking at their own board. Either kind of duel.
        if (live.isBusy(callerId)) {
            sockets.sendError(callerId, "already_in_duel", "Jang paytida tomosha qilib bo'lmaydi");
            return;
        }
        if (!friends.areFriends(callerId, targetUserId)) {
            sockets.sendError(callerId, "not_friends", "Avval do'st bo'lish kerak");
            return;
        }
        // Cheap first: no duel lookup is worth doing for someone who is not
        // even flagged as fighting.
        if (!presence.isInBattle(targetUserId)) {
            sockets.sendError(callerId, "not_in_duel", "Do'stingiz hozir jangda emas");
            return;
        }
        DuelSession session = duelOf(targetUserId).orElse(null);
        if (session == null) {
            sockets.sendError(callerId, "not_in_duel", "Do'stingiz hozir jangda emas");
            return;
        }
        // The friendship answers for the friend, since a block would have ended
        // it, but not for whoever they are playing. Which of the two it was is
        // not said: a blocked player hears what a stranger does.
        if (blocks.blockedAcross(List.of(callerId), List.of(session.playerOne(), session.playerTwo()))) {
            sockets.sendError(callerId, "not_friends", "Avval do'st bo'lish kerak");
            return;
        }

        stopSpectating(callerId);

        DuelMessages.SpectateState state;
        synchronized (session) {
            // The lookup above and this lock are not one step, so the duel
            // can have finished in between — the same gap sendState guards
            // against for a reconnecting player.
            if (session.finished()) {
                sockets.sendError(callerId, "not_in_duel", "Do'stingiz hozir jangda emas");
                return;
            }
            spectatorsByDuelId.computeIfAbsent(session.id(), id -> ConcurrentHashMap.newKeySet()).add(callerId);
            spectatingDuelByUser.put(callerId, session.id());
            state = spectateState(session);
        }
        sockets.send(callerId, "duel.spectate_state", state);
    }

    /** Stops watching whatever duel this caller was spectating, if any. */
    public void stopSpectating(long callerId) {
        String duelId = spectatingDuelByUser.remove(callerId);
        if (duelId == null) return;
        Set<Long> spectators = spectatorsByDuelId.get(duelId);
        if (spectators == null) return;
        spectators.remove(callerId);
        // Only if it is still the same (now empty) set: a duel this id was
        // reused for since — it never is, ids are random, but the pattern
        // this class uses elsewhere costs nothing to repeat — must not lose
        // spectators that just joined it.
        if (spectators.isEmpty()) spectatorsByDuelId.remove(duelId, spectators);
    }

    /**
     * Ends whatever either of the two is watching the other play, now that a
     * block stands between them. The reason names no block: nothing tells a
     * blocked player that they are.
     */
    public void endSpectatingBetween(long one, long two) {
        endSpectatingOf(one, two);
        endSpectatingOf(two, one);
    }

    private void endSpectatingOf(long spectatorId, long playerId) {
        String duelId = spectatingDuelByUser.get(spectatorId);
        if (duelId == null || !duelId.equals(duelByPlayer.get(playerId))) return;
        stopSpectating(spectatorId);
        sockets.send(spectatorId, "duel.spectate_ended", Map.of("reason", "stopped"));
    }

    /** Every spectator still watching, pushed the same frame each player got. */
    private void broadcastToSpectators(DuelSession session) {
        Set<Long> spectatorIds = spectatorsByDuelId.get(session.id());
        if (spectatorIds == null || spectatorIds.isEmpty()) return;
        DuelMessages.SpectateState state;
        synchronized (session) {
            if (session.finished()) return;
            state = spectateState(session);
        }
        for (Long spectatorId : spectatorIds) {
            sockets.send(spectatorId, "duel.spectate_state", state);
        }
    }

    /** Tells every spectator the duel they were watching is over, and drops them. */
    private void endSpectating(DuelSession session, String reason) {
        Set<Long> spectatorIds = spectatorsByDuelId.remove(session.id());
        if (spectatorIds == null) return;
        for (Long spectatorId : spectatorIds) {
            spectatingDuelByUser.remove(spectatorId, session.id());
            sockets.send(spectatorId, "duel.spectate_ended", Map.of("reason", reason));
        }
    }

    /** Callers hold the session's monitor. */
    private DuelMessages.SpectateState spectateState(DuelSession session) {
        Players players = duelPlayers.get(session.id());
        List<DuelMessages.SpectateChainEntry> chain = new ArrayList<>();
        for (DuelSession.ChainWord word : session.chain()) {
            chain.add(new DuelMessages.SpectateChainEntry(word.word(), word.playerId(), word.spentMs()));
        }
        return new DuelMessages.SpectateState(
                session.id(),
                players == null ? null : players.one(),
                players == null ? null : players.two(),
                chain,
                session.turn(),
                String.valueOf(session.requiredLetter()),
                substitutedFrom(session),
                timeLeftMs(session),
                props.duel().turnSeconds(),
                session.wordsBy(session.playerOne()),
                session.wordsBy(session.playerTwo()));
    }

    // ---------------------------------------------------------- disconnects

    /**
     * The player's socket dropped. Losing the connection still hands the win to
     * the opponent — otherwise pulling the plug would be a free escape — but a
     * phone drops its socket for all sorts of innocent reasons, so the forfeit
     * waits out {@link #DISCONNECT_GRACE_SECONDS} and only lands if the player
     * has not come back by then.
     */
    public void connectionLost(long playerId) {
        if (duelOf(playerId).isEmpty()) return;
        ScheduledFuture<?> previous = pendingForfeits.put(
                playerId,
                scheduler.schedule(() -> forfeitIfStillAway(playerId), DISCONNECT_GRACE_SECONDS, TimeUnit.SECONDS));
        if (previous != null) previous.cancel(false);
    }

    /** The player is back on a socket: call off any forfeit waiting on them. */
    public void connectionRestored(long playerId) {
        ScheduledFuture<?> pending = pendingForfeits.remove(playerId);
        if (pending != null) pending.cancel(false);
    }

    private void forfeitIfStillAway(long playerId) {
        // Always drop the entry, including for players who never come back:
        // the task has run and nothing else will clean up after it.
        pendingForfeits.remove(playerId);
        // The window can run out a hair after the new socket turned up.
        if (sockets.isConnected(playerId)) return;
        log.info("Player {} stayed away for {}s, forfeiting", playerId, DISCONNECT_GRACE_SECONDS);
        forfeit(playerId);
    }

    /**
     * Hands a returning player the result of the duel that ended while they
     * were disconnected. Without it they come back to a duel screen that will
     * never move again, because the finish frame was written to a dead socket.
     *
     * <p>Called by the socket handler when a player reconnects with no live
     * duel, and by {@link #deliverFinish} when the reconnect got there first and
     * found the shelf still empty.
     */
    public void sendMissedFinish(long playerId) {
        MissedFinish missed = missedFinishes.remove(playerId);
        if (missed == null || missed.at().isBefore(Instant.now().minus(MISSED_FINISH_TTL))) return;
        // start() clears the shelf for a 1v1 and never hears of a 2v2, so a
        // result a team duel has superseded is found here and dropped here.
        if (live.isBusy(playerId)) return;
        // Back on the shelf if the write did not land. A shelved result is only
        // ever reached for on a reconnect, so taking it off for a socket that
        // turns out to be gone spends the one attempt it was being kept for and
        // leaves the next reconnect nothing to find. Put back only if the shelf
        // is empty again: anything there now belongs to a duel this player has
        // started since, and that one supersedes this result rather than
        // queueing behind it — the rule start() and notifyFinish() both keep.
        resultsUnderWay.put(playerId, missed.frame().duelId());
        sockets.send(playerId, "duel.finished", missed.frame()).thenAccept(went -> {
            if (!went) missedFinishes.putIfAbsent(playerId, missed);
            resultsUnderWay.remove(playerId, missed.frame().duelId());
        });
    }

    /**
     * Whether a player who is in no duel is about to be sent the result of their
     * last one — because it is on the shelf for {@link #sendMissedFinish}, or
     * because it has not got that far yet and will be sent as soon as it has.
     */
    public boolean resultFollows(long playerId) {
        if (live.isBusy(playerId)) return false;
        if (resultsUnderWay.containsKey(playerId)) return true;
        MissedFinish missed = missedFinishes.get(playerId);
        return missed != null && !missed.at().isBefore(Instant.now().minus(MISSED_FINISH_TTL));
    }

    private void rememberMissedFinish(long playerId, DuelMessages.Finished frame) {
        Instant now = Instant.now();
        // Players who never return never collect theirs, so anything past its
        // shelf life is swept here rather than left to pile up.
        missedFinishes.values().removeIf(missed -> missed.at().isBefore(now.minus(MISSED_FINISH_TTL)));
        missedFinishes.put(playerId, new MissedFinish(frame, now));
    }

    // --------------------------------------------------------------- timers

    /**
     * Callers hold the session's monitor: {@code turnTimer} is an ordinary field.
     *
     * <p>Armed for what is left of the turn rather than for a whole one, which
     * is the same thing at the start of a turn and the point of the method on a
     * turn {@link PowerUp#ADD_TIME} has lengthened. One definition of when the
     * turn ends, shared by the timer that enforces it and the number the player
     * is shown counting down — see {@link #timeLeftMs}.
     */
    private void armTurnTimer(DuelSession session) {
        long armedForTurn = session.turnNumber();
        session.setTurnTimer(scheduler.schedule(
                () -> onTurnExpired(session, armedForTurn), timeLeftMs(session), TimeUnit.MILLISECONDS));
    }

    /** How long whoever holds the turn still has, bought seconds included. */
    private int timeLeftMs(DuelSession session) {
        int elapsed = (int) Duration.between(session.turnStartedAt(), Instant.now()).toMillis();
        return Math.max(0, props.duel().turnSeconds() * 1000 + session.turnBonusMs() - elapsed);
    }

    /**
     * Times out whoever is sitting on the turn — but only if it is still the
     * turn this timer was armed for.
     *
     * <p>That check is the whole point of the method taking a turn number.
     * Cancelling a timer is {@code Future.cancel(false)}, which by contract
     * cannot stop a task the scheduler has already picked up, and the task's
     * first act is to wait on the session's monitor, which is not interruptible
     * either. So a player answering with milliseconds to spare could win the
     * monitor first, pass the turn on and arm a fresh timer, and the expiry for
     * the turn they had just finished would then run and hand a rated TIMEOUT
     * loss to the opponent — who had held the turn for about a millisecond. The
     * turn number is the only thing that tells the two apart.
     *
     * <p>Package-private so the concurrency test can fire a stale expiry on cue
     * rather than trying to hit the interleaving by sleeping.
     */
    void onTurnExpired(DuelSession session, long armedForTurn) {
        synchronized (session) {
            if (session.finished()) return;
            if (session.turnNumber() != armedForTurn) return;
            long loser = session.turn();
            finish(session, session.opponentOf(loser), EndReason.TIMEOUT);
        }
    }

    /**
     * How long the bot sits on its answer before playing it. It has the word
     * the moment the turn reaches it — a natural human-like pause is the only thing
     * between that and a robotic duel where every reply lands unnaturally instant.
     */
    public static final int BOT_DELAY_MIN_MS = 1200;
    public static final int BOT_DELAY_SPREAD_MS = 1000;

    /**
     * The same pause once {@link PowerUp#PRESSURE} has been spent on it: about
     * as fast as an answer can arrive and still be read as one.
     */
    public static final int PRESSED_BOT_DELAY_MIN_MS = 300;
    public static final int PRESSED_BOT_DELAY_SPREAD_MS = 300;

    /**
     * Calculates realistic, human-like thinking delay for bot moves based on:
     * 1. Pressure power-up (fast 300-600ms).
     * 2. Bot difficulty tier determined by rating:
     *    - Novice (< 900): 1800ms - 3000ms (searching everyday words)
     *    - Tactician (900 - 1499): 1200ms - 2200ms (steady natural pacing)
     *    - Master (>= 1500): 800ms - 1500ms (rapid mastery)
     * 3. Rare-letter cognitive contemplation: adds 300-600ms for uncommon starting letters ('x', 'q', 'z', 'j').
     */
    public static long calculateBotThinkingDelayMs(boolean isPressed, double botRating, Character requiredLetter) {
        if (isPressed) {
            return PRESSED_BOT_DELAY_MIN_MS + ThreadLocalRandom.current().nextInt(PRESSED_BOT_DELAY_SPREAD_MS);
        }

        int baseMin;
        int spread;
        if (botRating < 900) {
            // Novice: beginner hesitation searching vocabulary
            baseMin = 1800;
            spread = 1200;
        } else if (botRating < 1500) {
            // Tactician: natural human rhythm
            baseMin = 1200;
            spread = 1000;
        } else {
            // Master: sharp and quick
            baseMin = 800;
            spread = 700;
        }

        long delay = baseMin + ThreadLocalRandom.current().nextInt(spread);

        // Rare starting letter contemplation bonus
        if (requiredLetter != null) {
            char lower = Character.toLowerCase(requiredLetter);
            if (lower == 'x' || lower == 'q' || lower == 'z' || lower == 'j') {
                delay += 300 + ThreadLocalRandom.current().nextInt(300);
            }
        }

        return delay;
    }

    private void scheduleBotMove(DuelSession session) {
        boolean isPressed = session.takePressure();
        long delay = calculateBotThinkingDelayMs(isPressed, session.botRating(), session.requiredLetter());
        scheduler.schedule(() -> playBotMove(session), delay, TimeUnit.MILLISECONDS);
    }

    private void playBotMove(DuelSession session) {
        synchronized (session) {
            if (session.finished() || session.turn() != DuelSession.BOT_ID) return;

            int minLength = props.duel().minWordLength() + 1;
            String word = session.theme() == null
                    ? dictionary.botMove(session.requiredLetter(), session.used(), minLength, session.botRating())
                    : dictionary.botMove(
                            session.theme(),
                            session.requiredLetter(),
                            session.used(),
                            minLength,
                            session.botRating());
            if (word == null) {
                // The bot is stuck: the human wins.
                finish(session, session.playerOne(), EndReason.NO_MOVES);
                return;
            }

            int spentMs = (int) Duration.between(session.turnStartedAt(), Instant.now()).toMillis();
            session.addWord(word, DuelSession.BOT_ID, spentMs);
            session.passTurnTo(session.playerOne());
            broadcastState(session);
            armTurnTimer(session);
        }
    }

    // -------------------------------------------------------------- finish

    /** @return the settlement scheduled for it, or null if it had already ended. */
    private Future<?> finish(DuelSession session, long winnerId, EndReason reason) {
        if (!session.finish()) return null;
        // Ahead of the registries letting go of it, so that somebody who comes
        // back in this very moment finds one or the other: the duel they were
        // in, or a result on its way to them.
        resultsUnderWay.put(session.playerOne(), session.id());
        if (!session.botOpponent()) resultsUnderWay.put(session.playerTwo(), session.id());
        deregister(session);
        endSpectating(session, "finished");

        // Recording a result is a database transaction, and every caller of
        // finish() holds this duel's monitor. Settling on the pool instead
        // keeps that monitor — and the timer thread that took it — free.
        return scheduler.submit(() -> settle(session, winnerId, reason));
    }

    private void settle(DuelSession session, long winnerId, EndReason reason) {
        MatchResultService.Outcome outcome = recordResult(session, winnerId, reason);
        if (outcome == null) {
            outcome = MatchResultService.Outcome.unrecorded();
        }

        // Read and cleared here, before either player is told: a tournament
        // match's winner advancing into the next round is not something either
        // screen's own frame handling should have to wait on or be able to miss.
        Long tournamentMatchId = tournamentMatchByDuel.remove(session.id());
        if (tournamentMatchId != null) {
            try {
                tournaments.onDuelFinished(tournamentMatchId, winnerId, outcome.matchId());
            } catch (RuntimeException e) {
                log.error("Tournament match {} could not be advanced from duel {}", tournamentMatchId, session.id(), e);
            }
        }

        try {
            notifyFinish(session, session.playerOne(), winnerId, reason, outcome);
            if (!session.botOpponent()) {
                notifyFinish(session, session.playerTwo(), winnerId, reason, outcome);
            }
        } catch (RuntimeException e) {
            log.error("Duel {} could not be reported to its players", session.id(), e);
            resultsUnderWay.remove(session.playerOne(), session.id());
            resultsUnderWay.remove(session.playerTwo(), session.id());
        }
        log.info("Duel {} finished: winner={} reason={}", session.id(), winnerId, reason);

        // Last, with no monitor held and nobody waiting: the players have been told.
        if (session.rated() && !session.botOpponent()) {
            pace.look(outcome.matchId(), List.of(session.playerOne(), session.playerTwo()), session.chain());
        }
    }

    /**
     * Writes the result, trying again when the database turns it down. Two
     * settlements sharing a player race for that player's row, and the one that
     * loses is refused at commit and rolled back whole — not a row of it
     * survives — so replaying it over freshly read values is both safe and all
     * the recovery it needs. Two sharing more than one player can also end up
     * each holding the row the other is waiting for; the database then picks one
     * and rolls that back, which comes as another exception and is the same
     * defeat. The retry belongs out here rather than inside the result service:
     * only a call through the bean opens a fresh transaction.
     *
     * <p>Never throws, and that is the point. A result nobody could write is
     * still a duel that ended, and both players have to be told: without the
     * finish frame they sit on a duel screen that never moves again, and even
     * the missed-finish backstop has nothing to hand them when they come back.
     */
    private MatchResultService.Outcome recordResult(DuelSession session, long winnerId, EndReason reason) {
        for (int attempt = 1; attempt <= SETTLE_ATTEMPTS; attempt++) {
            try {
                return results.record(session, winnerId, reason);
            } catch (ConcurrencyFailureException e) {
                log.warn("Duel {} settlement lost a race for a player's row (attempt {} of {})",
                        session.id(), attempt, SETTLE_ATTEMPTS);
                pauseBeforeRetry(attempt);
            } catch (RuntimeException e) {
                log.error("Duel {} could not be settled", session.id(), e);
                return MatchResultService.Outcome.unrecorded();
            }
        }
        log.error("Duel {} gave up settling after {} attempts", session.id(), SETTLE_ATTEMPTS);
        return MatchResultService.Outcome.unrecorded();
    }

    /**
     * A scattered moment before trying again, growing with each attempt so that
     * settlements queued on one player's row spread out instead of colliding
     * again in the same instant. Waiting on the pool is deliberate: whoever
     * forfeited may be waiting for this result to be written, and handing the
     * retry to another thread would tell them it had landed before it had.
     */
    private void pauseBeforeRetry(int attempt) {
        try {
            Thread.sleep(attempt * (5L + ThreadLocalRandom.current().nextInt(20)));
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }

    /**
     * Ends a duel nobody won — used when the server itself is going away. No
     * result is recorded and no rating moves; the players are simply told the
     * duel is over so their screens can move on.
     */
    private void abort(DuelSession session) {
        if (!session.finish()) return;
        deregister(session);
        endSpectating(session, "aborted");
        for (long playerId : session.botOpponent()
                ? new long[] {session.playerOne()}
                : new long[] {session.playerOne(), session.playerTwo()}) {
            sockets.send(playerId, "duel.aborted", Map.of(
                    "duelId", session.id(),
                    "message", "Server qayta ishga tushmoqda — jang bekor qilindi"));
        }
        log.info("Duel {} aborted (shutdown)", session.id());

        // The bracket has to hear of it as well: a match left as being played,
        // by a duel that is over, would never be offered to its players again.
        // On the pool like a settlement, because the caller holds this duel's
        // monitor and this is a database transaction.
        Long tournamentMatchId = tournamentMatchByDuel.remove(session.id());
        if (tournamentMatchId != null) scheduler.submit(() -> handBackTournamentMatch(session, tournamentMatchId));
    }

    /**
     * Best effort, and enough: a server on its way down may already have let go
     * of the tournament service, and whatever could not be handed back from
     * here is found by {@code InterruptedMatchRecovery} on the next start.
     */
    private void handBackTournamentMatch(DuelSession session, long tournamentMatchId) {
        try {
            tournaments.onDuelAborted(tournamentMatchId);
        } catch (RuntimeException e) {
            log.warn("Tournament match {} of aborted duel {} is left to the next start: {}",
                    tournamentMatchId, session.id(), e.toString());
        }
    }

    /**
     * Takes the duel out of the live registries. Both removals are conditional
     * on the entry still belonging to <em>this</em> session: an unconditional
     * remove would tear down whatever duel the player had moved on to.
     */
    private void deregister(DuelSession session) {
        duels.remove(session.id(), session);
        duelPlayers.remove(session.id());
        lastSocialAt.remove(session.playerOne());
        if (duelByPlayer.remove(session.playerOne(), session.id())) {
            presence.battleEnded(session.playerOne());
        }
        if (!session.botOpponent()) {
            lastSocialAt.remove(session.playerTwo());
            if (duelByPlayer.remove(session.playerTwo(), session.id())) {
                presence.battleEnded(session.playerTwo());
            }
        }
    }

    private void notifyFinish(
            DuelSession session, long playerId, long winnerId, EndReason reason, MatchResultService.Outcome outcome) {

        // A duel the player has already left behind must not speak for the one
        // they are in now. Settling happens on the pool after a database
        // transaction, so by the time it gets here somebody who backed out and
        // queued again can be several moves into a new duel — and the finish
        // frame would go down that same live socket, where the app applied it to
        // whatever duel it was holding: their board vanished onto a result
        // screen and their new opponent was left playing someone who had gone
        // silent. start() drops any waiting missed finish for exactly this
        // reason; this is that same rule on the live path.
        //
        // Dropped rather than kept for later, deliberately. The result was
        // written before this ran, so their rating, their stats and their match
        // history all have it; what is given up is only the win or lose screen
        // for a duel they chose to walk out of. Keeping the frame instead would
        // hand them that stale screen on their next reconnect — the same
        // supersession coming back through the other door. Only the player who
        // moved on is skipped: their opponent is told through their own call.
        //
        // This duel left the registries before it was settled, so a player who
        // is busy is busy with another one — a 2v2 as much as a 1v1, since the
        // win or lose screen would take either board away.
        if (live.isBusy(playerId)) {
            log.info("Duel {} result withheld from {}: they are already in another one", session.id(), playerId);
            resultsUnderWay.remove(playerId, session.id());
            return;
        }

        MatchResultService.PlayerResult result =
                outcome != null ? outcome.forPlayer(playerId) : new MatchResultService.PlayerResult(0, 0, 0, 0, 0);
        boolean won = winnerId == playerId;

        // The lose screen offers three words for the letter the player got
        // stuck on, so the hint is only computed for the loser. That is the
        // letter the rules handed over, substitution and all — which is also
        // why there is always something to suggest: no chain ever ends on a
        // letter the dictionary is thin on.
        String stuckLetter = null;
        List<String> hints = List.of();
        if (!won) {
            stuckLetter = String.valueOf(Character.toUpperCase(session.requiredLetter()));
            hints = hintsFor(session);
        }

        DuelMessages.Finished frame = new DuelMessages.Finished(
                session.id(),
                session.opponentOf(playerId),
                session.botOpponent(),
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
                hints);

        deliverFinish(playerId, frame);
    }

    /**
     * Hands the player their result, or shelves it for their return — and then
     * looks once more, which is the part with a reason behind it.
     *
     * <p>A returning player asks for a shelved result exactly once, when their
     * socket comes up, and they are sent to the shelf rather than to a board
     * because the duel left the registries back in {@link #finish}, before the
     * settlement was even queued. Everything therefore rests on whether the
     * frame is on that shelf by the time they look. It is put there one
     * statement after the registry is read here, with no lock held across the
     * two — the settlement runs off the session's monitor on purpose, so that
     * moves and turn timers never queue behind a database transaction. A pool
     * thread stopped between those two statements for a few milliseconds, which
     * is a GC pause, an exhausted CPU quota or simply four other duels wanting
     * the same cores, is all the room a whole reconnect needs: the player
     * registers a socket, is told there is nothing waiting for them, and settles
     * onto the lobby — and the result is shelved a moment later for a return
     * that has already happened. Nobody looks again. Their next reconnect may be
     * hours off and the shelf only keeps a result for {@link #MISSED_FINISH_TTL},
     * so the duel does not arrive late, it never arrives at all: a rating that
     * moved when the result was recorded, and nothing on screen to account for
     * it.
     *
     * <p>Hence the second look. Shelving first and reading the registry after
     * leaves the two threads no gap to fall through, because each map is atomic
     * on its own — either this read sees the socket the reconnect registered and
     * the result goes out from here, or it does not, and a read taken after the
     * shelving that still missed the registration means the reconnect registered
     * later still, so its own look at the shelf found the frame already on it.
     * Both threads taking it at once is not a double send; one remove wins and
     * the other finds nothing.
     *
     * <p>Standing in for a reconnect means standing in for its conditions too,
     * so the live duel is checked the way the socket handler checks it before
     * asking. That is the supersession rule {@link #notifyFinish} opens with,
     * applied at the last moment before the send rather than the first: a result
     * must never land on the board of a duel the player has started since.
     *
     * <p>Whether the frame went is the send's own answer rather than a guess
     * taken beforehand, and that is the second thing here with a reason behind
     * it. Asking the registry first and writing after left a gap of exactly the
     * same shape as the one above: {@link SocketRegistry#send} does nothing at
     * all for a session that has closed since, and a write that fails outright
     * is logged at DEBUG and forgotten — so a socket dying in that gap took the
     * result with it. Nothing was shelved, so the reconnect that followed found
     * the shelf empty and was shown the lobby, and a rated duel ended with the
     * rating moved and the player never told which way. A send that comes back
     * false now lands on the same path as a player who was never connected at
     * all, which is the path that was already right.
     *
     * <p>That answer is there at once unless another thread was caught writing
     * to the same phone, and then this does not wait for it: the shelving is
     * left with the frame, for whoever learns that it did not go.
     */
    private void deliverFinish(long playerId, DuelMessages.Finished frame) {
        sockets.send(playerId, "duel.finished", frame).thenAccept(went -> {
            // A player who lost the socket — the usual way a duel ends this way —
            // cannot be told now, so the result is kept for their reconnect.
            if (!went) rememberMissedFinish(playerId, frame);
            resultsUnderWay.remove(playerId, frame.duelId());
            if (went) return;
            if (sockets.isConnected(playerId) && !live.isBusy(playerId)) sendMissedFinish(playerId);
        });
    }

    // ---------------------------------------------------------------- state

    private void broadcastState(DuelSession session) {
        sendState(session, session.playerOne());
        if (!session.botOpponent()) sendState(session, session.playerTwo());
        broadcastToSpectators(session);
    }

    /**
     * Callable from any thread — a reconnect arrives on a socket thread while a
     * bot move may be appending to the chain on a timer thread. Reading the
     * session without its monitor could see that list mid-write.
     *
     * <p>Nothing is sent for a duel that has already ended, and that guard is
     * what keeps a dead board from coming back to life. A reconnect finds the
     * duel in the live registry on a socket thread and arrives here a moment
     * later; in between, a turn can expire and end it. The finish frame is
     * written to the same socket, so without this the app would be handed the
     * result and then told to raise a board for the very duel it settled — and
     * would sit on that board forever, because nothing else was ever coming for
     * it. Both the flag and this method take the session's monitor, which is
     * what puts the two in an order: either the state goes out before the duel
     * ends, or the result is the last thing that duel says.
     */
    public void sendState(DuelSession session, long playerId) {
        DuelMessages.DuelState state;
        synchronized (session) {
            if (session.finished()) return;

            long opponent = session.opponentOf(playerId);

            state = new DuelMessages.DuelState(
                    session.id(),
                    opponentFor(session, playerId),
                    session.rated(),
                    themeName(session),
                    chainFor(session, playerId),
                    session.turn() == playerId,
                    String.valueOf(session.requiredLetter()),
                    substitutedFrom(session),
                    substitutionReason(session),
                    timeLeftMs(session),
                    props.duel().turnSeconds(),
                    session.wordsBy(playerId),
                    session.wordsBy(opponent),
                    session.turn() != playerId);
        }
        sockets.send(playerId, "duel.update", state);
    }

    private List<ChainEntry> chainFor(DuelSession session, long playerId) {
        List<ChainEntry> out = new ArrayList<>();
        for (DuelSession.ChainWord word : session.chain()) {
            out.add(new ChainEntry(word.word(), word.playerId() == playerId, word.spentMs()));
        }
        return out;
    }

    public Optional<DuelSession> duelOf(long playerId) {
        String id = duelByPlayer.get(playerId);
        return id == null ? Optional.empty() : Optional.ofNullable(duels.get(id));
    }

    public boolean isPlaying(long playerId) {
        return duelOf(playerId).isPresent();
    }

    public int activeDuels() {
        return duels.size();
    }

    /** Words in this duel that the player had never played before. */
    Set<String> wordsPlayedBy(DuelSession session, long playerId) {
        Set<String> out = new HashSet<>();
        for (DuelSession.ChainWord word : session.chain()) {
            if (word.playerId() == playerId) out.add(word.word());
        }
        return out;
    }

    User requireUser(long id) {
        return users.require(id);
    }
}
