# shellcheck shell=bash
# What watch.sh and publish.sh share. Sourced, never run.

say() { printf '%s\n' "$*"; }

# 2 is for what trying again will not mend; the unit file goes by it.
fail() {
  printf 'Xato: %s\n' "$*" >&2
  exit 2
}

# setting NAME [DEFAULT] - one value, from the environment or else from the
# settings file. The file is read and never run.
setting() {
  local value=${!1-}
  if [[ -z $value ]]; then
    value=$(sed -n "s/^$1=//p" "${TUNNEL_CONFIG:-$HOME/.config/wordbattle-tunnel.env}" 2>/dev/null | tail -n 1)
  fi
  if [[ $value == '~/'* ]]; then value=$HOME/${value:2}; fi
  printf '%s' "${value:-${2-}}"
}

# The two kinds of address that are ever published: a tunnel's, and the lasting
# one of the hosting (backend/deploy/render), which is given by hand. The app
# holds the file to the same rule, so anything else would be ignored there anyway.
is_lasting_address() { [[ $1 =~ ^https://[a-z0-9]+(-[a-z0-9]+)*\.onrender\.com$ ]]; }
is_address() { [[ $1 =~ ^https://[a-z0-9]+(-[a-z0-9]+)+\.trycloudflare\.com$ ]]; }

export LC_ALL=C
umask 077
