#!/usr/bin/env bash
# Load the deploy key into ssh-agent and pin the remote host key.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

: "${OCI_SSH_KEY:?OCI_SSH_KEY is required}"
: "${HOST:?HOST is required}"

oci_validate_host "$HOST"
oci_mask_secret "$OCI_SSH_KEY"
oci_mask_secret "${OCI_SSH_PASSPHRASE:-}"

mkdir -p "${HOME}/.ssh"
chmod 700 "${HOME}/.ssh"

KEYFILE=$(mktemp)
ASKPASS=""
cleanup_setup() {
  rm -f "$KEYFILE"
  if [ -n "$ASKPASS" ]; then
    rm -f "$ASKPASS"
  fi
}
trap cleanup_setup EXIT

printf '%s\n' "$OCI_SSH_KEY" | tr -d '\r' > "$KEYFILE"
chmod 600 "$KEYFILE"

# ssh-agent -s prints export statements for the current shell.
eval "$(ssh-agent -s)"
oci_append_github_env "SSH_AUTH_SOCK" "$SSH_AUTH_SOCK"
oci_append_github_env "SSH_AGENT_PID" "$SSH_AGENT_PID"

if [ -n "${OCI_SSH_PASSPHRASE:-}" ]; then
  export OCI_SSH_PASSPHRASE
  ASKPASS=$(mktemp)
  # The askpass helper must expand OCI_SSH_PASSPHRASE at runtime, not now.
  # shellcheck disable=SC2016
  printf '%s\n' '#!/bin/sh' 'printf "%s\n" "$OCI_SSH_PASSPHRASE"' > "$ASKPASS"
  chmod 700 "$ASKPASS"
  DISPLAY=:0 SSH_ASKPASS="$ASKPASS" SSH_ASKPASS_REQUIRE=force \
    setsid -w ssh-add "$KEYFILE" </dev/null
else
  ssh-add "$KEYFILE"
fi
rm -f "$KEYFILE"

KNOWN_HOSTS_FILE="${HOME}/.ssh/known_hosts"
touch "$KNOWN_HOSTS_FILE"
chmod 644 "$KNOWN_HOSTS_FILE"

if [ -n "${KNOWN_HOSTS:-}" ]; then
  printf '%s\n' "$KNOWN_HOSTS" >> "$KNOWN_HOSTS_FILE"
else
  scanned=0
  attempt=1
  while [ "$attempt" -le 3 ]; do
    scan_out=$(mktemp)
    if ssh-keyscan -T 10 -H "$HOST" > "$scan_out" 2>/dev/null && [ -s "$scan_out" ]; then
      cat "$scan_out" >> "$KNOWN_HOSTS_FILE"
      scanned=1
      rm -f "$scan_out"
      break
    fi
    rm -f "$scan_out"
    attempt=$((attempt + 1))
    sleep "${OCI_KEYSCAN_RETRY_SLEEP:-2}"
  done
  if [ "$scanned" -ne 1 ]; then
    oci_die "ssh-keyscan failed for host; refusing to connect without a host key" || exit 1
  fi
fi
