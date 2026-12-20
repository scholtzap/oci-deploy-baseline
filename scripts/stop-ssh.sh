#!/usr/bin/env bash
# Best-effort cleanup of the ssh-agent started by setup-ssh.sh.
set -euo pipefail

if [ -n "${SSH_AGENT_PID:-}" ]; then
  ssh-agent -k >/dev/null 2>&1 || true
fi
