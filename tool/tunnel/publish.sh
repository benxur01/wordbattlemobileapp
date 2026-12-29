#!/usr/bin/env bash
#
# Serverning hozirgi manzilini GitHub'dagi alohida shoxga (server.json) yozadi.
# Ilova manzilni o'sha yerdan o'qiydi. Odatda uni watch.sh chaqiradi.
#
#   tool/tunnel/publish.sh https://<so'zlar>.trycloudflare.com
#   tool/tunnel/publish.sh https://<nom>.onrender.com      # bir marta, qo'lda
#
# The branch holds server.json and a line of README and nothing else: no
# workflow is on it, so no CI runs for it, and main is never touched. Each change
# is an ordinary commit on top of the last one, and nothing is ever forced. A
# push that would overwrite somebody is then refused by GitHub instead of done,
# and the script needs no right to rewrite anything; the price is a commit of two
# hundred bytes each time the tunnel is opened again.
#
# Whoever can write to the repository could name a server of their own there and
# be sent the players' passwords. So the address is signed with a key that only
# this computer has, and the app follows no other:
#
#   {"api": "<address>", "t": <unix time>, "sig": "<base64>"}
#
# sig is RSA PKCS#1 v1.5 with SHA-256 over "wb-address-v1\n<address>\n<t>\n". The
# app refuses a t older than the last it has seen, or an old file put back would
# do as well; so t grows with every publication, whatever the clock says. Copies
# of the app from before the signature read "api" and pass over the rest.
#
# The commits are put together in a small bare clone in the state folder, with no
# working tree and no index: there is nothing for an interrupted run to leave
# half done, and the repository this script lies in is not involved.
#
# git signs in with whatever credentials it is set up with on this computer.

set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
# shellcheck source=lib.sh
source "$here/lib.sh"

main() {
  [[ $# -eq 1 ]] || fail "bitta argument kutilgan edi — server manzili"
  is_address "$1" || is_lasting_address "$1" || fail "bu tunnel yoki Render manzili emas, e'lon qilinmaydi: $1"
  local address=$1 state repo branch
  state=$(setting TUNNEL_STATE "$HOME/.local/state/wordbattle-tunnel")
  repo=$(setting TUNNEL_REPO)
  branch=$(setting TUNNEL_BRANCH server-address)
  [[ -n $repo ]] || fail "TUNNEL_REPO berilmagan (repo manzili)"
  # A password in the address would be in the list of processes and in a file.
  [[ ! $repo =~ ^https?://[^/]*@ ]] || fail "TUNNEL_REPO ichida login yoki token bo'lmasin — git o'zi saqlaganini ishlatadi"
  git check-ref-format "refs/heads/$branch" || fail "TUNNEL_BRANCH noto'g'ri: $branch"
  [[ $branch != main && $branch != master ]] || fail "TUNNEL_BRANCH alohida shox bo'lsin, $branch emas"
  local key
  key=$(signing_key) || exit

  # Nobody is there to answer a question about a password.
  export GIT_TERMINAL_PROMPT=0 GIT_ASKPASS=false SSH_ASKPASS=false
  export GIT_SSH_COMMAND=${GIT_SSH_COMMAND:-ssh -o BatchMode=yes}
  # Not the owner's own name and email: the branch is public.
  export GIT_AUTHOR_NAME='Word Battle tunnel' GIT_AUTHOR_EMAIL=tunnel@wordbattle.invalid
  export GIT_COMMITTER_NAME=$GIT_AUTHOR_NAME GIT_COMMITTER_EMAIL=$GIT_AUTHOR_EMAIL
  # Started from a git hook or alias these would point git somewhere else.
  unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

  clone=$state/address-repo.git
  mkdir -p "$state"
  [[ -f $clone/HEAD ]] || git init --quiet --bare "$clone"

  local parent='' status=0
  remote ls-remote --exit-code "$repo" "refs/heads/$branch" >/dev/null || status=$?
  case $status in
    0)
      remote fetch --quiet --no-tags --depth 1 "$repo" "refs/heads/$branch" || unreachable
      parent=$(in_clone rev-parse FETCH_HEAD)
      # Somebody's work rather than ours. It would not be lost, but the branch
      # would no longer hold it.
      [[ -z $(in_clone ls-tree --name-only "$parent" | grep -vxE 'README\.md|server\.json') ]] ||
        fail "$branch shoxida boshqa fayllar bor — bu manzil shoxi emas"
      ;;
    2) ;; # there is no such branch yet
    *) unreachable ;;
  esac

  local said json readme tree commit
  if [[ -n $key ]]; then
    said=$(signed "$address" "$parent") || exit
  else
    say "DIQQAT: manzil imzosiz (TUNNEL_UNSIGNED=1). Imzoni tekshiradigan ilova uni qabul qilmaydi." >&2
    said="{\"api\": \"$address\"}"
  fi
  json=$(printf '%s\n' "$said" | in_clone hash-object -w --stdin)
  readme=$(printf '%s\n' "Word Battle ilovasi serverning hozirgi manzilini shu shoxdagi server.json dan o'qiydi (tool/tunnel, main shoxida)." |
    in_clone hash-object -w --stdin)
  tree=$(printf '100644 blob %s\tREADME.md\n100644 blob %s\tserver.json\n' "$readme" "$json" | in_clone mktree)
  if [[ -n $parent && $(in_clone rev-parse "$parent^{tree}") == "$tree" ]]; then
    say "Manzil o'zgarmagan, e'lon qilingan: $address"
    return
  fi
  commit=$(in_clone commit-tree ${parent:+-p "$parent"} -m "Server manzili: ${address#https://}" "$tree")
  # Before the push, which may be done and not known to be: a time that was given
  # out is never given out again.
  if [[ $said =~ $signed_form ]]; then printf '%s\n' "${BASH_REMATCH[2]}" >"$state/address.t"; fi
  remote push --quiet "$repo" "$commit:refs/heads/$branch" || unreachable
  say "Manzil e'lon qilindi: $address"
}

# The key to sign with, or nothing where the owner has said in so many words that
# there is none yet. One that is there is always used: a signed file is as good
# to an old copy of the app.
signing_key() {
  local given path size
  given=$(setting TUNNEL_ADDRESS_KEY)
  path=${given:-$HOME/wordbattle-keys/address-key.pem}
  if [[ ! -e $path && -z $given && $(setting TUNNEL_UNSIGNED) == 1 ]]; then return; fi
  [[ -f $path ]] || fail "imzo kaliti yo'q: $path
Manzil imzosiz e'lon qilinmaydi. Kalitni bir marta yarating: $here/make_address_key.sh
Kalit boshqa joyda bo'lsa, yo'lini TUNNEL_ADDRESS_KEY ga yozing (~/.config/wordbattle-tunnel.env)."
  [[ -r $path ]] || fail "imzo kalitini o'qib bo'lmadi: $path"
  [[ -z $(find -L "$path" -prune -perm /077) ]] || fail "imzo kaliti boshqalarga ochiq. Avval: chmod 600 '$path'"
  command -v openssl >/dev/null || fail "openssl o'rnatilmagan"
  # An empty password is given so that a key that has one is refused, not asked for.
  size=$(openssl rsa -in "$path" -passin pass: -noout -modulus 2>/dev/null) || fail "bu parolsiz RSA kaliti emas: $path"
  [[ $size =~ ^Modulus=[89A-F][0-9A-F]{767}$ ]] || fail "imzo kaliti 3072 bitli emas: $path"
  printf '%s' "$path"
}

readonly signed_form='^\{"api": "([^"]*)", "t": ([1-9][0-9]{0,11}), "sig": "([A-Za-z0-9+/]{512})"\}$'

# What is signed for address $1 and time $2.
statement() { printf 'wb-address-v1\n%s\n%s\n' "$1" "$2"; }

# Whether signature $3 is this key's own, over address $1 and time $2.
own_signature() {
  statement "$1" "$2" | openssl dgst -sha256 -verify <(openssl pkey -in "$key" -passin pass: -pubout) \
    -signature <(openssl base64 -d -A <<<"$3") >/dev/null 2>&1
}

# signed ADDRESS PARENT - what server.json is to say. That is what it says in
# commit PARENT already, if that is this address, well signed and not something
# older put back. The time in it counts for nothing unless the signature holds:
# anybody could have written it.
signed() {
  local last=0 old='' t sig
  if [[ $(cat "$state/address.t" 2>/dev/null) =~ ^[1-9][0-9]{0,11}$ ]]; then last=${BASH_REMATCH[0]}; fi
  if [[ -n $2 ]]; then old=$(in_clone show "$2:server.json" 2>/dev/null) || old=''; fi
  if [[ $old =~ $signed_form ]]; then
    local api=${BASH_REMATCH[1]} at=${BASH_REMATCH[2]} by=${BASH_REMATCH[3]}
    if ((at >= last)) && { is_address "$api" || is_lasting_address "$api"; } && own_signature "$api" "$at" "$by"; then
      if [[ $api == "$1" ]]; then
        printf '%s' "$old"
        return
      fi
      last=$at
    fi
  fi
  t=$(date +%s)
  ((t > last)) || t=$((last + 1))
  sig=$(statement "$1" "$t" | openssl dgst -sha256 -sign "$key" -passin pass: | openssl base64 -A) ||
    fail "manzilni imzolab bo'lmadi"
  said="{\"api\": \"$1\", \"t\": $t, \"sig\": \"$sig\"}"
  [[ $said =~ $signed_form ]] || fail "manzilni imzolab bo'lmadi"
  printf '%s' "$said"
}

in_clone() { git --git-dir="$clone" "$@"; }

# A connection that hangs must not hold the watcher.
remote() { timeout 60 git --git-dir="$clone" "$@"; }

unreachable() {
  say "GitHub'ga yozib bo'lmadi (yuqoridagi xatoga qarang)." >&2
  exit 1
}

main "$@"
exit
