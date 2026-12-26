-- Four small additions behind one deploy: a deadline for tournament matches
-- nobody turns up to, the moment a player accepted the terms, a lock on a
-- nickname an admin had to replace, and whether a duel counted for rating.
--
-- Additive throughout. Every column is nullable or carries a constant default,
-- which PostgreSQL records without rewriting the table, so this is as quick on
-- a full database as on an empty one.

-- A bracket is a chain: one match nobody plays holds up everything after it,
-- and the weekly Global one holds up every later week as well. ready_deadline
-- is how long a match that can be played waits to be; it is set whenever the
-- match becomes READY and null in every other state.
--
-- The four came_at columns mirror the four player columns, and say when that
-- player first came to play this match: they decide who goes through when the
-- deadline passes. decided_at is when the winner was settled, and walkover
-- that nobody had to play for it.
alter table tournament_matches
    add column ready_deadline timestamptz,
    add column player_one_came_at timestamptz,
    add column player_one_partner_came_at timestamptz,
    add column player_two_came_at timestamptz,
    add column player_two_partner_came_at timestamptz,
    add column decided_at timestamptz,
    add column walkover boolean not null default false;

-- The matches already waiting were never given a deadline, and nobody has been
-- told of one. They get a full day from this deploy, whichever kind of bracket
-- they belong to.
update tournament_matches
set ready_deadline = now() + interval '24 hours'
where status = 'READY';

-- What the sweep asks for every half a minute. Partial, because a match is
-- READY for a small part of its life and the rest of the table is of no
-- interest to it.
create index ix_tournament_matches_ready on tournament_matches (ready_deadline) where status = 'READY';

-- When this player accepted the terms of use and the privacy policy. Null for
-- every account opened before the question was asked: nobody can say when they
-- did, and a made-up date would be worse than none.
--
-- nickname_locked_until is set when an admin replaces a nickname, and stops the
-- player from taking the old one straight back.
alter table users
    add column terms_accepted_at timestamptz,
    add column nickname_locked_until timestamptz;

-- Whether the duel moved anybody's rating. Every duel between people did until
-- now, which is what the default says; duels against the bot never have, and
-- are told apart by bot_opponent as they always were.
--
-- duel_id is the id the duel had while it was being played. The daily limit on
-- rated duels between the same two players counts the settled ones here and the
-- ones still in memory together, and this is what keeps a duel settling at that
-- very moment from being counted twice.
alter table matches
    add column rated boolean not null default true,
    add column duel_id varchar(64);
alter table team_matches
    add column rated boolean not null default true,
    add column duel_id varchar(64);
