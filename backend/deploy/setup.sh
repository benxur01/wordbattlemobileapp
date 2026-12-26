#!/usr/bin/env bash
#
# Yangi Ubuntu 24.04 serverini tayyorlaydi. Qayta ishga tushirsa bo'ladi: bor
# narsaga tegmaydi.
#
#   sudo ./setup.sh
#   sudo ./setup.sh --ssh-keys-only   # qo'shimcha: SSH'ga parol bilan kirishni
#                                     # o'chiradi, faqat kalit ishlayotgan bo'lsa
#
# Qiladigan ishlari: xavfsizlik yangilanishlari, firewall (22, 80, 443), swap,
# Docker, «wordbattle» foydalanuvchisi, zaxira papkasi va har kechalik nusxa.

set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

readonly OPERATOR=wordbattle
readonly BACKUPS=/var/backups/wordbattle
readonly SSH_CONFIG=/etc/ssh/sshd_config.d/00-wordbattle.conf
deploy=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)

step() { printf '\n==> %s\n' "$*"; }

fail() {
  printf '\nXato: %s\n' "$*" >&2
  exit 1
}

install_base() {
  step "Paketlar va xavfsizlik yangilanishlari"
  apt-get update -q
  apt-get install -yq ca-certificates curl git ufw unattended-upgrades age openssl
  cat >/etc/apt/apt.conf.d/20auto-upgrades <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
EOF
}

# From Docker's own repository, as docs.docker.com has it.
install_docker() {
  step "Docker"
  if docker compose version >/dev/null 2>&1; then
    echo "bor: $(docker --version)"
    return
  fi
  ! command -v docker >/dev/null ||
    fail "Docker bor, lekin compose yo'q. Uni o'chirib, qayta urining: apt-get remove docker.io"
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
  cat >/etc/apt/sources.list.d/docker.sources <<EOF
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF
  apt-get update -q
  apt-get install -yq docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
}

# What guards SSH and anything else on the machine itself. It does not guard a
# port Docker publishes, which is let in before these rules are asked: for that
# compose.yml publishes 80 and 443 and nothing else.
configure_firewall() {
  step "Firewall"
  local port ports
  ports=$(sshd -T 2>/dev/null | awk '$1 == "port" { print $2 }') || ports=
  ufw default deny incoming
  ufw default allow outgoing
  # The port SSH really listens on, or this would be the last anybody saw of it.
  for port in ${ports:-22}; do ufw allow "$port/tcp"; done
  ufw allow 80/tcp
  ufw allow 443/tcp
  # It would write down the address of everybody it turns away.
  ufw logging off
  ufw --force enable
}

configure_swap() {
  step "Swap"
  if [[ -n $(swapon --show --noheadings) ]]; then
    echo "bor"
    return
  fi
  [[ ! -e /swapfile ]] || fail "/swapfile bor, lekin ishlatilmayapti — ko'rib chiqing"
  fallocate -l 2G /swapfile
  chmod 600 /swapfile
  mkswap /swapfile
  swapon /swapfile
  echo '/swapfile none swap sw 0 0' >>/etc/fstab
}

configure_operator() {
  step "«$OPERATOR» foydalanuvchisi, papkalar va har kechalik nusxa"
  id "$OPERATOR" >/dev/null 2>&1 || useradd --create-home --shell /bin/bash "$OPERATOR"
  # As good as root, to be clear about it. Nobody signs in as this user from
  # outside: it has no password and no key.
  usermod -aG docker "$OPERATOR"
  install -d -m 700 -o "$OPERATOR" -g "$OPERATOR" "$BACKUPS"
  chown -R "$OPERATOR:$OPERATOR" "$(cd "$deploy/../.." && pwd -P)"
  runuser -u "$OPERATOR" -- test -r "$deploy/compose.yml" ||
    fail "$OPERATOR $deploy papkasiga kira olmaydi. Repo /opt/wordbattle da tursin"
  local unit
  for unit in wordbattle-backup.service wordbattle-backup.timer; do
    sed "s|@DEPLOY@|$deploy|" "$deploy/systemd/$unit" >"/etc/systemd/system/$unit"
  done
  systemctl daemon-reload
  systemctl enable --now wordbattle-backup.timer
}

# Not that a key is there, which proves nothing, but that somebody has come in
# with one.
check_key_login() {
  local who=${SUDO_USER:-root} home
  home=$(getent passwd "$who" | cut -d: -f6)
  ssh-keygen -l -f "$home/.ssh/authorized_keys" >/dev/null 2>&1 ||
    fail "$who uchun SSH kaliti yo'q, parol bilan kirish o'chirilmadi. O'z kompyuteringizda: ssh-copy-id $who@SERVER"
  [[ -n $(journalctl -q --no-pager -n 1 -t sshd -t sshd-session --grep "Accepted publickey for $who ") ]] ||
    fail "$who hali kalit bilan kirmagan, parol bilan kirish o'chirilmadi. Yangi oynada kalit bilan kirib, qayta urining"
}

close_password_login() {
  step "SSH: faqat kalit"
  cat >"$SSH_CONFIG" <<'EOF'
# setup.sh --ssh-keys-only. O'chirilsa, avvalgi sozlama qaytadi.
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin prohibit-password
EOF
  local in_force
  in_force=$(sshd -T) || in_force=
  if [[ $in_force != *'passwordauthentication no'* ]]; then
    rm -f "$SSH_CONFIG"
    fail "SSH sozlamasi qabul qilinmadi, avvalgisi qoldi"
  fi
  systemctl reload ssh
  echo "Bu oynani YOPMANG: avval yangi oynada kirib ko'ring."
}

main() {
  local keys_only=
  case ${1:-} in
    '') ;;
    --ssh-keys-only) keys_only=1 ;;
    *) fail "noma'lum: $1" ;;
  esac
  [[ $EUID -eq 0 ]] || fail "root kerak: sudo ./setup.sh"
  # shellcheck source=/dev/null
  [[ $(. /etc/os-release && echo "$ID $VERSION_ID") == 'ubuntu 24.04' ]] || fail "bu skript Ubuntu 24.04 uchun"
  # Before anything is touched.
  [[ -z $keys_only ]] || check_key_login

  install_base
  install_docker
  systemctl enable --now docker
  configure_firewall
  configure_swap
  configure_operator
  [[ -z $keys_only ]] || close_password_login

  step "Tayyor"
  [[ ! -e /var/run/reboot-required ]] || echo "Yangilanishlar uchun serverni bir marta qayta yoqing: reboot"
  cat <<EOF
Keyingi qadam:
  sudo -iu $OPERATOR
  cd $deploy
  ./init-env.sh
EOF
}

# Sourced by the CI job, which tries the steps one at a time.
[[ ${BASH_SOURCE[0]} != "$0" ]] || main "$@"
