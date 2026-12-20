<!-- global-rules-pointer -->
> **Global rules:** `C:\Users\apsch\.claude\AGENTS.md` is the canonical global agent rules file on this machine (Windows, git, secrets, subagents). If your harness does not already load it globally, read it at the start of substantive work. Repo-specific rules below override it where they conflict.

# AGENTS.md — oci-deploy-baseline

## What this repo is

Shared GitHub composite action for OCI (Oracle Cloud Infrastructure) deployments: `scholtzap/oci-deploy-baseline@v1` (root `action.yml`). Consumed by other repos — it is not a standalone service.

## Layout

- `action.yml` — the composite action definition (the public interface)
- `scripts/` — bash invoked by `action.yml` (`setup-ssh.sh`, `rsync-remote.sh`, `stop-ssh.sh`)
- `tests/test_action.sh` — unit and smoke tests
- `docs/` — usage docs for consumers

## How to run

No local runtime. Local checks: `shellcheck -x -P SCRIPTDIR -P scripts scripts/*.sh tests/*.sh`, `actionlint`, `bash tests/test_action.sh`. Changes ship as version tags (`v1`) consumed by downstream workflows; bump deliberately and keep `action.yml` inputs backward-compatible for the tagged major.
