#!/usr/bin/env bash
set -euo pipefail

QSH="$HOME/.local/bin/qsh"

term_cmd=""
if [ -x "$QSH" ]; then
  term_cmd="$("$QSH" apps get terminal 2>/dev/null || true)"
fi
if [ -z "$term_cmd" ]; then
  term_cmd="${TERMINAL:-kitty.desktop}"
fi

# Resolve desktop id / command to an executable + base args.
exec_name=""
if [[ "$term_cmd" == *.desktop && "$term_cmd" != */* ]]; then
  desktop_file=""
  for d in "$HOME/.local/share/applications" "/usr/local/share/applications" "/usr/share/applications"; do
    if [ -f "$d/$term_cmd" ]; then desktop_file="$d/$term_cmd"; break; fi
  done
  if [ -n "$desktop_file" ]; then
    exec_line="$(grep -m1 '^Exec=' "$desktop_file" | sed 's/^Exec=//' | sed 's/ %[fFuUdDnNickvm]//g')"
    # shellcheck disable=SC2086
    read -r -a parts <<< "$exec_line"
    exec_name="${parts[0]:-}"
  else
    exec_name="${term_cmd%.desktop}"
  fi
else
  # shellcheck disable=SC2086
  read -r -a parts <<< "$term_cmd"
  exec_name="${parts[0]:-}"
fi

if [ -z "$exec_name" ]; then
  exec_name="${TERMINAL:-kitty}"
fi

exec "$exec_name" --app-id="$(basename "$1")" -e "$1" "${@:2}"
