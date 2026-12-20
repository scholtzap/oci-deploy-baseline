#!/usr/bin/env bash
# Unit and smoke tests for the OCI rsync composite action scripts.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=../scripts/lib.sh
source "${ROOT}/scripts/lib.sh"

PASS=0
FAIL=0

assert_eq() {
  local name="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$name" "$expected" "$actual" >&2
  fi
}

assert_ok() {
  local name="$1"
  shift
  if "$@"; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL %s (expected success)\n' "$name" >&2
  fi
}

assert_fail() {
  local name="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    FAIL=$((FAIL + 1))
    printf 'FAIL %s (expected failure)\n' "$name" >&2
  else
    PASS=$((PASS + 1))
  fi
}

# --- lib validators ---
assert_eq "trim spaces" "abc" "$(oci_trim '  abc  ')"
assert_eq "trim cr" "abc" "$(oci_trim $'abc\r')"

assert_ok "host ipv4" oci_validate_host "130.61.39.219"
assert_ok "host dns" oci_validate_host "vm.example.com"
assert_fail "host inject" oci_validate_host 'evil;id'
assert_fail "host space" oci_validate_host 'host name'
assert_fail "host empty" oci_validate_host ""

assert_ok "user ubuntu" oci_validate_user "ubuntu"
assert_fail "user inject" oci_validate_user 'ubuntu;id'

assert_ok "remote abs" oci_validate_remote_path "/opt/dify"
assert_ok "remote trailing slash" oci_validate_remote_path "/opt/dify/"
assert_fail "remote relative" oci_validate_remote_path "opt/dify"
assert_fail "remote dotdot" oci_validate_remote_path "/opt/../etc"

assert_ok "rel path nested" oci_validate_rel_path "infrastructure/systemd"
assert_fail "rel path abs" oci_validate_rel_path "/etc/passwd"
assert_fail "rel path dotdot" oci_validate_rel_path "../secret"

assert_ok "local default" oci_validate_local_path "."
assert_ok "local ./ " oci_validate_local_path "./"
assert_fail "local dotdot" oci_validate_local_path "../outside"

# --- mock tools for script smoke tests ---
WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT
MOCKBIN="${WORKDIR}/bin"
mkdir -p "$MOCKBIN" "${WORKDIR}/home/.ssh" "${WORKDIR}/src/legal-scraper" "${WORKDIR}/src/infrastructure/systemd"
printf 'hello\n' > "${WORKDIR}/src/legal-scraper/app.py"
printf 'unit\n' > "${WORKDIR}/src/infrastructure/systemd/foo.service"
printf 'root\n' > "${WORKDIR}/src/README.md"

cat > "${MOCKBIN}/ssh-agent" <<'EOF'
#!/usr/bin/env bash
if [ "${1:-}" = "-k" ]; then
  exit 0
fi
echo "SSH_AUTH_SOCK=${TMPDIR:-/tmp}/mock-agent.sock; export SSH_AUTH_SOCK;"
echo "SSH_AGENT_PID=4242; export SSH_AGENT_PID;"
echo "echo Agent pid 4242;"
EOF

cat > "${MOCKBIN}/ssh-add" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF

cat > "${MOCKBIN}/ssh-keyscan" <<'EOF'
#!/usr/bin/env bash
# Last argument is the host.
host="${@: -1}"
printf '|1|mockhash|mock=%s ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMockHostKeyForTestsOnly=\n' "$host"
EOF

cat > "${MOCKBIN}/ssh" <<'EOF'
#!/usr/bin/env bash
printf 'ssh' >> "${MOCK_LOG:?}"
for arg in "$@"; do
  printf ' %q' "$arg" >> "$MOCK_LOG"
done
printf '\n' >> "$MOCK_LOG"
exit 0
EOF

cat > "${MOCKBIN}/rsync" <<'EOF'
#!/usr/bin/env bash
printf 'rsync' >> "${MOCK_LOG:?}"
for arg in "$@"; do
  printf ' %q' "$arg" >> "$MOCK_LOG"
done
printf '\n' >> "$MOCK_LOG"
exit 0
EOF

chmod +x "${MOCKBIN}/"*

export PATH="${MOCKBIN}:${PATH}"
export HOME="${WORKDIR}/home"
export OCI_KEYSCAN_RETRY_SLEEP=0
export MOCK_LOG="${WORKDIR}/mock.log"
export GITHUB_ENV="${WORKDIR}/github.env"
: > "$GITHUB_ENV"
: > "$MOCK_LOG"

# --- setup-ssh smoke ---
export OCI_SSH_KEY=$'-----BEGIN TEST KEY-----\nabc\n-----END TEST KEY-----'
export OCI_SSH_PASSPHRASE=""
export HOST="130.61.39.219"
export KNOWN_HOSTS=""
if bash "${ROOT}/scripts/setup-ssh.sh"; then
  PASS=$((PASS + 1))
else
  FAIL=$((FAIL + 1))
  echo "FAIL setup-ssh.sh exited non-zero" >&2
fi
if grep -q 'SSH_AUTH_SOCK=' "$GITHUB_ENV" && grep -q 'mockhash' "${HOME}/.ssh/known_hosts"; then
  PASS=$((PASS + 1))
else
  FAIL=$((FAIL + 1))
  echo "FAIL setup-ssh.sh did not persist agent env or host key" >&2
fi

# pinned known_hosts skips keyscan
: > "${HOME}/.ssh/known_hosts"
export KNOWN_HOSTS="130.61.39.219 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPinnedHostKeyForTestsOnly="
# Make keyscan fail so a skip is observable.
cat > "${MOCKBIN}/ssh-keyscan" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
chmod +x "${MOCKBIN}/ssh-keyscan"
if bash "${ROOT}/scripts/setup-ssh.sh" && grep -q 'PinnedHostKeyForTestsOnly' "${HOME}/.ssh/known_hosts"; then
  PASS=$((PASS + 1))
else
  FAIL=$((FAIL + 1))
  echo "FAIL setup-ssh.sh did not honour known_hosts pin" >&2
fi

# restore keyscan and require failure when scan fails and no pin
export KNOWN_HOSTS=""
if bash "${ROOT}/scripts/setup-ssh.sh"; then
  FAIL=$((FAIL + 1))
  echo "FAIL setup-ssh.sh succeeded without host keys" >&2
else
  PASS=$((PASS + 1))
fi

# restore working keyscan for any later setup
cat > "${MOCKBIN}/ssh-keyscan" <<'EOF'
#!/usr/bin/env bash
host="${@: -1}"
printf '|1|mockhash|mock=%s ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMockHostKeyForTestsOnly=\n' "$host"
EOF
chmod +x "${MOCKBIN}/ssh-keyscan"

# --- rsync-remote smoke: avocado-style selective paths ---
: > "$MOCK_LOG"
export HOST="130.61.39.219"
export SSH_USER="ubuntu"
export REMOTE_ROOT="/opt/dify"
export LOCAL_PATH="."
export DELETE_FLAG="false"
export EXCLUDES=$'.git/\n.env\n'
export PATHS=$'legal-scraper\ninfrastructure/systemd\nmissing-dir\n'
(
  cd "${WORKDIR}/src"
  bash "${ROOT}/scripts/rsync-remote.sh"
)
if grep -q 'rsync' "$MOCK_LOG" && grep -q '/opt/dify/legal-scraper/' "$MOCK_LOG" && grep -q -- '--exclude=.git/' "$MOCK_LOG"; then
  PASS=$((PASS + 1))
else
  FAIL=$((FAIL + 1))
  echo "FAIL rsync-remote.sh selective paths" >&2
  cat "$MOCK_LOG" >&2 || true
fi
if grep -q -- '--delete' "$MOCK_LOG"; then
  FAIL=$((FAIL + 1))
  echo "FAIL delete flag applied when delete=false" >&2
else
  PASS=$((PASS + 1))
fi
if grep -q 'StrictHostKeyChecking=yes' "$MOCK_LOG"; then
  PASS=$((PASS + 1))
else
  FAIL=$((FAIL + 1))
  echo "FAIL rsync did not enforce StrictHostKeyChecking=yes" >&2
fi

# whole-tree mode with delete
: > "$MOCK_LOG"
export PATHS=""
export DELETE_FLAG="true"
export LOCAL_PATH="${WORKDIR}/src"
bash "${ROOT}/scripts/rsync-remote.sh"
if grep -q -- '--delete' "$MOCK_LOG" && grep -q '/opt/dify/' "$MOCK_LOG"; then
  PASS=$((PASS + 1))
else
  FAIL=$((FAIL + 1))
  echo "FAIL whole-tree rsync with delete" >&2
  cat "$MOCK_LOG" >&2 || true
fi

# reject path traversal in paths
export PATHS='../etc'
export DELETE_FLAG="false"
if bash "${ROOT}/scripts/rsync-remote.sh"; then
  FAIL=$((FAIL + 1))
  echo "FAIL rsync-remote.sh accepted .. path" >&2
else
  PASS=$((PASS + 1))
fi

# reject injected host
export PATHS=""
export HOST='127.0.0.1;id'
if bash "${ROOT}/scripts/rsync-remote.sh"; then
  FAIL=$((FAIL + 1))
  echo "FAIL rsync-remote.sh accepted injected host" >&2
else
  PASS=$((PASS + 1))
fi

# file path triggers quoted remote mkdir
: > "$MOCK_LOG"
export HOST="130.61.39.219"
export PATHS="README.md"
(
  cd "${WORKDIR}/src"
  bash "${ROOT}/scripts/rsync-remote.sh"
)
if grep -q 'ssh' "$MOCK_LOG" && grep -q 'mkdir' "$MOCK_LOG"; then
  PASS=$((PASS + 1))
else
  FAIL=$((FAIL + 1))
  echo "FAIL file path did not mkdir remote parent" >&2
  cat "$MOCK_LOG" >&2 || true
fi

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
if [ "$FAIL" -ne 0 ]; then
  exit 1
fi
