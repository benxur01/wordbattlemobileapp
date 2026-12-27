#!/usr/bin/env bash
#
# Kompyuterdagi serverni internetga ochib turadi: bitta bepul Cloudflare
# tunnelini kuzatadi, o'lsa yangisini ochadi va yangi manzilni e'lon qiladi
# (publish.sh). To'xtatish: Ctrl+C yoki systemctl --user stop.
#
#   tool/tunnel/watch.sh
#
# Settings come from the environment or from ~/.config/wordbattle-tunnel.env,
# see tunnel.env.example beside this file.
#
# A quick tunnel gets a new address each time it is opened, and every phone has
# to find its way there. So a tunnel is given up only when it is certain that the
# tunnel is what is broken: not while the server itself is down, not without
# internet, and not for a single failed request.

set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
# shellcheck source=lib.sh
source "$here/lib.sh"

pid=''        # the cloudflared being watched
url=''        # and its address, once that has answered
own_log=''    # whether $log is what that cloudflared writes to
published=''  # the address the file is known to hold
fails=0       # health checks failed in a row
tries=0       # tunnels opened since one last held
opened=0
next_open=0
publish_tries=0
next_publish=0
noted=''

main() {
  cloudflared=$(setting TUNNEL_CLOUDFLARED cloudflared)
  state=$(setting TUNNEL_STATE "$HOME/.local/state/wordbattle-tunnel")
  server=$(setting TUNNEL_SERVER http://127.0.0.1:8080)
  # Asked by name, so that a resolver that is down counts as no internet too.
  internet=$(setting TUNNEL_INTERNET https://www.cloudflare.com/cdn-cgi/trace)
  every=$(setting TUNNEL_EVERY 20)       # seconds between two checks
  limit=$(setting TUNNEL_LIMIT 3)        # failed checks that make a dead tunnel
  backoff=$(setting TUNNEL_BACKOFF 30)   # the first pause between two tunnels
  held=$(setting TUNNEL_HELD 600)        # how long a tunnel lives to count as good
  dns_wait=$(setting TUNNEL_DNS_WAIT 60) # how long a new name may take to appear
  answer_wait=$(setting TUNNEL_ANSWER_WAIT 120)

  cloudflared=$(command -v "$cloudflared") || fail "cloudflared topilmadi (TUNNEL_CLOUDFLARED)"
  cloudflared=$(readlink -f "$cloudflared")
  [[ -n $(setting TUNNEL_REPO) ]] || fail "TUNNEL_REPO berilmagan (repo manzili)"
  local tool
  for tool in curl git flock; do
    command -v "$tool" >/dev/null || fail "$tool o'rnatilmagan"
  done
  mkdir -p "$state" || fail "$state papkasini ochib bo'lmadi"
  log=$state/tunnel.log

  # Held for as long as this runs. Everything started from here closes it, or a
  # cloudflared left behind would go on holding it.
  exec 9>"$state/watch.lock"
  flock -n 9 || fail "kuzatuvchi allaqachon ishlayapti ($state)"

  trap finish EXIT
  trap 'exit 0' TERM INT HUP
  adopt
  while :; do
    round
    nap "$every"
  done
}

round() {
  if ! healthy "$server"; then
    note server "Server ($server) javob bermayapti. Tunnelga tegilmaydi, server yoqilishi kutilmoqda."
    fails=0
    return
  fi
  if [[ -n $url ]] && gone; then close_tunnel; fi
  if [[ -n $url ]]; then
    if healthy "$url"; then
      note "$url" "Ishlayapti: $url"
      fails=0
      if ((SECONDS - opened >= held)); then tries=0; fi
      trim_log
      publish
      return
    fi
    online || return
    fails=$((fails + 1))
    if ((fails <= limit)); then note '' "$url javob bermadi ($fails/$limit)."; fi
    if ((fails < limit)); then return; fi
  fi
  online || return
  if ((SECONDS < next_open)); then
    note backoff "Yangi tunnelgacha kutilmoqda: $((next_open - SECONDS)) soniya."
    return
  fi
  if ! closed_to_strangers; then
    note dev "Server parolsiz test kirishini (DEV_LOGIN_ENABLED) yopmagan — internetga ochilmaydi."
    return
  fi
  open_tunnel
}

# Whether the game server is what answers at $1, and is well.
healthy() { curl -fs -m 10 "$1/actuator/health" 9>&- 2>/dev/null | grep -q '"status":"UP"'; }

online() {
  curl -s -m 10 -o /dev/null "$internet" 9>&- && return
  note offline "Internet yo'q. Tunnelga tegilmaydi, internet kutilmoqda."
  fails=0
  return 1
}

# The development login makes an account out of nothing, and says 401 when it is
# switched off. The public has no business with a server where it is on.
closed_to_strangers() {
  [[ $(curl -s -m 5 -o /dev/null -w '%{http_code}' -X POST -H 'Content-Type: application/json' -d '{}' \
    "$server/api/auth/dev" 9>&-) == 401 ]]
}

# Whether $1 is a cloudflared that serves our server. A number alone may belong
# to another program by now.
ours() {
  [[ -n $1 && -r /proc/$1/cmdline ]] || return 1
  local -a words
  mapfile -d '' words 2>/dev/null <"/proc/$1/cmdline" || return 1
  local word program='' target=''
  for word in "${words[@]}"; do
    [[ $word != /* || $(readlink -f "$word") != "$cloudflared" ]] || program=1
    [[ $word != "$server" ]] || target=1
  done
  [[ -n $program && -n $target ]]
}

# The tunnel is no more, and no waiting will bring it back: cloudflared has
# exited, or Cloudflare has forgotten the tunnel, which it does while a laptop
# sleeps.
gone() {
  if ! ours "$pid"; then
    note '' "cloudflared to'xtab qolgan."
    return 0
  fi
  if [[ -n $own_log ]] && grep -q 'Tunnel not found' "$log" 2>/dev/null; then
    note '' "Cloudflare bu tunnelni endi tanimayapti."
    return 0
  fi
  return 1
}

# A tunnel that is open already, by an earlier run or by another script that
# keeps tunnel.pid and tunnel.url the same way, is taken over: opening another
# would change the address for nothing.
adopt() {
  local old address
  old=$(cat "$state/tunnel.pid" 2>/dev/null) || return
  address=$(cat "$state/tunnel.url" 2>/dev/null)
  ours "$old" || return
  pid=$old
  if is_address "$address"; then
    url=$address
    opened=$SECONDS
    note '' "Ochiq turgan tunnel davom ettiriladi: $url"
  else
    close_tunnel
  fi
}

open_tunnel() {
  local found='' host deadline
  close_tunnel
  tries=$((tries + 1))
  note '' "Yangi tunnel ochilmoqda…"
  : >"$log"
  "$cloudflared" tunnel --url "$server" --no-autoupdate >>"$log" 2>&1 </dev/null 9>&- &
  pid=$!
  own_log=1
  printf '%s\n' "$pid" >"$state/tunnel.pid"

  deadline=$((SECONDS + 60))
  while ((SECONDS < deadline)) && kill -0 "$pid" 2>/dev/null; do
    if grep -q 'Registered tunnel connection' "$log"; then
      found=$(grep -oE 'https://[a-z0-9]+(-[a-z0-9]+)+\.trycloudflare\.com' "$log" | head -n 1)
      break
    fi
    nap 1
  done
  if ! is_address "$found"; then
    # Asked to slow down: straight to the longest pause.
    if grep -qE '429|Too Many Requests|1015' "$log"; then tries=$((tries + 10)); fi
    give_up "Tunnel ochilmadi ($log ga qarang)."
    return
  fi

  host=${found#https://}
  await_name "$host"
  deadline=$((SECONDS + answer_wait))
  until healthy "$found"; do
    if ((SECONDS >= deadline)) || ! ours "$pid"; then
      give_up "Yangi manzil javob bermadi: $found"
      return
    fi
    nap 5
  done

  url=$found
  opened=$SECONDS
  fails=0
  next_publish=0
  publish_tries=0
  rest_open
  printf '%s\n' "$url" >"$state/.tunnel.url" && mv "$state/.tunnel.url" "$state/tunnel.url"
  note "$url" "Tunnel ochildi: $url"
  publish
}

give_up() {
  close_tunnel
  rest_open
  note '' "$1 Keyingi urinish $((next_open - SECONDS)) soniyadan keyin."
}

# Twice as long after each tunnel that did not hold, up to a quarter of an hour.
rest_open() { next_open=$((SECONDS + $(pause "$tries" $((backoff * 30))))); }

# pause N MOST - backoff, doubled N-1 times, and no more than MOST.
pause() {
  local n=$1 seconds=$backoff
  while ((n > 1 && seconds < $2)); do
    seconds=$((seconds * 2))
    n=$((n - 1))
  done
  printf '%s' $((seconds < $2 ? seconds : $2))
}

# Waits until the name of a new tunnel exists. That takes up to a minute, and
# whoever asks before is told that there is no such name, which the resolver then
# goes on repeating for a good while after there is one. So until then nobody is
# asked but Cloudflare's own name servers, which remember no such answers.
await_name() {
  local deadline=$((SECONDS + dns_wait)) master
  if ! command -v dig >/dev/null; then
    nap "$dns_wait"
    return
  fi
  while ((SECONDS < deadline)); do
    master=$(dig +short +time=3 +tries=1 NS trycloudflare.com 9>&- 2>/dev/null | grep -m 1 -E '^[a-z0-9.-]+$')
    if [[ -n $master ]] &&
      dig +short +time=3 +tries=1 "@$master" A "$1" 9>&- 2>/dev/null | grep -qE '^[0-9.]+$'; then
      return
    fi
    nap 3
  done
}

# Tells the phones, until it has worked once for this address. They stay with the
# old one till then, so it is said out loud.
publish() {
  [[ $url != "$published" ]] && ((SECONDS >= next_publish)) || return 0
  "$here/publish.sh" "$url" 9>&- &
  if wait $!; then
    published=$url
    publish_tries=0
    return
  fi
  publish_tries=$((publish_tries + 1))
  next_publish=$((SECONDS + $(pause "$publish_tries" $((backoff * 10)))))
  note '' "DIQQAT: manzil e'lon qilinmadi, telefonlar yangi manzilni bilmaydi. Yana uriniladi: $((next_publish - SECONDS)) soniyadan keyin."
}

close_tunnel() {
  local i
  rm -f "$state/tunnel.url"
  # A child that was started a moment ago does not look like cloudflared yet.
  if [[ -n $pid ]] && { ours "$pid" || jobs -pr | grep -qx "$pid"; }; then
    kill "$pid" 2>/dev/null
    for ((i = 0; i < 50; i++)); do
      kill -0 "$pid" 2>/dev/null || break
      sleep 0.2 9>&-
    done
    kill -9 "$pid" 2>/dev/null
  fi
  rm -f "$state/tunnel.pid"
  pid=''
  url=''
  own_log=''
  fails=0
}

finish() {
  trap '' TERM INT HUP
  close_tunnel
  say "To'xtatildi, tunnel yopildi."
  local left
  left=$(jobs -pr)
  # shellcheck disable=SC2086  # one word for each process
  [[ -z $left ]] || kill $left 2>/dev/null
}

# cloudflared writes a line for every attempt while there is no internet.
trim_log() {
  if [[ -n $own_log && $(stat -c %s "$log" 2>/dev/null || echo 0) -gt 5000000 ]]; then : >"$log"; fi
}

# In the background, since bash hears a signal only between two commands.
nap() {
  sleep "$1" 9>&- &
  wait $!
}

# note KIND TEXT - said once for as long as the kind stays the same, and always
# without one.
note() {
  [[ -z $1 || $1 != "$noted" ]] || return 0
  noted=$1
  say "$2"
}

# Read whole before any of it runs: a `git pull` may replace the file meanwhile.
main "$@"
exit
