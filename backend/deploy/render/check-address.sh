#!/usr/bin/env bash
#
# Render ortidagi server o'yinchining manzilini to'g'ri taniydimi? Bir marta,
# server birinchi ishga tushgandan keyin, o'yinchilar kelishidan oldin:
#
#   ./check-address.sh https://<nom>.onrender.com
#
# Telefon kerak: ikkinchi qismida kompyuter uning mobil internetiga ulanadi.
#
# What it finds out, since Render does not write down how it passes an address on:
#
#   a  whether a caller can have a new allowance by writing an address of his own
#      into a header. He could then guess passwords without end.
#   b  whether two callers from two places have an allowance each. If not, one
#      player who mistypes a password keeps everybody out.
#
# It is found out from outside, by what the server does anyway: a sign-in with
# nothing in it is refused as such (400) for as long as there is an allowance for
# the address, and with 429 when there is none. Twenty at once and then ten a
# minute, see AUTH_ATTEMPTS_PER_MINUTE. So there is nothing to be opened on the
# server for this, no account is touched, and nothing of anybody's is sent: the
# addresses in the headers are from the ranges set aside for examples. Neither
# this nor the server writes down a real one.
#
# How to read it: QOLLANMA.md, «Manzil tekshiruvi».

set -euo pipefail

say() { printf '%s\n' "$*"; }
fail() {
  printf 'Xato: %s\n' "$*" >&2
  exit 2
}

[[ $# -eq 1 && $1 =~ ^(https://[a-z0-9.-]+|http://127\.0\.0\.1:[0-9]+)/?$ ]] ||
  fail "server manzilini bering: ./check-address.sh https://<nom>.onrender.com"
readonly server=${1%/}
command -v curl >/dev/null || fail "curl o'rnatilmagan"
readonly BURST=${AUTH_ATTEMPT_BURST:-20} PER_MINUTE=${AUTH_ATTEMPTS_PER_MINUTE:-10}

# attempt [HEADER] - one empty sign-in: `yes` if it was let through as far as the
# sign-in itself, `no` if the allowance was gone, and otherwise the status of
# whoever else answered.
attempt() {
  local answer
  answer=$(curl -s -m 30 -w '\n%{http_code}' -X POST -H 'Content-Type: application/json' ${1:+-H "$1"} \
    -d '{}' "$server/api/auth/login") || { echo "ulanmadi"; return; }
  case $answer in
    *too_many_attempts*429) echo no ;;
    *'"code"'*400) echo yes ;;
    *) echo "${answer##*$'\n'}" ;;
  esac
}

# drain - uses the allowance up, and counts what there was in $passed. Not more
# than there can be for one address: past that the server takes this computer for
# several.
drain() {
  local got began=$SECONDS refused=0
  passed=0
  while :; do
    got=$(attempt)
    case $got in
      # Three in a row: one may be another address's, that was used up before.
      no) if ((++refused == 3)); then return 0; fi ;;
      yes) passed=$((passed + 1)) refused=0 ;;
      *) fail "server kutilgandek javob bermadi ($got). Keyinroq qayta urinib ko'ring." ;;
    esac
    ((passed <= BURST + 5 + (SECONDS - began) * PER_MINUTE / 60)) || return 1
  done
}

made_up() { printf '%s.%s' "$1" $((RANDOM % 250 + 1)); }

say "Server uyg'otilyapti (bir necha daqiqagacha)…"
for ((i = 0; ; i++)); do
  [[ $(curl -s -m 30 -o /dev/null -w '%{http_code}' "$server/actuator/health/readiness" || true) != 200 ]] || break
  ((i < 60)) || fail "server javob bermayapti"
  sleep 8
done

say "1-qism: bitta joydan…"
if ! drain; then
  say
  say "NATIJA b: YOMON (bitta kompyuter har safar boshqa manzilda ko'rinyapti: $passed urinish o'tdi)"
  say "Server o'yinchining emas, oradagi proxy'larning manzilini ko'ryapti."
  exit 1
fi
say "  $passed urinishdan keyin to'xtatdi."

bad=''
while IFS='|' read -r name shape; do
  # Again before each, since the allowance grows back by one every few seconds.
  drain || true
  through=0
  others=''
  for i in 1 2 3 4; do
    got=$(attempt "$name: $(eval "printf '%s' \"$shape\"")")
    case $got in
      yes) through=$((through + 1)) ;;
      no) ;;
      *) others=$got ;;
    esac
  done
  if ((through >= 2)); then
    [[ $bad == *" $name"* ]] || bad+=" $name"
    say "  $name: o'ylab topilgan manzil bilan $through/4 o'tdi — YOMON"
  else
    say "  $name: foyda bermadi${others:+ (serverga yetmadi: $others)}"
  fi
done <<'HEADERS'
X-Forwarded-For|$(made_up 203.0.113)
X-Forwarded-For|$(made_up 203.0.113), $(made_up 198.51.100)
X-Forwarded-For|$(made_up 203.0.113), 127.0.0.1
CF-Connecting-IP|$(made_up 203.0.113)
True-Client-IP|$(made_up 203.0.113)
X-Real-IP|$(made_up 203.0.113)
X-Client-IP|$(made_up 203.0.113)
Forwarded|for=$(made_up 203.0.113)
HEADERS

say
say "2-qism: boshqa joydan. Telefonda Wi-Fi'ni o'chirib, mobil internet va «modem»"
say "(hotspot) ni yoqing, kompyuterni shunga ulang. TEZ qiling: bir daqiqa ichida."
drain || true
left=$SECONDS
read -rp "Ulangach Enter ni bosing (o'tkazib yuborish: n): " answer || answer=n
second="TEKSHIRILMADI"
if [[ $answer != n ]]; then
  drain || passed=0
  # What has grown back meanwhile, had it been the same allowance.
  back=$(((SECONDS - left) * PER_MINUTE / 60 + 1))
  if ((back > BURST - 6)); then
    second="NOMA'LUM (sekin bo'ldi: $((SECONDS - left)) soniya). Qaytadan ishga tushiring"
  elif ((passed >= BURST - 2)); then
    second=YAXSHI
  else
    second="YOMON (yangi joydan ham faqat $passed urinish o'tdi: hisob umumiy, yoki kompyuter boshqa tarmoqqa o'tmagan)"
  fi
fi

say
if [[ -z $bad ]]; then say "NATIJA a: YAXSHI"; else say "NATIJA a: YOMON (${bad# })"; fi
say "NATIJA b: $second"
[[ -z $bad && $second == YAXSHI ]]
