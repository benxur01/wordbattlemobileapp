#!/usr/bin/env bash
#
# Serverni yangi versiyaga o'tkazadi.
#
#   ./update.sh                 origin/main
#   ./update.sh v1.2.0          boshqa tarmoq, teg yoki commit
#   ./update.sh --yes [...]     so'ramasdan
#
# Avval zaxira nusxa oladi, keyin yig'adi, keyin bitta serverni almashtiradi.
# Yangisi ishga tushmasa, avvalgisini qaytaradi. Baza migratsiyalari bunda
# ORQAGA QAYTMAYDI - oxirida nima qilish yozib beriladi.

set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

readonly IMAGE=wordbattle-app
old_commit=
new_commit=
# How far it got, and so how much there is to undo: checkout, then started.
stage=

# Open connections from Caddy to the server: roughly one for every player
# online. There is no count of duels to be had from outside.
connections() {
  compose exec -T app cat /proc/net/tcp /proc/net/tcp6 </dev/null 2>/dev/null |
    awk '$2 ~ /:1F90$/ && $4 == "01"' | wc -l
}

start() {
  compose up -d --no-build --remove-orphans
  # Only a changed Caddyfile makes this do anything. Every socket is closed by
  # it, and the server has just been restarted under them all the same.
  compose exec -T caddy caddy reload --config /etc/caddy/Caddyfile --adapter caddyfile </dev/null
}

undo() {
  local status=$?
  trap - EXIT
  [[ -n $stage ]] || exit "$status"
  set +e
  say >&2
  if [[ $stage == started ]]; then
    compose logs --no-color --tail 300 app >"$deploy/update-failed.log" 2>&1
    say "Yangi versiya ishga tushmadi. Avvalgisi qaytarilyapti…" >&2
  fi
  git -C "$repo" checkout --quiet --detach "$old_commit"
  if [[ $stage == started ]]; then
    docker tag "$IMAGE:previous" "$IMAGE:current"
    start
    if wait_ready 240; then
      say "Avvalgi versiya (${old_commit:0:10}) yana ishlayapti." >&2
    else
      say "AVVALGI VERSIYA HAM ISHGA TUSHMADI: docker compose logs app" >&2
    fi
    say "Yangi versiyaning jurnali: $deploy/update-failed.log" >&2
    local migrations
    migrations=$(git -C "$repo" diff --name-only --diff-filter=A "$old_commit" "$new_commit" -- \
      backend/src/main/resources/db/migration)
    if [[ -n $migrations ]]; then
      cat >&2 <<EOF

Yangi versiyada baza migratsiyasi bor edi, u orqaga qaytarilmagan bo'lishi mumkin:
$migrations
Avvalgi versiya ishlayotgan bo'lsa, hech narsa qilmang. Ishlamayotgan yoki xato
berayotgan bo'lsa, yangilashdan oldin olingan nusxani qaytaring:
  ./restore.sh --live $(find "$(setting BACKUP_DIR /var/backups/wordbattle)" -maxdepth 1 -name 'wordbattle-*.dump' | sort | tail -n 1)
EOF
    fi
  else
    say "Yangi versiya yig'ilmadi. Server avvalgidek ishlayapti." >&2
  fi
  exit 1
}

# All of it is read before any of it runs: the checkout below replaces this
# very file.
main() {
  local yes='' ref=main container online answer
  while (($#)); do
    case $1 in
      --yes) yes=1 ;;
      -*) fail "noma'lum: $1" ;;
      *) ref=$1 ;;
    esac
    shift
  done

  as_operator
  lock
  cd "$repo"
  git diff --quiet HEAD -- || fail "repodagi fayllar o'zgartirilgan. Ko'ring: git status"
  container=$(compose ps -aq app | head -n 1)
  [[ -n $container ]] || fail "server hali yoqilmagan. Avval: docker compose up -d --build"

  git fetch --quiet --tags --force origin
  new_commit=$(git rev-parse --verify --quiet "origin/$ref^{commit}" ||
    git rev-parse --verify --quiet "$ref^{commit}") || fail "bunday versiya yo'q: $ref"
  old_commit=$(git rev-parse HEAD)
  say "Hozir:  $(git log -1 --format='%h %s' "$old_commit")"
  say "Yangi:  $(git log -1 --format='%h %s' "$new_commit")"

  online=$(connections) || online=0
  say "Ochiq ulanishlar: $online (taxminan shuncha o'yinchi onlayn). Server bir"
  say "daqiqacha to'xtaydi, ketayotgan janglar uziladi."
  if [[ -z $yes ]]; then
    IFS= read -rp "Davom etaylikmi? (ha/yo'q): " answer || answer=
    [[ ${answer,,} == ha ]] || fail "bekor qilindi, hech narsa o'zgarmadi"
  fi

  "$deploy/backup.sh"

  # The one that runs, not the one a tag says should.
  docker tag "$(docker inspect -f '{{.Image}}' "$container")" "$IMAGE:previous"
  trap undo EXIT
  stage=checkout
  git checkout --quiet --detach "$new_commit"
  # What can be known to be wrong is found out while the old one still runs.
  compose config --quiet
  compose run --rm --no-deps -T caddy \
    caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile </dev/null
  compose build --pull app

  stage=started
  start
  wait_ready 240
  stage=
  trap - EXIT

  docker image prune --force >/dev/null || true
  docker builder prune --force --filter until=720h >/dev/null || true
  say
  say "Tayyor: $(git log -1 --format='%h %s') ishlayapti."
}

main "$@"
exit
