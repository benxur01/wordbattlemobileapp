#!/usr/bin/env bash
#
# Serverning hozirgi manzilini GitHub'dagi alohida shoxga (server.json) yozadi.
# Ilova manzilni o'sha yerdan o'qiydi. Odatda uni watch.sh chaqiradi.
#
#   tool/tunnel/publish.sh https://<so'zlar>.trycloudflare.com
#
# The branch holds server.json and a line of README and nothing else: no
# workflow is on it, so no CI runs for it, and main is never touched. Each change
# is an ordinary commit on top of the last one, and nothing is ever forced. A
# push that would overwrite somebody is then refused by GitHub instead of done,
# and the script needs no right to rewrite anything; the price is a commit of two
# hundred bytes each time the tunnel is opened again.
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
  is_address "$1" || fail "bu tunnel manzili emas, e'lon qilinmaydi: $1"
  local address=$1 state repo branch
  state=$(setting TUNNEL_STATE "$HOME/.local/state/wordbattle-tunnel")
  repo=$(setting TUNNEL_REPO)
  branch=$(setting TUNNEL_BRANCH server-address)
  [[ -n $repo ]] || fail "TUNNEL_REPO berilmagan (repo manzili)"
  # A password in the address would be in the list of processes and in a file.
  [[ ! $repo =~ ^https?://[^/]*@ ]] || fail "TUNNEL_REPO ichida login yoki token bo'lmasin — git o'zi saqlaganini ishlatadi"
  git check-ref-format "refs/heads/$branch" || fail "TUNNEL_BRANCH noto'g'ri: $branch"
  [[ $branch != main && $branch != master ]] || fail "TUNNEL_BRANCH alohida shox bo'lsin, $branch emas"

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

  local json readme tree commit
  json=$(printf '{"api": "%s"}\n' "$address" | in_clone hash-object -w --stdin)
  readme=$(printf '%s\n' "Word Battle ilovasi serverning hozirgi manzilini shu shoxdagi server.json dan o'qiydi (tool/tunnel, main shoxida)." |
    in_clone hash-object -w --stdin)
  tree=$(printf '100644 blob %s\tREADME.md\n100644 blob %s\tserver.json\n' "$readme" "$json" | in_clone mktree)
  if [[ -n $parent && $(in_clone rev-parse "$parent^{tree}") == "$tree" ]]; then
    say "Manzil o'zgarmagan, e'lon qilingan: $address"
    return
  fi
  commit=$(in_clone commit-tree ${parent:+-p "$parent"} -m "Server manzili: ${address#https://}" "$tree")
  remote push --quiet "$repo" "$commit:refs/heads/$branch" || unreachable
  say "Manzil e'lon qilindi: $address"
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
