#!/usr/bin/env bash
#
# Zaxira nusxani tiklaydi.
#
#   ./restore.sh NUSXA.dump           sinov bazasiga: nusxa butunligini isbotlaydi,
#                                     ishlab turgan bazaga tegmaydi
#   ./restore.sh --keep NUSXA.dump    xuddi shunday, sinov bazasi o'chirilmaydi
#   ./restore.sh --live NUSXA.dump    ISHLAB TURGAN BAZA o'rniga qo'yadi. Tasdiq
#                                     so'raydi va avval yangi nusxa oladi
#   ./restore.sh --drop-old           --live dan qolgan eski bazani o'chiradi

set -euo pipefail
umask 077
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

readonly LIVE=wordbattle
readonly CHECK=wordbattle_restore_check
readonly INCOMING=wordbattle_incoming
readonly OLD=wordbattle_before_restore

drop() { compose exec -T db dropdb -U wordbattle --if-exists --force "$1" </dev/null; }

rename() { sql postgres "alter database $1 rename to $2" >/dev/null; }

exists() { [[ $(sql postgres "select count(*) from pg_database where datname = '$1'") == 1 ]]; }

# load DATABASE FILE - all of it or none.
load() {
  drop "$1"
  compose exec -T db createdb -U wordbattle -T template0 "$1" </dev/null
  compose exec -T db pg_restore -U wordbattle -d "$1" --single-transaction --exit-on-error \
    --no-owner --no-privileges <"$2" || fail "nusxa tiklanmadi: $2"
  [[ $(sql "$1" "select count(*) from information_schema.tables where table_schema = 'public'
    and table_name in ('users', 'flyway_schema_history')") == 2 ]] || fail "bu Word Battle bazasining nusxasi emas: $2"
  say "Nusxada: $(sql "$1" "select count(*) from users where deleted_at is null") ta akkaunt," \
    "$(sql "$1" "select count(*) from matches") ta jang, sxema" \
    "V$(sql "$1" "select version from flyway_schema_history where success order by installed_rank desc limit 1")"
}

# Whatever goes wrong while the server is stopped, it is started again.
stopped=
start_again() {
  local status=$?
  [[ -n $stopped ]] || return 0
  say "Server qaytadan yoqilyapti…" >&2
  if ! exists "$LIVE" && exists "$OLD"; then rename "$OLD" "$LIVE"; fi
  compose start app >/dev/null
  return "$status"
}

live() {
  local file=$1 domain answer
  domain=$(setting DOMAIN)
  load "$INCOMING" "$file"

  say
  say "DIQQAT: ishlab turgan baza shu nusxa bilan almashadi. Nusxadan keyingi"
  say "akkauntlar, janglar va reytinglar yo'qoladi. Hozirgi janglar uziladi."
  IFS= read -rp "Davom etish uchun domenni yozing ($domain): " answer || answer=
  if [[ $answer != "$domain" ]]; then
    drop "$INCOMING"
    fail "tasdiqlanmadi, hech narsa o'zgarmadi"
  fi

  stopped=1
  trap start_again EXIT
  compose stop app
  # With the server stopped, so that nothing played meanwhile is missing from it.
  "$deploy/backup.sh"
  drop "$OLD"
  rename "$LIVE" "$OLD"
  rename "$INCOMING" "$LIVE"
  compose start app
  if ! wait_ready 240; then
    say "Server bu baza bilan ishga tushmadi, avvalgisi qaytarilyapti…" >&2
    compose logs --no-color --tail 40 app >&2 || true
    compose stop app
    drop "$INCOMING"
    rename "$LIVE" "$INCOMING"
    rename "$OLD" "$LIVE"
    fail "tiklash bekor qilindi, avvalgi baza joyida"
  fi
  stopped=

  say
  say "Tiklandi va server ishlayapti."
  say "Avvalgi baza $OLD nomi bilan turibdi. Hammasi joyida bo'lsa: ./restore.sh --drop-old"
  say "Nusxadan KEYIN o'chirilgan akkauntlar qaytib keldi — ularni admin paneldan qayta o'chiring."
}

main() {
  local mode=check file=
  while (($#)); do
    case $1 in
      --keep) mode=keep ;;
      --live) mode=live ;;
      --drop-old) mode=drop ;;
      -*) fail "noma'lum: $1" ;;
      *) file=$1 ;;
    esac
    shift
  done

  as_operator
  if [[ $mode != drop ]]; then
    [[ -n $file ]] || fail "nusxa faylini bering: ./restore.sh /var/backups/wordbattle/wordbattle-….dump"
    [[ $file != *.age ]] || fail "bu nusxa shifrlangan. Maxfiy kalit turgan kompyuterda oching: age -d -i kalit.txt -o nusxa.dump $file"
    [[ -r $file ]] || fail "$file o'qilmaydi"
  fi
  lock
  compose up -d --wait --wait-timeout 90 db </dev/null >/dev/null 2>&1 || fail "baza ishga tushmayapti: docker compose logs db"

  case $mode in
    drop)
      drop "$OLD"
      say "Eski baza o'chirildi."
      ;;
    live) live "$file" ;;
    *)
      load "$CHECK" "$file"
      if [[ $mode == check ]]; then
        drop "$CHECK"
      else
        say "Sinov bazasi: $CHECK"
      fi
      say "Nusxa butun. Ishlab turgan bazaga tegilmadi."
      ;;
  esac
}

main "$@"
