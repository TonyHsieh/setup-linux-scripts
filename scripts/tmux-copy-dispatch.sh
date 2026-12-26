#!/usr/bin/env bash
# tmux-copy-dispatch <client_pid> <client_tty>
# Selection arrives on stdin. Decide per-copy, per-client:
#   SSH client  -> OSC 52 written to the client tty (reaches Termius/iOS)
#   local       -> native clipboard tool for this OS
set -u
client_pid="${1:-}"
client_tty="${2:-/dev/null}"

client_env() {
  # $1 = variable name; read it from the attaching client's environment
  if [ -n "$client_pid" ] && [ -r "/proc/$client_pid/environ" ]; then
    tr '\0' '\n' < "/proc/$client_pid/environ" | sed -n "s/^$1=//p" | head -n 1
  fi
}

osc52() {
  printf '\033]52;c;%s\a' "$(base64 | tr -d '\n')" > "$client_tty"
}

# --- Is this client remote? ---
ssh_conn="$(client_env SSH_CONNECTION)"
if [ -z "$ssh_conn" ] && [ -n "$client_pid" ]; then
  # macOS has no /proc; walk the client's ancestors looking for sshd/mosh.
  pid="$client_pid"
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    [ "$pid" -gt 1 ] 2>/dev/null || break
    comm="$(ps -o comm= -p "$pid" 2>/dev/null)" || break
    case "$comm" in
      *sshd*|*mosh-server*) ssh_conn="ancestor:$comm"; break ;;
    esac
    pid="$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')"
    [ -n "$pid" ] || break
  done
fi

if [ -n "$ssh_conn" ]; then
  osc52
  exit 0
fi

# --- Local client: native clipboard ---
case "$(uname -s)" in
  Darwin)
    exec pbcopy
    ;;
  Linux)
    if grep -qi microsoft /proc/sys/kernel/osrelease 2>/dev/null; then
      if command -v clip.exe >/dev/null 2>&1; then
        exec clip.exe
      elif [ -x /mnt/c/Windows/System32/clip.exe ]; then
        exec /mnt/c/Windows/System32/clip.exe
      fi
    fi
    wayland="$(client_env WAYLAND_DISPLAY)"
    if [ -n "$wayland" ] && command -v wl-copy >/dev/null 2>&1; then
      xdg_runtime="$(client_env XDG_RUNTIME_DIR)"
      WAYLAND_DISPLAY="$wayland" XDG_RUNTIME_DIR="${xdg_runtime:-${XDG_RUNTIME_DIR:-}}" exec wl-copy
    fi
    display="$(client_env DISPLAY)"
    if [ -n "$display" ] && command -v xclip >/dev/null 2>&1; then
      DISPLAY="$display" exec xclip -selection clipboard -in
    fi
    # No native tool reachable: fall back to OSC 52 to the local terminal.
    osc52
    ;;
  *)
    osc52
    ;;
esac
