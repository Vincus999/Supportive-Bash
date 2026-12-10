#!/usr/bin/env bash

# naptime.sh - Simple nap timer with optional terminal screensavers
# Bonus: Windows XP-style bouncing logo screensaver.

set -Eeuo pipefail

DEFAULT_NAP_MINUTES=20
DEFAULT_SCREENSAVER="none"

NAP_MINUTES="$DEFAULT_NAP_MINUTES"
SCREENSAVER="$DEFAULT_SCREENSAVER"
DEMO_MODE=0
DEMO_SECONDS=20
QUIET=0

usage() {
  cat <<EOF
Usage: $(basename "$0") [minutes] [options]

Take a short nap with a countdown timer.

Options:
  -m, --minutes N          Nap length in minutes (default: ${DEFAULT_NAP_MINUTES})
  -s, --seconds N          Nap length in seconds (overrides minutes)
      --screensaver NAME   Screensaver during nap: none, xp, starfield, matrix (default: none)
      --xp                 Shortcut for --screensaver xp
      --demo [NAME]        Preview a screensaver (default: xp) and exit
      --demo-seconds N     Demo duration in seconds (default: ${DEMO_SECONDS})
  -q, --quiet              Less text output
  -h, --help               Show this help

Examples:
  $(basename "$0")                 # 20 minute nap with countdown
  $(basename "$0") 15              # 15 minute nap
  $(basename "$0") 5 --xp          # 5 minute nap with Windows XP screensaver
  $(basename "$0") --screensaver starfield -m 10
  $(basename "$0") --demo xp       # preview the XP screensaver

Notes:
  - Press Ctrl+C to cancel the nap early.
  - The XP screensaver is a terminal animation bonus (not an actual Windows binary).
EOF
}

die() {
  echo "Error: $*" >&2
  exit 1
}

is_uint() {
  [[ "${1:-}" =~ ^[0-9]+$ ]]
}

# Terminal helpers
HAS_TTY=0
if [[ -t 1 ]]; then
  HAS_TTY=1
fi

supports_color() {
  [[ "$HAS_TTY" -eq 1 && -z "${NO_COLOR:-}" ]]
}

if supports_color; then
  C_RESET=$'\033[0m'
  C_BOLD=$'\033[1m'
  C_DIM=$'\033[2m'
  C_BLUE=$'\033[1;34m'
  C_GREEN=$'\033[1;32m'
  C_YELLOW=$'\033[1;33m'
  C_CYAN=$'\033[1;36m'
  C_MAGENTA=$'\033[1;35m'
  C_WHITE=$'\033[1;37m'
  C_RED=$'\033[1;31m'
else
  C_RESET='' C_BOLD='' C_DIM='' C_BLUE='' C_GREEN='' C_YELLOW='' C_CYAN='' C_MAGENTA='' C_WHITE='' C_RED=''
fi

hide_cursor() { [[ "$HAS_TTY" -eq 1 ]] && printf '\033[?25l' || true; }
show_cursor() { [[ "$HAS_TTY" -eq 1 ]] && printf '\033[?25h' || true; }
clear_screen() { [[ "$HAS_TTY" -eq 1 ]] && printf '\033[2J\033[H' || true; }
move_to() { [[ "$HAS_TTY" -eq 1 ]] && printf '\033[%d;%dH' "$1" "$2" || true; }

cleanup() {
  local status=$?
  trap - EXIT INT TERM
  show_cursor
  if [[ "$HAS_TTY" -eq 1 ]]; then
    printf '\033[0m\033[?25h\n' || true
  fi
  # 130 = interrupted by Ctrl+C, 143 = SIGTERM (e.g. timeout/cancel) - treat as normal cancellation.
  if [[ "$status" -ne 0 && "$status" -ne 130 && "$status" -ne 143 ]]; then
    printf '\n%sNap timer exited (status %s).%s\n' "$C_YELLOW" "$status" "$C_RESET" >&2
  fi
  return "$status"
}
trap cleanup EXIT INT TERM

# Parse args
POSITIONAL_MINUTES=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      usage
      exit 0
      ;;
    -m|--minutes)
      [[ $# -ge 2 ]] || die "--minutes requires a value"
      NAP_MINUTES="$2"
      shift 2
      ;;
    -s|--seconds)
      [[ $# -ge 2 ]] || die "--seconds requires a value"
      is_uint "$2" || die "Seconds must be a non-negative integer"
      TOTAL_SECONDS_OVERRIDE="$2"
      shift 2
      ;;
    --screensaver)
      [[ $# -ge 2 ]] || die "--screensaver requires a value (none|xp|starfield|matrix)"
      SCREENSAVER="$2"
      shift 2
      ;;
    --xp)
      SCREENSAVER="xp"
      shift
      ;;
    --demo)
      DEMO_MODE=1
      if [[ $# -ge 2 && "${2:-}" != -* ]]; then
        SCREENSAVER="$2"
        shift 2
      else
        SCREENSAVER="xp"
        shift
      fi
      ;;
    --demo-seconds)
      [[ $# -ge 2 ]] || die "--demo-seconds requires a value"
      is_uint "$2" || die "Demo seconds must be a non-negative integer"
      DEMO_SECONDS="$2"
      shift 2
      ;;
    -q|--quiet)
      QUIET=1
      shift
      ;;
    --)
      shift
      break
      ;;
    -* )
      die "Unknown option: $1 (use --help)"
      ;;
    *)
      if [[ -z "$POSITIONAL_MINUTES" ]]; then
        POSITIONAL_MINUTES="$1"
        shift
      else
        die "Unexpected argument: $1"
      fi
      ;;
  esac
done

if [[ -n "$POSITIONAL_MINUTES" ]]; then
  NAP_MINUTES="$POSITIONAL_MINUTES"
fi

is_uint "$NAP_MINUTES" || die "Nap time must be a number (minutes)"

if [[ -n "${TOTAL_SECONDS_OVERRIDE:-}" ]]; then
  TOTAL_SECONDS="$TOTAL_SECONDS_OVERRIDE"
else
  TOTAL_SECONDS=$((NAP_MINUTES * 60))
fi

case "$SCREENSAVER" in
  none|xp|starfield|matrix) ;;
  *) die "Unknown screensaver: $SCREENSAVER (use none|xp|starfield|matrix)" ;;
esac

if [[ "$DEMO_MODE" -eq 1 ]]; then
  TOTAL_SECONDS="$DEMO_SECONDS"
fi

format_time() {
  local total=$1
  local h=$((total / 3600))
  local m=$(((total % 3600) / 60))
  local s=$((total % 60))
  if (( h > 0 )); then
    printf '%d:%02d:%02d' "$h" "$m" "$s"
  else
    printf '%02d:%02d' "$m" "$s"
  fi
}

term_size() {
  local cols lines
  cols=$(tput cols 2>/dev/null || echo 80)
  lines=$(tput lines 2>/dev/null || echo 24)
  [[ "$cols" =~ ^[0-9]+$ ]] || cols=80
  [[ "$lines" =~ ^[0-9]+$ ]] || lines=24
  (( cols < 20 )) && cols=20
  (( lines < 10 )) && lines=10
  printf '%s %s\n' "$cols" "$lines"
}

# -----------------------------
# Screensavers (terminal bonus)
# -----------------------------

screensaver_xp() {
  local end_epoch=$1
  local cols lines x y dx dy w h color_idx
  read -r cols lines < <(term_size)
  local logo_lines=(
    "[ Windows XP ]"
    "   zZz...     "
  )
  w=14
  h=2
  x=2
  y=3
  dx=1
  dy=1
  color_idx=0
  local colors=(
    $'\033[1;34m'
    $'\033[1;32m'
    $'\033[1;31m'
    $'\033[1;33m'
    $'\033[1;36m'
    $'\033[1;35m'
  )

  hide_cursor
  clear_screen
  while (( $(date +%s) < end_epoch )); do
    read -r cols lines < <(term_size)
    (( cols < 24 || lines < 8 )) && {
      clear_screen
      printf '%sTerminal too small for XP screensaver. Falling back to countdown.%s\n' "$C_YELLOW" "$C_RESET"
      sleep 1
      return 1
    }

    local max_x=$((cols - w - 1))
    local max_y=$((lines - h - 2))
    (( max_x < 2 )) && max_x=2
    (( max_y < 3 )) && max_y=3

    # bounce
    local nx=$((x + dx))
    local ny=$((y + dy))
    local bounced=0
    if (( nx < 2 || nx > max_x )); then dx=$((-dx)); nx=$((x + dx)); bounced=1; fi
    if (( ny < 3 || ny > max_y )); then dy=$((-dy)); ny=$((y + dy)); bounced=1; fi
    x=$nx; y=$ny
    if (( bounced == 1 )); then
      color_idx=$(((color_idx + 1) % ${#colors[@]}))
    fi

    local remaining=$((end_epoch - $(date +%s)))
    (( remaining < 0 )) && remaining=0

    clear_screen
    move_to 1 2
    printf '%sWindows XP Screensaver (bonus)%s  %s|%s  Time left: %s%s%s' \
      "$C_BOLD" "$C_RESET" "$C_DIM" "$C_RESET" "$C_CYAN" "$(format_time "$remaining")" "$C_RESET"

    local c="${colors[$color_idx]}"
    move_to "$y" "$x"
    printf '%s%s%s' "$c" "${logo_lines[0]}" "$C_RESET"
    move_to "$((y + 1))" "$x"
    printf '%s%s%s' "$c" "${logo_lines[1]}" "$C_RESET"

    move_to "$lines" 2
    printf '%sPress Ctrl+C to wake up early%s' "$C_DIM" "$C_RESET"

    sleep 0.2
  done
  return 0
}

screensaver_starfield() {
  local end_epoch=$1
  local cols lines
  hide_cursor
  clear_screen
  local stars=()
  while (( $(date +%s) < end_epoch )); do
    read -r cols lines < <(term_size)
    (( cols < 20 || lines < 8 )) && { screensaver_xp "$end_epoch" || true; return 0; }
    local remaining=$((end_epoch - $(date +%s)))
    (( remaining < 0 )) && remaining=0

    # add a few stars
    for _ in 1 2 3 4 5; do
      local sx=$((RANDOM % (cols - 2) + 2))
      local sy=$((RANDOM % (lines - 3) + 2))
      local ch='.'
      (( RANDOM % 5 == 0 )) && ch='*'
      (( RANDOM % 9 == 0 )) && ch='+'
      stars+=("$sy;$sx;$ch")
    done
    # keep list bounded
    if (( ${#stars[@]} > 120 )); then
      stars=("${stars[@]: -120}")
    fi

    clear_screen
    move_to 1 2
    printf '%sStarfield nap mode%s  %s|%s  Time left: %s%s%s' "$C_BOLD" "$C_RESET" "$C_DIM" "$C_RESET" "$C_CYAN" "$(format_time "$remaining")" "$C_RESET"
    for entry in "${stars[@]}"; do
      local sy="${entry%%;*}"
      local rest="${entry#*;}"
      local sx="${rest%%;*}"
      local ch="${rest#*;}"
      move_to "$sy" "$sx"
      printf '%s%s%s' "$C_WHITE" "$ch" "$C_RESET"
    done
    move_to "$lines" 2
    printf '%sPress Ctrl+C to wake up early%s' "$C_DIM" "$C_RESET"
    sleep 0.25
  done
}

screensaver_matrix() {
  local end_epoch=$1
  local cols lines
  hide_cursor
  clear_screen
  local chars='abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789@#$%*+'
  while (( $(date +%s) < end_epoch )); do
    read -r cols lines < <(term_size)
    (( cols < 20 || lines < 8 )) && { screensaver_xp "$end_epoch" || true; return 0; }
    local remaining=$((end_epoch - $(date +%s)))
    (( remaining < 0 )) && remaining=0
    clear_screen
    move_to 1 2
    printf '%sMatrix nap mode%s  %s|%s  Time left: %s%s%s' "$C_BOLD" "$C_RESET" "$C_DIM" "$C_RESET" "$C_CYAN" "$(format_time "$remaining")" "$C_RESET"
    local drops=$((cols / 4))
    (( drops < 12 )) && drops=12
    for ((i=0; i<drops; i++)); do
      local x=$((RANDOM % (cols - 2) + 2))
      local y=$((RANDOM % (lines - 3) + 2))
      local idx=$((RANDOM % ${#chars}))
      local ch="${chars:idx:1}"
      move_to "$y" "$x"
      printf '%s%s%s' "$C_GREEN" "$ch" "$C_RESET"
    done
    move_to "$lines" 2
    printf '%sPress Ctrl+C to wake up early%s' "$C_DIM" "$C_RESET"
    sleep 0.12
  done
}

run_screensaver() {
  local name="$1"
  local end_epoch=$2
  case "$name" in
    xp) screensaver_xp "$end_epoch" ;;
    starfield) screensaver_starfield "$end_epoch" ;;
    matrix) screensaver_matrix "$end_epoch" ;;
    none) return 0 ;;
    *) return 0 ;;
  esac
}

countdown_plain() {
  local end_epoch=$1
  while (( $(date +%s) < end_epoch )); do
    local remaining=$((end_epoch - $(date +%s)))
    (( remaining < 0 )) && remaining=0
    printf '\r%sTime remaining: %s%s%s ' "$C_CYAN" "$C_WHITE" "$(format_time "$remaining")" "$C_RESET"
    sleep 1
  done
  printf '\r%sTime remaining: 00:00%s          \n' "$C_CYAN" "$C_RESET"
}

print_banner_start() {
  local total=$1
  local label
  label=$(format_time "$total")
  if (( QUIET == 0 )); then
    echo
    printf '%sNap time activated%s\n' "$C_BLUE" "$C_RESET"
    if [[ "$DEMO_MODE" -eq 1 ]]; then
      printf 'Screensaver demo: %s%s%s (%s)\n' "$C_WHITE" "$SCREENSAVER" "$C_RESET" "$label"
    else
      printf 'Nap length: %s%s%s\n' "$C_WHITE" "$label" "$C_RESET"
      if [[ "$SCREENSAVER" != "none" ]]; then
        printf 'Screensaver: %s%s%s\n' "$C_WHITE" "$SCREENSAVER" "$C_RESET"
      fi
      printf '%sRest well. Your work will be there when you wake up.%s\n' "$C_MAGENTA" "$C_RESET"
    fi
    echo
  fi
}

print_banner_end() {
  local total=$1
  local label
  label=$(format_time "$total")
  local lines=()
  if [[ "$DEMO_MODE" -eq 1 ]]; then
    lines=("Screensaver demo finished!" "Press Enter and get back to it.")
  else
    lines=("Your ${label} nap is over!" "Time to get back to work!")
  fi
  local width=39
  local border
  border=$(printf '%*s' "$width" '' | tr ' ' '*')
  echo
  printf '%s* %s *%s\n' "$C_GREEN" "$border" "$C_RESET"
  printf '%s* %-*s *%s\n' "$C_GREEN" "$width" "" "$C_RESET"
  for line in "${lines[@]}"; do
    printf '%s* %s%-*s%s *%s\n' "$C_GREEN" "$C_WHITE" "$width" "$line" "$C_GREEN" "$C_RESET"
  done
  printf '%s* %-*s *%s\n' "$C_GREEN" "$width" "" "$C_RESET"
  printf '%s* %s *%s\n' "$C_GREEN" "$border" "$C_RESET"
  echo
}

main() {
  if (( TOTAL_SECONDS < 0 )); then
    die "Time must be >= 0"
  fi

  # No-TTY or no color-like dumb terminals: don't run full-screen animations.
  if [[ "$SCREENSAVER" != "none" && "$HAS_TTY" -ne 1 ]]; then
    [[ "$QUIET" -eq 0 ]] && echo "No TTY detected; disabling screensaver and using plain countdown." >&2
    SCREENSAVER="none"
  fi

  local start_epoch end_epoch
  start_epoch=$(date +%s)
  end_epoch=$((start_epoch + TOTAL_SECONDS))

  print_banner_start "$TOTAL_SECONDS"

  if [[ "$SCREENSAVER" == "none" ]]; then
    countdown_plain "$end_epoch"
  else
    # Run screensaver; it shows remaining time and handles Ctrl+C via trap.
    run_screensaver "$SCREENSAVER" "$end_epoch" || countdown_plain "$end_epoch"
    show_cursor
    # Ensure we end exactly at/after target time (screensaver loops on seconds).
    while (( $(date +%s) < end_epoch )); do
      sleep 1
    done
    clear_screen
    move_to 1 1
  fi

  print_banner_end "$TOTAL_SECONDS"
}

main "$@"
