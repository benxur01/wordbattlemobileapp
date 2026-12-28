-- Rated duels in which somebody answered as a program does and a person does
-- not, for the administrators to look at. Nothing is done to a player over a row
-- here, and nothing is stored of the duels in which nothing was noticed. The
-- words and their times are in match_words, where they always were: these are the
-- figures they came to.
--
-- On a live database: two new tables, and nothing is touched that is there. The
-- duels from before are not gone through.
create table pace_signs (
    id             bigserial   primary key,
    user_id        bigint      not null references users (id),
    -- The duel, 1v1 or 2v2.
    match_id       bigint      references matches (id),
    team_match_id  bigint      references team_matches (id),
    played_at      timestamptz not null,
    words          int         not null,
    fast_words     int         not null,
    ms_per_letter  int         not null,
    average_ms     int         not null,
    spread_percent int         not null,
    fast           boolean     not null,
    steady         boolean     not null,
    constraint ck_pace_sign_of_one_duel check ((match_id is null) <> (team_match_id is null))
);

-- A player's own, newest first: the panel's list, and deleting the account.
create index ix_pace_signs_user on pace_signs (user_id, played_at desc);
-- What is old enough to go.
create index ix_pace_signs_played on pace_signs (played_at);

-- When an administrator last looked at a player there. What was noticed before
-- that is dealt with, and the player is shown again only for what comes after.
create table pace_reviews (
    user_id     bigint      primary key references users (id),
    reviewed_by bigint      not null references users (id),
    reviewed_at timestamptz not null
);
