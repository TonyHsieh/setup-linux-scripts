#!/usr/bin/env bash
# ==============================================================================
# detect-machine-id.sh
# Single source of truth for deriving the short TS_MACHINE_ID (max 10 alnum chars)
# used in Tailscale MagicDNS hostnames across bootstrap.sh, justfile, and sync scripts.
# Usage: detect-machine-id.sh [optional-hostname-override]
# ==============================================================================
set -euo pipefail

HOST_STRING="${1:-}"
if [ -z "${HOST_STRING}" ]; then
  HOST_STRING="$(cat /etc/hostname 2>/dev/null || hostname 2>/dev/null || echo "")"
fi
# Trim whitespace/newlines
HOST_STRING="$(printf '%s' "${HOST_STRING}" | tr -d '\r\n' | xargs 2>/dev/null || printf '%s' "${HOST_STRING}" | tr -d '\r\n')"

if [[ "${HOST_STRING}" =~ [Ee][Nn][Vv][Yy] ]]; then
  MACHINE_ID="envy"
elif [[ "${HOST_STRING}" =~ [Aa][Ss][Uu][Ss] ]]; then
  MACHINE_ID="asus"
elif [[ "${HOST_STRING}" =~ [Aa][Rr][Cc][Hh] ]]; then
  MACHINE_ID="arch"
else
  SHORT_HOST="${HOST_STRING%%.*}"
  SHORT_HOST="${SHORT_HOST%%-*}"
  MACHINE_ID="$(printf '%s' "${SHORT_HOST}" | tr '[:upper:]' '[:lower:]' | tr -cd '[:alnum:]' | cut -c1-10)"
fi

printf '%s\n' "${MACHINE_ID:-laptop}"
