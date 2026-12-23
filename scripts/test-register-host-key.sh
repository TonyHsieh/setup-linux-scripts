#!/usr/bin/env bash
# ==============================================================================
# test-register-host-key.sh
# Purpose: Automated temp-file test suite for scripts/register-host-key.sh
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET_SCRIPT="${SCRIPT_DIR}/register-host-key.sh"

if ! command -v yq >/dev/null 2>&1 && [ -x "${HOME}/.nix-profile/bin/yq" ]; then
  export PATH="${HOME}/.nix-profile/bin:${PATH}"
fi

if ! command -v yq >/dev/null 2>&1; then
  echo "❌ Error: 'yq' (Mike Farah yq v4 / yq-go) is required to run this test suite." >&2
  exit 1
fi

TMPD="$(mktemp -d)"
trap 'rm -rf "$TMPD"' EXIT

TEST_PUBKEY_BODY="ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAITestHostKey00000000000000000000000000000001"
TEST_PUBKEY_FILE="${TMPD}/id_ed25519.pub"
TEST_PRIVKEY_FILE="${TMPD}/id_ed25519"
TEST_SECRET_FILE="${TMPD}/nonexistent.enc.yaml"

printf '%s test-host@example\n' "${TEST_PUBKEY_BODY}" > "${TEST_PUBKEY_FILE}"

PASS_COUNT=0

fail() {
  echo "❌ FAIL: $*" >&2
  exit 1
}

pass() {
  PASS_COUNT=$((PASS_COUNT + 1))
  echo "✅ PASS: $*"
}

run_register() {
  local cfg="$1"
  SOPS_CONFIG="${cfg}" \
  SECRET_FILE="${TEST_SECRET_FILE}" \
  SSH_PUBKEY_FILE="${TEST_PUBKEY_FILE}" \
  SSH_PRIVKEY_FILE="${TEST_PRIVKEY_FILE}" \
    bash "${TARGET_SCRIPT}" --add-key-only >/dev/null
}

# ------------------------------------------------------------------------------
# Test Case 1: Standard .sops.yaml (multi-line age: >- layout matching repo)
# ------------------------------------------------------------------------------
CASE1_DIR="${TMPD}/case1"
mkdir -p "${CASE1_DIR}"
CASE1_CFG="${CASE1_DIR}/.sops.yaml"
cat > "${CASE1_CFG}" <<'EOF'
# .sops.yaml - SOPS configuration for multi-recipient age & SSH encryption
# Documentation: docs/SOPS-AGE-Guide.md
creation_rules:
  - path_regex: secrets/.*\.enc\.ya?ml$
    age: >-
      age1k5z7amtmz0s6lr2388x5zcqfw3vypu3uk7v4rcuhlu4mlnk8a4uqjr6x07,
      ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAID/lNe5zgM/4RupoOVTw38BAtWvBOmt+RUvhDFnH2J5o,
      ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICyDMhsjd9GYBfS5jtN4CXDqk0TjroQz2VeeDqJSg6PJ
EOF

run_register "${CASE1_CFG}"

yq -e '.' "${CASE1_CFG}" >/dev/null || fail "Case 1: output is not valid YAML"
CASE1_AGE="$(yq -e '.creation_rules[0].age' "${CASE1_CFG}")"
grep -qF -- "age1k5z7amtmz0s6lr2388x5zcqfw3vypu3uk7v4rcuhlu4mlnk8a4uqjr6x07" <<< "${CASE1_AGE}" || fail "Case 1: missing original age key"
grep -qF -- "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAID/lNe5zgM/4RupoOVTw38BAtWvBOmt+RUvhDFnH2J5o" <<< "${CASE1_AGE}" || fail "Case 1: missing original SSH key 1"
grep -qF -- "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICyDMhsjd9GYBfS5jtN4CXDqk0TjroQz2VeeDqJSg6PJ" <<< "${CASE1_AGE}" || fail "Case 1: missing original SSH key 2"
grep -qF -- "${TEST_PUBKEY_BODY}" <<< "${CASE1_AGE}" || fail "Case 1: new host key not found in .creation_rules[0].age"
[ "$(yq -e '.creation_rules[0].path_regex' "${CASE1_CFG}")" = 'secrets/.*\.enc\.ya?ml$' ] || fail "Case 1: path_regex corrupted"
[ -z "$(find "${CASE1_DIR}" -maxdepth 1 -name '.sops.yaml.*')" ] || fail "Case 1: leftover temp file in config directory"
pass "Case 1: Standard multi-line age: >- .sops.yaml updated cleanly"

# ------------------------------------------------------------------------------
# Test Case 2: .sops.yaml with trailing comments after the last key
# ------------------------------------------------------------------------------
CASE2_DIR="${TMPD}/case2"
mkdir -p "${CASE2_DIR}"
CASE2_CFG="${CASE2_DIR}/.sops.yaml"
cat > "${CASE2_CFG}" <<'EOF'
# Header comment
creation_rules:
  - path_regex: secrets/.*\.enc\.ya?ml$
    age: >-
      age1k5z7amtmz0s6lr2388x5zcqfw3vypu3uk7v4rcuhlu4mlnk8a4uqjr6x07,
      ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAID/lNe5zgM/4RupoOVTw38BAtWvBOmt+RUvhDFnH2J5o
# Trailing comment after last key
# Second trailing comment line
EOF

run_register "${CASE2_CFG}"

yq -e '.' "${CASE2_CFG}" >/dev/null || fail "Case 2: output is not valid YAML"
CASE2_AGE="$(yq -e '.creation_rules[0].age' "${CASE2_CFG}")"
grep -qF -- "age1k5z7amtmz0s6lr2388x5zcqfw3vypu3uk7v4rcuhlu4mlnk8a4uqjr6x07" <<< "${CASE2_AGE}" || fail "Case 2: missing original age key"
grep -qF -- "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAID/lNe5zgM/4RupoOVTw38BAtWvBOmt+RUvhDFnH2J5o" <<< "${CASE2_AGE}" || fail "Case 2: missing original SSH key"
grep -qF -- "${TEST_PUBKEY_BODY}" <<< "${CASE2_AGE}" || fail "Case 2: new host key not found in .creation_rules[0].age"
if grep -qF -- "Trailing comment" <<< "${CASE2_AGE}"; then
  fail "Case 2: trailing comment leaked into .creation_rules[0].age"
fi
grep -qF -- "# Trailing comment after last key" "${CASE2_CFG}" || fail "Case 2: trailing comment 1 lost"
grep -qF -- "# Second trailing comment line" "${CASE2_CFG}" || fail "Case 2: trailing comment 2 lost"
if grep -qF -- "# Second trailing comment line," "${CASE2_CFG}"; then
  fail "Case 2: stray comma appended to trailing comment"
fi
pass "Case 2: Trailing comments preserved without YAML corruption"

# ------------------------------------------------------------------------------
# Test Case 3: .sops.yaml with TWO creation_rules entries
# ------------------------------------------------------------------------------
CASE3_DIR="${TMPD}/case3"
mkdir -p "${CASE3_DIR}"
CASE3_CFG="${CASE3_DIR}/.sops.yaml"
RULE1_ORIG_AGE="age1devonly000000000000000000000000000000000000000000000000000"
cat > "${CASE3_CFG}" <<'EOF'
creation_rules:
  - path_regex: secrets/prod/.*\.enc\.ya?ml$
    age: >-
      age1k5z7amtmz0s6lr2388x5zcqfw3vypu3uk7v4rcuhlu4mlnk8a4uqjr6x07,
      ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAID/lNe5zgM/4RupoOVTw38BAtWvBOmt+RUvhDFnH2J5o
  - path_regex: secrets/dev/.*\.enc\.ya?ml$
    age: >-
      age1devonly000000000000000000000000000000000000000000000000000
EOF

run_register "${CASE3_CFG}"

yq -e '.' "${CASE3_CFG}" >/dev/null || fail "Case 3: output is not valid YAML"
[ "$(yq -e '.creation_rules | length' "${CASE3_CFG}")" = "2" ] || fail "Case 3: expected 2 creation_rules entries"
CASE3_AGE0="$(yq -e '.creation_rules[0].age' "${CASE3_CFG}")"
CASE3_AGE1="$(yq -e '.creation_rules[1].age' "${CASE3_CFG}")"
grep -qF -- "${TEST_PUBKEY_BODY}" <<< "${CASE3_AGE0}" || fail "Case 3: new host key missing from .creation_rules[0].age"
[ "${CASE3_AGE1}" = "${RULE1_ORIG_AGE}" ] || fail "Case 3: .creation_rules[1].age was modified (got: ${CASE3_AGE1})"
if grep -qF -- "${TEST_PUBKEY_BODY}" <<< "${CASE3_AGE1}"; then
  fail "Case 3: new host key leaked into .creation_rules[1].age"
fi
pass "Case 3: Multiple creation_rules — only .creation_rules[0].age modified"

# ------------------------------------------------------------------------------
# Test Case 4: Idempotency — running a second time leaves file unchanged
# ------------------------------------------------------------------------------
CASE4_DIR="${TMPD}/case4"
mkdir -p "${CASE4_DIR}"
CASE4_CFG="${CASE4_DIR}/.sops.yaml"
CASE4_SNAPSHOT="${CASE4_DIR}/.sops.yaml.after-first-run"
cp "${CASE1_CFG}" "${CASE4_CFG}"
cp "${CASE4_CFG}" "${CASE4_SNAPSHOT}"

run_register "${CASE4_CFG}"

cmp -s "${CASE4_SNAPSHOT}" "${CASE4_CFG}" || fail "Case 4: second run modified .sops.yaml"
CASE4_AGE="$(yq -e '.creation_rules[0].age' "${CASE4_CFG}")"
KEY_COUNT="$(grep -oF -- "${TEST_PUBKEY_BODY}" <<< "${CASE4_AGE}" | wc -l | tr -d '[:space:]')"
[ "${KEY_COUNT}" = "1" ] || fail "Case 4: expected key once, found ${KEY_COUNT} times"
pass "Case 4: Idempotent second run left .sops.yaml unchanged without duplicating key"

echo ""
echo "🎉 All ${PASS_COUNT} register-host-key.sh tests passed!"
