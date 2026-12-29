#!/usr/bin/env bash
#
# The whole production stack, put up and used the way the operator will. For the
# `deploy` job of .github/workflows/ci.yml and nowhere else: it stops things,
# overwrites a database and publishes to the repository it was cloned from.
#
#   stack.sh ORIGIN    - the bare repository /opt/wordbattle was cloned from
#
# setup.sh has been run before it. The certificate is Caddy's own, since the
# domain does not exist; the mail settings lead nowhere, as nothing here waits
# for a letter.

set -euo pipefail

readonly ORIGIN=$1
readonly DOMAIN=wordbattle.test
readonly DEPLOY=/opt/wordbattle/backend/deploy
readonly BACKUPS=/var/backups/wordbattle
work=$(mktemp -d)
ca=$work/root.crt

part() { printf '\n\033[1m=== %s\033[0m\n' "$*"; }
ok() { printf 'ok   %s\n' "$*"; }
die() {
  printf 'FAIL %s\n' "$*" >&2
  exit 1
}

finish() {
  local status=$?
  if [[ $status -ne 0 ]]; then
    part "it failed; the logs"
    compose ps -a || true
    compose logs --no-color --tail 80 || true
  fi
  sudo rm -rf "$work"
  exit "$status"
}
trap finish EXIT

# As the operator, in the operator's folder.
op() { sudo -u wordbattle -H -- env -C "$DEPLOY" "$@"; }
compose() { op docker compose "$@"; }
db() { compose exec -T db psql -X -U wordbattle -d "$1" -Atc "$2" </dev/null; }

web() { curl -sS --max-time 20 --cacert "$ca" --resolve "$DOMAIN:443:127.0.0.1" --resolve "$DOMAIN:80:127.0.0.1" "$@"; }
status() { web -o /dev/null -w '%{http_code}' "$@"; }

# is WHAT EXPECTED ACTUAL
is() { if [[ $2 == "$3" ]]; then ok "$1"; else die "$1: expected «$2», got «$3»"; fi; }

ready() {
  local i
  for ((i = 0; i < 120; i++)); do
    [[ $(status "https://$DOMAIN/actuator/health" 2>/dev/null) != 200 ]] || return 0
    sleep 2
  done
  die "the server never became ready"
}

register() {
  web -X POST "https://$DOMAIN/api/auth/register" -H 'Content-Type: application/json' -d \
    "{\"nickname\":\"$1\",\"email\":\"$1@$DOMAIN\",\"password\":\"sinov-parol-1\",\"acceptedTerms\":true}" |
    python3 -c 'import json, sys; print(json.load(sys.stdin)["token"])'
}

players() { db "$1" "select string_agg(nickname, ',' order by nickname) from users where nickname like 'ci\_%'"; }

image() { sudo docker inspect -f '{{.Image}}' wordbattle-app-1; }

part "init-env.sh"
# An apostrophe, a dollar and a hash: what a value in .env can go wrong on.
answers=("$DOMAIN" "admin@$DOMAIN" "O'ktam \$HOME #1 MChJ" "smtp.$DOMAIN" 587 "xat@$DOMAIN" "p'a\$\$ w#rd" "")
printf '%s\n' "${answers[@]}" | op ./init-env.sh >"$work/init" 2>&1 || { cat "$work/init"; die "init-env.sh"; }
is "readable by its owner only" "600 wordbattle" "$(sudo stat -c '%a %U' "$DEPLOY/.env")"
! grep -qF 'w#rd' "$work/init" || die "the mail password was printed"
for name in JWT_SECRET DB_PASSWORD; do
  secret=$(sudo sed -n "s/^$name='\(.*\)'$/\1/p" "$DEPLOY/.env")
  ((${#secret} >= 32)) || die "$name is short"
  ! grep -qF "$secret" "$work/init" || die "$name was printed"
done
ok "secrets made and not printed"
before=$(sudo sha256sum "$DEPLOY/.env")
if printf '%s\n' "${answers[@]}" | op ./init-env.sh >/dev/null 2>&1; then die "a second run overwrote .env"; fi
is "a second run changes nothing" "$before" "$(sudo sha256sum "$DEPLOY/.env")"
echo "CADDY_TLS='internal'" | sudo tee -a "$DEPLOY/.env" >/dev/null

part "Caddyfile"
compose run --rm --no-deps -T caddy caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile </dev/null

part "an address of its own"
# Some runners have a proxy of their own on 127.0.0.2:443, and with it nothing
# can take that port on every address. So here Caddy takes 127.0.0.1 alone. By a
# commit, since update.sh rightly refuses a checkout somebody has edited.
git clone --quiet "$ORIGIN" "$work/repo"
git -C "$work/repo" config user.name ci
git -C "$work/repo" config user.email ci@example.test
sed -i 's/"0\.0\.0\.0:\(80\|443\):/"127.0.0.1:\1:/' "$work/repo/backend/deploy/compose.yml"
is "both ports" 2 "$(grep -c '"127\.0\.0\.1:' "$work/repo/backend/deploy/compose.yml")"
git -C "$work/repo" commit --quiet -am 'ci: an address of its own'
git -C "$work/repo" push --quiet origin main
op git pull --quiet --ff-only

part "the first start"
# Maven Central has had enough of the runner's address before now, which says
# nothing about the stack.
for pause in 30 90 0; do
  if compose up -d --build; then break; fi
  ((pause)) || die "the stack did not start"
  sleep "$pause"
done
for _ in {1..60}; do
  compose exec -T caddy cat /data/caddy/pki/authorities/local/root.crt </dev/null >"$ca" 2>/dev/null && [[ -s $ca ]] && break
  sleep 2
done
ready
ok "health over https"
is "the settings arrive as typed" "O'ktam \$HOME #1 MChJ|p'a\$\$ w#rd" \
  "$(compose exec -T app sh -c 'printf "%s|%s" "$LEGAL_OPERATOR_NAME" "$MAIL_PASSWORD"' </dev/null)"

part "what is open and what is not"
is "http goes to https" "308 https://$DOMAIN/privacy" \
  "$(web -o /dev/null -w '%{http_code} %{redirect_url}' "http://$DOMAIN/privacy")"
for path in /privacy /terms /delete-account /.well-known/assetlinks.json /t/1; do
  is "$path" 200 "$(status "https://$DOMAIN$path")"
done
for path in /actuator /actuator/info /actuator/env /actuator/health/readiness /actuator/health/ /%61ctuator/info /ACTUATOR/info; do
  is "$path is closed" 404 "$(status "https://$DOMAIN$path")"
done
is "dev login is refused" 401 "$(status -X POST "https://$DOMAIN/api/auth/dev" -H 'Content-Type: application/json' -d '{"displayName":"x"}')"
is "the panel answers under /admin/ and is not built" 404 "$(status "https://$DOMAIN/admin/")"
echo '<p>panel</p>' | sudo tee "$DEPLOY/admin/index.html" >/dev/null
is "and is served once it is" '<p>panel</p>' "$(web "https://$DOMAIN/admin/")"
is "with a policy of its own" 1 "$(web -o /dev/null -D - "https://$DOMAIN/admin/" | grep -ci '^content-security-policy:')"
sudo rm "$DEPLOY/admin/index.html"

headers=$(web -o /dev/null -D - "https://$DOMAIN/privacy" | tr -d '\r' | tr '[:upper:]' '[:lower:]')
is "one Strict-Transport-Security" "strict-transport-security: max-age=31536000" "$(grep '^strict-transport' <<<"$headers")"
is "one X-Content-Type-Options" "x-content-type-options: nosniff" "$(grep '^x-content-type' <<<"$headers")"
is "one X-Frame-Options" "x-frame-options: deny" "$(grep '^x-frame' <<<"$headers")"
grep -q "^content-security-policy: default-src 'none'" <<<"$headers" || die "no policy on the legal pages"
! grep -q '^server:' <<<"$headers" || die "the server names itself"
is "the tournament page keeps its own policy, alone" 1 \
  "$(web -o /dev/null -D - "https://$DOMAIN/t/1" | grep -ci '^content-security-policy:')"
grep -q "$DOMAIN" <<<"$(web -A 'Android' "https://$DOMAIN/t/1")" || die "Host does not reach the server"
ok "Host reaches the server"

# Too long for the server, and then for Caddy in front of it as well.
for length in 40000 200000; do
  is "a body of $length bytes is refused" 413 \
    "$(head -c "$length" /dev/zero | tr '\0' ' ' |
      status -X POST "https://$DOMAIN/api/auth/google" -H 'Content-Type: application/json' --data-binary @-)"
done
is "a zero byte is refused" 400 "$(status "https://$DOMAIN/api/users/search?q=%00")"

for port in 5432 8080 2019; do
  if timeout 3 bash -c "</dev/tcp/127.0.0.1/$port" 2>/dev/null; then die "port $port is open on the host"; fi
  ok "port $port is closed on the host"
done

part "a player, and a socket that stays open"
token=$(register ci_first)
[[ -n $token ]] || die "no token"
python3 "$(dirname "$0")/hold_socket.py" "$DOMAIN" "$ca" "$token" 75

part "whose sign-in limit it is"
# A new name each time: one account has a limit of its own, whoever is asking.
attempt() {
  status -X POST "https://$DOMAIN/api/auth/login" -H 'Content-Type: application/json' \
    -H "X-Forwarded-For: $1" -H "X-Real-IP: $1" -H "Forwarded: for=$1" \
    -d "{\"nickname\":\"ci_nobody$2\",\"password\":\"yoq-bunday\"}"
}
last=
for i in {1..40}; do
  last=$(attempt "203.0.113.$i" "$i")
  [[ $last != 429 ]] || break
done
is "a new made-up address each time buys nothing" 429 "$last"
# From another address for real, while the one above is still refused.
caddy_image=$(sudo docker inspect -f '{{.Config.Image}}' wordbattle-caddy-1)
caddy_address=$(sudo docker inspect -f '{{(index .NetworkSettings.Networks "wordbattle_edge").IPAddress}}' wordbattle-caddy-1)
other=$(sudo docker run --rm --network wordbattle_edge --add-host "$DOMAIN:$caddy_address" "$caddy_image" \
  wget -S -O- --no-check-certificate --header 'Content-Type: application/json' \
  --post-data '{"nickname":"ci_nobody","password":"yoq-bunday"}' "https://$DOMAIN/api/auth/login" 2>&1 || true)
grep -q ' 401' <<<"$other" || die "somebody else is refused as well: $other"
ok "somebody else is not in the same bucket"
log=$(compose logs --no-color --no-log-prefix app)
grep -q 'Auth rate limit reached' <<<"$log" || die "the refusal is not in the log"
gateway=$(sudo docker network inspect -f '{{(index .IPAM.Config 0).Gateway}}' wordbattle_edge)
! grep -qF "$gateway" <<<"$log" || die "an address is in the server's log"
ok "no address in the server's log"

part "backup.sh"
op ./backup.sh
backup=$(sudo find "$BACKUPS" -name 'wordbattle-*.dump' | sort | tail -n 1)
is "readable by its owner only" "600 wordbattle" "$(sudo stat -c '%a %U' "$backup")"
sudo touch -d '15 days ago' "$BACKUPS/wordbattle-20200101-000000.dump"
sudo touch -d '13 days ago' "$BACKUPS/wordbattle-20200102-000000.dump"
sudo chown wordbattle: "$BACKUPS"/wordbattle-2020010{1,2}-000000.dump
sudo systemctl start wordbattle-backup.service
ok "from systemd"
systemctl is-active --quiet wordbattle-backup.timer || die "the timer is not running"
[[ -z $(sudo find "$BACKUPS" -name '*20200101*') ]] || die "an old backup was kept"
[[ -n $(sudo find "$BACKUPS" -name '*20200102*') ]] || die "a backup went before its time"
ok "fourteen days are kept"
sudo rm "$BACKUPS/wordbattle-20200102-000000.dump"

age-keygen -o "$work/key" 2>/dev/null
sudo sed -i "s/^BACKUP_AGE_RECIPIENT=.*/BACKUP_AGE_RECIPIENT='$(age-keygen -y "$work/key")'/" "$DEPLOY/.env"
sudo install -d -m 777 "$work/away"
sudo chmod 755 "$work"
# shellcheck disable=SC2016
printf '#!/bin/sh\ncp "$1" %s/\n' "$work/away" | sudo tee "$DEPLOY/backup-upload.sh" >/dev/null
sudo chmod 755 "$DEPLOY/backup-upload.sh"
sleep 1
op ./backup.sh
sudo chmod -R a+rX "$work/away"
away=$(find "$work/away" -type f)
is "only the encrypted one leaves" age "${away##*.}"
age -d -i "$work/key" -o "$work/opened" "$away"
sudo cmp "$work/opened" "$BACKUPS/$(basename "$away" .age)"
ok "and it opens with the key to the very same file"

# A failure is told of in all three ways.
python3 - "$work/told" <<'PY' &
import http.server, sys
class Told(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        with open(sys.argv[1], "wb") as told:
            told.write(self.rfile.read(int(self.headers["Content-Length"])))
        self.send_response(204)
        self.end_headers()
http.server.HTTPServer(("127.0.0.1", 9099), Told).handle_request()
PY
sudo sed -i "s|^BACKUP_WEBHOOK_URL=.*|BACKUP_WEBHOOK_URL='http://127.0.0.1:9099/x'|" "$DEPLOY/.env"
count=$(sudo find "$BACKUPS" -type f | wc -l)
compose stop db
if sudo systemctl start wordbattle-backup.service; then die "a backup of nothing passed for one"; fi
is "the unit says failed" failed "$(systemctl is-failed wordbattle-backup.service)"
is "nothing half done is left" "$count" "$(sudo find "$BACKUPS" -type f | wc -l)"
grep -q 'olinmadi' "$work/told" || die "the webhook was not told"
ok "the webhook was told"
sudo systemctl reset-failed wordbattle-backup.service
compose start db
sudo sed -i "s/^BACKUP_\(AGE_RECIPIENT\|WEBHOOK_URL\)=.*/BACKUP_\1=''/" "$DEPLOY/.env"
sudo rm "$DEPLOY/backup-upload.sh"
ready

part "restore.sh"
op ./restore.sh --keep "$backup"
is "the player is in the copy" ci_first "$(players wordbattle_restore_check)"
op ./restore.sh "$backup"
is "which goes again" 0 "$(db postgres "select count(*) from pg_database where datname like '%check'")"
sudo head -c "$(($(sudo stat -c %s "$backup") / 2))" "$backup" | sudo -u wordbattle tee "$BACKUPS/torn.dump" >/dev/null
if op ./restore.sh "$BACKUPS/torn.dump" >/dev/null 2>&1; then die "a torn backup passed for a whole one"; fi
ok "a torn one is told from a whole one"

# The allowance spent above comes back at ten a minute.
sleep 15
[[ -n $(register ci_second) ]] || die "no second player"
if echo nimadir | op ./restore.sh --live "$backup" >/dev/null 2>&1; then die "restored without the word"; fi
is "without the word nothing changes" ci_first,ci_second "$(players wordbattle)"
echo "$DOMAIN" | op ./restore.sh --live "$backup"
ready
is "the live database is the copy" ci_first "$(players wordbattle)"
is "the one before it is kept" ci_first,ci_second "$(players wordbattle_before_restore)"
op ./restore.sh --drop-old
is "the player signs in again" 200 "$(status "https://$DOMAIN/api/users/me" -H "Authorization: Bearer $token")"

part "update.sh"
echo '<!-- ci: the new version -->' >>"$work/repo/backend/src/main/resources/legal/terms.html"
git -C "$work/repo" commit --quiet -am 'ci: a new version'
git -C "$work/repo" push --quiet origin main
first=$(image)
op ./update.sh --yes
ready
grep -q 'ci: the new version' <<<"$(web "https://$DOMAIN/terms")" || die "the old version still answers"
second=$(image)
[[ $first != "$second" ]] || die "the image is the same"
is "one instance" 1 "$(sudo docker ps -q --filter label=com.docker.compose.service=app | wc -l)"
is "the player is still there" ci_first "$(players wordbattle)"

# A migration that cannot run, which is how a server fails to start for real.
git -C "$work/repo" checkout --quiet -b broken
echo 'select * from no_such_table;' >"$work/repo/backend/src/main/resources/db/migration/V999__broken.sql"
git -C "$work/repo" add -A
git -C "$work/repo" commit --quiet -m 'ci: a broken version'
git -C "$work/repo" push --quiet origin broken
if op ./update.sh --yes broken 2>&1 | tee "$work/broken"; then die "a broken version passed for a good one"; fi
ready
is "the image before it runs again" "$second" "$(image)"
is "and its commit is checked out" "$(git -C "$work/repo" rev-parse main)" "$(op git rev-parse HEAD)"
is "the player is still there" ci_first "$(players wordbattle)"
grep -q 'V999__broken.sql' "$work/broken" || die "the migration is not named"
grep -q 'restore.sh --live /var' "$work/broken" || die "the way back is not named"
ok "the operator is told about the migration"

part "stopping, and .env lost"
compose stop app
is "the server ends by itself and is not killed" 143 "$(sudo docker inspect -f '{{.State.ExitCode}}' wordbattle-app-1)"
is "nobody home" 502 "$(status "https://$DOMAIN/privacy" -H 'Authorization: Bearer secret-in-a-header')"
log=$(compose logs --no-color --no-log-prefix caddy)
grep -q '"status":502' <<<"$log" || die "the failure is not in Caddy's log"
for private in remote_ip client_ip secret-in-a-header; do
  ! grep -q "$private" <<<"$log" || die "$private is in Caddy's log"
done
ok "neither addresses nor headers in Caddy's log"
sudo rm "$DEPLOY/.env"
if printf '%s\n' "${answers[@]}" | op ./init-env.sh >/dev/null 2>&1; then die "a new password for an old database"; fi
printf '%s\n' "${answers[@]}" | op ./init-env.sh --db-exists >/dev/null
echo "CADDY_TLS='internal'" | sudo tee -a "$DEPLOY/.env" >/dev/null
compose up -d
ready
is "the player outlives a lost .env" ci_first "$(players wordbattle)"

# Nothing of the stack's, but this is the job that has Docker.
"$(dirname "$0")/render.sh"

part "all of it holds"
