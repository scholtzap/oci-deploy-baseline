#!/usr/bin/env bash
# Shared helpers for the OCI rsync composite action.
# Safe to source from tests; does not enable errexit by itself.

oci_trim() {
  local value="${1-}"
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  value="${value%$'\r'}"
  printf '%s' "$value"
}

oci_die() {
  printf '%s\n' "$*" >&2
  return 1
}

oci_has_dotdot() {
  local value="${1-}"
  case "/${value}/" in
    */../*) return 0 ;;
  esac
  return 1
}

oci_validate_host() {
  local host="${1-}"
  if [ -z "$host" ]; then
    oci_die "host is required" || return 1
  fi
  if [[ ! "$host" =~ ^[A-Za-z0-9._:-]+$ ]]; then
    oci_die "host contains unsupported characters" || return 1
  fi
  if [[ "$host" == -* ]]; then
    oci_die "host must not start with '-'" || return 1
  fi
}

oci_validate_user() {
  local user="${1-}"
  if [ -z "$user" ]; then
    oci_die "ssh_user is required" || return 1
  fi
  if [[ ! "$user" =~ ^[A-Za-z0-9._-]+$ ]]; then
    oci_die "ssh_user contains unsupported characters" || return 1
  fi
}

oci_validate_remote_path() {
  local path="${1-}"
  path="${path%/}"
  if [ -z "$path" ]; then
    oci_die "remote_path is required" || return 1
  fi
  if [[ "$path" != /* ]]; then
    oci_die "remote_path must be an absolute path" || return 1
  fi
  if oci_has_dotdot "$path"; then
    oci_die "remote_path must not contain '..'" || return 1
  fi
  if [[ "$path" == *$'\n'* ]]; then
    oci_die "remote_path must be a single line" || return 1
  fi
}

oci_validate_rel_path() {
  local path="${1-}"
  if [ -z "$path" ]; then
    oci_die "paths entries must not be empty" || return 1
  fi
  if [[ "$path" == /* ]]; then
    oci_die "paths entries must be relative: $path" || return 1
  fi
  if oci_has_dotdot "$path"; then
    oci_die "paths entries must not contain '..': $path" || return 1
  fi
}

oci_validate_local_path() {
  local path="${1-}"
  if [ -z "$path" ]; then
    oci_die "local_path is required" || return 1
  fi
  if oci_has_dotdot "$path"; then
    oci_die "local_path must not contain '..'" || return 1
  fi
}

oci_mask_secret() {
  local secret="${1-}"
  local line
  if [ -z "${GITHUB_ACTIONS:-}" ] || [ -z "$secret" ]; then
    return 0
  fi
  while IFS= read -r line || [ -n "$line" ]; do
    [ -z "$line" ] && continue
    printf '::add-mask::%s\n' "$line"
  done <<< "$secret"
}

oci_append_github_env() {
  local key="$1"
  local value="$2"
  if [ -n "${GITHUB_ENV:-}" ]; then
    printf '%s=%s\n' "$key" "$value" >> "$GITHUB_ENV"
  fi
}

oci_ssh_rsh() {
  # Single remote-shell string for rsync -e. Paths are expanded locally.
  printf 'ssh -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=%s/.ssh/known_hosts' "$HOME"
}
