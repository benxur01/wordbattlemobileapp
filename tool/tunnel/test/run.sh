#!/usr/bin/env bash
#
# Tests of watch.sh, publish.sh and make_address_key.sh. They need no internet: cloudflared, curl and
# dig are the stand-ins of stubs/, and GitHub is a bare repository in a temporary
# folder.
#
#   tool/tunnel/test/run.sh
#
# `flutter test` runs them too, from test/tunnel_scripts_test.dart.

set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
tunnel=$(dirname "$here")
work=$(mktemp -d)
export STUB PATH=$here/stubs:$PATH HOME=$work/home
# Nothing of the computer's own git settings or of the caller's repository.
export GIT_CONFIG_NOSYSTEM=1
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE XDG_CONFIG_HOME ${!TUNNEL_@}
failed=0
watcher=''

cleanup() {
  [[ -z $watcher ]] || kill "$watcher" 2>/dev/null
  wait
  cat "$work"/*/stub/started 2>/dev/null | while read -r left; do
    if grep -qs "$here/stubs/cloudflared" "/proc/$left/cmdline"; then kill "$left"; fi
  done
  rm -rf "$work"
}
trap cleanup EXIT

# part NAME - a clean slate: a world where everything is up.
part() {
  [[ -z $watcher ]] || stop
  printf '\n%s\n' "$1"
  world=$(mktemp -d "$work/XXXXXX")
  STUB=$world/stub
  mkdir -p "$STUB/up" "$HOME"
  echo ok >"$STUB/cloudflared"
  printf 401 >"$STUB/dev"
  touch "$STUB/started" "$STUB/asked" "$STUB/named"
  up 127.0.0.1:8080 www.cloudflare.com stub-tunnel-{1..9}.trycloudflare.com
  git init --quiet --bare -b main "$world/origin.git"
  git --git-dir="$world/origin.git" config core.logAllRefUpdates true
  export TUNNEL_CONFIG=$world/none TUNNEL_STATE=$world/state TUNNEL_REPO=$world/origin.git
  export TUNNEL_CLOUDFLARED=$here/stubs/cloudflared
  export TUNNEL_ADDRESS_KEY=$keys/address-key.pem
  unset TUNNEL_UNSIGNED
  export TUNNEL_EVERY=0.2 TUNNEL_BACKOFF=1 TUNNEL_DNS_WAIT=20 TUNNEL_ANSWER_WAIT=5
}

up() { local host; for host in "$@"; do touch "$STUB/up/$host"; done; }
down() { local host; for host in "$@"; do rm -f "$STUB/up/$host"; done; }

check() {
  if "${@:2}"; then
    printf '  ok   %s\n' "$1"
  else
    printf '  FAIL %s\n' "$1"
    failed=1
    [[ ! -e $world/out ]] || sed 's/^/       | /' "$world/out"
  fi
}
not() { ! "$@"; }

# soon COMMAND... - true once the command is, given a while.
soon() {
  local i
  for ((i = 0; i < 150; i++)); do
    "$@" && return
    sleep 0.1
  done
  return 1
}

start() {
  "$tunnel/watch.sh" >"$world/out" 2>&1 &
  watcher=$!
}
stop() {
  kill "$watcher" 2>/dev/null
  wait "$watcher"
  stopped=$?
  watcher=''
}

publish() { "$tunnel/publish.sh" "$@" >"$world/out" 2>&1; }
origin() { git --git-dir="$world/origin.git" "$@" 2>/dev/null; }
published() { signed_by "$keys/address-key.pem" "https://stub-tunnel-$1.trycloudflare.com"; }
published_unsigned() { [[ $(origin show server-address:server.json) == "{\"api\": \"https://stub-tunnel-$1.trycloudflare.com\"}" ]]; }
field() { origin show server-address:server.json | sed -nE "s/^\\{\"api\": \"([^\"]*)\", \"t\": ([0-9]+), \"sig\": \"([^\"]*)\"\\}\$/\\$1/p"; }
# signed_by KEY ADDRESS - what is published is that address, and KEY's word for it.
signed_by() {
  [[ $(field 1) == "$2" ]] || return
  field 3 | openssl base64 -d -A >"$world/sig"
  openssl pkey -in "$1" -pubout -out "$world/pub" &&
    printf 'wb-address-v1\n%s\n%s\n' "$2" "$(field 2)" |
    openssl dgst -sha256 -verify "$world/pub" -signature "$world/sig" >/dev/null 2>&1
}
# put_file TEXT - server.json as somebody else who can write to the repository
# would leave it.
put_file() {
  local parent readme blob tree
  parent=$(origin rev-parse server-address)
  readme=$(origin rev-parse server-address:README.md)
  blob=$(printf '%s\n' "$1" | origin hash-object -w --stdin)
  tree=$(printf '100644 blob %s\tREADME.md\n100644 blob %s\tserver.json\n' "$readme" "$blob" | origin mktree)
  origin update-ref refs/heads/server-address "$(GIT_AUTHOR_NAME=a GIT_AUTHOR_EMAIL=a@b GIT_COMMITTER_NAME=a GIT_COMMITTER_EMAIL=a@b \
    git --git-dir="$world/origin.git" commit-tree -p "$parent" -m x "$tree")"
}
at() { [[ $(cat "$TUNNEL_STATE/tunnel.url" 2>/dev/null) == "https://stub-tunnel-$1.trycloudflare.com" ]]; }
started() { [[ $(wc -l <"$STUB/started") -eq $1 ]]; }
said() { grep -q "$1" "$world/out"; }
commits() { [[ $(origin rev-list --count server-address) == "$1" ]]; }
alive() { grep -qs cloudflared "/proc/$1/cmdline"; }
last_started() { tail -n 1 "$STUB/started"; }
# checks N - the watcher goes round N more times.
checks() {
  local before
  before=$(grep -c '127.0.0.1:8080/actuator' "$STUB/asked")
  soon eval "[[ \$(grep -c '127.0.0.1:8080/actuator' '$STUB/asked') -ge $((before + $1)) ]]"
}
# foreign_branch NAME - somebody's own branch in the repository.
foreign_branch() {
  local blob tree
  blob=$(echo code | origin hash-object -w --stdin)
  tree=$(printf '100644 blob %s\tmain.dart\n' "$blob" | origin mktree)
  origin update-ref "refs/heads/$1" "$(GIT_AUTHOR_NAME=a GIT_AUTHOR_EMAIL=a@b GIT_COMMITTER_NAME=a GIT_COMMITTER_EMAIL=a@b \
    git --git-dir="$world/origin.git" commit-tree -m code "$tree")"
}

readonly ONE=https://stub-tunnel-1.trycloudflare.com TWO=https://stub-tunnel-2.trycloudflare.com
readonly keys=$work/keys

part "make_address_key.sh"
make_key() { "$tunnel/make_address_key.sh" "$@" >"$world/out" 2>&1; }
check "makes a key" make_key "$keys/address-key.pem"
check "for the owner alone" [ "$(stat -c %a "$keys" "$keys/address-key.pem" | tr '\n' ' ')" = '700 600 ' ]
modulus=$(openssl rsa -in "$keys/address-key.pem" -noout -modulus)
check "of 3072 bits" [ ${#modulus} = $((8 + 768)) ]
check "whose public half is beside it" [ "Modulus=$(cat "$keys/address-key.pub")" = "$modulus" ]
check "and is shown" said "^${modulus#Modulus=}\$"
check "with nothing left over" [ "$(ls -A "$keys" | tr '\n' ' ')" = 'address-key.pem address-key.pub ' ]
before=$(cat "$keys"/*)
check "never over one that is there" not make_key "$keys/address-key.pem"
mv "$keys/address-key.pem" "$world/away.pem"
check "nor over its public half" not make_key "$keys/address-key.pem"
mv "$world/away.pem" "$keys/address-key.pem"
check "which are as they were" [ "$(cat "$keys"/*)" = "$before" ]
check "not in the repository" not make_key "$tunnel/address-key.pem"
ln -s "$tunnel" "$world/elsewhere"
check "nor there by another way" not make_key "$world/elsewhere/new/address-key.pem"
check "and nothing came of it" eval '[[ ! -e $tunnel/new && ! -e $tunnel/address-key.pem ]]'
mkdir -m 755 "$world/open"
check "not in a folder open to others" not make_key "$world/open/address-key.pem"
check "a spare one beside it" make_key "$keys/address-key-spare.pem"
check "is another" not cmp -s "$keys/address-key.pub" "$keys/address-key-spare.pub"

part "publish.sh"
foreign_branch main
main_before=$(origin rev-parse main)
check "the first address makes the branch" publish "$ONE"
check "with the address in server.json" published 1
check "and only README.md beside it" [ "$(origin ls-tree --name-only server-address | tr '\n' ' ')" = 'README.md server.json ' ]
check "on a history of its own" commits 1
check "the owner is not named in it" [ "$(origin log -1 --format='%an %ae %cn %ce' server-address)" = \
  'Word Battle tunnel tunnel@wordbattle.invalid Word Battle tunnel tunnel@wordbattle.invalid' ]
check "the same address again is fine" publish "$ONE"
check "and is no commit" commits 1
check "another address" publish "$TWO"
check "is one more, on top" commits 2
check "and is what is read" published 2
rm -rf "$TUNNEL_STATE"
check "a lost clone is made again" publish "$ONE"
check "and goes on from what is there" commits 3
check "main is where it was" [ "$(origin rev-parse main)" = "$main_before" ]

part "publish.sh signs"
check "an address" publish "$ONE"
check "so that openssl says it holds" signed_by "$keys/address-key.pem" "$ONE"
check "and not for another key" not signed_by "$keys/address-key-spare.pem" "$ONE"
check "with the time it is" [ $(($(date +%s) - $(field 2))) -le 5 ]
first=$(field 2) first_file=$(origin show server-address:server.json)
publish "$TWO"
second=$(field 2)
check "the next with a later one, in the same second too" [ "$second" -gt "$first" ]
put_file "$first_file"
check "an old file put back" publish "$ONE"
check "is not taken for ours" [ "$(field 2)" -gt "$second" ]
third=$(field 2)
put_file "{\"api\": \"$ONE\", \"t\": 99999999999, \"sig\": \"$(field 3)\"}"
publish "$ONE"
check "nor is a time somebody else has written" [ "$(field 2)" -lt 9999999999 ]
check "and it is later still" [ "$(field 2)" -gt "$third" ]
put_file "{\"api\": \"$ONE\"}"
check "one with the signature taken off" publish "$ONE"
check "is signed again" published 1
date=$(field 2)
rm -rf "$TUNNEL_STATE"
printf '#!/bin/sh\necho 1000000000\n' >"$world/date" && chmod +x "$world/date"
check "a clock that has gone back" env PATH="$world:$PATH" "$tunnel/publish.sh" "$TWO" >/dev/null
check "does not take the time with it" [ "$(field 2)" -gt "$date" ]
check "and that is signed as well" published 2
export TUNNEL_ADDRESS_KEY=$keys/address-key-spare.pem
check "the spare key" publish "$TWO"
check "signs the same address anew" signed_by "$keys/address-key-spare.pem" "$TWO"

part "publish.sh and no key"
unset TUNNEL_ADDRESS_KEY
check "publishes nothing" not publish "$ONE"
check "and says what to do" said make_address_key.sh
export TUNNEL_UNSIGNED=yes
check "nor for a word that is not 1" not publish "$ONE"
export TUNNEL_UNSIGNED=1 TUNNEL_ADDRESS_KEY=$world/none.pem
check "nor when a key is named and is not there" not publish "$ONE"
check "nothing came of any of them" [ -z "$(origin for-each-ref)" ]
unset TUNNEL_ADDRESS_KEY
check "told to go without, it does" publish "$ONE"
check "as it always did" published_unsigned 1
check "and says so" said imzosiz
publish "$ONE"
check "without a commit each time" commits 1
mkdir -p "$HOME/wordbattle-keys" && cp "$keys/address-key.pem" "$HOME/wordbattle-keys/"
check "once there is a key" publish "$ONE"
check "it is used, whatever was said" published 1
rm -rf "$HOME/wordbattle-keys"
unset TUNNEL_UNSIGNED
cp "$keys/address-key.pem" "$world/open.pem" && chmod 640 "$world/open.pem"
check "one that others can read is refused" not env TUNNEL_ADDRESS_KEY="$world/open.pem" "$tunnel/publish.sh" "$TWO" 2>/dev/null
openssl genrsa -out "$world/short.pem" 2048 2>/dev/null
check "so is a short one" not env TUNNEL_ADDRESS_KEY="$world/short.pem" "$tunnel/publish.sh" "$TWO" 2>/dev/null
openssl pkey -in "$keys/address-key.pem" -aes256 -passout pass:secret -out "$world/locked.pem"
check "and one with a password" not env TUNNEL_ADDRESS_KEY="$world/locked.pem" "$tunnel/publish.sh" "$TWO" 2>/dev/null
check "the address is where it was" published 1

part "publish.sh gives out the lasting address of a hosting, by hand"
readonly LASTING=https://wordbattle-x1y2.onrender.com
publish "$ONE"
check "over a tunnel's" publish "$LASTING"
check "signed" signed_by "$keys/address-key.pem" "$LASTING"
check "once more is nothing new" publish "$LASTING"
check "so there are two commits" commits 2
check "and back, should it come to that" publish "$TWO"
check "to a tunnel" published 2

part "publish.sh refuses"
for address in http://a-b.trycloudflare.com https://evil.com https://eviltrycloudflare.com https://trycloudflare.com \
  https://a-b.trycloudflare.com.evil.com https://u@a-b.trycloudflare.com https://a-b.trycloudflare.com:443 \
  http://a.onrender.com https://onrender.com https://evilonrender.com https://a.onrender.com.evil.com \
  https://a.b.onrender.com https://a.onrender.com/x https://a.onrender.com:443 https://u@a.onrender.com \
  https://a-b.trycloudflare.com/x 'https://a-b.trycloudflare.com"}' $'https://a-b.trycloudflare.com\n' ''; do
  check "address '$address'" not publish "$address"
done
check "no address at all" not publish
check "nothing came of any of them" [ -z "$(origin for-each-ref)" ]
foreign_branch work
check "a branch with something else on it" not env TUNNEL_BRANCH=work "$tunnel/publish.sh" "$ONE" 2>/dev/null
check "main" not env TUNNEL_BRANCH=main "$tunnel/publish.sh" "$ONE" 2>/dev/null
check "a token in the address of the repository" \
  not env TUNNEL_REPO=https://user:secret@example.invalid/r.git "$tunnel/publish.sh" "$ONE" 2>/dev/null
check "a repository that is not there" not env TUNNEL_REPO="$world/nowhere.git" "$tunnel/publish.sh" "$ONE" 2>/dev/null

part "watch.sh opens a tunnel and publishes it"
rm "$STUB/named"
start
check "cloudflared is started" soon started 1
check "and its name looked for" soon grep -qs 'A stub-tunnel-1.trycloudflare.com' "$STUB/dug"
sleep 0.5
check "nobody asks for the address before it has a name" not grep -q stub-tunnel "$STUB/asked"
check "nor is it given out" not test -e "$TUNNEL_STATE/tunnel.url"
touch "$STUB/named"
check "then it is in tunnel.url" soon at 1
check "and published" soon published 1
checks 5
check "one tunnel, one commit" eval 'started 1 && commits 1'
check "a second watcher is refused" not "$tunnel/watch.sh" 2>/dev/null
check "and has spoiled nothing" eval 'at 1 && alive "$(last_started)"'
child=$(last_started)
stop
check "SIGTERM ends it well" [ "$stopped" = 0 ]
check "with the tunnel closed" not alive "$child"
check "and no address left behind" not test -e "$TUNNEL_STATE/tunnel.url"

part "watch.sh leaves the tunnel alone"
start
soon published 1
down 127.0.0.1:8080 stub-tunnel-1.trycloudflare.com
check "while the server is down, and says so" soon said 'Server (http://127.0.0.1:8080) javob bermayapti'
checks 6
check "however long that takes" eval 'started 1 && at 1'
down www.cloudflare.com
up 127.0.0.1:8080
check "without internet" soon said "Internet yo'q"
checks 6
check "however long that takes too" eval 'started 1 && at 1'
up www.cloudflare.com stub-tunnel-1.trycloudflare.com
checks 3
check "and goes on with it afterwards" eval 'started 1 && at 1'

part "watch.sh opens another"
start
soon published 1
sleep 1
down stub-tunnel-1.trycloudflare.com
first=$(last_started)
check "when the address stops answering" soon published 2
check "after three times" said '(3/3)'
check "with the old one closed" not alive "$first"
check "and tunnel.url follows" at 2
kill "$(last_started)"
check "when cloudflared is gone" soon published 3
echo 'ERR Unauthorized: Tunnel not found' >>"$TUNNEL_STATE/tunnel.log"
check "when Cloudflare has forgotten the tunnel" soon published 4
check "one at a time" started 4

part "watch.sh does not hurry"
echo refused >"$STUB/cloudflared"
export TUNNEL_BACKOFF=30
start
check "a refused tunnel is given up" soon said 'Tunnel ochilmadi'
checks 10
check "and not tried again at once" started 1
stop
echo ok >"$STUB/cloudflared"
export TUNNEL_BACKOFF=1
down stub-tunnel-{1..9}.trycloudflare.com
export TUNNEL_ANSWER_WAIT=0
start
sleep 6
check "tunnels that never answer come ever more seldom" [ "$(wc -l <"$STUB/started")" -le 4 ]
check "and are not published" [ -z "$(origin for-each-ref)" ]

part "watch.sh and a push that fails"
mv "$world/origin.git" "$world/away.git"
start
check "it is said" soon said 'DIQQAT'
check "the tunnel is open all the same" at 1
mv "$world/away.git" "$world/origin.git"
check "and it is tried again" soon published 1
check "over the same tunnel" started 1

part "watch.sh and a key that is not there yet"
export TUNNEL_ADDRESS_KEY=$world/later.pem
start
check "it is said" soon said 'DIQQAT'
check "with what to do" said make_address_key.sh
check "the tunnel is open all the same" at 1
cp "$keys/address-key.pem" "$world/later.pem"
check "and once there is one the address goes out" soon published 1
check "over the same tunnel" started 1

part "watch.sh takes over"
mkdir -p "$TUNNEL_STATE"
"$here/stubs/cloudflared" tunnel --url http://127.0.0.1:8080 --no-autoupdate 2>/dev/null &
echo $! >"$TUNNEL_STATE/tunnel.pid"
echo "$ONE" >"$TUNNEL_STATE/tunnel.url"
soon started 1
start
check "a tunnel that is open already" soon published 1
checks 3
check "without opening another" started 1
stop
sleep 60 &
stranger=$!
echo "$stranger" >"$TUNNEL_STATE/tunnel.pid"
echo "$ONE" >"$TUNNEL_STATE/tunnel.url"
start
check "but not a program that only has its number" soon at 2
check "which lives on" kill -0 "$stranger"
kill "$stranger"

part "watch.sh and a server anybody can sign in to"
printf 200 >"$STUB/dev"
start
check "is not opened to the internet" soon said DEV_LOGIN_ENABLED
checks 3
check "at all" started 0
printf 401 >"$STUB/dev"
check "until that is closed" soon published 1

part "watch.sh reads its settings"
mkdir -p "$HOME/kept-key" && cp "$keys/address-key.pem" "$HOME/kept-key/"
printf 'TUNNEL_REPO=%s\nTUNNEL_STATE=~/kept\nTUNNEL_ADDRESS_KEY=~/kept-key/address-key.pem\n' "$TUNNEL_REPO" >"$world/settings"
unset TUNNEL_REPO TUNNEL_STATE TUNNEL_ADDRESS_KEY
check "none is refused" not "$tunnel/watch.sh" 2>/dev/null
export TUNNEL_CONFIG=$world/settings
start
check "from the file" soon published 1
check "with ~ for the home folder" test -s "$HOME/kept/tunnel.url"
stop

echo
if [[ $failed -ne 0 ]]; then
  echo "FAILED"
  exit 1
fi
echo "all well"
