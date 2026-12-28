-- What brought the sides of a duel together, for the two daily limits on rated
-- duels that depend on it: after a restart the server has only this to count by.
--
-- On a live database: every column has a constant default, which PostgreSQL
-- records without rewriting the table.

-- Whether the duel was a round of a tournament some player had made. The rows
-- from before say no, which at worst gives somebody a few more on the day of the
-- deploy.
alter table matches
    add column player_tournament boolean not null default false;

-- The same in 2v2, and whether there were friends on both sides of the board,
-- which is what matches.invited is to a team duel: nobody can challenge a team.
alter table team_matches
    add column player_tournament boolean not null default false,
    add column among_friends boolean not null default false;
