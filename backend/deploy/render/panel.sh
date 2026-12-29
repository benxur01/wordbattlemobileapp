#!/usr/bin/env bash
#
# Serverni shu kompyuterda, Supabase'dagi baza bilan ishga tushiradi: admin panel
# va kod ilovasini ulash uchun (QOLLANMA.md, «Admin panel»). Avval Render'da
# xizmatni «Suspend» qiling.
#
#   ./panel.sh        # to'xtatish: Ctrl+C
#
# The panel is closed on Render, where nobody can be told to be on the machine
# itself. And there is one server at a time: each holds the duels it runs in its
# memory, and takes those it finds in the database for interrupted.

set +x
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

[[ $# -eq 0 ]] || fail "noma'lum: $*"
find_java
url=$(setting DB_URL) || exit
user=$(setting DB_USER) || exit
schema=$(setting DB_SCHEMA wordbattle)
server=$(setting SERVER_URL) || exit
jar=$(find "$backend/target" -maxdepth 1 -name 'wordbattle-backend-*.jar' 2>/dev/null | head -n 1)
[[ -n $jar ]] || fail "server yig'ilmagan. Bir marta: (cd '$backend' && ./mvnw -q package -DskipTests)"

# Asked for long enough to find one that is only asleep, which this then wakes.
say "Render'dagi server to'xtaganini tekshirish…"
if [[ $(curl -s -m 60 -o /dev/null -w '%{http_code}' "$server/actuator/health/readiness" || true) == @(200|000) ]]; then
  fail "u ishlab turibdi yoki uyg'onyapti. Render: xizmat → Settings → Suspend Web Service"
fi
read -rp "Render'da xizmat «Suspended» holatidami? (ha): " answer
[[ $answer == ha ]] || fail "avval to'xtating"

ask_secret() {
  [[ -z ${!1:-} ]] || return 0
  local typed
  IFS= read -rsp "$2 (ko'rinmaydi): " typed
  echo
  [[ -n $typed ]] || fail "$1 kiritilmadi"
  printf -v "$1" %s "$typed"
}
ask_secret DB_PASSWORD "Supabase baza paroli"
ask_secret JWT_SECRET "JWT_SECRET, Render'dagining o'zi"

say "Tayyor bo'lgach (Started WordBattleApplication) boshqa oynada, repo papkasida:"
say
say "  flutter run -d linux -t lib/main_admin.dart --dart-define=WB_API=http://localhost:8080"
say
# Nobody but this computer reaches it, so nobody reads who runs it.
export DB_PASSWORD JWT_SECRET
DB_URL=$url DB_USER=$user DB_SCHEMA=$schema DB_POOL_MAX=5 DB_POOL_MIN_IDLE=1 \
  SPRING_PROFILES_ACTIVE=prod SERVER_ADDRESS=127.0.0.1 PORT=${PORT:-8080} ADMIN_LOCAL_ONLY=true \
  MAIL_REQUIRED=false MANAGEMENT_HEALTH_MAIL_ENABLED=false \
  LEGAL_CONTACT_EMAIL=panel@wordbattle.invalid LEGAL_OPERATOR_NAME=panel \
  exec "$java" -jar "$jar"
