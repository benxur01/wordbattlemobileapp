package uz.wordbattle.migration;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.ArrayList;
import java.util.List;
import org.flywaydb.core.Flyway;
import org.flywaydb.core.api.configuration.FluentConfiguration;
import org.flywaydb.core.api.output.MigrateResult;
import org.junit.jupiter.api.Test;

/**
 * Runs {@code db/migration} against a real PostgreSQL.
 *
 * <p>The rest of the suite is fast because it runs on H2 with {@code
 * ddl-auto: create-drop}, which builds the schema out of the entities and never
 * opens a migration file. Production does the opposite — Flyway builds the
 * schema and Hibernate only checks it — so without this test the migrations
 * would first run on the production database, and a migration that fails takes
 * the whole server down with it rather than one endpoint.
 *
 * <p>Two paths get there, and they break differently: a fresh install replays
 * the whole chain into an empty schema, while an upgrade applies the new
 * migrations to a database that already holds rows. {@code V3} dropping a
 * column and {@code V5} adding a {@code not null} one only mean anything on the
 * second path.
 *
 * <p>Each test owns a schema of its own inside the shared database, so they
 * neither see each other's tables nor the one {@link SchemaMatchesEntitiesTest}
 * boots the application against.
 */
class MigrationChainTest {

    /**
     * A fresh install, migrated with the {@code baseline-on-migrate: true}
     * production runs with. The flag is harmless only because the schema is
     * empty: aimed at a schema that already holds tables it adopts that schema
     * at version 1 and skips {@code V1} entirely, which is why the applied
     * versions are worth asserting rather than only the count.
     */
    @Test
    void anEmptySchemaGetsEveryMigrationInOrder() throws SQLException {
        MigrateResult result = migrate("fresh", null);

        assertThat(result.migrationsExecuted).isEqualTo(24);
        assertThat(query(
                        "fresh",
                        "select version from flyway_schema_history where type = 'SQL' order by installed_rank"))
                .containsExactly(
                        "1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11", "12", "13", "14", "15", "16",
                        "17", "18", "19", "20", "21", "22", "23", "24");
        // Two row types are expected: the SQL migrations, and the rank-0 row
        // Flyway writes to record that it created the schema itself. A BASELINE
        // row is the one that must never appear — it marks a migration applied
        // without being run, and is the only way this test passes while the
        // schema is wrong.
        assertThat(query("fresh", "select type from flyway_schema_history"))
                .containsOnly("SCHEMA", "SQL")
                .doesNotContain("BASELINE");

        assertThat(tables("fresh"))
                .containsExactlyInAnyOrder(
                        "flyway_schema_history",
                        "users",
                        "friendships",
                        "friend_requests",
                        "matches",
                        "match_words",
                        "rating_history",
                        "practice_words",
                        "user_words",
                        "admin_audit_log",
                        "tournaments",
                        "tournament_participants",
                        "tournament_matches",
                        "team_matches",
                        "team_match_words",
                        "user_blocks",
                        "user_reports",
                        "auth_recovery_codes",
                        "user_favorite_words",
                        "pace_signs",
                        "pace_reviews",
                        "admin_second_factors",
                        "admin_recovery_codes");

        // Where the chain leaves the table everything else edits: V3 traded the
        // Telegram identity for Google's, V4 added the deletion marker, V5 the
        // optimistic lock, V6 the counter a signed-out token is measured
        // against, V7 the clock Glicko-2's inactivity growth counts from, V9
        // the two the admin panel reads — who may use it, and whose account has
        // been taken away — and V10 the password hash a nickname-and-password
        // account signs in with; V18 adds a verified recovery address and
        // short-lived, hashed email challenges.
        assertThat(columnsOf("fresh", "users"))
                .contains(
                        "google_subject",
                        "deleted_at",
                        "version",
                        "token_generation",
                        "rating_period_at",
                        "is_admin",
                        "banned_at",
                        "password_hash",
                        "recovery_email",
                        "recovery_email_verified_at",
                        "pending_recovery_email")
                .doesNotContain("telegram_id");

        // V8 put the same optimistic lock on the other table two calls can
        // settle at once — a friend request answered by a double tap.
        assertThat(columnsOf("fresh", "friend_requests")).contains("version");

        // V12 lets a tournament open itself to strangers: visibility gates
        // TournamentService#join, kind tells a scheduler-opened GLOBAL bracket
        // apart from the two a human already starts, and created_by_admin_id
        // can no longer be not-null now that a GLOBAL tournament has none.
        assertThat(columnsOf("fresh", "tournaments")).contains("visibility", "kind", "min_rating");

        // V16 seats a pair of players where a SOLO bracket seats one: the
        // teammate beside every id the bracket itself still keys on, their own
        // answer to the invite, and the settled 2v2 duel behind a decided slot
        // — which cannot share match_id, whose foreign key points at the 1v1
        // table.
        assertThat(columnsOf("fresh", "tournaments")).contains("format");
        assertThat(columnsOf("fresh", "tournament_participants")).contains("partner_user_id", "partner_status");
        assertThat(columnsOf("fresh", "tournament_matches"))
                .contains("player_one_partner_user_id", "player_two_partner_user_id", "team_match_id");

        // Partial indexes are the reason this test needs PostgreSQL at all:
        // H2 accepts neither of these, so the H2 suite proves nothing about
        // them, and losing the predicate would turn one into a unique index
        // over every row.
        assertThat(indexDefinition("fresh", "ix_users_deleted_at")).contains("deleted_at IS NOT NULL");
        assertThat(indexDefinition("fresh", "ix_users_banned_at")).contains("banned_at IS NOT NULL");
        assertThat(indexDefinition("fresh", "ux_friend_requests_pending"))
                .contains("UNIQUE")
                .contains("'PENDING'");
        // And V16's is a third: without the predicate every SOLO seat's null
        // teammate would be a duplicate of every other one's.
        assertThat(indexDefinition("fresh", "ux_tournament_participants_partner"))
                .contains("UNIQUE")
                .contains("partner_user_id IS NOT NULL");

        // V17's blocks are keyed on the pair, so a second block of the same
        // player is the same row; and a player can neither block nor report
        // themselves, which the database refuses as well as the API.
        assertThat(indexDefinition("fresh", "user_blocks_pkey")).contains("(blocker_id, blocked_id)");
        assertThat(query("fresh", "select c.conname from pg_constraint c"
                        + " join pg_namespace n on n.oid = c.connamespace"
                        + " where c.contype = 'c' and n.nspname = current_schema()"))
                .contains("ck_user_block_not_self", "ck_user_report_not_self");

        // V19's bookmarks are keyed the way V17's blocks are: on the player and
        // the word, so saving the same word twice is the same row.
        assertThat(indexDefinition("fresh", "user_favorite_words_pkey")).contains("(user_id, word)");

        // V20 gives a tournament match a deadline and remembers who came for
        // it, and the index the sweep reads twice a minute is partial for the
        // same reason the others are: a match is READY for a small part of its
        // life, and the rest of the table is of no interest to it.
        assertThat(columnsOf("fresh", "tournament_matches"))
                .contains(
                        "ready_deadline",
                        "player_one_came_at",
                        "player_one_partner_came_at",
                        "player_two_came_at",
                        "player_two_partner_came_at",
                        "decided_at",
                        "walkover");
        assertThat(indexDefinition("fresh", "ix_tournament_matches_ready"))
                .contains("(ready_deadline)")
                .contains("'READY'");
        assertThat(columnsOf("fresh", "users")).contains("terms_accepted_at", "nickname_locked_until");
        assertThat(columnsOf("fresh", "matches")).contains("rated", "duel_id");
        assertThat(columnsOf("fresh", "team_matches")).contains("rated", "duel_id");

        // Every restart re-runs migrate against a schema that is already up to
        // date; it has to be a no-op rather than an error.
        assertThat(migrate("fresh", null).migrationsExecuted).isZero();
    }

    /**
     * An upgrade of a live database. The rows go in at {@code V2} — the schema
     * of a server that shipped before Google sign-in — and the rest of the
     * chain runs over them.
     */
    @Test
    void anExistingDatabaseIsUpgradedWithItsRowsIntact() throws SQLException {
        assertThat(migrate("upgrade", "2").migrationsExecuted).isEqualTo(2);
        execute(
                "upgrade",
                """
                insert into users (telegram_id, nickname, display_name, rating) values
                    (1001, 'aziza_m', 'Aziza', 1420),
                    (1002, 'bekzod_99', 'Bekzod', 1180)
                """);
        // One of the two has a rated game behind her and the other has none,
        // which is the fork V7's backfill has to get right — see the assertions
        // on rating_period_at below.
        execute(
                "upgrade",
                """
                insert into rating_history (user_id, rating, recorded_at)
                select id, 1420, timestamptz '2026-01-02 03:04:05+00' from users where nickname = 'aziza_m'
                """);
        // An unanswered request caught by the upgrade, so that V8's not-null
        // column has a row to fall over on if its default ever goes missing.
        execute(
                "upgrade",
                """
                insert into friend_requests (from_user_id, to_user_id, status)
                select a.id, b.id, 'PENDING'
                from users a, users b
                where a.nickname = 'aziza_m' and b.nickname = 'bekzod_99'
                """);

        assertThat(migrate("upgrade", null).migrationsExecuted).isEqualTo(22);

        // The rows are the point: an upgrade that empties the users table would
        // have passed every assertion in the test above.
        assertThat(query("upgrade", "select nickname from users order by nickname"))
                .containsExactly("aziza_m", "bekzod_99");
        assertThat(columnsOf("upgrade", "users")).doesNotContain("telegram_id");

        // V3 creates the unique index on google_subject before it drops
        // telegram_id, so it meets two rows that both leave the new column
        // empty. It survives only because PostgreSQL counts nulls as distinct —
        // which is also what lets dev-login accounts, which have no Google
        // identity at all, coexist.
        assertThat(query("upgrade", "select google_subject from users")).containsOnlyNulls();

        // V5 adds a not-null column to a populated table. Without its default
        // the migration would fail outright; with it, the rows that were
        // already there have to read back as 0, because the entity maps this to
        // a primitive long and a null would break the first duel they settle.
        assertThat(query("upgrade", "select version from users")).containsExactly("0", "0");

        // V6 is the same shape and the same trap, and the value matters twice
        // over here: every token these two players are holding predates the
        // counter and carries none, so all of them are refused whatever this
        // says — but the accounts have to come back on generation zero, or the
        // token their very next sign-in produces would be stamped with a number
        // the column disagrees with and be dead on arrival.
        assertThat(query("upgrade", "select token_generation from users")).containsExactly("0", "0");

        // V7 is a not-null column with no default at all, so the backfill in the
        // middle of it is the whole migration. Defaulting it to now() would have
        // been the easy way and the wrong one: every existing player would be
        // recorded as having just played, and the idle time they had actually
        // served — the only thing the column exists to measure — would be
        // written off on the day it shipped.
        assertThat(query(
                        "upgrade",
                        "select to_char(rating_period_at at time zone 'UTC', 'YYYY-MM-DD HH24:MI:SS')"
                                + " from users where nickname = 'aziza_m'"))
                .as("a player with rated history is dated from her newest rating_history row")
                .containsExactly("2026-01-02 03:04:05");
        assertThat(query(
                        "upgrade",
                        "select count(*) from users"
                                + " where nickname = 'bekzod_99' and rating_period_at = created_at"))
                .as("a player who has never settled a rated duel falls back to when he signed up")
                .containsExactly("1");

        // V8 is V5's shape again, on the other row two calls can settle at once.
        // The request that was already pending has to read back as 0 for the
        // same reason: the entity maps this to a primitive long, and the first
        // answer to that request would break on a null.
        assertThat(query("upgrade", "select version from friend_requests")).containsExactly("0");

        // V9 is a not-null column with a default over populated rows once more,
        // and the value is the whole point of it: an upgrade that let is_admin
        // arrive as anything but false would hand the admin panel to every
        // account that already existed. The entity maps it to a primitive
        // boolean, so a null would break on the first read as well.
        assertThat(query("upgrade", "select count(*) from users where is_admin = false"))
                .as("an upgrade makes nobody an admin")
                .containsExactly("2");
        // And nobody is banned by being upgraded. This one is nullable, so the
        // risk is the opposite: a default of now() would have locked both
        // players out of accounts they still have, since a banned row answers
        // no token generation at all and every token for it dies.
        assertThat(query("upgrade", "select count(*) from users where banned_at is null")).containsExactly("2");

        // V10 adds a nullable column with no backfill of its own: an upgrade
        // must leave both rows exactly as it found them, with no password
        // either account ever had.
        assertThat(query("upgrade", "select count(*) from users where password_hash is null"))
                .containsExactly("2");

        // V11 adds three tables and nothing else — no tournament existed before
        // this feature shipped, so an upgraded server starts with none.
        assertThat(tables("upgrade")).contains("tournaments", "tournament_participants", "tournament_matches");
        assertThat(query("upgrade", "select count(*) from tournaments")).containsExactly("0");

        // V12 only adds columns and relaxes a constraint — nothing to backfill
        // on a table that upgraded with no rows in it.
        assertThat(columnsOf("upgrade", "tournaments")).contains("visibility", "kind", "min_rating");

        // V15 adds two tables and nothing else — the 2v2 mode existed for no
        // upgraded server either, the same shape V11 is above.
        assertThat(tables("upgrade")).contains("team_matches", "team_match_words");

        // V16 is V12's shape once more: columns onto tables an upgrade brought
        // no rows into, and a not-null one whose default is the whole point —
        // every tournament that already existed has to come back a SOLO one.
        assertThat(columnsOf("upgrade", "tournaments")).contains("format");
        assertThat(query("upgrade", "select count(*) from tournaments where format <> 'SOLO'")).containsExactly("0");
        assertThat(columnsOf("upgrade", "tournament_participants")).contains("partner_user_id", "partner_status");
        assertThat(columnsOf("upgrade", "tournament_matches"))
                .contains("player_one_partner_user_id", "player_two_partner_user_id", "team_match_id");

        // V17 adds two tables and nothing else: nobody could block or report
        // anybody before it shipped, so an upgraded server starts with neither.
        assertThat(tables("upgrade")).contains("user_blocks", "user_reports");
        assertThat(query("upgrade", "select count(*) from user_reports")).containsExactly("0");

        // V18 adds recovery addresses and no rows of its own.
        assertThat(columnsOf("upgrade", "users")).contains("recovery_email", "recovery_email_verified_at", "pending_recovery_email");
        assertThat(tables("upgrade")).contains("auth_recovery_codes");
        assertThat(query("upgrade", "select count(*) from auth_recovery_codes")).containsExactly("0");

        // V19 adds one table and nothing else: nobody could bookmark a word
        // before it shipped, so an upgraded server starts with none.
        assertThat(tables("upgrade")).contains("user_favorite_words");
        assertThat(query("upgrade", "select count(*) from user_favorite_words")).containsExactly("0");
    }

    /**
     * The upgrade the live server takes: {@code V20} over a database that
     * already has brackets being played, accounts and settled duels in it.
     * What the test above cannot show, because at {@code V2} none of those
     * tables existed yet.
     */
    @Test
    void theNoShowMigrationMeetsRowsOfEveryKind() throws SQLException {
        assertThat(migrate("from_v19", "19").migrationsExecuted).isEqualTo(19);
        execute(
                "from_v19",
                """
                insert into users (nickname, display_name, rating_period_at) values
                    ('aziza_m', 'Aziza', now()), ('bekzod_99', 'Bekzod', now()),
                    ('dilnoza', 'Dilnoza', now()), ('sardor_x', 'Sardor', now())
                """);
        execute(
                "from_v19",
                """
                insert into tournaments (name, size, status, started_at) values
                    ('Yarim final', 4, 'IN_PROGRESS', now() - interval '3 days')
                """);
        // One match of every state: the one waiting for its players, the one a
        // duel is being played for, the one settled long ago and the one whose
        // players are not known yet.
        execute(
                "from_v19",
                """
                insert into tournament_matches
                    (tournament_id, round, slot, player_one_user_id, player_two_user_id, winner_user_id, status)
                select t.id, v.round, v.slot, one.id, two.id, won.id, v.status
                from tournaments t,
                    (values
                        (1, 0, 'aziza_m', 'bekzod_99', null, 'READY'),
                        (1, 1, 'dilnoza', 'sardor_x', null, 'LIVE'),
                        (2, 0, 'aziza_m', 'dilnoza', 'dilnoza', 'DONE'),
                        (2, 1, null, null, null, 'PENDING')
                    ) as v (round, slot, one, two, won, status)
                left join users one on one.nickname = v.one
                left join users two on two.nickname = v.two
                left join users won on won.nickname = v.won
                """);
        execute(
                "from_v19",
                """
                insert into matches (player_one_id, player_two_id, bot_opponent, winner_id, end_reason,
                    player_one_rating_before, player_one_rating_after, started_at, finished_at)
                select one.id, two.id, false, one.id, 'TIMEOUT', 400, 420, now(), now()
                from users one, users two
                where one.nickname = 'aziza_m' and two.nickname = 'bekzod_99'
                """);
        execute(
                "from_v19",
                """
                insert into team_matches (team_a_member_one_id, team_a_member_two_id, team_b_member_one_id,
                    team_b_member_two_id, team_a_won, end_reason,
                    team_a_member_one_rating_before, team_a_member_one_rating_after,
                    team_a_member_two_rating_before, team_a_member_two_rating_after,
                    team_b_member_one_rating_before, team_b_member_one_rating_after,
                    team_b_member_two_rating_before, team_b_member_two_rating_after,
                    started_at, finished_at)
                select a.id, b.id, c.id, d.id, true, 'TIMEOUT', 400, 410, 400, 410, 400, 390, 400, 390, now(), now()
                from users a, users b, users c, users d
                where a.nickname = 'aziza_m' and b.nickname = 'bekzod_99'
                    and c.nickname = 'dilnoza' and d.nickname = 'sardor_x'
                """);

        assertThat(migrate("from_v19", "20").migrationsExecuted).isEqualTo(1);

        // A full day from the deploy, and only for the match somebody can play:
        // nobody was ever told of a deadline, so it cannot start in the past.
        assertThat(query(
                        "from_v19",
                        "select status from tournament_matches where ready_deadline"
                                + " between now() + interval '23 hours' and now() + interval '24 hours'"))
                .containsExactly("READY");
        assertThat(query("from_v19", "select status from tournament_matches where ready_deadline is null"))
                .containsExactlyInAnyOrder("LIVE", "DONE", "PENDING");
        // What is already decided was decided by a duel, and when is not
        // something the upgrade can know.
        assertThat(query("from_v19", "select count(*) from tournament_matches where walkover or decided_at is not null"))
                .containsExactly("0");
        assertThat(query("from_v19", "select count(*) from tournament_matches where player_one_came_at is null"
                        + " and player_one_partner_came_at is null and player_two_came_at is null"
                        + " and player_two_partner_came_at is null"))
                .containsExactly("4");

        // Nobody can say when these four accepted the terms, and a date made
        // up for them would be worse than none.
        assertThat(query("from_v19", "select count(*) from users where terms_accepted_at is null"
                        + " and nickname_locked_until is null"))
                .containsExactly("4");

        // Every duel between people was rated until now. The entity maps this
        // to a primitive boolean, so a null would break the match history.
        assertThat(query("from_v19", "select rated from matches")).containsExactly("t");
        assertThat(query("from_v19", "select rated from team_matches")).containsExactly("t");
        assertThat(query("from_v19", "select duel_id from matches")).containsOnlyNulls();
    }

    /** {@code V21} over a database with something in every table it touches. */
    @Test
    void theIndexesAreBuiltOverRowsThatAreThere() throws SQLException {
        assertThat(migrate("from_v20", "20").migrationsExecuted).isEqualTo(20);
        execute(
                "from_v20",
                """
                insert into users (nickname, display_name, rating_period_at) values
                    ('aziza_m', 'Aziza', now()), ('bekzod_99', 'Bekzod', now()), ('dilnoza', 'Dilnoza', now());
                insert into friendships (user_id, friend_id)
                    select a.id, b.id from users a, users b where a.id <> b.id;
                insert into tournaments (name, size, status, created_by_admin_id)
                    select 'Turnir', 4, 'OPEN', id from users;
                insert into tournament_participants (tournament_id, user_id, partner_user_id, status, partner_status)
                    select t.id, a.id, b.id, 'INVITED', 'INVITED'
                    from tournaments t, users a, users b
                    where a.nickname = 'aziza_m' and b.nickname = 'bekzod_99';
                insert into tournament_participants (tournament_id, user_id, status)
                    select t.id, u.id, 'INVITED' from tournaments t, users u where u.nickname = 'dilnoza';
                insert into matches (player_one_id, player_two_id, bot_opponent, winner_id, end_reason,
                        player_one_rating_before, player_one_rating_after, started_at, finished_at)
                    select a.id, b.id, false, a.id, 'TIMEOUT', 400, 420, now(), now()
                    from users a, users b where a.nickname = 'aziza_m' and b.nickname = 'dilnoza'
                """);

        assertThat(migrate("from_v20", "21").migrationsExecuted).isEqualTo(1);

        assertThat(indexDefinition("from_v20", "ix_friendships_friend")).contains("(friend_id)");
        assertThat(indexDefinition("from_v20", "ix_tournament_participants_partner_user"))
                .contains("(partner_user_id)")
                .contains("WHERE (partner_user_id IS NOT NULL)");
        assertThat(indexDefinition("from_v20", "ix_tournaments_created_by")).contains("(created_by_admin_id)");
        // Nobody can say how the players of an old duel came together.
        assertThat(query("from_v20", "select invited from matches")).containsExactly("f");
        assertThat(query("from_v20", "select count(*) from friendships")).containsExactly("6");
        assertThat(query("from_v20", "select count(*) from tournament_participants")).containsExactly("6");
    }

    /** {@code V22} over duels that were settled before anybody asked what brought their players together. */
    @Test
    void settledDuelsAreNobodysTournament() throws SQLException {
        assertThat(migrate("from_v21", "21").migrationsExecuted).isEqualTo(21);
        execute(
                "from_v21",
                """
                insert into users (nickname, display_name, rating_period_at) values
                    ('aziza_m', 'Aziza', now()), ('bekzod_99', 'Bekzod', now()),
                    ('dilnoza', 'Dilnoza', now()), ('sardor_x', 'Sardor', now());
                insert into matches (player_one_id, player_two_id, bot_opponent, winner_id, end_reason,
                        player_one_rating_before, player_one_rating_after, started_at, finished_at, invited)
                    select a.id, b.id, false, a.id, 'TIMEOUT', 400, 420, now(), now(), true
                    from users a, users b where a.nickname = 'aziza_m' and b.nickname = 'dilnoza';
                insert into team_matches (team_a_member_one_id, team_a_member_two_id, team_b_member_one_id,
                        team_b_member_two_id, team_a_won, end_reason,
                        team_a_member_one_rating_before, team_a_member_one_rating_after,
                        team_a_member_two_rating_before, team_a_member_two_rating_after,
                        team_b_member_one_rating_before, team_b_member_one_rating_after,
                        team_b_member_two_rating_before, team_b_member_two_rating_after,
                        started_at, finished_at)
                    select a.id, b.id, c.id, d.id, true, 'TIMEOUT', 400, 410, 400, 410, 400, 390, 400, 390, now(), now()
                    from users a, users b, users c, users d
                    where a.nickname = 'aziza_m' and b.nickname = 'bekzod_99'
                        and c.nickname = 'dilnoza' and d.nickname = 'sardor_x'
                """);

        assertThat(migrate("from_v21", "22").migrationsExecuted).isEqualTo(1);

        assertThat(query("from_v21", "select player_tournament from matches")).containsExactly("f");
        assertThat(query("from_v21", "select invited from matches")).as("as it was").containsExactly("t");
        assertThat(query("from_v21", "select player_tournament or among_friends from team_matches"))
                .containsExactly("f");
    }

    /** {@code V23} beside duels that are there: it judges none of them, and takes figures about them from now on. */
    @Test
    void whatWasNoticedInADuelPointsAtTheDuel() throws SQLException {
        assertThat(migrate("from_v22", "22").migrationsExecuted).isEqualTo(22);
        execute(
                "from_v22",
                """
                insert into users (nickname, display_name, rating_period_at) values
                    ('aziza_m', 'Aziza', now()), ('bekzod_99', 'Bekzod', now());
                insert into matches (player_one_id, player_two_id, bot_opponent, winner_id, end_reason,
                        player_one_rating_before, player_one_rating_after, started_at, finished_at)
                    select a.id, b.id, false, a.id, 'TIMEOUT', 400, 420, now(), now()
                    from users a, users b where a.nickname = 'aziza_m' and b.nickname = 'bekzod_99';
                insert into match_words (match_id, user_id, position, word, spent_ms)
                    select m.id, m.player_one_id, 1, 'apple', 40 from matches m
                """);

        assertThat(migrate("from_v22", "23").migrationsExecuted).isEqualTo(1);

        assertThat(query("from_v22", "select count(*) from pace_signs")).containsExactly("0");
        assertThat(query("from_v22", "select spent_ms from match_words")).as("as it was").containsExactly("40");
        execute(
                "from_v22",
                """
                insert into pace_signs (user_id, match_id, played_at, words, fast_words, ms_per_letter, average_ms,
                        spread_percent, fast, steady)
                    select player_one_id, id, finished_at, 9, 9, 20, 100, 30, true, false from matches;
                insert into pace_reviews (user_id, reviewed_by, reviewed_at)
                    select a.id, b.id, now() from users a, users b
                    where a.nickname = 'aziza_m' and b.nickname = 'bekzod_99'
                """);
        assertThat(query("from_v22", "select count(*) from pace_signs s join matches m on m.id = s.match_id"))
                .containsExactly("1");
        // Of one duel, and of one only.
        assertThatThrownBy(() -> execute(
                        "from_v22",
                        "insert into pace_signs (user_id, played_at, words, fast_words, ms_per_letter, average_ms,"
                                + " spread_percent, fast, steady)"
                                + " select id, now(), 9, 9, 20, 100, 30, true, false from users"))
                .hasMessageContaining("ck_pace_sign_of_one_duel");
    }

    /** {@code V24} beside administrators that are there: they stay what they are, and none has a second factor yet. */
    @Test
    void anAdministratorIsLeftToSetUpTheirSecondFactor() throws SQLException {
        assertThat(migrate("from_v23", "23").migrationsExecuted).isEqualTo(23);
        execute(
                "from_v23",
                """
                insert into users (nickname, display_name, rating_period_at, is_admin) values
                    ('aziza_m', 'Aziza', now(), true), ('bekzod_99', 'Bekzod', now(), false);
                insert into admin_audit_log (admin_user_id, action, target_user_id)
                    select a.id, 'user_ban', b.id from users a, users b
                    where a.nickname = 'aziza_m' and b.nickname = 'bekzod_99'
                """);

        assertThat(migrate("from_v23", "24").migrationsExecuted).isEqualTo(1);

        assertThat(query("from_v23", "select nickname from users where is_admin")).containsExactly("aziza_m");
        assertThat(query("from_v23", "select action from admin_audit_log")).containsExactly("user_ban");
        assertThat(query("from_v23", "select count(*) from admin_second_factors")).containsExactly("0");
        // One that has been shown is not one that is set up, and neither is there by half.
        execute(
                "from_v23",
                "insert into admin_second_factors (user_id, pending_secret, pending_at)"
                        + " select id, 'sealed', now() from users where is_admin");
        assertThat(query("from_v23", "select last_step from admin_second_factors where not reset_done"))
                .containsExactly("0");
        assertThatThrownBy(() -> execute("from_v23", "update admin_second_factors set secret = 'sealed'"))
                .hasMessageContaining("ck_admin_second_factor_confirmed");
        assertThatThrownBy(() -> execute("from_v23", "update admin_second_factors set pending_at = null"))
                .hasMessageContaining("ck_admin_second_factor_pending");
        execute("from_v23", "insert into admin_recovery_codes (user_id, code_hash) select id, 'a' from users");
        assertThatThrownBy(() -> execute(
                        "from_v23", "insert into admin_recovery_codes (user_id, code_hash) select id, 'a' from users"))
                .hasMessageContaining("uq_admin_recovery_code");
    }

    // --------------------------------------------------------------- helpers

    /** Runs the production migrations into {@code schema}; {@code target} null means all of them. */
    private static MigrateResult migrate(String schema, String target) {
        FluentConfiguration flyway = Flyway.configure()
                .dataSource(
                        MigrationDatabase.jdbcUrl(),
                        MigrationDatabase.username(),
                        MigrationDatabase.password())
                // The real files, not a copy: a copy would drift.
                .locations("classpath:db/migration")
                .schemas(schema)
                // As application.yml configures it.
                .baselineOnMigrate(true);
        if (target != null) {
            flyway.target(target);
        }
        return flyway.load().migrate();
    }

    private static List<String> columnsOf(String schema, String table) throws SQLException {
        return query(
                schema,
                "select column_name from information_schema.columns"
                        + " where table_schema = current_schema() and table_name = '" + table + "'");
    }

    private static List<String> tables(String schema) throws SQLException {
        return query(
                schema,
                "select table_name from information_schema.tables"
                        + " where table_schema = current_schema() and table_type = 'BASE TABLE'");
    }

    /** The {@code create index} PostgreSQL rebuilt from what the migration actually left behind. */
    private static String indexDefinition(String schema, String index) throws SQLException {
        List<String> found =
                query(schema, "select indexdef from pg_indexes where schemaname = current_schema()"
                        + " and indexname = '" + index + "'");
        assertThat(found).as("index %s", index).hasSize(1);
        return found.get(0);
    }

    /** The first column of every row, in the order the query returned them. */
    private static List<String> query(String schema, String sql) throws SQLException {
        try (Connection connection = connect(schema);
                Statement statement = connection.createStatement();
                ResultSet rows = statement.executeQuery(sql)) {
            List<String> values = new ArrayList<>();
            while (rows.next()) {
                values.add(rows.getString(1));
            }
            return values;
        }
    }

    private static void execute(String schema, String sql) throws SQLException {
        try (Connection connection = connect(schema);
                Statement statement = connection.createStatement()) {
            statement.execute(sql);
        }
    }

    /**
     * A connection whose unqualified table names resolve inside {@code schema},
     * the way Flyway's own connection did while it was migrating it.
     */
    private static Connection connect(String schema) throws SQLException {
        Connection connection = DriverManager.getConnection(
                MigrationDatabase.jdbcUrl(),
                MigrationDatabase.username(),
                MigrationDatabase.password());
        try (Statement statement = connection.createStatement()) {
            statement.execute("set search_path to " + schema);
        }
        return connection;
    }
}
