#!/usr/bin/env bash
#
# The image for Render's free plan, built and started the way Render does it, on
# a PostgreSQL that is thrown away afterwards. stack.sh ends with it, in the
# `deploy` job of .github/workflows/ci.yml. The first deploy over there fails in
# any case, for want of a certificate, and would not show an image that is broken
# as well.
#
#   render.sh
#
# What it is given is read from render.yaml, and what that leaves to the owner is
# made up. A tenth of a processor is not imitated: how long a start takes is
# printed and not judged.

set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd -P)
readonly root
readonly IMAGE=wordbattle-render:ci NAME=wordbattle-render
work=$(mktemp -d)

part() { printf '\n\033[1m=== %s\033[0m\n' "$*"; }
ok() { printf 'ok   %s\n' "$*"; }
die() {
  printf 'FAIL %s\n' "$*" >&2
  exit 1
}
is() { if [[ $2 == "$3" ]]; then ok "$1"; else die "$1: expected «$2», got «$3»"; fi; }

finish() {
  local status=$? container
  if [[ $status -ne 0 ]]; then
    part "Render's image failed; the logs"
    for container in "$NAME-app" "$NAME-db"; do
      printf '%s\n' "--- $container"
      sudo docker logs --tail 80 "$container" 2>&1 || true
    done
  fi
  sudo docker rm --force --volumes "$NAME-app" "$NAME-db" >/dev/null 2>&1 || true
  sudo docker network rm "$NAME" >/dev/null 2>&1 || true
  rm -rf "$work"
  exit "$status"
}
trap finish EXIT

# on_db DATABASE SQL - as the superuser, which the server is not.
on_db() { sudo docker exec "$NAME-db" psql -X -v ON_ERROR_STOP=1 -U postgres -d "$1" -Atc "$2"; }
state() { sudo docker inspect -f "{{.State.$1}}" "$NAME-app"; }
status() { curl -s --max-time 20 -o /dev/null -w '%{http_code}' "$server$1" || true; }

part "Render: the scripts read well"
# As the job does with those beside this folder.
(
  cd "$root/backend/deploy/render"
  for script in *.sh; do bash -n "$script"; done
  shellcheck --severity=warning --external-sources --source-path=SCRIPTDIR ./*.sh
)
ok "backend/deploy/render/*.sh"

part "Render: render.yaml"
db_password=$(openssl rand -hex 24)
jwt_secret=$(openssl rand -hex 48)
# No library for YAML here: the file is written in one plain form, and whatever
# is in another is an error rather than a variable less.
python3 - "$root/render.yaml" "$work" "$db_password" "$jwt_secret" "$NAME-db" <<'PY'
import re, sys

path, work, db_password, jwt_secret, db = sys.argv[1:]
lines = [line.rstrip() for line in open(path, encoding="utf-8")]
lines = [line for line in lines if line.strip() and not line.lstrip().startswith("#")]
at = lines.index("    envVars:")

service = dict(re.fullmatch(r" {2}(?:- | {2})(\w+): (.+)", line).groups() for line in lines[1:at])
for name in ("dockerContext", "dockerfilePath", "healthCheckPath"):
    with open(f"{work}/{name}", "w", encoding="utf-8") as out:
        out.write(service[name])

made_up = {
    "DB_URL": f"jdbc:postgresql://{db}:5432/render",
    "DB_USER": "render_game",
    "DB_PASSWORD": db_password,
    "JWT_SECRET": jwt_secret,
    "LEGAL_CONTACT_EMAIL": "admin@example.test",
    "LEGAL_OPERATOR_NAME": "Sinov MChJ",
}
entries = lines[at + 1 :]
assert entries and len(entries) % 2 == 0, "a key without a value"
with open(f"{work}/env", "w", encoding="utf-8") as out:
    out.write("PORT=10000\n")
    for key, value in zip(entries[::2], entries[1::2]):
        name = re.fullmatch(r"      - key: (\w+)", key).group(1)
        if value == "        sync: false":
            out.write(f"{name}={made_up.pop(name)}\n")
        else:
            value = re.fullmatch(r"        value: (.+)", value).group(1)
            quoted = re.fullmatch(r'"([^"\\]*)"', value)
            out.write(f"{name}={quoted.group(1) if quoted else value}\n")
assert not made_up, f"no longer asked for: {', '.join(made_up)}"
PY
ok "$(($(wc -l <"$work/env") - 1)) variables"

part "Render: the image"
# As in stack.sh: Maven Central may have had enough of the runner's address.
for pause in 30 90 0; do
  if sudo docker build --tag "$IMAGE" --file "$root/$(cat "$work/dockerfilePath")" "$root/$(cat "$work/dockerContext")"; then
    break
  fi
  ((pause)) || die "the image was not built"
  sleep "$pause"
done
java_opts=$(sudo docker run --rm --entrypoint printenv "$IMAGE" JAVA_OPTS)
[[ -n $java_opts ]] || die "the image has no JAVA_OPTS"

part "Render: the first start"
sudo docker network create "$NAME" >/dev/null
sudo docker run --detach --name "$NAME-db" --network "$NAME" --env POSTGRES_PASSWORD="$(openssl rand -hex 24)" \
  "$(sed -n 's/^ *image: \(postgres:16.*\)$/\1/p' "$root/backend/deploy/compose.yml")" >/dev/null
for i in {1..60}; do
  # Over TCP: on its socket it answers while it is still being set up.
  if sudo docker exec "$NAME-db" pg_isready -q -h 127.0.0.1 -U postgres; then break; fi
  ((i < 60)) || die "no database"
  sleep 1
done
# What Supabase gives: a role that may make a schema and is no superuser.
on_db postgres "create role render_game login password '$db_password'" >/dev/null
on_db postgres "create database render" >/dev/null
on_db postgres "grant create on database render to render_game" >/dev/null

# With a cache that does not fit, Java starts all the same and only takes longer,
# which nobody would notice here. AOTMode=on has it stop instead. That is the one
# thing that is not as on Render.
readonly STRICT="$java_opts -XX:AOTMode=on"
# shellcheck disable=SC2024  # $work is ours and not root's
if sudo docker run --rm --entrypoint sh --env JAVA_OPTS="$STRICT" "$IMAGE" \
  -c 'exec java $JAVA_OPTS -XX:AOTCache=app.aot -cp /tmp -version' >"$work/strict" 2>&1; then
  die "Java does not mind a cache that does not fit"
fi
grep -q 'Unable to use AOT cache' "$work/strict" || die "Java stopped for another reason: $(cat "$work/strict")"
ok "Java stops at a cache that does not fit"

sudo docker run --detach --name "$NAME-app" --network "$NAME" --publish 127.0.0.1::10000 \
  --memory 512m --memory-swap 512m --env-file "$work/env" --env JAVA_OPTS="$STRICT" "$IMAGE" >/dev/null
server=http://$(sudo docker port "$NAME-app" 10000/tcp | head -n 1)
health=$(cat "$work/healthCheckPath")
for i in {1..120}; do
  if [[ $(status "$health") == 200 ]]; then break; fi
  is_running=$(state Running)
  [[ $is_running == true ]] || die "the server did not start (exit $(state ExitCode))"
  ((i < 120)) || die "the server never became ready"
  sleep 2
done
is "$health, with the cache in use" 200 "$(status "$health")"

part "Render: what it answers"
is "/actuator/info is closed" 404 "$(status /actuator/info)"
is "/privacy" 200 "$(status /privacy)"
answer=$(curl -s --max-time 30 -w '\n%{http_code}' -X POST "$server/api/auth/register" -H 'Content-Type: application/json' \
  -d '{"nickname":"ci_render","email":"ci_render@example.test","password":"sinov-parol-1","acceptedTerms":true}' || true)
is "a player registers" 200 "${answer##*$'\n'}"
is "and is in the schema of the game's own" ci_render "$(on_db render 'select nickname from wordbattle.users')"
is "with the tables Flyway made" flyway_schema_history,matches,users "$(on_db render "select string_agg(tablename, ',' order by tablename)
  from pg_tables where schemaname = 'wordbattle' and tablename in ('users', 'matches', 'flyway_schema_history')")"
is "and none in public" 0 "$(on_db render "select count(*) from pg_tables where schemaname = 'public'")"

part "Render: the end"
peak=$(sudo docker exec "$NAME-app" cat /sys/fs/cgroup/memory.peak 2>/dev/null || true)
# As long as Render waits.
sudo docker stop --time 30 "$NAME-app" >/dev/null
is "it ends by itself and is not killed" 143 "$(state ExitCode)"
is "nor did it run out of memory" false "$(state OOMKilled)"
# shellcheck disable=SC2024  # as above
sudo docker logs "$NAME-app" >"$work/log" 2>&1
grep -o 'Started WordBattleApplication in .*' "$work/log" || die "no line about the start"
if [[ $peak =~ ^[0-9]+$ ]]; then
  printf '%s\n' "at most $((peak / 1048576)) MB of 512"
else
  echo "the kernel does not say how much memory it took"
fi
