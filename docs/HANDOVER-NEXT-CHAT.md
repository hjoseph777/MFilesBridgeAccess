# Handover to the next Claude chat

Written 2026-11-22 19:57 (America/New_York) by Claude, at Harry's request. It replaces the 2026-11-16 handover (still in git history). Read this file, then `CLAUDE.md`, then the newest reports at the END of `docs/PROGRESS.md`, then the "Proven scope register" and the "Acme requirements, one row each" table in `docs/stepsTodemo.md`.

## 1. Kick-off prompt (paste this into the new chat)

```
Read docs/HANDOVER-NEXT-CHAT.md first, then CLAUDE.md, then the last ten "### Report:" entries at the end of docs/PROGRESS.md, then the "Proven scope register" and the "Acme requirements, one row each" table in docs/stepsTodemo.md.

Standing rules for this chat:
- Every configuration follows docs/ACME-REQUIREMENTS.md. In every design, build and report, map each ACME line touched to the design and name every deviation with its reason.
- Before any command or tool that connects to a vault (plan, dry run, readback, discovery), ask me to confirm M-Files Admin is online and wait.
- Live writes: you plan and dry-run; I approve and apply in the console; I say "done"; you read my Terminal panel, then run readback and discovery read-only.
- After every step: a full report in docs/PROGRESS.md (clock time), and update docs/stepsTodemo.md (tracker row, proven scope register, Acme status table).
- No commit unless I ask. No PRD edit unless I approve the text.

Next step: the Step 17l live cycle (automatic values). The fixture blueprints/spikes/automatic-values.json is design-approved. Confirm with me that Admin is online, then plan and dry-run it.
```

## 2. What this project is

MFilesBridgeAccess. An AI writes a JSON blueprint. PowerShell scripts check it (offline), plan it against the vault (read-only), and write only after Harry approves in the console. Readback verifies; rollback works from the journal.

```
blueprint -> bridge-check (offline) -> bridge-plan (read-only) -> dry run
-> Harry: bridge-approve.ps1 (types testVault) -> bridge-apply -Apply -Open<Capability>Guard
-> readback, discovery -> Harry: rollback approval and rollback -> readback, discovery at baseline
```

- Owner and decider: Harry Joseph. ACME is his M-Files certification exercise (contracts and NDAs).
- Repo: `C:\Users\50594893\OneDrive - Xerox\Documents\Xerox\MFilesBridgeAccess`. M-Files 26.10, pwsh 7, Python 3.13.
- Write target: `testVault` only, GUID `{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}`.
- Roles now: Claude builds (code, tests, fixtures, reports) and runs read-only vault commands after Harry confirms Admin online; Harry approves, applies and rolls back in his console and confirms maturity levels. The VS Code AI (Copilot) is optional.

## 3. Rules (summary; `CLAUDE.md` and `docs/PRD.md` section 10 win)

1. Write only to `testVault`. Dry run is the default; writes only through approve plus apply or rollback in Harry's console.
2. Ask Harry to confirm M-Files Admin is online before any vault-connected command, and wait.
3. No commit, push or `git add` unless Harry asks. GitHub is disabled: commits stay local, never push.
4. No `docs/PRD.md` edit unless Harry approves the text ("approve" plus "add it to the PRD" pattern; D52 row extensions).
5. `.ps1` files pure ASCII; run `scripts\check-ascii.ps1` after every edit.
6. Reflection first: check every COM member in `IngestionPropertiesMfiles\Interop.MFilesAPI.dll` before using it.
7. Labels: "Confirmed" only for what you ran or read; otherwise "Not verified".
8. Never print secrets or encoded error blobs (give a one-line summary).
9. Harry's standing rule (2026-11-22): every configuration follows the ACME requirements; map lines, name deviations, smallest deviation, ACME wins over outside advice (also in Claude's memory).
10. Each new capability goes: design review with a D52 draft (step `-0`, docs only), Harry approves decisions and the D52 text, offline build behind a new closed switch and an exact spike scope, Harry approves the fixture design, live cycle, Harry confirms level 4.

## 4. Where we are (2026-11-22 19:57)

Vault: at baseline. Last discovery `local\discovery\7ed8a4e5-105f-4108-b273-e374ef782f2f`: value lists 11, object types 7, property definitions 96, classes 7, workflows 0, user groups 2, named ACLs 4, unresolved links 0.

Commits (local): `cfac6e2` (Steps 17g live, 17h, 17i, 17j) and `0852268` (its report). Not committed yet: Step 17k (views), 17k-fix (searchable properties), 17l (automatic values offline build), all docs since `0852268`. Untracked gate folders left out by Harry's decision: `d58-step15a-gate-10`, `wp3-gate-5`, `wp3-gate-6`.

Proven live with rollback, level 4 confirmed by Harry (configuration level; behaviour on objects is untested everywhere):

| Step | Capability | ACME | Switch | Plan |
|---|---|---|---|---|
| 17e/17f | Fixed-group transition permission; state "Set permissions" action (edit lock) | 1.3.6, 1.3.7 | `-OpenPermissionGuard`, `-OpenSetPermissionsGuard` | `382b3f8c`, `610bd667` |
| 18c | Entry transition (FromState 0) | supports 1.3.3 | `-OpenEntryTransitionGuard` | `d625ee81` |
| 17g | Automatic transitions with a property criterion (EUR 50,000 routing) | 1.3.6 | `-OpenTransitionCriteriaGuard` | `b6c00e1c` |
| 17h | State preconditions "is not missing" (dates at signing) | 1.3.6, 1.3.7 | `-OpenPreconditionGuard` | `f2de0bbe` |
| 17i | "Create separate assignment" to a group, automatic move on completion (parallel review) | 1.3.5 | `-OpenAssignmentGuard` | `2d657335` |
| 17j | Automatic transitions on days to a date (expiry) | 1.3.8 | `-OpenDateCriteriaGuard` | `b7108c43` |
| 17k (+fix) | Common views with state conditions and grouping; every bridge-created property searchable | 1.3.10 | `-OpenViewGuard` | `c3fc8b59` |

Groups for these spikes: `blueprints\spikes\state-permissions-groups.json` with `-OpenGroupGuard` (create first, roll back last).

Decisions in force (details in PROGRESS reports):
- People fields stay Employee lookups (17k-0 D1 c). Deviations: fixed reviewers group (1.3.5), fixed signer recipient (1.3.6), fixed owner group or recipient (1.3.8), "My Service Agreements" by creator (1.3.10), no Contract Owner default (1.3.4).
- Rejection in parallel review is a manual "Return to draft" (17i D3).
- EUR 50,000: exactly 50,000 goes to Contract Managers; labels "> EUR 50k" and "<= EUR 50k" in the Acme build.
- Property Calculator v2 is off the ACME path (not needed).
- Data-model gaps to add in the Acme build: Contract Manager flag and Role list on Employee; Contract Title properties per class.

## 5. Next steps, in order

1. Step 17l live cycle. Fixture `blueprints\spikes\automatic-values.json` (design approved). Ask Admin online; then:
   ```powershell
   pwsh -NoProfile -File .\scripts\bridge-plan.ps1 -BlueprintPath '.\blueprints\spikes\automatic-values.json'
   pwsh -NoProfile -File .\scripts\bridge-apply.ps1 -PlanId <PLAN_ID>
   ```
   Harry: `bridge-approve.ps1 -PlanId <PLAN_ID>` then `bridge-apply.ps1 -PlanId <PLAN_ID> -Apply -OpenAutoValueGuard -ApprovalFile ".\local\approvals\<PLAN_ID>.apply.json"`. Expected 8 creates plus Document reused; readback 8 `match`. Live questions: does the server keep `%PROPERTY_<id>%` placeholders and the auto-number; which `UpdateType` it reports. Then rollback and baseline check, tracker and register update, level confirmation.
2. Commit Steps 17k, 17k-fix, 17l and docs when Harry asks.
3. Small D52 extension: class condition in views (needed for the Service Agreement views).
4. Defaults: Document Date by a Metadata Card default rule (design step).
5. Employee data model (Contract Manager flag, Role list), then the Contract Owner lookup filter (`IPropertyDef.StaticFilter`).
6. Named ACLs (1.3.3), not designed yet.
7. Acme build: merge the proven pieces into the Acme blueprint with the ACME labels and states; one combined D52 decision for tests on objects (routing, enforcement, tasks, firing, view contents).

## 6. Working notes (what bites)

- Bash heredocs with backticks or `\` before a backtick fail in this shell. Write report text to a scratchpad file with the Write tool, then append it with `cat`. Stamp times from `date`.
- Older tests import bridge-apply functions by name (`test-step17d-permissions.ps1`, `test-workflow-aliases.ps1`); a new helper called from a shared path must be added to their import lists.
- Gate: `run-gate.ps1 -Package d58-step15a`, compare with `compare-baseline.ps1 -Baseline wp0-run-2 -Current <run>` (22/22, 20/20). The `wp3` package fails in `test-apply.ps1`; that failure is pre-existing (fails the same at HEAD).
- Regression set used for every build: entry-transition, 18b, 17d, 17d2, 17e-prep2, 17e-fix, 17f, workflow-aliases, 17g, 17h, 17i, 17j, 17k, 17l, and d58 10e, 13b3, 14c.
- Harry's terminal: read it with the terminal read tool when he says "done"; if it does not show the run, check `local\applied\<plan>.json` status and `local\approvals\` before saying anything.
- Each new spike scope function must reject everything except its exact fixture shape; dry runs need no switch; writers re-check the switch and scope.

## 7. Key files

| File | Purpose |
|---|---|
| `docs/PROGRESS.md` | Every step's full report (evidence), newest at the end |
| `docs/stepsTodemo.md` | Tracker, proven scope register, Acme status table (keep updated each step) |
| `docs/PRD.md` | Approved scope; D52 row holds every narrow extension |
| `docs/ACME-REQUIREMENTS.md` | The requirements |
| `scripts/bridge-check.ps1`, `bridge-plan.ps1`, `bridge-apply.ps1` | The bridge |
| `blueprints/spikes/*.json` | Spike fixtures (ZZ_SPIKE_) |
| `scripts/spikes/test-step*.ps1` | Offline tests with COM-like fakes |
