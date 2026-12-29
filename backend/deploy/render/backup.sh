#!/usr/bin/env bash
#
# Supabase'dagi bazaning zaxira nusxasini shu kompyuterga oladi. Haftada bir marta.
#
#   ./backup.sh                          # nusxa oladi
#   ./backup.sh --open 2026-12-29_2130   # nusxani ochib turadi (tiklash uchun)
#
# Baza qayerdaligi ~/.config/wordbattle-render.env da (render.env.example), parolni
# o'zi so'raydi.
#
# Each backup is a small PostgreSQL of its own in a folder of its own, with
# nothing to do with the one the server on this computer may be using: there is
# no pg_dump here, but there is what a database needs to run. It runs for as long
# as the copy takes, for this computer alone and behind a password made up for it.

set +x
set -euo pipefail
umask 077
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

folder=${BACKUP_DIR:-$HOME/wordbattle-zaxira}
postgres=${PG_BIN:-$HOME/wordbattle-local/pgbin/bin}
# The privacy policy promises that none is older than two weeks.
readonly KEEP_DAYS=14
readonly NAME='^[0-9]{4}-[0-9]{2}-[0-9]{2}_[0-9]{4}$'

[[ -x $postgres/initdb && -x $postgres/pg_ctl ]] ||
  fail "PostgreSQL topilmadi ($postgres). Papkasini bering: export PG_BIN=/.../bin"

running=''
unfinished=''
sleeping=''
finish() {
  if [[ -n $sleeping ]]; then kill "$sleeping" 2>/dev/null || true; fi
  if [[ -n $running ]]; then "$postgres/pg_ctl" -D "$running" -m fast -w stop >/dev/null || true; fi
  # Half a backup is one nobody should come to rely on.
  if [[ -n $unfinished ]]; then rm -rf -- "$unfinished" "$unfinished.parol"; fi
}
trap finish EXIT
trap 'exit 1' INT TERM HUP

# start FOLDER - runs the database in there, on a port that is free: $port.
start() {
  local try
  for try in 1 2 3 4 5; do
    port=$((20000 + RANDOM % 20000))
    if "$postgres/pg_ctl" -D "$1" -l "$1/jurnal.log" -w start \
      -o "-p $port -c listen_addresses=127.0.0.1 -c unix_socket_directories=''" >/dev/null 2>&1; then
      running=$1
      return
    fi
  done
  fail "nusxa bazasi ishga tushmadi: $1/jurnal.log ($try marta urinildi)"
}

take() {
  local new url user schema
  url=$(setting DB_URL) || exit
  user=$(setting DB_USER) || exit
  schema=$(setting DB_SCHEMA wordbattle)
  mkdir -p "$folder"
  new=$folder/$(date +%F_%H%M)
  [[ ! -e $new ]] || fail "$new allaqachon bor"
  unfinished=$new
  mkdir "$new"
  # Beside the data it opens, in a folder only its owner can look into.
  od -An -N24 -tx1 /dev/urandom | tr -d ' \n' >"$new.parol"
  "$postgres/initdb" -D "$new" -U zaxira -E UTF8 --locale=C --auth=scram-sha-256 --pwfile="$new.parol" >/dev/null
  mv "$new.parol" "$new/parol"
  start "$new"
  FROM_URL=$url FROM_USER=$user FROM_SCHEMA=$schema \
    TO_URL=jdbc:postgresql://127.0.0.1:$port/wordbattle TO_USER=zaxira TO_SCHEMA=wordbattle \
    TO_PASSWORD=$(cat "$new/parol") copy_database --create
  "$postgres/pg_ctl" -D "$new" -m fast -w stop >/dev/null
  running=''
  unfinished=''
  say "Nusxa: $new ($(du -sh "$new" | cut -f 1))"

  # Only now that there is a new one, and nothing but what this script has named.
  local old
  for old in "$folder"/*/; do
    old=${old%/}
    [[ ${old##*/} =~ $NAME && -f $old/PG_VERSION ]] || continue
    if (($(date +%s) - $(date -d "$(basename "$old" | cut -d _ -f 1)" +%s) > KEEP_DAYS * 86400)); then
      rm -rf -- "$old"
      say "Eskisi o'chirildi: $old"
    fi
  done
}

open_one() {
  [[ $1 =~ $NAME && -f $folder/$1/PG_VERSION ]] || fail "$folder da bunday nusxa yo'q: $1"
  start "$folder/$1"
  say "Nusxa ochiq. Boshqa oynada, copy-database.sh uchun:"
  say
  say "  export FROM_URL=jdbc:postgresql://127.0.0.1:$port/wordbattle FROM_USER=zaxira FROM_SCHEMA=wordbattle"
  say "  export FROM_PASSWORD=\"\$(cat '$folder/$1/parol')\""
  say
  say "Yopish: Ctrl+C"
  while :; do
    sleep 3600 &
    sleeping=$!
    wait "$sleeping"
  done
}

case ${1:-} in
  '') take ;;
  --open) open_one "${2:-}" ;;
  *) fail "noma'lum: $1" ;;
esac
