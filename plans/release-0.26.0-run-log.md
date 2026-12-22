# Submariner 0.26.0 release run log

Timestamped record of each step of the 0.26.0 release (Y-stream). All times UTC.

Kept by hand alongside the Jira tracker: the tracker records step state, this file
records *when* each step ran, what evidence was checked, and what the outcome was.

**Version:** 0.26.0 · **Type:** Y-stream · **ACM:** 5.1 (confirmed with release owner)
**Tracker:** [ACM-53316](https://issues.redhat.com/browse/ACM-53316) · 19 subtasks ACM-53317…53337

## Status

| # | Step | State | Started | Finished | Evidence |
| - | ---- | ----- | ------- | -------- | -------- |
| 0 | Create release tracker | **done** | 2026-12-17 13:39 | 2026-12-17 13:52 | ACM-53316 + 19 subtasks (needed repair — see entry) |
| 1 | Create upstream release branches | **done** | | 2026-12-16 19:06 | `release-0.26` on all 5 repos; Jira recorded 2026-12-17 14:0x |
| 2 | Configure downstream | **done** | 2026-12-17 14:0x | 2026-12-21 09:00 | MR merged; both ReleasePlans deployed, matched to admissions |
| 3 | Tekton components | **1 blocker** | 2026-12-22 07:4x | | all 8 through SBOM; only task-refs left (#184, #185) |
| 3b | Tekton config PRs — bundle | not started | | | bundle PR #4385 merged; fixes go to `release-0.26` |
| 4 | Tekton tasks / EC violations | not started | | | |
| 4b | RPM lockfiles | not started | | | |
| 5 | CVE scan | not started | | | |
| 5b | Version labels | not started | | | |
| 6 | Cut upstream release (`v0.26.0`) | not started | | | tags absent as of 2026-12-17 11:30 |
| 7 | Bundle SHAs | not started | | | |
| 8 | Component stage release | not started | | | |
| 9 | Release notes | not started | | | |
| 10 | Apply component stage | not started | | | |
| 11 | FBC catalog update | not started | | | |
| 12 | FBC stage releases | not started | | | |
| 13 | Apply FBC stage | not started | | | |
| 14 | Share stage FBC with QE | not started | | | |
| 15 | Component prod release | not started | | | |
| 16 | Apply component prod | not started | | | |
| 17 | FBC prod releases | not started | | | |
| 18 | Apply FBC prod | not started | | | |
| 19 | Share prod FBC with QE | not started | | | |
| 20 | FBC templates → prod URLs | not started | | | |

## Entries

### 2026-12-22 11:15-11:45 - RPM blocker cleared; all 8 components through SBOM

`make setup-entitlements` was run. The fan-out then still failed the four RPM
components with "Repository access failed", pointing at subscription-manager -
misleading, since `make check-entitlements` passed all three checks.

**Real cause: no TERM in the VM.** `check-repo-access.sh` in the component repos opens
with `set -euo pipefail` then `R=$(tput setaf 1)`. A non-interactive `limactl shell`
sets no TERM, so tput exits non-zero and `set -e` kills the script before it tests a
single repository. Measured in the VM on a release-0.26 checkout:

| TERM | Result |
| ---- | ------ |
| unset | exit 2, four `tput: No value for $TERM` lines |
| `dumb` | exit 1, silent (no `setaf`) |
| `xterm` | exit 0, every repository OK on all four arches |

Fixed in `linux_vm_reexec` (second commit on PR #185): forward a colour-capable TERM,
keeping the caller's when usable, substituting for unset/`dumb`/`unknown`.

**Result.** All 8 components selected `release-0.26` and completed through SBOM.
Commits on `release-0.26`, nothing pushed, all trees clean: operator +5, submariner
+15, lighthouse +8, shipyard +6, subctl +4. RPM lockfiles generated and committed:
gateway 56 package URLs, globalnet 36, route-agent 127, nettest 80.

**One blocker left, now affecting all 8:** the pipeline patcher at the task-references
stage. Unchanged diagnosis - the bot's pins are newer than `data-acceptable-bundles`
carries, and they are already trusted by the gating policy, so the bump is unnecessary.
The script has no way to skip it.

### 2026-12-22 07:40–09:45 — Step 3 run; fan-out bug fixed; two blockers remain

**All 9 bot PRs are merged.** The four that were open on 12-21 merged later the same
day (operator#4386 12:54, lighthouse#2400 12:57, submariner#4338 13:03,
submariner#4337 13:48), all by `submariner-bot`. There is no longer a split: every
component takes the release-branch path.

**Prep.** No local `release-0.26` branches existed. The fan-out's fetch only updates
`origin/release-0.26`, while the inner script tests `refs/heads/release-0.26`, so the
local branches were created from origin in all five repos first.

**Bug found and fixed — branch selection ignored the branch.** First run put work on
five different targets. Root cause in `konflux-component-setup.sh`:

```bash
git ls-tree -r "$RELEASE_BRANCH" -- ".tekton/${COMPONENT}-${VERSION_DASH}-"*
```

`git ls-tree` does no pathspec globbing (it rejects `:(glob)` outright), so the literal
wildcard never matches. The check passed only when the **shell** expanded the glob —
which it can only do against the **checked-out worktree**. Branch choice therefore
depended on whatever the previous component left behind:

| Repo was on | Component | Glob expanded? | Picked |
| ----------- | --------- | -------------- | ------ |
| `release-0.24` | submariner-operator | no | bot branch |
| `fix-0.24-cves` | submariner-gateway | no | bot branch |
| `konflux-submariner-gateway-0-26` | submariner-globalnet | yes | release-0.26 |
| `release-0.26` | submariner-route-agent | yes | release-0.26 |
| `release-0.24` | lighthouse-agent | no | bot branch |
| `konflux-lighthouse-agent-0-26` | lighthouse-coredns | yes | release-0.26 |
| `devel` | nettest | no | bot branch |
| `release-0.24` | subctl | no | bot branch gone → died |

Work landed on merged-and-closed bot branches. Those commits were saved under
`refs/backup/step3-misplaced/*` in each repo, then all branches reset to origin and the
run repeated. Fix + regression test in
[PR #184](https://github.com/stolostron/submariner-release-management/pull/184);
`make test-konflux-setup` 119 → 121, no new shellcheck warnings. Second run: all 8
components selected `release-0.26` deterministically.

**Blocker A — the pipeline-patcher cannot resolve the bot's task pins.** Stops Step 9
(task refs) for submariner-operator, lighthouse-agent, lighthouse-coredns, subctl,
which otherwise completed Steps 2-8:

```text
Can't find oci://quay.io/konflux-ci/tekton-catalog/task-apply-tags:0.4.0
in the trusted task list. Aborting.
```

apply-tags is only the first alphabetically. Spot checks show `buildah-remote-oci-ta:0.17.0`
and `init:0.4.4` fail the same way, while `apply-tags:0.3.2` and
`ecosystem-cert-preflight-checks:0.2` resolve. The bot pins versions newer than
`data-acceptable-bundles:latest` carries.

**This is not an EC violation.** The gating policy is
`rhtap-releng-tenant/registry-standard`, whose data is
`oci::quay.io/redhat-konflux/policy-data:latest` — a *different* artifact from the one
the patcher reads. It sets `trusted_task_rules_enabled: true` and governs trust by
pattern:

- allow: `oci://quay.io/konflux-ci/tekton-catalog/task-*`
- deny, apply-tags only: `<0.2` (eff. 2026-08-06) and `<0.3` (eff. 2026-09-05)

So `apply-tags:0.4.0` is trusted by EC. Downgrading it to 0.3.2 would be a regression
toward the deny floor, and `skip-completed-steps.md` forbids proactive task bumps
anyway. The patcher is simply behind the rules-based trust model.

**Conclusion:** the bot's pins are current and EC-trusted; Step 9's bump is unnecessary
for 0.26. The script has no skip flag, so finishing these four needs either one or
accepting Steps 2-8 as complete.

EC does fail on the newest 0-26 snapshot
(`submariner-0-26-20261221-134852-000-ak`,
`submariner-enterprise-contract-registry-standard-0-26` = `TestFail`), but that
snapshot was built from the raw bot config — amd64-only, no hermetic, no SBOM — which
is what Step 3 adds. The EC log could not be retrieved (all 0-26 PipelineRuns pruned),
so the violation is unidentified; recheck after the Step 3 work rebuilds.

**Blocker B — RPM lockfiles need the Linux VM registered.** Stops Step 4 (RPM lockfile)
for submariner-gateway, submariner-globalnet, submariner-route-agent, nettest.
`konflux-component-setup.sh` has no VM delegation (unlike `rpm-lockfile-update.sh`), so
it dies on macOS with `subscription-manager not found`. The Lima VM
`submariner-release` is running, `make linux-vm-check` passes, and both repo trees are
mounted at their host paths — but the VM is not registered and the team password is not
cached, so `make setup-entitlements` must be run interactively.

**State.** Partial Step 3 work is committed on `release-0.26` in each repo, nothing
pushed, all trees clean: operator +5, submariner +4, lighthouse +8, shipyard +2,
subctl +4.

### 2026-12-21 09:00 — Step 2 complete; Step 3 ready, split across two branch targets

**Step 2 done.** The konflux-release-data MR merged. Verified independently: 26 overlay
files and both RPA files on `origin/main`; on the cluster both ReleasePlans exist for
application `submariner-0-26`, each matched to its own admission
(`stage→admission-stage-0-26`, `prod→admission-prod-0-26`), both with autorelease unset
(manual release retained). `configureDownstream` has no verifier, so it was advanced
with `--complete`; ACM-53321 transitioned to Resolved.

**Step 3 state.** 5 of the 9 Konflux bot PRs merged into `release-0.26` carrying the
bot's baseline config; the 4 that fail CI are still open.

**Correction (2026-12-22).** An earlier revision of this entry called the merges
premature and the Dockerfile reference wrong. Both were wrong:

- `konflux-component-setup.sh:333-337` checks the release branch **first** and prints
  `✅ Checked out: $RELEASE_BRANCH (bot PR already merged)`. Merged is the preferred
  path; the bot branch is the fallback.
- 0.25 went the same way: bot PR merged 2026-10-22, Jaanki's five Step 3 commits landed
  on `release-0.25` on 2026-10-28.
- `package/Dockerfile.nettest.konflux` does not exist on `release-0.26`. Step 3 creates
  it (cf. Jaanki's "Add Konflux Dockerfile for nettest"). The bot referenced the file
  that exists and was correct to do so.

| Component | Bot PR | State | `.tekton` on release-0.26 |
| --------- | ------ | ----- | ------------------------- |
| submariner-bundle | operator#4385 | merged | present |
| submariner-globalnet | submariner#4336 | merged | present |
| lighthouse-coredns | lighthouse#2399 | merged | present |
| nettest | shipyard#2761 | merged | present |
| subctl | subctl#2011 | merged | present |
| submariner-operator | operator#4386 | open, failing | absent |
| submariner-gateway | submariner#4337 | open, failing | absent |
| submariner-route-agent | submariner#4338 | open, failing | absent |
| lighthouse-agent | lighthouse#2400 | open, failing | absent |

The gap Step 3 has to close, `nettest-0-26-push.yaml` against the finished 0-25 file:

| Param | 0-25 (after Step 3) | 0-26 (bot baseline) |
| ----- | ------------------- | ------------------- |
| `build-platforms` | x86_64, arm64, ppc64le, s390x | x86_64 only |
| `dockerfile` | `package/Dockerfile.nettest.konflux` | `package/Dockerfile.nettest` |
| `prefetch-input` | RPM lockfile path | absent |
| `hermetic` | `"true"` | absent |
| `build-source-image` | `"true"` | absent |

subctl matches (x86_64 only, `package/Dockerfile.subctl`), so this is the baseline shape
and not one bad file. Measured consequence, pending Step 3:
`submariner-globalnet-0-26@sha256:f328ba30…` carries `linux/amd64` only, against four
platforms on `submariner-globalnet-0-25@sha256:8d2f2aa6…`.

The 4 open PRs are all `BEHIND` and failing `Konflux .../…-on-pull-request`,
`submariner-enterprise-contract-registry-standard-0-26` and `Vulnerability Scanning`.

Repair splits across two branch targets:

- 5 merged components → Step 3 runs on `release-0.26`, fixes land as a PR to it.
- 4 open components → Step 3 checks out the bot branch, fixes land in the bot PR.

`check_bot_branches` only inspects **submariner-operator**'s branches, and
`konflux-submariner-operator-0-26` still exists there, so the gate passes and speaks for
all 8 components without measuring per-repo state. Harmless here (the 5 fall through to
the correct release-branch path), but worth tightening.

### 2026-12-17 14:07 — Step 1 recorded, Step 2 run, push blocked

`scripts/autorelease.sh 0.26.0`, second run.

**Step 1** completion recorded against the now-existing subtask; `--dry-run` confirms
`✓ Create upstream release branches: done`.

**Step 2** `configure-downstream.sh 0.26.0` ran clean in
`~/konflux/konflux-release-data`, on branch `subm-configure-v0.26`:

| Commit | Contents |
| ------ | -------- |
| `5089fcabe7` | Add Submariner v0.26 overlay structure — 26 overlay files |
| `f7cdeb0050` | Enable v0.26 in tenant config — kustomization entry + 22 generated manifests |
| `59e76b1af1` | Add v0.26 stage/prod RPAs — 2 files |

51 files, 1033 insertions. The script's own verifications passed: intentions,
component count (9), product version, tag format. **ACM 5.1 confirmed in both RPAs**
(`product_version: "5.1"`), so PR #181's mapping is what drove the generated config.

**Blocked.** The conductor attempted an automatic push and failed:

```text
fatal: could not read Username for 'https://gitlab.cee.redhat.com': Device not configured
```

Nothing was pushed. Step 2 therefore stays incomplete in the tracker; it only
completes once the MR merges and ArgoCD deploys the ReleasePlans.

Note for future runs: `configure-downstream.sh` does not push, but `autorelease.sh`
attempts the push itself afterwards. Checking only the step script understates what a
run will try to do.

### 2026-12-17 13:39–13:52 — Tracker created, 18/19 subtasks failed, repaired

`scripts/autorelease.sh 0.26.0` from branch `release-0.26.0` (ACM 5.1 row + tracker
Activity Type fix cherry-picked).

**13:39** Parent **ACM-53316** created. Then 18 of 19 subtasks failed; only
"QE testing" (ACM-53317) succeeded. The conductor verified Step 1 externally but
could not record its Jira completion, and stopped.

**Cause.** Every failing subtask carried `assignee: "@me"`. acli resolves `@me` to
`712020:66e84431-…`, which Jira rejects:

```text
✗ Error: User '712020:66e84431-196f-4f2e-a45d-f30ca57c1023' cannot be assigned issues.
```

That is **not** the account acli is logged in as. acli authenticates as
`maafried@redhat.com`, and the real account — the one Jira records as reporter, and
which `atlassianUserInfo` returns — is `70121:eeb28307-…`, a different identity realm.
Creating the same subtask with the `70121:` id succeeds. "QE testing" survived only
because it is the one subtask built with no `assignee` field (no `--qe-assignee` was
passed), so Jira auto-assigned it to Prachi Yadav. The script discards create stderr,
so the run reported a bare "Failed to create" with no reason.

**Repair, 13:42–13:52.** 17 missing subtasks created with the `70121:` account id
(ACM-53321…53337) via a one-off script reusing the library's own `STEP_ORDER`,
`STEP_TITLES` and `_generate_subtask_description`, so they match what
`create_release_tracker` would have produced. ACM-53318 was created by a diagnostic
probe with a placeholder description; replaced with the generated one via
`update_subtask_description`. Nothing deleted.

**Verified final state:** parent + 19 subtasks, every one with component
`Multicluster Networking[ext]` (33720) and Activity Type **Product / Portfolio Work**
(10610) — the PR #180 fix confirmed working in production. All assigned to Maayan
Friedman except QE testing (Prachi Yadav).

**The parent's assignment was broken too.** It was created assigned to Esha Vig, the
Jira component owner, because the parent's `--assignee "@me"` flag also failed to
resolve — silently, since acli's flag does not abort the create the way the JSON
`assignee` field does. Maayan reassigned it by hand in the Jira web UI, which is why
two reads minutes apart disagreed. So `@me` broke assignment on **both** paths: loudly
on subtasks (create rejected) and quietly on the parent (component-owner default).
Setting `JIRA_TRACKER_ASSIGNEE` fixes both; the unassigned-retry fallback only covers
the subtask path, because the parent path never reports an error to retry on.

### 2026-12-17 11:30 — Upstream branch + rc1 state verified

Read-only verification, no writes.

`release-0.26` heads, and `v0.26.0-rc1` tags, which match them exactly:

| Repo | `release-0.26` head | `v0.26.0-rc1` |
| ---- | ------------------- | ------------- |
| submariner-operator | `56e661764d24` | `56e661764d24` |
| submariner | `cf89d0bec403` | `cf89d0bec403` |
| lighthouse | `50dfbcafd07c` | `50dfbcafd07c` |
| shipyard | `9fe279200ae2` | `9fe279200ae2` |
| subctl | `46f8e2c0d30e` | `46f8e2c0d30e` |

`v0.26.0-rc0` is on four repos; **subctl has no rc0 tag**. rc1 is complete on all five.

`v0.26.0` (GA) is absent on all five repos, so Step 6 has not run.

Upstream state machine, `submariner-io/releases`:

- #1582 Initiating release of 0.26.0-rc1 — merged 2026-12-16 12:16
- #1583 → admiral — merged 2026-12-16 12:44
- #1584 → projects — merged 2026-12-16 13:44
- #1585 → installers — merged 2026-12-16 15:10
- #1586 → **released** — merged 2026-12-16 19:06 ← final upstream step for rc1
- #1587 Harden the create-release skill with fixes from the 0.26 cycle — still OPEN

### 2026-12-17 ~11:00 — ACM 5.1 row added (uncommitted)

Branch `add-acm-5-1-for-0-26`, cut from `main`. `0.26 → ACM 5.1` added to
`scripts/lib/acm-version.sh`; six test fixtures that used 0.26 as the known-bad
version moved to 0.27.

Suites run, zero failing assertions: konflux-setup 122, autorelease 538,
release-note-review 204, conductor 176, tracker 149, version-labels.

Not committed. Not pushed.

### 2026-12-17 ~10:50 — Dry run

`scripts/autorelease.sh 0.26.0 --dry-run` — nothing written. Reported no tracker,
all steps pending, next up Step 1 then Step 2.

## Open items

- **Step 3 blocker A: patcher cannot resolve the bot's pins.** Not an EC violation —
  the pins are trusted by the gating policy. Decide whether to add a skip for Step 9 or
  accept Steps 2-8 for those four components. Do *not* downgrade apply-tags.
- **EC failure on the 0-26 snapshot is unexplained.** Log unavailable (runs pruned).
  Recheck once the Step 3 config lands and rebuilds.
- **Step 3 blocker B: register the Lima VM.** `make setup-entitlements` needs the team
  password typed interactively, then rerun the four RPM components.
- **PR #184** (branch-selection fix) awaiting `/approve` + `/lgtm`.
- **`check_bot_branches` only inspects submariner-operator.** It gates the fan-out over
  all 8 components from one repo's branch list. Correct outcome here by luck, not by
  measurement; worth making per-repo.
- **acli `@me` is broken for assignment, on both paths.** Root cause above. Fixed in the
  working tree: `JIRA_TRACKER_ASSIGNEE` overrides the assignee for parent and subtasks,
  and a subtask create rejected with "cannot be assigned issues" is retried unassigned
  rather than dropped. Needs its own PR. Two things still open:
  - The parent failure is **silent** — it lands on the component owner with no error, so
    nobody notices until they look. Consider verifying the parent's assignee after
    creation and warning when it is not the requested one.
  - Worth asking Jira admins why `maafried@redhat.com` resolves to a non-assignable
    `712020:` account through an acli API token, when the same person is
    `70121:eeb28307-…` to Jira itself.
- **Release scope.** rc1 is cut upstream; `v0.26.0` GA is not. Whether the downstream
  work targets the rc or waits for GA is a release-owner call.
- **Step 2 not started.** `configure-downstream.sh` opens an MR against
  `konflux-release-data`; holding for explicit go-ahead.
- **Branch.** Work is on `release-0.26.0` (= `main` + ACM 5.1 row + Activity Type fix +
  uncommitted assignee fix). The conductor warns that release YAMLs need `main` or a
  working branch cut from current `main` changing only `releases/`.
