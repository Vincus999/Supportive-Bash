#!/bin/bash

set -u

DEFAULT_SESSION="session"

declare -a STARTED_SESSIONS=()
declare -a NEW_NAMES=()
declare -a WINDOW_SPECS=()

CLEANED_UP=0
ATTACH=1
SESSION_ARG=""
MENU_NEW_NAME=""
WATCHDOG_PID=""

usage() {
    cat <<'EOF'
Használat:
  session_starter.sh [opciók] [session_név] [ablaknév:parancs ...]

Opciók:
  -h, --help            Súgó megjelenítése
  -l, --list            Futó screen sessionök listázása
  -n, --new [NÉV]       Új session létrehozása; foglalt név esetén sorszámot kap
                        (többször is megadható)
  -d, --detach          Indítás után ne csatlakozzon, csak hagyja futni

Példák:
  session_starter.sh                       # menü, vagy az alapértelmezett session indítása
  session_starter.sh munka                 # "munka" indítása/csatlakozás
  session_starter.sh -n munka -n dev       # két új session, az elsőhöz csatlakozik
  session_starter.sh dev "server:npm run dev" "shell:bash"
  session_starter.sh -d teszt              # "teszt" indítása háttérben

Megjegyzés:
  A Terminal bezárásakor (HUP/TERM/INT) az összes screen session automatikusan
  bezáródik.
  Normál leváláskor (Ctrl-A d) a sessionök futva maradnak.
EOF
}

list_session_names() {
    screen -ls 2>/dev/null | sed -n 's/^[[:space:]]*[0-9][0-9]*\.\([^[:space:]]*\).*/\1/p'
}

session_exists() {
    local wanted="$1" name
    while IFS= read -r name; do
        [[ "$name" == "$wanted" ]] && return 0
    done < <(list_session_names)
    return 1
}

unique_session_name() {
    local base="$1" candidate="$base" i=2

    while session_exists "$candidate"; do
        candidate="${base}-${i}"
        i=$((i + 1))
    done

    printf '%s\n' "$candidate"
}

cleanup() {
    local status="${1:-1}"

    if [[ "$CLEANED_UP" -eq 1 ]]; then
        exit "$status"
    fi
    CLEANED_UP=1

    # Terminal bezárás/jelzés esetén az összes screen session bezárása.
    local line s
    while IFS= read -r line; do
        s="${line#*.}"
        s="${s%%[[:space:]]*}"
        [[ -n "$s" ]] && screen -S "$s" -X quit >/dev/null 2>&1 || true
    done < <(screen -ls 2>/dev/null | grep -E '^[[:space:]]*[0-9]+\\.')

    exit "$status"
}

# Terminal bezárás/jelzés esetén zárjuk be az összes screen sessiont.
trap 'cleanup 129' HUP
trap 'cleanup 130' INT
trap 'cleanup 143' TERM

pick_session_interactively() {
    local -a names=()
    local name

    while IFS= read -r name; do
        names+=("$name")
    done < <(list_session_names)

    if [[ ${#names[@]} -eq 0 ]]; then
        return 1
    fi

    echo "Futó screen sessionök:"
    local i default=1
    for i in "${!names[@]}"; do
        if [[ "${names[$i]}" == "$DEFAULT_SESSION" ]]; then
            default=$((i + 1))
        fi
        printf '  %d) %s\n' "$((i + 1))" "${names[$i]}"
    done
    printf '  n) Új session létrehozása\n'
    printf '  q) Kilépés\n'

    local choice
    while true; do
        if ! read -r -p "Választás [$default]: " choice; then
            return 1
        fi
        [[ -z "$choice" ]] && choice="$default"

        case "$choice" in
            q|Q)
                exit 0
                ;;
            n|N)
                local newname
                if ! read -r -p "Új session neve [$DEFAULT_SESSION]: " newname; then
                    return 1
                fi
                [[ -z "$newname" ]] && newname="$DEFAULT_SESSION"
                MENU_NEW_NAME="$newname"
                return 0
                ;;
            *[!0-9]*)
                echo "Érvénytelen választás." >&2
                ;;
            *)
                if (( choice >= 1 && choice <= ${#names[@]} )); then
                    SESSION_ARG="${names[$((choice - 1))]}"
                    return 0
                fi
                echo "Érvénytelen választás." >&2
                ;;
        esac
    done
}

create_default_windows() {
    local name="$1"

    screen -S "$name" -p 0 -X title "Archiver" >/dev/null 2>&1 || true
    screen -S "$name" -p 0 -X stuff "echo 'Hacsi'\n"

    screen -S "$name" -X screen -t "htop"
    screen -S "$name" -p "htop" -X stuff "echo 'htop'\n"

    screen -S "$name" -X screen -t "script"
    screen -S "$name" -p "script" -X stuff "echo 'Script'\n"
}

create_custom_windows() {
    local name="$1"
    shift
    local first=1
    local spec win cmd

    for spec in "$@"; do
        if [[ "$spec" == *:* ]]; then
            win="${spec%%:*}"
            cmd="${spec#*:}"
        else
            win="$spec"
            cmd=""
        fi

        if [[ "$first" -eq 1 ]]; then
            screen -S "$name" -p 0 -X title "$win" >/dev/null 2>&1 || true
            if [[ -n "$cmd" ]]; then
                screen -S "$name" -p 0 -X stuff "${cmd}\n"
            fi
            first=0
        else
            screen -S "$name" -X screen -t "$win"
            if [[ -n "$cmd" ]]; then
                screen -S "$name" -p "$win" -X stuff "${cmd}\n"
            fi
        fi
    done
}

add_windows_to_existing() {
    local name="$1"
    shift
    local spec win cmd

    for spec in "$@"; do
        if [[ "$spec" == *:* ]]; then
            win="${spec%%:*}"
            cmd="${spec#*:}"
        else
            win="$spec"
            cmd=""
        fi

        screen -S "$name" -X screen -t "$win"
        if [[ -n "$cmd" ]]; then
            screen -S "$name" -p "$win" -X stuff "${cmd}\n"
        fi
    done
}

start_session() {
    local name="$1"
    shift
    local is_new=0

    if [[ -z "$name" ]]; then
        echo "Hiba: üres sessionnév." >&2
        return 1
    fi

    if session_exists "$name"; then
        echo "A(z) '$name' session már fut, csatlakozás..."
    else
        if ! screen -dmS "$name"; then
            echo "Hiba: a(z) '$name' session nem indult el." >&2
            return 1
        fi
        STARTED_SESSIONS+=("$name")
        is_new=1
        echo "A(z) '$name' session elindítva."
    fi

    if [[ $# -gt 0 ]]; then
        if [[ "$is_new" -eq 1 ]]; then
            create_custom_windows "$name" "$@"
        else
            add_windows_to_existing "$name" "$@"
        fi
    elif [[ "$is_new" -eq 1 ]]; then
        create_default_windows "$name"
    fi
}

# A watchdog a 9-es fájlleírót figyeli. Ha a szkript rendesen leválik, "keep"
# üzenetet kap; ha a Terminal bezárul és a szkript megszakad, a leíró lezárul,
# amire a watchdog kilövi az összes screen sessiont.
start_watchdog() {

    local tmpdir fifo
    tmpdir="$(mktemp -d "${TMPDIR:-/tmp}/session_starter.XXXXXX")" || return 0
    fifo="$tmpdir/pipe"

    if ! mkfifo -m 600 "$fifo" 2>/dev/null; then
        rm -rf "$tmpdir"
        return 0
    fi

    exec 9<>"$fifo" || { rm -rf "$tmpdir"; return 0; }

    (
        exec 9>&-
        exec 3<"$fifo" || { rm -rf "$tmpdir"; exit 0; }
        rm -rf "$tmpdir"

        if read -r _ <&3; then
            exit 0
        fi

        local line s
        while IFS= read -r line; do
            s="${line#*.}"
            s="${s%%[[:space:]]*}"
            [[ -n "$s" ]] && screen -S "$s" -X quit >/dev/null 2>&1 || true
        done < <(screen -ls 2>/dev/null | grep -E '^[[:space:]]*[0-9]+\\.')
    ) </dev/null >/dev/null 2>&1 &

    WATCHDOG_PID=$!
}

finish_gracefully() {
    if [[ -n "$WATCHDOG_PID" ]]; then
        printf 'keep\n' >&9 2>/dev/null || true
        wait "$WATCHDOG_PID" 2>/dev/null || true
        exec 9>&-
        WATCHDOG_PID=""
    fi
}

attach_session() {
    local name="$1"

    if [[ -n "$WATCHDOG_PID" ]]; then
        # A screen ne örökölje a watchdog felé mutató leírót.
        ( exec 9>&-; exec screen -r "$name" )
    else
        screen -r "$name"
    fi
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -h|--help)
            usage
            exit 0
            ;;
        -l|--list)
            if ! command -v screen >/dev/null 2>&1; then
                echo "Hiba: a 'screen' nincs telepítve." >&2
                exit 1
            fi
            screen -ls
            exit 0
            ;;
        -d|--detach)
            ATTACH=0
            shift
            ;;
        -n|--new)
            shift
            if [[ $# -gt 0 && "$1" != -* ]]; then
                NEW_NAMES+=("$1")
                shift
            else
                NEW_NAMES+=("")
            fi
            ;;
        --new=*)
            NEW_NAMES+=("${1#*=}")
            shift
            ;;
        -n?*)
            NEW_NAMES+=("${1#-n}")
            shift
            ;;
        --)
            shift
            break
            ;;
        -*)
            echo "Ismeretlen opció: $1" >&2
            usage >&2
            exit 2
            ;;
        *)
            break
            ;;
    esac
done

if [[ $# -gt 0 && ${#NEW_NAMES[@]} -eq 0 ]]; then
    SESSION_ARG="$1"
    shift
fi
WINDOW_SPECS=("$@")

if ! command -v screen >/dev/null 2>&1; then
    echo "Hiba: a 'screen' nincs telepítve." >&2
    exit 1
fi

if [[ ${#NEW_NAMES[@]} -eq 0 && -z "$SESSION_ARG" ]]; then
    if [[ "$ATTACH" -eq 1 ]]; then
        if ! pick_session_interactively; then
            SESSION_ARG="$DEFAULT_SESSION"
        fi
    else
        SESSION_ARG="$DEFAULT_SESSION"
    fi
fi

if [[ -n "$MENU_NEW_NAME" ]]; then
    NEW_NAMES=("$MENU_NEW_NAME")
fi

if [[ ${#NEW_NAMES[@]} -gt 0 ]]; then
    ATTACH_TARGET=""
    for base in "${NEW_NAMES[@]}"; do
        [[ -z "$base" ]] && base="$DEFAULT_SESSION"
        target="$(unique_session_name "$base")"

        if [[ -z "$ATTACH_TARGET" ]]; then
            ATTACH_TARGET="$target"
            if [[ ${#WINDOW_SPECS[@]} -gt 0 ]]; then
                start_session "$target" "${WINDOW_SPECS[@]}" || exit 1
            else
                start_session "$target" || exit 1
            fi
        else
            start_session "$target" || exit 1
        fi
    done
else
    if [[ ${#WINDOW_SPECS[@]} -gt 0 ]]; then
        start_session "$SESSION_ARG" "${WINDOW_SPECS[@]}" || exit 1
    else
        start_session "$SESSION_ARG" || exit 1
    fi

    ATTACH_TARGET="$SESSION_ARG"
fi

if [[ "$ATTACH" -eq 1 ]]; then
    start_watchdog
    attach_session "$ATTACH_TARGET"
    rc=$?

    if [[ "$rc" -eq 0 ]]; then
        # Normál leválás (Ctrl-A d): hagyjuk futni a sessionöket.
        finish_gracefully
    else
        cleanup "$rc"
    fi
else
    echo "A session(ök) futnak. Csatlakozás: screen -r $ATTACH_TARGET"
fi
