#!/usr/bin/env bash
#
# Server manzilini imzolaydigan kalitni yaratadi (publish.sh shu kalit bilan
# imzolaydi, ilova esa imzoni tekshiradi).
#
#   tool/tunnel/make_address_key.sh                                       # ~/wordbattle-keys/address-key.pem
#   tool/tunnel/make_address_key.sh ~/wordbattle-keys/address-key-spare.pem   # zaxira kalit
#
# Yonidagi .pub fayliga ochiq qismi yoziladi: ilova build'iga WB_ADDRESS_KEYS
# bo'lib o'sha ketadi, u maxfiy emas. Mavjud fayl hech qachon ustidan
# yozilmaydi.
#
# There is no password on the key: the watcher signs with nobody there to type
# one, and a password kept in a file beside the key would protect nothing.

set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
# shellcheck source=lib.sh
source "$here/lib.sh"

[[ $# -le 1 ]] || fail "bitta argument kutilgan edi — kalit fayli yo'li"
key=${1:-$HOME/wordbattle-keys/address-key.pem}
[[ $key == /* ]] || key=$PWD/$key
[[ $key == *.pem ]] || fail "kalit fayli nomi .pem bilan tugasin: $key"
public=${key%.pem}.pub
command -v openssl >/dev/null || fail "openssl o'rnatilmagan"

# ---- nothing is written until all of this holds ----

for file in "$key" "$public"; do
  [[ ! -e $file && ! -L $file ]] || fail "$file allaqachon bor, ustidan yozilmaydi"
done

# Where the key really ends up, links followed: the folder itself may not be
# there yet, so it is asked of the nearest one that is.
repo=$(cd "$here/../.." && pwd -P)
directory=$(dirname "$key")
existing=$directory
while [[ ! -d $existing ]]; do existing=$(dirname "$existing"); done
real=$(cd "$existing" && pwd -P)
[[ $real/ != "$repo"/* ]] || fail "kalit repo ichida turmasin: $key"
if [[ -d $directory && -z $(find "$directory/" -prune -perm 700) ]]; then
  fail "$directory boshqalarga ochiq. Avval: chmod 700 '$directory'"
fi

# ---- the key ----

mkdir -p "$directory"
work=$(mktemp -d "$directory/.new.XXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 130' INT TERM HUP

say "Kalit yaratilmoqda…"
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:3072 -pkeyopt rsa_keygen_pubexp:65537 \
  -out "$work/key" 2>"$work/log" || {
  cat "$work/log" >&2
  fail "openssl kalitni yarata olmadi"
}
modulus=$(openssl rsa -in "$work/key" -noout -modulus)
modulus=${modulus#Modulus=}
[[ $modulus =~ ^[89A-F][0-9A-F]{767}$ ]] || fail "yaratilgan kalitni o'qib bo'lmadi"
printf '%s\n' "$modulus" >"$work/public"
chmod 600 "$work/key" "$work/public"

# Linking, unlike moving, refuses to take the place of a file that is there.
ln "$work/public" "$public" || fail "$public ni yozib bo'lmadi"
ln "$work/key" "$key" || {
  rm -f "$public"
  fail "$key ni yozib bo'lmadi"
}

cat <<EOF

Tayyor.
  Kalit:       $key   (MAXFIY)
  Ochiq qismi: $public

Ilova build'iga ochiq qismi beriladi:

  --dart-define=WB_ADDRESS_KEYS="\$(cat '$public')"

$modulus

MUHIM: kalitda parol yo'q — uni o'qiy olgan odam o'yinchilarni o'z serveriga
yo'naltira oladi. Repoga qo'shmang, hech kimga yubormang. Nusxasini shu
kompyuterdan tashqarida, shifrlangan joyda saqlang.
EOF
