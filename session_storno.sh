#!/bin/bash

set -u

DEFAULT_SESSION="session"

usage() {
    cat <<'EOF'
Használat:
  session_storno.sh [session_név ...]
  session_storno.sh --all

Példák:
  session_storno.sh                 # alapértelmezett "session" bezárása
  session_storno.sh munka teszt     # megadott sessionök bezárása
  session_storno.sh --all           # minden futó screen session bezárása
EOF
}

session_exists() {
    screen -ls | grep -q "[.]${1}[[:space:]]"
}

close_session() {
    local name="$1"
    if session_exists "$name"; then
        echo "Screen session lezárása: $name"
        screen -S "$name" -X quit
        echo "Session '$name' lezárva."
    else
        echo "Nincs futó session: $name"
    fi
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    usage
    exit 0
fi

if ! command -v screen >/dev/null 2>&1; then
    echo "Hiba: a 'screen' nincs telepítve." >&2
    exit 1
fi

if [[ "${1:-}" == "--all" ]]; then
    mapfile -t sessions < <(screen -ls | awk '/[0-9]+\./{gsub(/^[[:space:]]*[0-9]+\./,"",$1); print $1}')
    if [[ ${#sessions[@]} -eq 0 ]]; then
        echo "Nincs futó screen session."
        exit 0
    fi
    for s in "${sessions[@]}"; do
        close_session "$s"
    done
    exit 0
fi

if [[ $# -eq 0 ]]; then
    close_session "$DEFAULT_SESSION"
    exit 0
fi

for s in "$@"; do
    close_session "$s"
done
