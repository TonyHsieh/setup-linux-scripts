#!/usr/bin/env bash
# ==============================================================================
# register-host-key.sh
# Purpose: Authorize current host's SSH ed25519 key for SOPS multi-recipient encryption
# Allows new laptops/servers to decrypt secrets locally without plaintext keys.
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
SOPS_CONFIG="${SOPS_CONFIG:-${REPO_ROOT}/.sops.yaml}"
SECRET_FILE="${SECRET_FILE:-${REPO_ROOT}/secrets/tailscale.enc.yaml}"
SSH_PUBKEY_FILE="${SSH_PUBKEY_FILE:-${HOME}/.ssh/id_ed25519.pub}"
SSH_PRIVKEY_FILE="${SSH_PRIVKEY_FILE:-${HOME}/.ssh/id_ed25519}"

DO_COMMIT=false
ADD_KEY_ONLY=false
for arg in "$@"; do
  case "$arg" in
    --commit)
      DO_COMMIT=true
      ;;
    --add-key-only)
      ADD_KEY_ONLY=true
      ;;
  esac
done

# Ensure yq (Mike Farah yq v4 / yq-go) is discoverable
if ! command -v yq >/dev/null 2>&1 && [ -x "${HOME}/.nix-profile/bin/yq" ]; then
  export PATH="${HOME}/.nix-profile/bin:${PATH}"
fi

if ! command -v yq >/dev/null 2>&1; then
  echo "❌ Error: 'yq' (Mike Farah yq v4 / yq-go) is required to safely update ${SOPS_CONFIG}." >&2
  echo "   Install it via Nix / Home Manager (home/packages.nix) or ensure ~/.nix-profile/bin is in PATH." >&2
  exit 1
fi

if [ ! -f "${SOPS_CONFIG}" ]; then
  echo "❌ Error: SOPS config file not found at ${SOPS_CONFIG}" >&2
  exit 1
fi

echo "==> 🔑 Checking Host SSH Key for SOPS Authorization..."

# 1. Ensure SSH ed25519 keypair exists
if [ ! -f "$SSH_PUBKEY_FILE" ]; then
  echo "==> Generating new ed25519 SSH keypair at ${SSH_PRIVKEY_FILE}..."
  mkdir -p "$(dirname "${SSH_PRIVKEY_FILE}")"
  chmod 700 "$(dirname "${SSH_PRIVKEY_FILE}")"
  ssh-keygen -t ed25519 -N "" -f "${SSH_PRIVKEY_FILE}" -C "tailscale-$(hostname -s 2>/dev/null || echo 'host')"
fi

PUBKEY="$(awk '{print $1" "$2}' "${SSH_PUBKEY_FILE}" | tr -d '\r\n')"
KEY_COMMENT="$(awk '{print $3}' "${SSH_PUBKEY_FILE}" 2>/dev/null || echo "")"

if [ -z "$PUBKEY" ]; then
  echo "❌ Error: Could not read public key from ${SSH_PUBKEY_FILE}" >&2
  exit 1
fi

echo "    Host Public Key: ${PUBKEY:0:30}... (${KEY_COMMENT:-no-comment})"

# 2. Check if key is already in .creation_rules[0].age of .sops.yaml
EXISTING_AGE="$(yq '.creation_rules[0].age // ""' "${SOPS_CONFIG}")"
if grep -qF -- "${PUBKEY}" <<< "${EXISTING_AGE}"; then
  echo "✅ Host SSH key is already registered in ${SOPS_CONFIG}."
else
  echo "==> Registering host SSH key in ${SOPS_CONFIG}..."

  if ! yq -e '.creation_rules[0].age' "${SOPS_CONFIG}" >/dev/null 2>&1; then
    echo "❌ Error: Expected .creation_rules[0].age to exist in ${SOPS_CONFIG}." >&2
    exit 1
  fi

  TMP_CONFIG=""
  cleanup_tmp() {
    if [ -n "${TMP_CONFIG:-}" ] && [ -f "${TMP_CONFIG}" ]; then
      rm -f "${TMP_CONFIG}"
    fi
  }
  trap cleanup_tmp EXIT

  TMP_CONFIG="$(mktemp "$(dirname "${SOPS_CONFIG}")/.sops.yaml.XXXXXX")"
  NEW_KEY="${PUBKEY}" yq '(.creation_rules[0].age) |= (sub("[[:space:]]*,?[[:space:]]*$", "") + ", " + strenv(NEW_KEY))' "${SOPS_CONFIG}" > "${TMP_CONFIG}"

  if ! UPDATED_AGE="$(yq -e '.creation_rules[0].age' "${TMP_CONFIG}" 2>/dev/null)" || ! grep -qF -- "${PUBKEY}" <<< "${UPDATED_AGE}"; then
    echo "❌ Error: Validation failed — updated ${SOPS_CONFIG} is invalid YAML or missing the new key in .creation_rules[0].age." >&2
    exit 1
  fi

  chmod --reference="${SOPS_CONFIG}" "${TMP_CONFIG}" 2>/dev/null || chmod 644 "${TMP_CONFIG}"
  mv -f "${TMP_CONFIG}" "${SOPS_CONFIG}"
  TMP_CONFIG=""
  echo "✅ Added host SSH key to ${SOPS_CONFIG}"
fi

if [ "$ADD_KEY_ONLY" = true ]; then
  exit 0
fi

# 3. Test if machine can decrypt existing secrets to perform updatekeys
SOPS_KEY_ENV=""
if [ -z "${SOPS_AGE_KEY_FILE:-}" ]; then
  if [ -f "${HOME}/.config/sops/age/keys.txt" ]; then
    SOPS_KEY_ENV="${HOME}/.config/sops/age/keys.txt"
  elif [ -f "${SSH_PRIVKEY_FILE}" ]; then
    SOPS_KEY_ENV="${SSH_PRIVKEY_FILE}"
  fi
else
  SOPS_KEY_ENV="${SOPS_AGE_KEY_FILE}"
fi

CAN_DECRYPT=false
if [ -n "$SOPS_KEY_ENV" ] && [ -f "$SECRET_FILE" ]; then
  if SOPS_AGE_KEY_FILE="$SOPS_KEY_ENV" sops --decrypt "$SECRET_FILE" >/dev/null 2>&1; then
    CAN_DECRYPT=true
  fi
fi

if [ "$CAN_DECRYPT" = true ]; then
  echo "==> Re-encrypting secrets with newly updated recipient list..."
  SOPS_AGE_KEY_FILE="$SOPS_KEY_ENV" sops updatekeys -y "$SECRET_FILE"
  echo "🎉 Secret successfully re-encrypted! Current host is now fully authorized."

  if [ "$DO_COMMIT" = true ]; then
    echo "==> Committing updated .sops.yaml and secrets..."
    git -C "${REPO_ROOT}" add "${SOPS_CONFIG}" "${SECRET_FILE}"
    git -C "${REPO_ROOT}" commit -m "chore(sops): authorize host SSH key for $(hostname -s 2>/dev/null || echo 'new host')"
    echo "✅ Changes committed to git."
  fi
else
  echo ""
  echo "ℹ️  NOTICE: Host SSH key added to ${SOPS_CONFIG}."
  echo "👉 Because this is a new machine without pre-existing decryption keys,"
  echo "   please run one of the following to complete authorization:"
  echo "   1. Commit and push .sops.yaml to GitHub: git add .sops.yaml && git commit -m 'chore(sops): add host key' && git push"
  echo "   2. On an authorized machine (e.g. envy): git pull && sops updatekeys -y secrets/tailscale.enc.yaml && git commit -am 'chore: re-encrypt' && git push"
  echo "   3. Or allow the automated GitHub Actions rotation workflow to re-encrypt secrets for all recipients."
fi
