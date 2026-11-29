-- Personal vocabulary bookmarks saved by players for review and practice.
create table user_favorite_words (
    user_id   bigint       not null references users (id) on delete cascade,
    word      varchar(32)  not null,
    ipa       varchar(64)  not null default '',
    meaning   varchar(255) not null default '',
    saved_at  timestamptz  not null default now(),
    primary key (user_id, word)
);

create index user_favorite_words_user_saved_idx
    on user_favorite_words (user_id, saved_at desc);
