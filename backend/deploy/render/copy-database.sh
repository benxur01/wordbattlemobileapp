#!/usr/bin/env bash
#
# O'yinning hamma ma'lumotini bir bazadan boshqasiga ko'chiradi (QOLLANMA.md,
# «Akkauntlarni ko'chirish»).
#
#   export FROM_URL=jdbc:postgresql://... FROM_USER=... [FROM_SCHEMA=public]
#   export TO_URL=jdbc:postgresql://... TO_USER=... TO_SCHEMA=wordbattle
#   ./copy-database.sh            # nishon bazasi bor
#   ./copy-database.sh --create   # TO_URL dagi bazani avval yaratadi
#
# Parollarni o'zi so'raydi. Nishonda o'yinchi bo'lsa, rad etadi.

# Tracing would print a password that is in the environment.
set +x
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

[[ $# -eq 0 || ($# -eq 1 && $1 == --create) ]] || fail "noma'lum: $*"
copy_database "$@"
