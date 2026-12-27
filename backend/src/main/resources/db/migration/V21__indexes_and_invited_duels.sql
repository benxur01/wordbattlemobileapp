-- Three foreign keys nobody had an index for, and a column that says how the two
-- players of a duel came together.
--
-- On a live database: the column has a constant default, which PostgreSQL records
-- without rewriting the table, and each index is built in one pass over a table
-- of some thousands of rows. Writes to it wait for that moment.

-- Unfriending, blocking and deleting an account look for a friendship from its
-- other end too: "who has this player as a friend". The unique constraint begins
-- with user_id and cannot answer that.
create index ix_friendships_friend on friendships (friend_id);

-- Every socket that opens asks which invites its player has not answered, as
-- either half of a team's seat. ux_tournament_participants_partner begins with
-- the tournament. Partial for the same reason that one is: a seat in a bracket
-- of single players has nobody here.
create index ix_tournament_participants_partner_user
    on tournament_participants (partner_user_id)
    where partner_user_id is not null;

-- Whose tournaments these are: asked when an organizer's account goes, and now
-- for how many they have open and how many they made today.
create index ix_tournaments_created_by on tournaments (created_by_admin_id);

-- Whether one of the two had invited the other. Duels with friends count for
-- rating only a few times a day for each player, and what a restarted server has
-- to go by is what is written here. Nobody can say it of the duels before this,
-- which at worst gives somebody a few more on the day of the deploy.
alter table matches
    add column invited boolean not null default false;
