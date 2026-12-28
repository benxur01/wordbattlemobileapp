-- The second factor of the administrators' panel: what the code from an
-- authenticator app is checked against, and the codes for when the app is lost.
--
-- On a live database: two new tables, and nothing is touched that is there.
-- Nobody has a second factor after it, so an administrator sets one up before
-- the panel opens again.
create table admin_second_factors (
    user_id        bigint       primary key references users (id),
    -- Encrypted by the server with a key made from JWT_SECRET. Null until a
    -- right code has confirmed it, and again once it has been removed.
    secret         varchar(128),
    confirmed_at   timestamptz,
    -- The thirty seconds, counted from 1970, of the last code that was used. No
    -- code of that time or before it is taken again.
    last_step      bigint       not null default 0,
    -- One that has been shown and not yet confirmed, beside the one in use.
    pending_secret varchar(128),
    pending_at     timestamptz,
    -- ADMIN_SECOND_FACTOR_RESET_USER_ID has done its work here, and leaves what
    -- is set up after that alone.
    reset_done     boolean      not null default false,
    constraint ck_admin_second_factor_confirmed check ((secret is null) = (confirmed_at is null)),
    constraint ck_admin_second_factor_pending check ((pending_secret is null) = (pending_at is null))
);

-- SHA-256 of each recovery code that has not been used yet.
create table admin_recovery_codes (
    id        bigserial   primary key,
    user_id   bigint      not null references users (id),
    code_hash varchar(64) not null,
    constraint uq_admin_recovery_code unique (user_id, code_hash)
);
