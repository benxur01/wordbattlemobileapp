#!/usr/bin/env bash
#
# Google Play uchun upload kalitini yaratadi va android/key.properties ni yozadi.
#
#   tool/make_upload_key.sh                       # ~/wordbattle-keys/upload-keystore.jks
#   tool/make_upload_key.sh /boshqa/joy/kalit.jks
#
# Parolni o'zingiz terasiz: u ekranda ko'rinmaydi, buyruq argumentlariga va
# tarixga tushmaydi. Mavjud kalit ham, mavjud key.properties ham hech qachon
# ustidan yozilmaydi.

# Tracing would print the password: `bash -x` is switched off before it is read.
set +x
set -euo pipefail
umask 077

readonly ALIAS=upload
readonly MIN_LENGTH=12

fail() {
  printf '\nXato: %s\n' "$1" >&2
  exit 1
}

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
properties=$repo/android/key.properties
keystore=${1:-$HOME/wordbattle-keys/upload-keystore.jks}

[[ $# -le 1 ]] || fail "bitta argument kutilgan edi — kalit fayli yo'li"
[[ $keystore == /* ]] || keystore=$PWD/$keystore

if [[ -n ${JAVA_HOME:-} && -x $JAVA_HOME/bin/keytool ]]; then
  keytool=$JAVA_HOME/bin/keytool
else
  keytool=$(command -v keytool) || fail "keytool topilmadi — JDK o'rnating yoki JAVA_HOME ni bering"
fi

# ---- nothing is written until all of this holds ----

[[ -d $repo/android ]] || fail "$repo/android papkasi yo'q"
[[ ! -e $properties && ! -L $properties ]] ||
  fail "$properties allaqachon bor, ustidan yozilmaydi"
[[ ! -e $keystore && ! -L $keystore ]] ||
  fail "$keystore allaqachon bor, ustidan yozilmaydi"

# A tracked file is not reported as ignored either, so this covers both.
git -C "$repo" check-ignore -q android/key.properties 2>/dev/null ||
  fail "git android/key.properties ni e'tiborsiz qoldirmayapti (.gitignore) — parol repoga tushib qolishi mumkin"

# Where the keystore really ends up, links followed: the folder itself may not
# be there yet, so it is asked of the nearest one that is.
directory=$(dirname "$keystore")
existing=$directory
while [[ ! -d $existing ]]; do existing=$(dirname "$existing"); done
real=$(cd "$existing" && pwd -P)
[[ $real/ != "$repo"/* ]] || fail "kalit repo ichida turmasin: $keystore"

# java.util.Properties reads the file as Latin-1, and Gradle looks for the
# keystore under whatever comes out of it.
if LC_ALL=C grep -q '[^ -~]' <<<"$keystore"; then
  fail "kalit yo'lida faqat lotin harflari, raqam va oddiy belgilar bo'lsin: $keystore"
fi

if [[ -d $directory && -z $(find "$directory/" -prune -perm 700) ]]; then
  fail "$directory boshqalarga ochiq. Avval: chmod 700 '$directory'"
fi

# ---- the password ----

echo "Upload kaliti uchun parol o'ylab toping (kamida $MIN_LENGTH ta belgi)."
echo "Yozganingiz ekranda ko'rinmaydi."
IFS= read -rsp 'Parol: ' password || fail "parol kiritilmadi"
echo
[[ ${#password} -ge $MIN_LENGTH ]] || fail "parol kamida $MIN_LENGTH ta belgidan iborat bo'lsin"
if LC_ALL=C grep -q '[^ -~]' <<<"$password"; then
  fail "parolda faqat lotin harflari, raqam va oddiy belgilar bo'lsin"
fi
IFS= read -rsp 'Parolni takrorlang: ' again || fail "parol takrorlanmadi"
echo
[[ $password == "$again" ]] || fail "parollar bir xil emas"
unset again

# ---- the key ----

mkdir -p "$directory"

work=$(mktemp -d "$directory/.new.XXXXXX")
made_keystore=
made_properties=
finished=
cleanup() {
  rm -rf "$work"
  # Only what this run made, and only when it did not get to the end.
  [[ -z $finished ]] || return 0
  [[ -z $made_properties ]] || rm -f "$properties"
  [[ -z $made_keystore ]] || rm -f "$keystore"
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

# keytool takes the password from its own environment; an argument would be in
# the process list for everybody on the machine.
run_keytool() {
  WB_KEY_PASSWORD=$password "$keytool" -J-Duser.language=en "$@" -storepass:env WB_KEY_PASSWORD
}

echo "Kalit yaratilmoqda…"
run_keytool -genkeypair -keystore "$work/key" -storetype PKCS12 -alias "$ALIAS" \
  -keyalg RSA -keysize 4096 -sigalg SHA256withRSA -validity 10000 \
  -dname 'CN=Word Battle' >"$work/log" 2>&1 || {
  cat "$work/log" >&2
  fail "keytool kalitni yarata olmadi"
}
chmod 600 "$work/key"
run_keytool -list -v -keystore "$work/key" -alias "$ALIAS" >"$work/list" 2>"$work/log" || {
  cat "$work/log" >&2
  fail "yaratilgan kalitni o'qib bo'lmadi"
}
sha1=$(sed -n 's/^[[:space:]]*SHA1:[[:space:]]*//p' "$work/list" | head -n 1)
sha256=$(sed -n 's/^[[:space:]]*SHA256:[[:space:]]*//p' "$work/list" | head -n 1)
[[ -n $sha1 && -n $sha256 ]] || fail "kalitning barmoq izlarini o'qib bo'lmadi"

# A backslash is an escape in a .properties file, and spaces in front are
# dropped.
escaped() {
  local value=${1//\\/\\\\}
  [[ $value != ' '* ]] || value="\\$value"
  printf '%s' "$value"
}

# Linking, unlike moving, refuses to take the place of a file that is there.
ln "$work/key" "$keystore" || fail "$keystore ni yozib bo'lmadi"
made_keystore=1
set -o noclobber
{
  : >"$properties"
} 2>/dev/null || fail "$properties ni yozib bo'lmadi"
made_properties=1
set +o noclobber
{
  printf 'storeFile=%s\n' "$(escaped "$keystore")"
  printf 'storePassword=%s\n' "$(escaped "$password")"
  printf 'keyAlias=%s\n' "$ALIAS"
  # PKCS12 has one password for the store and the key in it.
  printf 'keyPassword=%s\n' "$(escaped "$password")"
} >>"$properties"
chmod 600 "$properties"
finished=1
unset password

cat <<EOF

Tayyor.
  Kalit:     $keystore
  Sozlama:   $properties (git'ga tushmaydi)

  SHA-1:     $sha1
  SHA-256:   $sha256

SHA-1 — Google Cloud Console'dagi Android OAuth client uchun,
SHA-256 — serverning ASSETLINKS_SHA256 sozlamasi uchun. Bular maxfiy emas.

MUHIM: kalit faylining nusxasini va parolni shu kompyuterdan tashqarida,
ishonchli joyda saqlang (masalan, parol menejeri va shifrlangan flesh-disk).
Ular yo'qolsa ilovaning yangi versiyasini yuklay olmaysiz: Play Console orqali
kalitni almashtirishni so'rashga to'g'ri keladi. Kalitni ham, parolni ham hech
kimga yubormang va repoga qo'shmang.
EOF
