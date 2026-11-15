# MFilesBridgeAccess: architecture and rules

This folder is a standalone copy of the M-Files workflow bridge from `ProvisioningAI` (extracted 2026-11-10). It takes a workflow JSON spec, validates it, prints a dry-run plan, and on `-Apply` creates the workflow over the M-Files COM API.

The scripts were copied byte for byte. Since then, `create-workflow-from-spec.ps1` has diverged from the archive in three ways (2026-11-10). The duplicate-name check is wrapped in `@()`. Both rollback modes write an audit folder. The rollback hint printed after a create uses full paths. The other three scripts are still identical to the archive.

Every passage below marked **Quoted** is verbatim, and its source path and line numbers point into `C:\Users\Owner\Xerox\ProvisioningAI` as it stood at commit `57f9aad`, plus its uncommitted working tree on 2026-11-10. Text not marked as quoted is explanatory.

## Contents of this folder

| Path | Role |
|---|---|
| `scripts/create-workflow-from-spec.ps1` | Validates a spec, plans, and with `-Apply` creates the workflow. Also has `-RollbackWorkflowId` and `-RollbackPropertyId`. |
| `scripts/_mfiles-common.ps1` | Dot-sourced by both scripts; sets console output encoding. |
| `scripts/test-connection.ps1` | Connection smoke test. |
| `scripts/check-ascii.ps1` | Fails if any `.ps1` in this folder has a byte above 0x7F. |
| `.githooks/pre-commit` | Runs `check-ascii.ps1` before each commit. |
| `uix/workflow-canvas/` | The spec format's home: the canvas UI, `sample-workflow.json`, `specs/`, and `specs/PROMPT_TEMPLATE.md`. |
| `rollback/` | `create-workflow-from-spec.ps1 -Apply` writes its audit folder here (`<timestamp>_create-workflow/`). |

**Runtime requirements:**
- The M-Files COM API (`MFilesAPI.*`) installed on the machine.
- A reachable M-Files server (default `localhost:2266`, Windows SSO).
- PowerShell 7, or Windows PowerShell 5.1.

## 1. Plan/apply and dry-run-first rules

**Quoted:** `CLAUDE.md`, lines 902-904:

> ### 4.5 Plan/Apply
>
> All provisioning operations generate a plan for operator approval before any COM write. Maintain rollback checkpoints. No writes without an approval record and a timestamp.

**Quoted:** `CLAUDE.md`, line 909. This is about NVS writes specifically, and it is the reason the script keeps its own audit file:

> 1. **NVS writes generate zero vault event-log entries.** Confirmed twice — `EventLogOperations.GetIDRange().MaxID` was identical before and after both the Phase 1 round-trip write and the Phase 2 Destination Vault GUID patch. The vault provides no audit trail for `SetNamedValues` calls. Self-maintained audit logging (timestamp, vault GUID, namespace/key, before/after hash, intended change, human authorization) is therefore **mandatory, not optional**, for every config write the provisioning engine ever makes — there is nothing to fall back on if that logging is skipped.

`CLAUDE.md` lines 906 and 910-913 (cross-vault validators, byte-faithful NVS writes, app reload, `SetNamedValuesIfUnmodified`) concern NVS and VAF configuration writes, which this bridge does not make. They are not quoted here.

**Quoted:** `MfilesProperties.md`, lines 419-428. The script's own header cites this as its "dry-run-first" source:

> **Decision 8 — the COM emitter is moved into V1 scope; CLAUDE.md §1A's read-only boundary is formally lifted for this phase, under explicit write-safety conditions.** CLAUDE.md §1A draws a hard line between STAGE V1 (read-only; "Writes nothing to any vault or SQL database") and STAGE V2 (writes, gated behind plan/apply), calling it explicitly "a SAFETY boundary, not just a sequence." This decision crosses that line for the COM emitter specifically — the one component whose whole purpose is writing a workflow into a real vault via COM. CLAUDE.md §2.4's "Studio writes to M-Files" tension and this document's own Decision 4 both anticipated this build without resolving when it could start; this decision is that resolution.
>
> Conditions attached, per this decision, not separable from it:
>
> - **Target vault: Conformity only** — not Approbation, not any production-adjacent vault beyond the one already used throughout this project's write-protocol work (§4.5's proven `SetNamedValues`/NVS mechanism), under the same standing "working copy only, never the demo baseline" rule CLAUDE.md §2.3's config-write milestones already operated under.
> - **Additive-only.** The emitter may create new states/transitions in this phase; it does not modify or delete existing ones.
> - **Dry-run-first.** Every real write is preceded by a dry-run/plan pass the operator reviews before anything touches the vault — the same shape as this document's own Decision 4 (refuse-by-default, explicit override required) and CLAUDE.md §4.5's plan/apply requirement.
> - **An explicit rollback plan is required before any real write**, not written after the fact — CLAUDE.md §4.5 already established that NVS/config writes leave no vault-side audit trail, so self-maintained rollback capability is mandatory here for the same reason, not a new precaution invented for this decision.
>
> **This decision does not reopen or resolve CLAUDE.md §1A's broader V1/V2 framing project-wide.** It is scoped narrowly to the COM emitter, under the conditions above, and should not be read as license to advance any other write capability into V1 without its own equally explicit decision — the same creep this project's own §1A already warns against ("Do not advance any writing capability into V1 because 'it's just a rewire'") applies with equal force here: this decision authorizes exactly what it says, not a general precedent.

How the script implements these rules (from its code, not quoted):
- Without `-Apply`, every mode exits 0 after printing the plan and writes nothing.
- `-Apply` writes `rollback/<timestamp>_create-workflow/audit.json`. A rollback with `-Apply` writes `rollback/<timestamp>_rollback-workflow/` or `_rollback-property/`, holding `audit.json` and `spec.json`. The audit is saved as `started` before the delete, then updated to `deleted` or `failed: ...`.
- Both rollback switches refuse to act unless the target's name matches the spec.

### Permitted target for this folder (updated 2026-11-12; prior decision 2026-11-10)

This bridge's permitted target vault is **`testVault`**. The earlier `test` vault is separate (GUID `{A81EA5C5-46E7-43B7-825C-89C658900A74}`); that GUID does not identify `testVault`. Record the `testVault` GUID in `docs/PROGRESS.md` before any write. For this folder, the permitted target replaces the "Target vault: Conformity only" condition in the Decision 8 quote above. The quote stays verbatim as the historical source, and its other conditions still apply: additive-only, dry-run-first, and a rollback plan before any real write. Writing to any other vault needs a new, explicit decision recorded here.

## 2. LayoutData format

**Quoted:** `discovering.md`, lines 551-584 (section 9.1):

> ### 9.1 State position (§8.1) — FOUND
>
> `IWorkflowAdmin.LayoutData` (a `String`, both a getter and a setter, confirmed
> via reflection) holds a real JSON document, one per workflow, read for real
> off Conformity_CP1's "Conformity" workflow (ID 103):
>
> ```json
> {
>   "version": "1.8",
>   "stateLayout": [
>     { "GUID": "{00000000-0000-0000-0000-000000000000}", "x": "-956.00", "y": "-345.00" },
>     { "GUID": "{EF586350-6D7D-4D4C-85CA-EC4A674D0FB4}", "x": "625.00", "y": "-325.00" }
>   ],
>   "transitionLayout": [ /* see 9.3 */ ],
>   "scale": "1.05", "xposition": "43", "yposition": "3"
> }
> ```
>
> `stateLayout` has one `{GUID, x, y}` entry per state — genuine, persisted
> diagram position, keyed by state GUID. **48 entries observed against Stage 5's
> already-known 47 real states for this workflow** — not a discrepancy: the
> extra entry is `GUID: {00000000-...}` (all-zero), the same all-zero-GUID
> convention `WorkflowScanner.cs`'s own comment documents for M-Files' entry/exit
> markers (`FromStateMFilesId == 0`). It's the diagram's rendering position for
> the workflow's own start marker, not a 48th real state. **Stage 1 needs to
> filter this row out the same way `WorkflowScanner.cs` already filters
> `FromStateMFilesId == 0`/`ToStateMFilesId == 0`, or per-vault state counts
> between `conformity.json` and `conformity_cp1_schema.json` will be off by
> one.**
>
> A second, essentially-empty workflow on the same vault ("Conformity - Copy -
> Copy2", ID 109) confirmed the schema generalizes: same four top-level keys,
> `stateLayout: []`/`transitionLayout: []` when nothing's been laid out.

**Quoted:** `discovering.md`, lines 621-640 (section 9.4, first part):

> ### 9.4 Bezier/curve geometry (§8.3) — FOUND, resolved: genuinely stored, not purely client-computed
>
> This is the one the addendum specifically flagged as "could go either way."
> It resolved toward the side the Mermaid-canvas precedent argued against:
>
> Each `transitionLayout` entry, read for real off Conformity_CP1, looks like
> this (four consecutive real entries, unedited):
>
> ```json
> {"id":"22","fromGUID":"{EF586350-...}","toGUID":"{90EE3A77-...}","isAutomatic":true,
>  "path":[763.81,-297.39, 791.75,-297.63, 819.69,-297.84, 847.60,-298.10]}
> {"id":"23","fromGUID":"{EF586350-...}","toGUID":"{D376BBCA-...}","isAutomatic":true,
>  "path":[705.64,-317.37, 736.03,-401.32, 787.53,-554.85, 891.14,-620.52]}
> ```
>
> `path` is a flat array of X/Y coordinate pairs — **every real transition
> observed carried exactly 4 points (8 numbers)**, not just start/end. That
> rules out "purely computed at render time with no backing data" outright:
> real, non-trivial geometry is persisted per transition and retrievable
> read-only via the same `GetWorkflowsAdmin()` call Stage 5 already makes.

**Quoted:** `discovering.md`, lines 852-862 (section 11.2):

> ### 11.2 A real schema gap this pass found — `LayoutData` has a fourth state, not three
>
> §9.1's schema only accounted for null vs. a populated JSON blob. This pass's
> second workflow (112, the pushed artifact — see the scoping note above) has
> `LayoutData` **non-null but an empty string** (`length: 0`) — not valid JSON,
> crashed a naive `JsonDocument.Parse` outright. **Stage 1's `LayoutData` read
> needs to branch on four states, not two: null (never laid out), empty string
> (present but blank — this project's own push path currently produces this),
> valid JSON with empty arrays (CP1's own near-empty second workflow, §9.1),
> and valid JSON with real data.** A parser that only handles "null or valid
> JSON" will throw on real vault data, confirmed live, not theoretical.

**Observed since, not part of the quoted sources.** From `ProvisioningAI/rollback/bridge-test-2026-11-10_083603/layout-check-report.md` and `layout-recheck-report.md`, on the `test` vault, 2026-11-10:
- After a Save in M-Files Admin, a workflow that this script wrote with `stateLayout` only (and `transitionLayout: []`) gained:
  - a `(no state)` entry under the all-zero GUID
  - one `transitionLayout` entry per transition, each with 4 points and `isAutomatic`
- `x`/`y` are stored as strings, and `path` values as numbers.

## 3. Known limits

**Quoted:** `scripts/create-workflow-from-spec.ps1`, lines 27-32 in the source and lines 30-35 in this copy (same text):

> Known limits, deliberately not papered over:
> - No initial state is flagged. MFStateFlags has only None/TechnicalState - setting 1 (as
>   push-to-vault.ps1 does) marks a technical state, not an initial one.
> - Diagram positions go into IWorkflowAdmin.LayoutData (stateLayout only; transition paths
>   are left for M-Files Admin to route). The format is reverse-engineered from real vaults
>   (discovering.md section 9), never written before this script - -SkipLayout leaves it out.

**Quoted:** the same file, lines 19-21 in the source and lines 22-24 in this copy, on transitions:

> - "automatic": true REQUIRES a "condition" ({ property, operator, value }). It becomes an
>   M-Files "criteria fulfilled" transition (TriggerMode 4) that fires when the condition holds.
>   An automatic transition without a condition is rejected, because it would fire on every object.

The comments mention `push-to-vault.ps1`, `CLAUDE.md`, `MfilesProperties.md`, `discovering.md` and `skills.md`. Those files are **not** in this folder; they live in `ProvisioningAI`. The references are comment-only, and the scripts do not read them.

## 4. Known issue: the sample spec fails validation

`uix/workflow-canvas/sample-workflow.json` ("Canvas Sample - Invoice Approval") marks 4 transitions `"automatic": true` without a `"condition"`:
- `received -> vendor-check`
- `vendor-check -> review`
- `vendor-check -> vendor-fix`
- `approved -> erp`

The validator (`Test-Spec`, `scripts/create-workflow-from-spec.ps1` line 89) rejects each of these. Validation runs **before** the script connects to M-Files (line 110 throws; the connection starts at line 113), so the sample fails with `Invalid spec` and exit 1, without contacting the vault. The sample is deliberately left unedited. Use a spec from `uix/workflow-canvas/specs/`, or fix the sample in a separate change.

## 5. Encoding rule

Every `.ps1` file in this folder is **ASCII only, with no BOM**. `scripts/check-ascii.ps1` enforces this, and `.githooks/pre-commit` runs it once hooks are enabled (`git config core.hooksPath .githooks`, already set in this repo).

**Quoted:** `scripts/check-ascii.ps1`, lines 6-7 (the reason):

> Windows PowerShell 5.1 reads a BOM-less script as Windows-1252, so one em dash
> is enough to break parsing.

**Quoted:** `ProvisioningAI/docs/encoding-check-report.md`, line 11 (the evidence):

> - Before this change, 3 of them failed to parse under Windows PowerShell 5.1: `create-workflow-from-spec.ps1` (17 errors), `test-acme-solution.ps1` (11) and `build-acme-solution.ps1` (1). Now all 10 files, including the new checker, parse with 0 errors under both 5.1.26100 and 7.5.0.

**Quoted:** the same report, line 442:

> Under 7, every original also parsed with 0 errors. `_mfiles-common.ps1` and `push-to-vault.ps1` parsed under 5.1 even before the change, because their non-ASCII bytes sat only in comments, where Windows-1252 misreading produces wrong text but no syntax error.
