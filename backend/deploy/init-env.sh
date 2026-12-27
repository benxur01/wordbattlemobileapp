#!/usr/bin/env bash
#
# .env faylini yaratadi: maxfiy kalitlarni o'zi o'ylab topadi, qolganini so'raydi.
#
#   ./init-env.sh
#   ./init-env.sh --db-exists    # .env yo'qolgan, baza esa bor: unga yangi parol
#                                # ham beradi. Hamma o'yinchi qaytadan kiradi
#
# Mavjud .env ustidan hech qachon yozilmaydi. Parollar ekranga chiqmaydi.

# Tracing would print them.
set +x
set -euo pipefail
umask 077
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

readonly EMAIL='^[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$'
readonly HOST='^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$'

# ask TEXT [DEFAULT] - the answer is in $answer.
ask() {
  local shown=$1
  [[ -z ${2:-} ]] || shown+=" [$2]"
  IFS= read -rp "$shown: " answer || fail "javob kiritilmadi"
  answer=${answer:-${2:-}}
  # The one thing a quoted value in .env cannot be trusted to carry.
  [[ $answer != *\\* ]] || fail "\\ belgisi bo'lmasin"
}

# An apostrophe ends the quotes, and there is one in half the names here.
line() { printf "%s='%s'\n" "$1" "${2//\'/\\\'}"; }

db_exists=
case ${1:-} in
  '') ;;
  --db-exists) db_exists=1 ;;
  *) fail "noma'lum: $1" ;;
esac
[[ ! -e $deploy/.env && ! -L $deploy/.env ]] || fail "$deploy/.env allaqachon bor, ustidan yozilmaydi"
command -v openssl >/dev/null || fail "openssl topilmadi"
if [[ -z $db_exists ]] && docker volume inspect wordbattle_db-data >/dev/null 2>&1; then
  fail "baza allaqachon bor, uning paroli esa avvalgi .env da edi. QOLLANMA.md dagi «.env yo'qolsa» ga qarang"
fi

say "Enter bosilsa, qavs ichidagi qiymat olinadi."
say

ask "Domen (masalan, wordbattle.uz)"
domain=${answer,,}
[[ $domain =~ $HOST ]] || fail "domen noto'g'ri: https:// va / siz yozing"
[[ $domain != *example.uz ]] || fail "haqiqiy domen kerak"

ask "Aloqa emaili (hammaga ko'rinadi)"
contact=$answer
[[ $contact =~ $EMAIL && $contact != support@example.uz ]] || fail "email noto'g'ri"

ask "Xizmatni kim boshqaradi (MChJ, YaTT yoki ism-familiya, hammaga ko'rinadi)"
operator=$answer
[[ -n ${operator// /} && ${operator,,} != 'word battle' ]] || fail "haqiqiy nom kerak"

say
say "Pochta: ro'yxatdan o'tish va parolni tiklash kodlari shu yerdan ketadi."
ask "SMTP server (masalan, smtp.gmail.com)"
mail_host=${answer,,}
[[ $mail_host =~ $HOST ]] || fail "server nomi noto'g'ri"
ask "SMTP port" 587
mail_port=$answer
[[ $mail_port =~ ^[0-9]{1,5}$ ]] || fail "port noto'g'ri"
[[ $mail_port != 465 ]] || fail "465 ishlamaydi: server STARTTLS bilan ulanadi. Odatda bu 587"
ask "SMTP login (odatda emailning o'zi)"
mail_user=$answer
[[ -n $mail_user ]] || fail "login kerak"
IFS= read -rsp "SMTP parol (ko'rinmaydi; Gmail'da — ilova paroli): " mail_password || fail "parol kiritilmadi"
echo
[[ -n $mail_password && $mail_password != *\\* ]] || fail "parol bo'sh bo'lmasin va unda \\ belgisi bo'lmasin"
default_from=
if [[ $mail_user =~ $EMAIL ]]; then default_from=$mail_user; fi
ask "Xatlar qaysi manzildan ketadi" "$default_from"
mail_from=$answer
[[ $mail_from =~ $EMAIL ]] || fail "email noto'g'ri"

jwt_secret=$(openssl rand -base64 48)
# Letters and digits only: it is part of nothing that has to be escaped.
db_password=$(openssl rand -hex 24)

# Refuses to take the place of a file that has appeared meanwhile.
set -o noclobber
{
  cat <<'EOF'
# init-env.sh yaratgan. Bu faylni hech kimga yubormang va repoga qo'shmang.
# O'zgartirgandan keyin:  docker compose up -d
#
# Qiymatlar '...' ichida turadi. Ichida ' bo'lsa, \' deb yoziladi.

EOF
  line DOMAIN "$domain"
  line LEGAL_CONTACT_EMAIL "$contact"
  line LEGAL_OPERATOR_NAME "$operator"
  echo
  echo "# Almashsa, hamma o'yinchi qaytadan kiradi."
  line JWT_SECRET "$jwt_secret"
  echo "# Bazaning o'zida ham yozilgan. Faqat shu yerda almashtirmang."
  line DB_PASSWORD "$db_password"
  echo
  line MAIL_HOST "$mail_host"
  line MAIL_PORT "$mail_port"
  line MAIL_USERNAME "$mail_user"
  line MAIL_PASSWORD "$mail_password"
  line MAIL_FROM "$mail_from"
  cat <<'EOF'

# Birinchi administrator: users.id raqami.
ADMIN_BOOTSTRAP_USER_ID=''
# Play Console -> App signing dagi SHA-256, bir nechtasi vergul bilan.
ASSETLINKS_SHA256=''
# Ilovaning Google Play'dagi sahifasi.
APP_STORE_URL=''

# Himoya cheklovlari kerak bo'lsagina: backend/README.md, «Himoya cheklovlari».
# Masalan, bitta maktab yoki mobil operatordan ko'p o'yinchi kelsa:
#REQUESTS_PER_ADDRESS_BURST='1000'
# O'yinning brauzer versiyasi bo'lmasa, token manzilda qabul qilinmasin:
#WS_TOKEN_IN_QUERY='false'

# Nusxalarni serverdan tashqariga chiqarish uchun age ochiq kaliti (age1...).
BACKUP_AGE_RECIPIENT=''
# Zaxira olinmasa, shu manzilga {"text": "..."} yuboriladi.
BACKUP_WEBHOOK_URL=''
EOF
} >"$deploy/.env" || fail "$deploy/.env ni yozib bo'lmadi"
chmod 600 "$deploy/.env"

if [[ -n $db_exists ]]; then
  compose up -d --wait --wait-timeout 90 db >/dev/null 2>&1 || fail "baza ishga tushmadi: docker compose logs db"
  # Asked of the database from inside its own container, where it takes no
  # password, and told by way of the input, where nobody can read it.
  printf "alter role wordbattle password '%s';\n" "$db_password" |
    compose exec -T db psql -X -q -U wordbattle -d wordbattle -v ON_ERROR_STOP=1 >/dev/null ||
    fail "bazaga yangi parol berilmadi"
fi

say
say "Tayyor: $deploy/.env"
say "Uning nusxasini serverdan tashqarida, ishonchli joyda saqlang (parol menejeri)."
