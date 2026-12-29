# shellcheck shell=bash
# What the scripts beside it share. Sourced, never run.

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
backend=$(dirname "$(dirname "$here")")

say() { printf '%s\n' "$*"; }
fail() {
  printf 'Xato: %s\n' "$*" >&2
  exit 1
}

# setting NAME [DEFAULT] - one line of the settings file, see render.env.example.
# The file is read and never run.
setting() {
  local value
  value=$(sed -n "s/^$1=//p" "${RENDER_CONFIG:-$HOME/.config/wordbattle-render.env}" 2>/dev/null | tail -n 1)
  value=${value:-${2-}}
  [[ -n $value && $value != *'<'* ]] ||
    fail "$1 berilmagan: ~/.config/wordbattle-render.env ni to'ldiring (render.env.example)"
  printf '%s' "$value"
}

# find_java - $java, or an end to it: a JRE would not do.
find_java() {
  java=${JAVA_HOME:+$JAVA_HOME/bin/}java
  "$java" --list-modules 2>/dev/null | grep -q '^jdk\.compiler@' ||
    fail "Java 21 yoki yangirog'i (JDK) kerak. Papkasini bering: export JAVA_HOME=..."
}

# copy_database [--create] - CopyDatabase.java, which says what it is told by.
copy_database() {
  local driver
  find_java
  # The driver the server itself has, which building it once has brought.
  driver=$(find "$HOME/.m2/repository/org/postgresql/postgresql" -name 'postgresql-42.*.jar' 2>/dev/null |
    sort -V | tail -n 1)
  [[ -n $driver ]] || fail "PostgreSQL drayveri topilmadi. Bir marta: (cd '$backend' && ./mvnw -q package -DskipTests)"
  "$java" -cp "$driver" "$here/CopyDatabase.java" --backend "$backend" "$@"
}
