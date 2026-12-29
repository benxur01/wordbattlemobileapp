package uz.wordbattle.config;

import java.time.Duration;
import java.time.ZoneId;
import java.util.List;
import java.util.Set;
import java.util.stream.Collectors;
import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.boot.context.properties.bind.DefaultValue;
import org.springframework.util.unit.DataSize;

/**
 * Every tunable the game has, bound from the {@code wordbattle.*} block of
 * application.yml.
 *
 * <p>Each section carries defaults: a missing block used to bind to {@code null}
 * and only blow up later inside a scheduled task, which is a poor way to learn
 * about a typo in the configuration.
 *
 * <p>Those defaults are not a fallback nobody meets — they are what the test
 * suite plays on. The test classpath carries an application.yml that shadows
 * the shipped one entirely rather than adding to it, and it restates only the
 * infrastructure it has to (an in-memory database, a signing secret, dev
 * login). Every game rule below is therefore bound from these annotations
 * during a test run and from application.yml in front of real players, which
 * means the two can disagree without anything saying so: change a rule in the
 * yml alone and the suite goes on proving the old one. That is not theoretical.
 * It was found by setting {@code turn-seconds: 99} in the shipped file and
 * watching the test that asserts 15 pass, and the matchmaking retune below came
 * within an afternoon of shipping the same way.
 *
 * <p>So every value here has to stay equal to the yml.
 * {@link uz.wordbattle.config.ShippedConfigurationTest} fails the build when
 * one of them moves without the other, and names the two properties that are
 * meant to differ.
 */
@ConfigurationProperties(prefix = "wordbattle")
public record AppProperties(
        @DefaultValue Jwt jwt,
        @DefaultValue Google google,
        @DefaultValue Duel duel,
        @DefaultValue Matchmaking matchmaking,
        @DefaultValue Rating rating,
        @DefaultValue Cors cors,
        @DefaultValue Limits limits,
        @DefaultValue Presence presence,
        @DefaultValue Auth auth,
        @DefaultValue Admin admin,
        @DefaultValue Tournament tournament,
        @DefaultValue AppLinks appLinks,
        @DefaultValue Legal legal,
        @DefaultValue Recovery recovery,
        @DefaultValue Protection protection,
        /**
         * The zone every "which day is it" decision is made in — daily streaks
         * and the practice word of the day. UTC would roll those over at 05:00
         * local time for the players this game is built for.
         */
        @DefaultValue("Asia/Tashkent") ZoneId timeZone,
        @DefaultValue("false") boolean devLoginEnabled) {

    /**
     * No default secret on purpose. A placeholder here is a placeholder in
     * production — one that anyone reading the repository can sign tokens with
     * — and the only way that never happens is for the server to refuse to
     * start without a real one. See {@code .env.example}.
     */
    public record Jwt(String secret, @DefaultValue("P30D") Duration ttl, @DefaultValue("wordbattle") String issuer) {}

    /**
     * Browser origins allowed to call the API. Empty — the default — means no
     * CORS headers at all, which is right for a phone app: CORS only exists to
     * let browsers relax the same-origin rule, and there is no browser here.
     */
    public record Cors(@DefaultValue List<String> allowedOrigins) {
        public boolean enabled() {
            return allowedOrigins != null && !allowedOrigins.isEmpty();
        }
    }

    /**
     * How the first admin comes to exist. The role is a column on {@code users}
     * and the panel grants it, which leaves the usual bootstrap problem: nobody
     * can open the panel until somebody already has it.
     *
     * <p>So one id, given as an environment variable, is granted the role on
     * startup and nothing else happens. Empty — the default — grants nobody,
     * which is what a server that has been set up already wants: leaving the
     * variable exported is harmless, since a second grant to an account that
     * holds the role writes nothing.
     */
    public record Admin(
            @DefaultValue("") String bootstrapUserId,
            /**
             * Whether the panel's API answers the machine the server runs on and
             * nobody else — see {@code uz.wordbattle.admin.LocalRequests} for
             * how the two are told apart.
             */
            @DefaultValue("false") boolean localOnly,
            /**
             * Whether the panel asks for a code from an authenticator app
             * besides the sign-in — see {@code
             * uz.wordbattle.admin.AdminSecondFactors}. Without it a password is
             * all that stands between a thief and everybody's account.
             */
            @DefaultValue("true") boolean secondFactor,
            /**
             * One user whose second factor is taken away at the start, for when
             * the phone and the recovery codes are both lost. Once only, however
             * long it is left set: see {@code
             * uz.wordbattle.admin.AdminSecondFactorReset}.
             */
            @DefaultValue("") String secondFactorResetUserId,
            /** How long a right code opens the panel for, however busy it is. */
            @DefaultValue("PT12H") Duration passLifetime,
            /** And how long the panel may have been left alone in that time. */
            @DefaultValue("PT1H") Duration passIdle) {
        public boolean configured() {
            return bootstrapUserId != null && !bootstrapUserId.isBlank();
        }
    }

    /**
     * Android App Links for shared tournament links. The app claims {@code
     * https://<host>/t/<id>} in its manifest, and Android hands such a link to
     * the app only once {@code /.well-known/assetlinks.json} on that host names
     * a certificate the installed build is signed with — see {@code
     * uz.wordbattle.site.AssetLinksController}.
     *
     * <p>Empty by default: until there is a production domain and a release key
     * the file publishes no statement at all, rather than a placeholder a
     * verifier would read as a claim about a certificate that does not exist.
     */
    public record AppLinks(
            @DefaultValue List<String> sha256Fingerprints,
            /**
             * Where the app can be installed from, offered on the page such a
             * link opens in a browser — see {@code
             * uz.wordbattle.site.TournamentLinkController}. Empty until the app
             * is in a store: the page then says so instead of linking to a
             * listing that is not there.
             */
            @DefaultValue("") String storeUrl) {}

    /**
     * Who {@code /privacy}, {@code /terms} and {@code /delete-account} name as
     * running the game, and where a player writes about their data — see {@code
     * uz.wordbattle.site.LegalController}. Both defaults are placeholders that
     * belong to nobody; a real deployment sets both.
     */
    public record Legal(
            @DefaultValue("support@example.uz") String contactEmail,
            @DefaultValue("Word Battle") String operatorName) {}

    /** Verified account-recovery email. */
    public record Recovery(
            /** The address the letters come from. */
            @DefaultValue("") String from,
            /**
             * Whether a production server may not start without a mail server to
             * send them through — see {@link RecoveryMailConfigurationGuard}.
             */
            @DefaultValue("true") boolean required) {}

    /** Per-connection ceilings, so one client cannot monopolise the server. */
    public record Limits(
            @DefaultValue("20") int socketFramesPerSecond,
            @DefaultValue("40") int socketFrameBurst,
            @DefaultValue("64") int maxWordLength) {}

    /**
     * When an open connection stops meaning that somebody is there. Nothing is
     * closed or taken from the player over either of these: the next frame from
     * them undoes it.
     */
    public record Presence(
            /**
             * How long a connection may say nothing before its player no longer
             * counts as online. The app sends a {@code ping} every 25 seconds
             * for as long as it runs, so this is two of them missed and a little
             * more: a phone that is asleep, or has left the network without a
             * word.
             */
            @DefaultValue("PT65S") Duration silenceLimit,
            /**
             * How long a player may have the app out of sight and still be put
             * in a tournament match. Long enough for a glance at a message, and
             * shorter than the turn they would come back to.
             */
            @DefaultValue("PT10S") Duration awayGrace) {}

    /**
     * How hard one address may try the two password routes. The pre-auth twin
     * of {@link Limits}: every other ceiling in the game is spent by a player
     * the server has already named, and {@code /api/auth/login} and
     * {@code /api/auth/register} are precisely where the caller is nobody yet —
     * one is where a password is guessed at, the other where accounts are
     * invented by the thousand.
     *
     * <p>Ten a minute is far above a player who mistyped their own password and
     * far below a dictionary run, and the burst is what carries a household or
     * a phone network sharing one address through a busy minute — see
     * {@link uz.wordbattle.auth.AuthRateLimiter} for why the address is the only
     * handle these two routes leave.
     */
    public record Auth(@DefaultValue("10") int attemptsPerMinute, @DefaultValue("20") int attemptBurst) {}

    /**
     * The <em>Web</em> OAuth client id, not the Android one: Google Sign-In on
     * the phone is asked for a token addressed to the backend, so {@code aud}
     * carries the web client id and that is what has to match here.
     */
    public record Google(@DefaultValue("") String webClientId) {
        public boolean configured() {
            return webClientId != null && !webClientId.isBlank();
        }
    }

    public record Duel(
            @DefaultValue("15") int turnSeconds,
            @DefaultValue("3") int minWordLength,
            @DefaultValue("9") int wordsToWin,
            @DefaultValue("12") int inviteTimeoutSeconds,
            /**
             * Letters no chain is ever left standing on: a word ending in one
             * of these hands the next player the letter before it instead. See
             * {@link uz.wordbattle.match.DuelSession#requiredLetter()} for the
             * rule, and for why these two are the ones that need it.
             */
            @DefaultValue({"x", "z"}) Set<Character> rareLetters) {

        /**
         * Words are lowercased before anything in the game looks at them, so a
         * configured {@code X} would match nothing and quietly put the trap
         * back. Folding the case here means the setting cannot be written in a
         * way that silently does nothing.
         */
        public Duel {
            rareLetters = rareLetters.stream()
                    .map(Character::toLowerCase)
                    .collect(Collectors.toUnmodifiableSet());
        }
    }

    /**
     * The queue's rating window and the moment the bot takes over. The numbers
     * are one setting between them: {@code maxBand} means nothing unless the
     * widening reaches it before {@code botFallbackSeconds} — see
     * application.yml for the pair of players stranded on bots when it did not.
     *
     * <p>{@code MatchmakingBandTest} holds that relationship, walking the window
     * second by second against the shipped file; the equality of these five with
     * the yml is covered with every other property, as described above.
     */
    public record Matchmaking(
            @DefaultValue("75") int initialBand,
            @DefaultValue("40") int bandStep,
            @DefaultValue("500") int maxBand,
            @DefaultValue("3") int stepSeconds,
            @DefaultValue("35") int botFallbackSeconds,
            /**
             * How far above the waiting player's own rating the fallback bot is
             * presented — and played, since the rating decides which words it
             * answers with. Above rather than level: the bot is what a player
             * gets instead of the opponent they were looking for, and one that
             * cannot lose interest is worth a little more than an even match.
             */
            @DefaultValue("75") int botRatingOffset) {}

    /**
     * How long one Glicko-2 rating period lasts, which is the unit the
     * inactivity growth in {@link uz.wordbattle.rating.Glicko2#inflateForInactivity}
     * counts in: a player away for one of these comes back one period's worth
     * less certain.
     *
     * <p>A day rather than the paper's usual week or month. Those windows are
     * sized for correspondence chess; a duel here is over in a couple of
     * minutes and the app is already built around a daily rhythm — the streak,
     * the practice word — so a day is far closer to "a typical player's worth
     * of games" than a longer one would be.
     */
    public record Rating(
            @DefaultValue("PT24H") Duration periodDuration,
            /**
             * How many duels between the same two players — or the same two
             * teams — count for rating in one local day. Two friends taking
             * turns to lose used to be the fastest way up the ladder there was.
             * Whatever they play after that is an ordinary duel in every other
             * way — see {@link uz.wordbattle.match.RatedDuels}.
             */
            @DefaultValue("3") int ratedDuelsPerPairPerDay,
            /**
             * How many duels a player was invited to, or invited somebody to,
             * count for rating in one local day, whoever they were with. The
             * limit above is one per pair, and a second account is easily made:
             * with ten of them it was thirty duels a day arranged to be won. The
             * queue chooses the opponent itself and is not counted here — except
             * in 2v2, where it has found a team with a friend of theirs in it.
             */
            @DefaultValue("3") int ratedFriendDuelsPerDay,
            /**
             * How many duels of tournaments that players made count for rating
             * for one player in one local day, 1v1 and 2v2 together. A bracket
             * of one's own can be filled with second accounts as well, and each
             * of them is another pair. Four is every round of a bracket of
             * sixteen. An administrator's tournament and the server's own are
             * not counted here.
             */
            @DefaultValue("4") int ratedTournamentDuelsPerDay) {}

    /**
     * What stands between the server and somebody who means it harm: how much,
     * how often and how many. None of it is met by anybody playing the game, and
     * a zero switches the limit it is given to off.
     *
     * <p>All of it is kept in memory, for a bounded number of accounts and
     * addresses, and begins again with a restart — except the limits on
     * tournaments, which are counted in the database, and what {@link PaceLimits}
     * finds.
     */
    public record Protection(
            @DefaultValue Requests requests,
            @DefaultValue Handshakes handshakes,
            @DefaultValue SignIn signIn,
            @DefaultValue Mail mail,
            @DefaultValue Play play,
            @DefaultValue PaceLimits pace) {

        /** The REST API. */
        public record Requests(
                /** No request the app makes comes near this. Anything longer is refused unread. */
                @DefaultValue("32KB") DataSize maxBody,
                /** How long a request may take to send its body, however steadily it trickles. */
                @DefaultValue("PT15S") Duration bodyTimeout,
                @DefaultValue("20") int perAccountPerSecond,
                @DefaultValue("100") int perAccountBurst,
                /**
                 * Wider than an account's, because an address is not a person: a
                 * school, or a mobile operator, is hundreds of players behind one.
                 */
                @DefaultValue("100") int perAddressPerSecond,
                @DefaultValue("500") int perAddressBurst) {}

        /** Opening the WebSocket. The app tries again after 1, 2, 4, 8 and 15 seconds. */
        public record Handshakes(
                @DefaultValue("20") int perAccountPerMinute,
                @DefaultValue("20") int perAccountBurst,
                /** Everybody behind one address comes back at once when the server restarts. */
                @DefaultValue("600") int perAddressPerMinute,
                @DefaultValue("400") int perAddressBurst,
                /**
                 * Whether the token may be in the address, as {@code ?token=}. A
                 * browser has no other way, and addresses end up in logs: with no
                 * web build of the game this can be switched off.
                 */
                @DefaultValue("true") boolean tokenInQuery) {}

        /** Beside {@link Auth}, which is one limit per address on all of the password routes. */
        public record SignIn(
                /** Wrong passwords for one account, and wrong codes for one email, in {@link #failureWindow}. */
                @DefaultValue("10") int failuresPerAccount,
                @DefaultValue("PT15M") Duration failureWindow,
                /**
                 * How long a phone the player has signed in on is remembered as
                 * theirs — see {@link uz.wordbattle.auth.DeviceTokens}. Every
                 * sign-in begins it again.
                 */
                @DefaultValue("P180D") Duration deviceTokenLifetime,
                /** Accounts opened with a password from one address. */
                @DefaultValue("200") int registrationsPerAddressPerHour,
                /** Google sign-ins from one address: a whole class may be doing it in the same minute. */
                @DefaultValue("120") int googlePerMinute,
                @DefaultValue("300") int googleBurst) {}

        /** The codes sent to an address, whoever asks for them and for whichever account. */
        public record Mail(
                @DefaultValue("3") int codesPerAddressPerHour,
                @DefaultValue("5") int codesPerAddressPerDay,
                /** To everybody together. Below what the mail provider allows, or it is the one that stops. */
                @DefaultValue("500") int codesPerDay) {}

        /** What players can do to each other, or to the database, by doing it too often. */
        public record Play(
                @DefaultValue("3") int unfinishedTournaments,
                @DefaultValue("10") int tournamentsPerDay,
                /** How many times one player may be invited to one tournament, whatever they answer. */
                @DefaultValue("3") int tournamentInvitesPerPlayerPerDay,
                @DefaultValue("50") int friendRequestsPerDay,
                /** After a challenge or a team invite was turned down, before the same friend can be asked again. */
                @DefaultValue("PT15S") Duration pauseAfterRefusal,
                /** Searches, bot duels and challenges begun by one player: each of them can end in a row written. */
                @DefaultValue("20") int gamesPerMinute,
                @DefaultValue("40") int gameBurst) {}

        /**
         * When the way somebody answers in rated duels is shown to an
         * administrator as a program's. Shown, and nothing else: see {@code
         * uz.wordbattle.moderation.PaceService}. Where the numbers come from is
         * in application.yml.
         */
        public record PaceLimits(
                /** Words of one player in one duel, below which it is not looked at. */
                @DefaultValue("6") int minWords,
                /** A word that took no more than this for each of its letters is a machine's. */
                @DefaultValue("80") int machineMsPerLetter,
                /** How many of the words have to be, for the duel to be. */
                @DefaultValue("0.8") double machineShare,
                /** The most the times of the answers differ by, as a part of their average, and are still too even. */
                @DefaultValue("0.05") double steadySpread,
                /** Answers slower than this are not called even: some people wait for the clock. */
                @DefaultValue("PT8S") Duration steadyWithin,
                /** Such duels before a player is shown. Zero switches all of it off. */
                @DefaultValue("4") int minDuels,
                /** And what part of all their rated duels they have to be. */
                @DefaultValue("0.25") double minShare,
                /** How far back the duels are counted, and how long what was noted about them is kept. */
                @DefaultValue("P30D") Duration window) {}
    }

    /**
     * How long a bracket waits for its players, and the two weekly Global
     * tournaments {@code GlobalTournamentScheduler} opens — nobody has to run
     * either, so each is a cron and a size rather than a whole record of
     * admin-shaped settings.
     */
    public record Tournament(
            /**
             * How long a match that could be played waits to be, before it is
             * decided without a duel — see {@code TournamentService#settleOverdue}.
             * A day, because the players of a friends' or an admin's bracket
             * agree on nothing beforehand: whatever hour one of them has free,
             * it comes round once in that time.
             */
            @DefaultValue("PT24H") Duration matchDeadline,
            @DefaultValue Global global,
            @DefaultValue GlobalTeam globalTeam) {
        public record Global(
                /** When a fresh bracket opens, in {@link AppProperties#timeZone()}. Monday at 08:00 by default. */
                @DefaultValue("0 0 8 * * MON") String cron,
                /**
                 * When the bracket kicks off, every week, whether or not it
                 * filled: Sunday evening in {@link AppProperties#timeZone()}.
                 * Fixed on purpose — the one tournament everybody is in has to
                 * be at an hour a player can plan their Sunday around, so a
                 * bracket that filled on Tuesday waits here with the rest.
                 *
                 * <p>Which makes this the end of the collecting as well: at
                 * this moment whoever has accepted plays, whoever has not is
                 * out, and the bracket shrinks to fit — see {@code
                 * TournamentService#finalizeOpenGlobal}.
                 */
                @DefaultValue("0 0 19 * * SUN") String finalizeCron,
                /** How many of the top-rated players this week's bracket is offered to. */
                @DefaultValue("32") int size,
                /**
                 * How long a Global invite waits for an answer before the seat
                 * is offered to the next player down the ladder. Long enough
                 * that a player who opens the app once over a weekend still
                 * gets to answer their own invite, short enough that a bracket
                 * is not held up for a week by somebody who has stopped
                 * playing. Both brackets are swept on this one value — a 2v2
                 * invite is no more urgent than a 1v1 one.
                 */
                @DefaultValue("PT48H") Duration inviteTtl,
                /**
                 * {@link Tournament#matchDeadline()} for the two Global
                 * brackets, which are played in one evening: 45 minutes a round
                 * puts the last of five rounds before midnight on Sunday, and
                 * the next bracket opens on Monday morning only if this one is
                 * over. Like the value above, it holds for the 2v2 bracket too.
                 */
                @DefaultValue("PT45M") Duration matchDeadline) {}

        /** The 2v2 bracket beside it, staggered at both ends so the two never open or kick off in the same instant. */
        public record GlobalTeam(
                /** When a fresh 2v2 bracket opens, in {@link AppProperties#timeZone()}. Monday at 09:00 by default. */
                @DefaultValue("0 0 9 * * MON") String cron,
                /** Its own kickoff, half an hour after the 1v1 one — see {@link Global#finalizeCron()}. */
                @DefaultValue("0 30 19 * * SUN") String finalizeCron,
                /** How many <em>teams</em> the bracket seats — twice as many players are invited. */
                @DefaultValue("8") int size) {}
    }
}
