---
name: configure-downstream
description: Configure Konflux for new Submariner version - creates overlays, tenant config, and RPAs for Y-stream releases.
version: 1.0.0
argument-hint: "<new-version>"
user-invocable: true
allowed-tools: Bash, Read, Glob
---

# Configure Downstream Release

Configures Konflux CI/CD for a new Submariner minor version (Y-stream releases).

**Invocation:**

```text
Claude: /release-management:configure-downstream 0.23
Codex:  $release-management:configure-downstream 0.23
```

`0.23.0` is also accepted and is reduced to its major/minor version.

**What it does:**

- Auto-detects previous version from existing overlays
- Creates feature branch (subm-configure-v0.23) from main
- Creates 3 commits with 49 total files:
  - Commit 1: 26 YAML overlay files
  - Commit 2: 22 auto-generated Kustomize manifests
  - Commit 3: 2 ReleasePlanAdmission files (stage + prod)
- Verifies all changes before committing
- Outputs push command and MR instructions

## Inputs and execution

The new Submariner version is required. Use exactly the value supplied by the
user; do not infer a release version.

Resolve the release-management root before running the operation. If
`${CLAUDE_PLUGIN_ROOT}` has been expanded to an absolute path, use that plugin
root. Otherwise, locate the checkout containing this `SKILL.md` and
`scripts/configure-downstream.sh`. Verify the script exists and is executable.

Run `scripts/configure-downstream.sh` with the supplied version as one argument.
Do not combine arguments into a shell string or use `eval`.

## No ACM version mapped yet

The script fails immediately, before touching any repository, when this
Y-stream has no recorded ACM version:

```text
❌ ERROR: No ACM version recorded for Submariner 0.Y.
   Confirm the ACM release with the release owner (don't guess it), then add
   a row for Y to acm_version_for.
```

Do not guess the ACM version yourself, and do not treat a Y.(minor-7) pattern
from older rows as reliable - it already broke once (0.25 maps to ACM 5.0, not
2.18). Ask the user (or the release owner, if different) to confirm the ACM
version for this Y-stream. Once they confirm it, run
`make add-acm-mapping VERSION=0.Y ACM=<confirmed-ACM-version>` to record it
and update the matching test coverage in one step, then re-run this skill.
