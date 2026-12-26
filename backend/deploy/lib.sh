# shellcheck shell=bash
# What the scripts beside this one share. Sourced, never run.

deploy=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
# shellcheck disable=SC2034  # update.sh's
repo=$(cd "$deploy/../.." && pwd -P)

say() { printf '%s\n' "$*"; }

fail() {
  printf '\nXato: %s\n' "$*" >&2
  exit 1
}

compose() { docker compose --project-directory "$deploy" -f "$deploy/compose.yml" "$@"; }

# setting NAME [DEFAULT] - one value out of .env. The file is read and never
# run: whatever is in a password must not become a command.
setting() {
  local value
  value=$(sed -n "s/^$1=//p" "$deploy/.env" 2>/dev/null | tail -n 1)
  if [[ $value == \'*\' ]]; then value=${value:1:-1}; fi
  printf '%s' "${value:-${2-}}"
}

# As root these would leave files behind that the nightly backup cannot write.
as_operator() {
  [[ $EUID -ne 0 ]] || fail "root sifatida emas. Avval: sudo -iu wordbattle"
  [[ -f $deploy/.env ]] || fail "$deploy/.env yo'q. Avval: ./init-env.sh"
  docker info >/dev/null 2>&1 || fail "Docker'ga ruxsat yo'q yoki u ishlamayapti. Avval: sudo -iu wordbattle"
}

# One of these at a time: a restore under a running backup would spoil both.
# The one that starts another hands its lock on.
lock() {
  [[ -z ${WB_LOCKED:-} ]] || return 0
  exec 9>"$deploy/.lock"
  flock -n 9 || fail "zaxira, tiklash yoki yangilash allaqachon ketyapti — tugashini kuting"
  export WB_LOCKED=1
}

# sql DATABASE QUERY
sql() { compose exec -T db psql -X -U wordbattle -d "$1" -v ON_ERROR_STOP=1 -Atc "$2" </dev/null; }

# wait_ready SECONDS - until the server takes requests, or until it is plain
# that it will not: Docker starts one that stops over and over.
wait_ready() {
  local id health restarts before='' deadline=$((SECONDS + $1))
  while ((SECONDS < deadline)); do
    id=$(compose ps -aq app 2>/dev/null | head -n 1)
    if [[ -n $id ]]; then
      IFS='|' read -r health restarts < <(docker inspect \
        -f '{{if .State.Health}}{{.State.Health.Status}}{{end}}|{{.RestartCount}}' "$id" 2>/dev/null || true) || true
      before=${before:-${restarts:-0}}
      [[ ${health:-} != healthy ]] || return 0
      ((${restarts:-0} < before + 2)) || return 1
    fi
    sleep 2
  done
  return 1
}
