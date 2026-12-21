#!/usr/bin/env bash
# ==============================================================================
# init-tailscale.sh
# Idempotently enables host tailscaled and joins the Tailnet.
#
# Default mode: Interactive browser login (registers personal host as your user /
#   autogroup:member so Tailscale SSH works without widening ACLs).
# Optional flag (--tagged / --auth-key): Uses the SOPS-encrypted auth key in
#   memory (registers as tagged-devices; intended for headless/server hosts).
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
SECRET_FILE="${REPO_ROOT}/secrets/tailscale.enc.yaml"

USE_AUTH_KEY=false
for arg in "$@"; do
  case "${arg}" in
    --tagged|--auth-key|--sops)
      USE_AUTH_KEY=true
      ;;
    -h|--help)
      echo "Usage: $(basename "$0") [--tagged|--auth-key]"
      echo ""
      echo "  (default)     Enable tailscaled and sign in via browser (registers as your user /"
      echo "                autogroup:member so 'ssh <host>.ts.net' works with default ACLs)."
      echo "  --tagged      Join using the SOPS-encrypted auth key in memory (registers as"
      echo "                tagged-devices; intended for headless servers/containers)."
      exit 0
      ;;
    *)
      echo "❌ Unknown argument: ${arg}" >&2
      exit 1
      ;;
  esac
done

# Ensure ~/.nix-profile/bin is in PATH for sops when invoked early
if [ -d "${HOME}/.nix-profile/bin" ] && ! command -v sops >/dev/null 2>&1; then
  export PATH="${HOME}/.nix-profile/bin:${PATH}"
fi

# 1. Verify Tailscale CLI is installed on the host
if ! command -v tailscale >/dev/null 2>&1; then
  echo "⚠️  tailscale CLI is not installed on this host." >&2
  echo "👉 Install host prerequisites with: ./bootstrap.sh --with-host-deps" >&2
  exit 1
fi

# 2. Ensure host tailscaled daemon is enabled and running (Linux systemd)
if [ "$(uname)" != "Darwin" ] && command -v systemctl >/dev/null 2>&1; then
  if ! systemctl is-active --quiet tailscaled 2>/dev/null; then
    echo "==> Enabling and starting host tailscaled.service..."
    sudo systemctl enable --now tailscaled
  fi
fi

# Helper: non-destructive check for systemd-resolved + NetworkManager wiring (Arch/CachyOS)
check_resolved_nm_wiring() {
  if [ "$(uname)" != "Darwin" ] && command -v systemctl >/dev/null 2>&1; then
    if systemctl is-active --quiet systemd-resolved 2>/dev/null && \
       systemctl is-active --quiet NetworkManager 2>/dev/null; then
      local resolv_target=""
      if [ -L /etc/resolv.conf ]; then
        resolv_target="$(readlink -f /etc/resolv.conf 2>/dev/null || true)"
      fi
      case "${resolv_target}" in
        /run/systemd/resolve/stub-resolv.conf|/run/systemd/resolve/resolv.conf)
          ;;
        *)
          echo ""
          echo "⚠️  DNS wiring warning: both systemd-resolved and NetworkManager are active,"
          echo "   but /etc/resolv.conf is not symlinked to systemd-resolved's stub resolver."
          echo "   To silence Tailscale's health check and protect MagicDNS, run:"
          echo "     sudo ln -sf /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf"
          echo "     sudo systemctl restart NetworkManager"
          echo "     sudo systemctl restart tailscaled"
          echo "   More info: https://tailscale.com/s/resolved-nm"
          ;;
      esac
    fi
  fi
}

# 3. Check if host is already connected to Tailscale (idempotent fast path)
if tailscale status >/dev/null 2>&1; then
  BACKEND_STATE=""
  if command -v jq >/dev/null 2>&1; then
    BACKEND_STATE="$(tailscale status --json 2>/dev/null | jq -r '.BackendState // empty' || true)"
  else
    BACKEND_STATE="Running"
  fi
  if [ "${BACKEND_STATE}" = "Running" ]; then
    echo "✅ Host Tailscale is already connected."
    tailscale status
    check_resolved_nm_wiring
    echo ""
    echo "ℹ️  If this personal laptop shows 'tagged-devices' instead of your user,"
    echo "   Tailscale SSH may be denied by ACL. Re-authenticate as your user with:"
    echo "     sudo tailscale up --force-reauth"
    exit 0
  fi
fi

# 4. Join the Tailnet
if [ "${USE_AUTH_KEY}" = true ]; then
  # Headless / server mode: ephemerally decrypt SOPS auth key into memory (never saved to disk)
  TS_AUTHKEY=""
  if command -v sops >/dev/null 2>&1 && [ -f "${SECRET_FILE}" ]; then
    if [ -z "${SOPS_AGE_KEY_FILE:-}" ]; then
      if [ -f "${HOME}/.config/sops/age/keys.txt" ]; then
        export SOPS_AGE_KEY_FILE="${HOME}/.config/sops/age/keys.txt"
      elif [ -f "${HOME}/.ssh/id_ed25519" ]; then
        export SOPS_AGE_KEY_FILE="${HOME}/.ssh/id_ed25519"
      fi
    fi

    TS_AUTHKEY="$(sops --decrypt --extract '["tailscale"]["auth_key"]' "${SECRET_FILE}" 2>/dev/null || true)"

    if [ -z "${TS_AUTHKEY}" ] && [ -f "${HOME}/.ssh/id_ed25519" ]; then
      export SOPS_AGE_KEY_FILE="${HOME}/.ssh/id_ed25519"
      TS_AUTHKEY="$(sops --decrypt --extract '["tailscale"]["auth_key"]' "${SECRET_FILE}" 2>/dev/null || true)"
    fi
  fi

  if [ -n "${TS_AUTHKEY}" ]; then
    echo "==> Joining Tailnet as tagged device via SOPS-decrypted auth key (in-memory only)..."
    sudo tailscale up --auth-key="${TS_AUTHKEY}"
    unset TS_AUTHKEY
    echo "✅ Host successfully joined Tailscale (tagged device)!"
    tailscale status
    check_resolved_nm_wiring
  else
    echo "❌ Could not decrypt Tailscale auth key from ${SECRET_FILE}." >&2
    echo "👉 Ensure this host's SSH key is registered in .sops.yaml and secrets/tailscale.enc.yaml is re-encrypted." >&2
    exit 1
  fi
else
  # Default personal laptop mode: browser auth as your user (autogroup:member)
  echo "==> Joining Tailnet via interactive browser login (registers as your user / autogroup:member)..."
  echo "    ℹ️  This ensures Tailscale SSH works with your default ACL policy."
  echo "       (For headless tagged servers instead, use: $(basename "$0") --tagged)"
  sudo tailscale up
  echo "✅ Host successfully joined Tailscale!"
  tailscale status
  check_resolved_nm_wiring
fi
