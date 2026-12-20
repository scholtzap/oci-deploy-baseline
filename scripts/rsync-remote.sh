#!/usr/bin/env bash
# Rsync local path(s) to the remote host using the agent from setup-ssh.sh.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib.sh
source "${SCRIPT_DIR}/lib.sh"

: "${HOST:?HOST is required}"
: "${SSH_USER:?SSH_USER is required}"
: "${REMOTE_ROOT:?REMOTE_ROOT is required}"
: "${LOCAL_PATH:?LOCAL_PATH is required}"

oci_validate_host "$HOST"
oci_validate_user "$SSH_USER"
oci_validate_remote_path "$REMOTE_ROOT"
oci_validate_local_path "$LOCAL_PATH"

USER_HOST="${SSH_USER}@${HOST}"
REMOTE_ROOT="${REMOTE_ROOT%/}"
RSYNC_RSH=$(oci_ssh_rsh)

RSYNC_ARGS=(-az -s)
if [ "${DELETE_FLAG:-false}" = "true" ]; then
  RSYNC_ARGS+=(--delete)
fi

while IFS= read -r line || [ -n "$line" ]; do
  line=$(oci_trim "$line")
  [ -z "$line" ] && continue
  RSYNC_ARGS+=(--exclude="$line")
done <<< "${EXCLUDES:-}"

ssh_remote() {
  ssh -o BatchMode=yes -o StrictHostKeyChecking=yes \
    -o "UserKnownHostsFile=${HOME}/.ssh/known_hosts" \
    "$USER_HOST" "$@"
}

remote_mkdir() {
  local dir="$1"
  local quoted
  quoted=$(printf '%q' "$dir")
  ssh_remote "mkdir -p -- ${quoted}"
}

do_rsync() {
  local src="$1"
  local dest="$2"
  echo "rsync → ${dest}"
  rsync "${RSYNC_ARGS[@]}" -e "$RSYNC_RSH" "$src" "$dest"
}

if [ -n "${PATHS//[[:space:]]/}" ]; then
  while IFS= read -r p || [ -n "$p" ]; do
    p=$(oci_trim "$p")
    [ -z "$p" ] && continue
    oci_validate_rel_path "$p"
    if [ ! -e "$p" ]; then
      echo "skip missing path: $p"
      continue
    fi
    if [ -d "$p" ]; then
      do_rsync "${p}/" "${USER_HOST}:${REMOTE_ROOT}/${p}/"
    else
      remote_mkdir "$(dirname "${REMOTE_ROOT}/${p}")"
      do_rsync "$p" "${USER_HOST}:${REMOTE_ROOT}/${p}"
    fi
  done <<< "$PATHS"
else
  src="$LOCAL_PATH"
  if [ ! -e "$src" ]; then
    oci_die "local_path does not exist: $src" || exit 1
  fi
  if [ -d "$src" ]; then
    do_rsync "${src%/}/" "${USER_HOST}:${REMOTE_ROOT}/"
  else
    do_rsync "$src" "${USER_HOST}:${REMOTE_ROOT}/"
  fi
fi

echo "rsync complete"
