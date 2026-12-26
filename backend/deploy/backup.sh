#!/usr/bin/env bash
#
# Bazaning zaxira nusxasini oladi, o'qilishini tekshiradi, 14 kundan eskisini
# o'chiradi. Har kecha systemd ishga tushiradi (wordbattle-backup.timer).
#
#   ./backup.sh
#
# .env da BACKUP_AGE_RECIPIENT bo'lsa, nusxa shifrlanadi va backup-upload.sh ga
# beriladi (backup-upload.sh.example ga qarang). Shifrlanmagan nusxa serverdan
# chiqmaydi. Xato bo'lsa: chiqish kodi 1, systemd'da «failed» va, sozlangan
# bo'lsa, BACKUP_WEBHOOK_URL ga xabar.

set -euo pipefail
umask 077
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

readonly KEEP_DAYS=14
partial=

finish() {
  local status=$?
  [[ -z $partial ]] || rm -f "$partial" "$partial.age"
  [[ $status -ne 0 ]] || return 0
  printf 'Zaxira nusxa OLINMADI\n' >&2
  local url
  url=$(setting BACKUP_WEBHOOK_URL)
  if [[ -n $url ]]; then
    # The address goes in by the back door: it is as good as a password, and an
    # argument is there for every user of the machine to read.
    printf 'url = "%s"\n' "$url" | curl -fsS -m 15 -o /dev/null -H 'Content-Type: application/json' \
      -d "{\"text\": \"Word Battle ($(hostname)): zaxira nusxa olinmadi\"}" -K - ||
      printf "Xabarni ham yuborib bo'lmadi\n" >&2
  fi
}

main() {
  trap finish EXIT
  as_operator
  lock

  local directory file recipient upload tables
  directory=$(setting BACKUP_DIR /var/backups/wordbattle)
  [[ -d $directory && -w $directory ]] || fail "$directory papkasi yo'q yoki unga yozib bo'lmaydi"
  file=$directory/wordbattle-$(date +%Y%m%d-%H%M%S).dump
  partial=$directory/.partial-$$

  compose exec -T db pg_dump -U wordbattle -d wordbattle --format=custom --no-owner --no-privileges \
    </dev/null >"$partial" || fail "pg_dump nusxa ololmadi"
  # The contents are listed from the head of the file. Reading it to the end is
  # what tells a whole one from one the disk ran out under.
  tables=$(compose exec -T db pg_restore --list <"$partial" | grep -c ' TABLE DATA public ') || tables=0
  ((tables > 0)) || fail "nusxada jadvallar yo'q"
  compose exec -T db pg_restore --file=- <"$partial" >/dev/null || fail "nusxa oxirigacha o'qilmadi"
  mv "$partial" "$file"

  recipient=$(setting BACKUP_AGE_RECIPIENT)
  upload=$deploy/backup-upload.sh
  if [[ -n $recipient ]]; then
    age --encrypt --recipient "$recipient" --output "$partial.age" "$file" || fail "nusxa shifrlanmadi"
    mv "$partial.age" "$file.age"
    if [[ -x $upload ]]; then
      "$upload" "$file.age" || fail "shifrlangan nusxa serverdan tashqariga ko'chmadi"
    else
      say "Diqqat: nusxa shifrlandi, lekin backup-upload.sh yo'q — u shu serverda qoldi" >&2
    fi
  elif [[ -e $upload ]]; then
    fail "BACKUP_AGE_RECIPIENT berilmagan. Shifrlanmagan nusxa serverdan chiqarilmaydi"
  fi

  # Only now, with a good one in hand.
  find "$directory" -maxdepth 1 -type f -name 'wordbattle-*.dump*' -mtime "+$((KEEP_DAYS - 1))" -delete

  say "Zaxira nusxa: $file ($(du -h "$file" | cut -f 1), $tables ta jadval)"
}

main "$@"
