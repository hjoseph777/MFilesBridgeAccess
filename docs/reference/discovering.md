# Discovering: Full Workflow Logic Capture, Extraction, and Generation

**Status: specification, plus one completed read-only Discovery pass.** No
extraction code (§3, §4) has been written or changed — `WorkflowScanner.cs`
and `IMFilesConnector.cs` are untouched. What HAS run: a live, read-only
Discovery pass against Conformity_CP1 (§9), answering §8's open questions
(especially the Bezier one) before any code gets written, per this document's
own stated sequencing. It records a three-part plan dictated and refined
across two sessions (Discovery → Stage 1 Extraction → Stage 2 Generation),
cross-checked against the real code that already exists in this repo so the
plan starts from what's true, not from a blank page. Where the plan touches
something already proven or already flagged elsewhere in this project, that's
cited directly rather than re-derived. Where it asked for something not yet
confirmed reachable via COM, that's been checked live (§9) rather than left as
a guess.

**This document does not authorize writing to a vault.** The Discovery pass
in §9 was read-only, matching Part 1's own stated scope. Building and running
Stage 1 extraction code, and any COM write, remain separate, explicit next
steps — see §0.

**Addendum (this session): target locked, scope extended to visual/schema
fidelity, live Discovery pass authorized.** Superseded/added, not a rewrite of
what's above:

- §1's open question is **resolved**: the target is **Conformity_CP1**
  (`{F542FB91-9563-4506-929F-BC279D1D5B37}`). No further vault-identity
  verification needed before Stage 1 work.
- Discovery/Stage 1 scope is extended to capture visual and structural
  fidelity, not just behavioral logic — §8 below.
- A live, read-only Discovery pass against Conformity_CP1 is authorized to run
  now, specifically to answer §8's open questions (especially the Bezier/curve
  geometry one) **before** any extraction code gets written or existing
  scanner code gets touched — same discipline as §5's list: investigate and
  report first, build second. Findings recorded in §9 as they come in.

---

## 0. Safety line — read before building any of this

`CLAUDE.md` §1A draws a hard boundary: **STAGE V1 is read-only.** Parts 1 and 2
below (Discovery, Stage 1 Extraction) are read-only and sit cleanly inside that
boundary — same category as everything `ProvisioningAI.Discovery` already does.

**Part 3 (Stage 2 Generation) is not.** Its final deliverable — "a function that
takes the generated JSON and provisions it into a new M-Files vault via the COM
API" — is a **write to a live vault**. That's explicitly V2-class under §1A, the
same open tension CLAUDE.md already records for two other features (Connection
III's COM-export step, §2.3's 2026-08-10 entry; and the pre-existing "Studio
writes to M-Files" item, §2.4). Recording this plan does not resolve that
tension. If and when Part 3's provisioning function gets built, it needs the
same plan/apply gate §4.5 already mandates for every other write this project
has ever made — preview, explicit approval, audit log, rollback — not a
straight-through COM write. Generating the JSON (the first half of Part 3) is
read-only and fine to build; the provisioning function (the second half) is not
a task to pick up without that gate designed first.

---

## 1. Which vault, exactly — RESOLVED

**Locked: `Conformity_CP1`, GUID `{F542FB91-9563-4506-929F-BC279D1D5B37}`.**
The dictation originally named `Conformity_V3.03_27_Juin_2026.mfb` (Conformity
v3.0, GUID `{465FACF7-...}` — per project memory, a structurally different
vault delivered fresh by the integrator, not a clone). That's superseded by
this session's explicit target lock: `Conformity_CP1` is the vault, matching
the one `CLAUDE.md`'s architecture sections (§4.4–§4.7) actually describe in
depth, and the one `LiveHarness`'s existing connection pattern already targets.
No further vault-identity verification needed before Stage 1 work — treat this
as closed, not as an assumption to keep re-checking.

---

## 2. Discovery — read-only reconnaissance pass

**Purpose:** answer, before any schema is locked, whether every category below
is actually detectable through the COM API on the target vault. This is a
run-and-report pass, not a code change — its output is a finding, not a
persisted artifact.

**Connection:** through the existing connector, `IMFilesConnector` /
`IVaultHandle` (`ProvisioningAI.MFilesConnectors`) — the project's one COM path
(`CLAUDE.md` §4.3, "No COM type may be referenced outside the connectors
project"). "VAF interface" in the dictation refers to reading installed
add-ons' own configuration, which is a distinct mechanism from vault login —
see §4 below, not a second connection method.

**Scope:** every workflow in the vault. For each, list its states and
transitions (already fully buildable today — see §3.1).

### 2.1 Per state, report

| # | Category | Detectable today? |
|---|---|---|
| 1 | Triggered actions, incl. automatic state-transition triggers and their conditions | **Yes** — `WorkflowStateActionsInfo` / `WorkflowStateGuardInfo` already capture this (§3.1) |
| 2 | Changes the object's workflow property to hand off to a different workflow in the same vault | **Partial, unconfirmed** — see §5.1 |
| 3 | Opens a second COM API connection to transfer the object to another vault | **Not on the state's own COM object — this lives in add-on config, not native actions.** See §5.2, and `CLAUDE.md` §4.4.3 |
| 4 | External call (HTTP Caller, VBScript) pointed at an ERP/OCR/third-party endpoint — the M-Files-stored config in full, not the external system's own internal behavior (see the 2026-08-31 scope-boundary note) | **Partial** — VBScript text is already captured verbatim (`ActionRunVBScriptDefinition`); HTTP Caller specifically is add-on config, see §4 |
| 5 | Depends on an installed add-on (HTTP Caller, SQL Query Vault Application, etc.) | **Yes, with the corrected mechanism** — see §4 |
| 6 | Visual icon/image assignment | **Unconfirmed — not yet reflected against the SDK.** See §5.3 |

### 2.2 Per transition, report

Same six categories as states, plus:

| # | Category | Detectable today? |
|---|---|---|
| 7 | Named ACL it references, resolved to the actual ACL name | **Partial, unconfirmed** — see §5.4 |
| 8 | Property value changers it applies | **N/A at the transition level — confirmed this lives on the destination state, not the transition.** See §2.3 below |
| 9 | Automatic (trigger condition, dotted line) vs. manual (user interaction, solid line) | **Yes — already captured, confirmed live.** See §2.3 below |

### 2.3 Two things already settled by prior work — don't re-derive these

**Property value changers are a state concept, not a transition concept.**
`WorkflowScanner.cs`'s own doc comment (lines 26–38) states this as a confirmed
fact, not a guess: *"WorkflowTransition.Actions is always null — confirmed live
there is no Actions concept at the transition level at all; the real action
data... lives on the destination STATE's IStateAdmin instead."* So "for every
transition, retrieve its... property value changers" (Stage 1's own wording,
§3.2 below) needs to read as: attribute the *destination state's*
`SetProperties` action to the transition that leads into it, not look for a
property-changer object hanging off the transition itself — there isn't one.

**Automatic vs. manual is already detectable, confirmed.** This directly
answers the "confirm it's actually detectable before we lock in the schema"
requirement: `WorkflowTransitionAdminInfo.TriggerMode` (an `int`, captured
verbatim today) is exactly M-Files' own automatic/manual flag —
`WorkflowScanner.cs` already reads it into `guardConditions.triggerMode`
per transition (line 211). A transition with `TriggerMode != 0` and non-null
`TriggerCriteriaExported` is the automatic/dotted-line case; `TriggerMode == 0`
with null criteria is the manual/solid-line case (this exact split is how
project memory's 2026-08-04 session already classified `Control Invoices`
(119)'s ten outgoing edges — nine `triggerMode:0`/unconditional, one real
`triggerMode:4` with criteria). **Nothing new needs building to detect this —
it needs a label added on top of a field already captured**, e.g. a computed
`IsAutomatic` alongside `TriggerMode` in Stage 1's output schema (§3.2).

---

## 3. Stage 1 — Extraction (code build)

**Purpose:** extend `ProvisioningAI.Discovery`'s existing Stage 5 scanner
(`WorkflowScanner.cs`, `ProvisioningAI.MFilesConnectors/IMFilesConnector.cs`)
to capture full logic, not just the skeleton it captures today. This is
additive to a real, working, live-verified scanner — not a rewrite.

### 3.1 What Stage 1 does NOT need to build — already real

Confirmed by reading the actual code, not assumed from the dictation:

- Per-workflow states + transitions, walked in dependency order: **done**
  (`WorkflowScanner.ScanAsync`, `WorkflowOperations.GetWorkflowsAdmin()`).
- Per-state triggered actions, all 9 action-enabled flags plus each one's typed
  definition (notification, assignment, set-properties, set-permissions,
  convert-to-PDF, run-VBScript): **done** (`WorkflowStateActionsInfo`,
  `VaultHandle.ReadStateActions`).
- Per-state guard conditions (pre/post, property and VBScript forms),
  captured verbatim via M-Files' own `GetAsExportedSearchString()`: **done**
  (`WorkflowStateGuardInfo`).
- Per-transition trigger mode, trigger-in-days, VBScript-gated trigger, and
  trigger criteria (verbatim export): **done** (`WorkflowTransitionAdminInfo`).
- VBScript text for any script-driven action, captured as raw text, not
  interpreted: **done** — the full script text is stored verbatim (this was
  never limited to a config "shape"; a script is M-Files-stored data in its
  own right, captured whole, same as everything else on this list).

### 3.2 What Stage 1 needs to add

**A. In-vault workflow handoff detection (dictation category 2).**
`WorkflowSetPropertyActionInfo` already captures every property a state's
`SetProperties` action writes (`PropertyDefMFilesId`, `FixedValueJson`). What's
missing is recognizing when that property IS the vault's built-in Workflow
property, and if so resolving `FixedValueJson` to a target workflow GUID via
the same Workflows built-in value list Stage 5 already reads
(`MFilesBuiltInValueListIds.Workflows`, id=7). **Needs confirming**: the exact
numeric ID M-Files uses for its built-in Workflow property on this vault — not
guessed here, confirm it live the same way every other ID in this project has
been confirmed (reflection or a live property-def dump), don't hardcode a
remembered number.

**B. Cross-vault transfer detection (dictation category 3) — this is the one
category that cannot be found by looking at a state's own COM object at all.**
`CLAUDE.md` §4.4.3 already established this for the vault this project has
studied most: a cross-vault move (Vault Toolbox's `MoveObject`) is wired via a
**VAF event handler** (`[EventHandler(MFEventHandlerBeforeCheckInChanges)]` on
the add-on's own `VaultApplication` class — confirmed by decompiling the real
assembly, `conformity_ii_session_codeword.md`'s 2026-08-02 session), bound to a
specific state by **name or ID inside that add-on's own NVS config**
(`MoveObjectSettings.VaultGuid`/`ObjectGuid`/`ClassGuid`/`Workflow`/
`WorkflowState`), not by any property visible on `IStateAdmin`. Detecting this
per state means: (1) reading every config-bearing add-on's NVS config (§4
below), (2) finding config entries shaped like a cross-vault move
(a destination `VaultGuid` differing from the current vault's own GUID is the
strongest signal), and (3) matching that entry's bound state/workflow reference
back to the states this scan already walked. **This cannot be a per-state COM
field check — it's a join between two data sources**, and the schema (§3.3)
needs a way to represent "this state has an add-on binding" separately from
"this state has a native action."

**C. HTTP Caller / external-endpoint config (dictation category 4, non-VBScript
half) — corrected boundary, see the 2026-08-31 scope-boundary note at the top
of this document.** `Docned.HTTPCaller.VaultApplication` is a real, registered
add-on on Conformity_CP1 (four task queues, found via task-queue enumeration,
`CLAUDE.md` §4.4.2 — **not yet decompiled or confirmed config-bearing**, per
that same note). If it applies to the target vault, its config needs the same
NVS-read treatment as (B), and — like SQL Query Vault Application's and Vault
Toolbox's own configs, both already captured in full — **the whole config
JSON is captured verbatim, not filtered down to a URL/host/auth-reference
subset.** The boundary is the add-on's own config vs. the external system's
own internal behavior (what the ERP does with a received payload), not "only
some fields of the config." M-Files/the add-on stores the former; nothing in
M-Files describes the latter, so there is nothing to filter — the config is
either fully readable (same NVS mechanism as B) or it isn't.

**D. Add-on dependency + instance reference (dictation category 5).** For any
action found to depend on an add-on (via B or C above), record which add-on
and a name/id reference into a **separate add-ons inventory JSON file** — not
inlined into the per-vault workflow JSON. §3.4 below is the concrete mechanism
for reading that config; the inventory file's job is to hold the actual
config instances once, keyed by a stable name, so every state/transition that
references one just carries a pointer.

**E. Icon/image assignment (dictation category 6) — genuinely unconfirmed.**
No field for this exists anywhere in the current model (`WorkflowStateAdminInfo`,
or any other Info record — checked, zero hits). Before this can be added to
the schema, it needs the same live-reflection confirmation pass that built
every other field here (`IMFilesConnector.cs`'s own comments document this
methodology repeatedly, e.g. `CustomApplicationInfo`'s doc comment: an earlier
version guessed a `.Configuration` field that didn't exist and only found out
when a live run threw). Do not add an `IconRef`-shaped field to the schema
until a real state's real properties have been reflected and a real icon
property found. **Superseded by §8 below** — icon/image is now part of the
addendum's visual-metadata scope, folded into the same live reflection pass
rather than tracked as a separate open item; see §9 for the live finding.

**F. Named ACL resolution (dictation, both states and transitions — category
7).** `GetNamedAclsAdminAsync()` already exists and returns `Name` + `Guid` +
`AclBase64` per named ACL (`NamedAclAdminInfo`). What's captured today for a
state's `ActionSetPermissions` (`SetPermissionsAclBase64`,
`VaultHandle.ReadStateActions` lines 712–735) is a **raw, inline
`AccessControlList.GetAsBytes()`** — there's no confirmation yet that this byte
blob is distinguishable from "this state/transition references Named ACL X" as
opposed to "this state has its own one-off ACL that happens to match Named ACL
X's bytes." Resolving to a name needs one of: (a) a byte-for-byte match against
every `NamedAclAdminInfo.AclBase64` (works, but silently misclassifies a
coincidentally-identical inline ACL as a named reference), or (b) a genuine
"is this a Named ACL reference" flag on the underlying COM object, not yet
found. **Needs the same reflection-and-confirm pass as E** before locking the
schema field.

**G. Automatic vs. manual (dictation, folded into Discovery per the
correction) — already done, see §2.3.** Stage 1 just needs to surface it: add
a computed `IsAutomatic` boolean to the transition schema, derived from
`TriggerMode`/`TriggerCriteriaExported` exactly as `WorkflowScanner.cs` already
computes `isIntegrationTouching` from name substrings today — same pattern,
new field.

### 3.3 Output shape

One JSON file per vault. Top level holds a `states` array and a `transitions`
array; each entry nests its own actions/conditions directly (not a separate
lookup table the reader has to join against) — matching the dictation's stated
shape exactly, and consistent with how `WorkflowStateActionsInfo`/
`WorkflowStateGuardInfo` are already nested records, not flat columns.

```
{
  "vaultGuid": "...",
  "vaultName": "...",
  "workflows": [
    {
      "workflowGuid": "...", "name": "...",
      "states": [
        {
          "stateGuid": "...", "name": "...",
          "nativeActions": { /* WorkflowStateActionsInfo shape, already real */ },
          "guard": { /* WorkflowStateGuardInfo shape, already real */ },
          "workflowHandoff": null | { "targetWorkflowGuid": "..." },       // 3.2.A — unconfirmed
          "crossVaultTransfer": null | { "addonRef": "...", "targetVaultGuid": "..." }, // 3.2.B
          "externalCall": null | { "addonRef": "...", "config": { /* the add-on's full M-Files-stored config, verbatim — not filtered to a URL/host/auth subset */ } }, // 3.2.C
          "addonDependency": null | { "addonRef": "..." },                 // 3.2.D — pointer into add-ons inventory
          "icon": null | { /* unconfirmed, 3.2.E */ },
          "namedAcl": null | { "name": "...", "guid": "..." }              // 3.2.F — unconfirmed resolution method
        }
      ],
      "transitions": [
        {
          "fromStateGuid": "...", "toStateGuid": "...", "name": "...",
          "isAutomatic": true | false,                                    // 3.2.G — real today, just needs surfacing
          "triggerMode": 0, "triggerCriteria": "...",                     // already real
          "propertyValueChangers": [ /* attributed from the destination state, per §2.3 */ ],
          "namedAcl": null | { "name": "...", "guid": "..." },
          "workflowHandoff": null | { ... }, "crossVaultTransfer": null | { ... },
          "externalCall": null | { ... }, "addonDependency": null | { ... }
        }
      ]
    }
  ]
}
```

### 3.4 Add-ons inventory JSON — mechanism already proven

This is the one piece with a fully confirmed, live-tested read path already —
`CLAUDE.md` §4.4.2's correction (2026-08-01) found and verified it:

- Read via `NamedValueStorageOperations.GetNamedValues`, exposed today as
  `IVaultHandle.GetNamedValuesAsync(namedValueType, namespaceName)` — the
  method already exists and its *implementation* is fine; **only its doc
  comment is stale**, written 2026-07-27, before the reversal. It still says
  *"not reachable through this or any other public COM/REST API found"* —
  that's the pre-correction finding. Update the comment as part of this work
  so the next reader isn't misled by it.
- The real call: `namedValueType = 8` (`MFNamedValueType.MFSystemAdminConfiguration`),
  `namespaceName = "{AppRootNamespace}.VaultApplication"`, then read the single
  key `"configuration"` — indented JSON, byte-faithful, no re-serialization
  (§4.5's three confirmed platform facts apply here too).
- Confirmed live for four apps on Conformity_CP1: `ConformityVaultApplication`,
  `Docned.SQL.VaultApplication` (SQL Query Vault Application),
  `Docned.VaultToolbox.VaultApplication` (Vault Toolbox),
  `PropertyCalculator.VaultApplication` (Property Calculator). A fifth,
  `Docned.HTTPCaller.VaultApplication`, is registered but **not yet decompiled
  or confirmed config-bearing** — don't assume it follows the same shape until
  checked.
- Each add-on's config JSON, read this way, becomes one entry in the add-ons
  inventory file, keyed by its `AppRootNamespace` (a stable name states/
  transitions can point at via `addonRef` in §3.3's schema) — not re-parsed or
  restructured, captured as returned, same discipline as everywhere else in
  this project (§4.5, "SetNamedValues is byte-faithful").

---

## 4. Add-on detection mechanism (used by 3.2.B/C/D and 3.4)

Summarized here since three separate capture categories all depend on it:

1. Enumerate installed apps: `GetCustomApplicationsAsync()` — already real,
   returns `ApplicationId`, `Name`, `Version`, `Publisher`, `Enabled`.
2. For each app whose config is needed, call `GetNamedValuesAsync(8,
   "{app's root namespace}.VaultApplication")` and read the `"configuration"`
   key — mechanism above.
3. The link from a specific state/transition to a specific add-on config entry
   is **inside that config's own JSON** (e.g. Vault Toolbox's
   `MoveObjectSettings` names a source state by ID/name), not on the COM
   workflow object. This is why 3.2.B/C are "joins," not per-state field reads.

---

## 5. Open questions carried into implementation — do not resolve silently

1. **§3.2.A** — confirm the built-in Workflow property's real numeric ID on
   the target vault before matching against it.
2. **§3.2.B/C** — confirm `Docned.HTTPCaller.VaultApplication`'s config shape
   (decompile, same method §4.4.2 used for the other four) before assuming it
   holds endpoint config at all.
3. **§3.2.E** — confirm whether a state-icon/image concept exists on the COM
   shape at all before adding a schema field for it.
4. **§3.2.F** — confirm whether an inline ACL can be reliably distinguished
   from a Named ACL reference before claiming "resolved to the actual ACL
   name" is accurate rather than a best-effort byte match.
5. ~~**§1** — confirm which vault this plan actually targets.~~ **RESOLVED** —
   locked to `Conformity_CP1`, see §1.
6. **§8** — the Bezier/curve-geometry question (does M-Files store connector
   curve data on the transition object, or is it purely client-rendered) —
   genuinely open either way, this is the primary thing the live Discovery
   pass in §9 exists to answer.

---

## 6. Stage 2 — Generation (design, not yet built)

**Input:** one reference vault's Stage 1 export (e.g. `conformity.json`, in the
shape from §3.3) plus its matching add-ons inventory JSON, plus a natural-
language or PRD-style description of a new business process.

**Behavior:** generate a new JSON workflow definition in the **same schema**
as §3.3, reusing — where the description's process genuinely matches a pattern
already present in the reference vault — logical patterns, conditions, named
ACLs, add-on dependencies, and action types from that reference. This is
explicitly pattern reuse, not verbatim copying: a generated workflow should
only carry a named ACL, add-on dependency, or condition shape forward when the
new process actually calls for that same kind of behavior, not because the
reference vault happened to have one.

**Provisioning function:** takes the generated JSON and writes it into a new
M-Files vault via the COM API — the same connector/mechanism Stage 1 reads
through (`ProvisioningAI.MFilesConnectors`), used in the opposite direction.
This is the write half of `ProvisioningAI.Provisioning`'s stated purpose
(`CLAUDE.md`'s Project Structure section, "V2: plan/apply rewiring") —
currently pure scaffolding, `Class1.cs` only, confirmed this session's grounding
pass. **Per §0 above, this function does not get built as a direct write.** It
needs a plan/apply wrapper — generate the plan, show it, get explicit approval,
write as one transaction, keep a rollback path — before any COM write call is
made, matching the discipline `CLAUDE.md` §4.5 already requires for every other
provisioning write in this project.

---

## 7. Summary — what's confirmed vs. what's new

**Superseded in two rows by §9/§10's live pass — kept here for the historical
record of what was open at this point in the document, not re-edited to hide
that this table predates the live pass.** Icon/image and Named ACL resolution
were both "blocked on confirming X" when this table was first written; both
are now resolved, see the rows themselves and §9/§10.

| Piece | State |
|---|---|
| Per-workflow state/transition walk | Real, live-verified, unchanged |
| Native state actions (9 kinds) + guard conditions | Real, live-verified, unchanged |
| Automatic vs. manual / dotted vs. solid | **Real today** — just needs a computed field surfaced |
| Property value changers | Real, but transition-level is a reattribution of the destination state's data, not a new read |
| VAF add-on config read (NVS, type 8) | Real mechanism, proven for 4 of 5 known add-ons; `GetNamedValuesAsync`'s doc comment needs updating to stop citing the pre-correction finding |
| In-vault workflow handoff | New capture — needs the built-in Workflow property ID confirmed first |
| Cross-vault transfer detection | New capture — architecturally a join between native state data and add-on NVS config, not a single field |
| HTTP Caller config, captured in full | New capture — blocked on decompiling `Docned.HTTPCaller.VaultApplication` first; scope corrected 2026-08-31 to full config, not a filtered "shape" |
| Icon/image | **RESOLVED (§9.2, §10)** — confirmed absent from the SDK via reflection + live keyword sweep; resolved as a derived naming-prefix rendering rule, not a COM capture target at all |
| Named ACL resolution | **RESOLVED (§9.5)** — confirmed no exact SDK mechanism exists; byte-match against `GetNamedAclsAdminAsync()` is the only available approach |
| State/transition position + curve geometry | **New finding, not anticipated when this table was written (§9.1, §9.4)** — both genuinely stored in `IWorkflowAdmin.LayoutData`, contrary to the Mermaid-canvas precedent that would have suggested "computed, not stored" |
| Add-ons inventory JSON | New file, but built entirely on an already-proven read mechanism |
| Stage 2 generation (JSON out) | New, read-only, no blocker beyond Stage 1 landing first |
| Stage 2 provisioning (COM write) | New, and gated behind a plan/apply mechanism that does not exist yet — see §0 |

---

## 8. Addendum scope — visual/structural fidelity

**Purpose:** the schema in §3.3 captures behavior. This section adds the
capture needed to reproduce a workflow's *appearance* — diagram layout,
per-state color/icon, and connector geometry — so a generated workflow (§6)
can eventually look like a hand-drawn one, not just behave like one.
Everything here is read-only Discovery/Stage 1 scope, same §0 boundary as the
rest of this document; none of it touches Stage 2's write path.

### 8.1 State visual metadata

Per state, capture — **report found/not-found per field, don't assume
presence of any of them**:

- **Position** — X/Y or layout coordinates in the workflow diagram, if M-Files
  stores diagram layout at all rather than always computing it client-side
  (M-Files Admin's own workflow diagram may auto-layout every time it opens,
  the same way this project's own Mermaid canvases do — not assumed either
  way, see §9).
- **Icon/image reference** — supersedes §3.2.E as an open item; same question,
  now investigated as part of this pass rather than tracked separately.
- **Explicit color assignment** — a color set on the state itself, distinct
  from any color a client UI might assign by convention (e.g. this project's
  own Studio/M-Files Flow canvases assign state colors client-side today —
  don't mistake a client convention for vault-stored data).

### 8.2 Transition visual metadata

Per transition, capture any explicit color assignment on the transition
object, same found/not-found discipline as 8.1.

**Automatic vs. manual (dotted/solid) needs no new work** — already resolved
via `TriggerMode`/`TriggerCriteriaExported`, see §2.3. Repeating that here only
to be explicit that the addendum does not reopen it.

### 8.3 Bezier/curve geometry — the open question, investigate and report either way

Does M-Files store curve or control-point geometry for a transition's
connecting line on the transition object itself, or is the line's shape
(straight, curved, bent) computed entirely by the client UI at render time
with no backing data on the transition?

This is asked as a genuine question because this project's own prior work
points in **both** directions depending on which system is looked at:

- **Argues for "computed, not stored":** this project's own Mermaid-based
  canvases (Studio, M-Files Flow) compute every edge's path client-side —
  `updateTransitionBend` (`useWorkflowStore.js`) persists a manually-dragged
  bend point in *this app's own* store, not anything read from or written
  back to M-Files. If M-Files Admin's real workflow diagram works the same
  way, curve geometry would be a pure rendering artifact with nothing to
  capture from COM.
- **Argues for "worth checking, not assuming":** `IWorkflowTransition`/
  `IStateTransition` has never actually been reflected for this specific
  question — every prior reflection pass in this project (the §4.4.2
  Configuration-node investigation, the icon-field question in §3.2.E) found
  real surprises by checking rather than assuming, in both directions (some
  guessed fields didn't exist; some assumed-unreachable data turned out to be
  reachable after all). Don't let the Mermaid-canvas precedent substitute for
  actually reflecting the transition object.

**Resolution mechanism:** live reflection against the real
`Interop.MFilesApi.dll`, same methodology as `CustomApplicationInfo`'s and
`IObjectTypeAdmin`'s own confirmed findings elsewhere in this project — list
every property `IStateTransition` (and whatever "workflow diagram" or
"layout" object the SDK might expose, if any) actually exposes, don't guess
from the property *names* alone. Finding recorded in §9.

### 8.4 Firebird schema documentation

Document the relevant Firebird (`MetaData.fdb`) table/column structure backing
these object types, **as reference material, not as a live query dependency**
— the COM API remains the sole extraction path at runtime, matching this
project's standing rule (`CLAUDE.md` §4.4, "Read over COM/REST," and the
Firebird-vs-SQL-tier distinction that section already draws). This
documentation has no live-reachability requirement of its own the way §3.2's
items do — it's schema reference, not a new read path — but it still needs to
come from a real, checkable source (M-Files' own published Firebird schema
reference, or direct inspection of a non-production `.fdb` file) rather than
recalled from memory, same rigor as everything else in this document.

### 8.5 Output — new file, kept separate from behavior

**`conformity_cp1_schema.json`** — new, holds:

- State visual metadata (8.1) and transition visual metadata (8.2), per
  state/transition, using the same GUID keys `conformity.json` uses so the two
  files can be joined by a reader without renaming anything.
- The resolved Bezier/curve-geometry finding (8.3) — recorded once, as a fact
  about the vault/SDK, not per-transition (unless the live pass finds it
  genuinely varies per transition, in which case per-transition is correct
  instead).
- The Firebird schema documentation (8.4).

Kept deliberately separate from `conformity.json` (workflow behavior, §3.3)
and the add-ons inventory JSON (§3.4) — the stated reason is that this file is
**reusable visual/structural reference material across any vault**, where the
other two are per-vault behavior/config captures. Properties and general
metadata (names, IDs, conditions, actions, ACLs, add-on dependencies) stay
exactly as already scoped in §3 — this addendum adds a new file, it doesn't
move anything out of the existing two.

---

## 9. Live Discovery pass — findings

**Status: complete.** Two passes, both read-only, no writes, no new objects,
no scanner code touched:

1. **Static reflection** against the real installed SDK —
   `C:\Program Files\M-Files\26.8.16330.5\Bin\x64\Interop.MFilesApi.dll`
   (typelib `Interop.MFilesAPI 7.0.0.0`, 1267 types) — loaded as a plain .NET
   assembly, no vault connection, zero risk. Same methodology `CLAUDE.md`
   §4.4.2 already used to resolve the Configuration-node question: list every
   member a type actually exposes, don't guess from names. Client version is
   newer than the 26.6.16115.9 some earlier memory entries cite — noted in
   case that ever matters, no discrepancy found because of it here.
2. **One live, read-only call** against Conformity_CP1
   (`{F542FB91-9563-4506-929F-BC279D1D5B37}`) — `WorkflowOperations.
   GetWorkflowsAdmin()` (the exact call `WorkflowScanner.cs` already makes),
   reading one additional property (`LayoutData`) off the same objects Stage 5
   already iterates. Login/logout via the same SSO pattern
   `LiveHarness/Program.cs` already used successfully in this environment.
   Logged out and released cleanly.

### 9.1 State position (§8.1) — FOUND

`IWorkflowAdmin.LayoutData` (a `String`, both a getter and a setter, confirmed
via reflection) holds a real JSON document, one per workflow, read for real
off Conformity_CP1's "Conformity" workflow (ID 103):

```json
{
  "version": "1.8",
  "stateLayout": [
    { "GUID": "{00000000-0000-0000-0000-000000000000}", "x": "-956.00", "y": "-345.00" },
    { "GUID": "{EF586350-6D7D-4D4C-85CA-EC4A674D0FB4}", "x": "625.00", "y": "-325.00" }
  ],
  "transitionLayout": [ /* see 9.3 */ ],
  "scale": "1.05", "xposition": "43", "yposition": "3"
}
```

`stateLayout` has one `{GUID, x, y}` entry per state — genuine, persisted
diagram position, keyed by state GUID. **48 entries observed against Stage 5's
already-known 47 real states for this workflow** — not a discrepancy: the
extra entry is `GUID: {00000000-...}` (all-zero), the same all-zero-GUID
convention `WorkflowScanner.cs`'s own comment documents for M-Files' entry/exit
markers (`FromStateMFilesId == 0`). It's the diagram's rendering position for
the workflow's own start marker, not a 48th real state. **Stage 1 needs to
filter this row out the same way `WorkflowScanner.cs` already filters
`FromStateMFilesId == 0`/`ToStateMFilesId == 0`, or per-vault state counts
between `conformity.json` and `conformity_cp1_schema.json` will be off by
one.**

A second, essentially-empty workflow on the same vault ("Conformity - Copy -
Copy2", ID 109) confirmed the schema generalizes: same four top-level keys,
`stateLayout: []`/`transitionLayout: []` when nothing's been laid out.

### 9.2 Icon/image (§8.1) — NOT FOUND, double-confirmed

Two independent checks, both negative:

- **Full reflection** of `IState` (7 members) and `IStateAdmin` (32 members,
  every action/guard/ACL field this project already captures) — no icon,
  image, or picture-shaped member of any kind.
- **Keyword sweep of the real 17,001-character `LayoutData` JSON** — zero
  matches for `icon` or `image` anywhere in the string.
- The only "icon" family in the entire 1267-type assembly is
  `IPropertyValueIconClue`/`PropertyValuesWithIconClues` — a **different,
  unrelated M-Files feature** (property-value-driven icon overlays shown in
  object listings/views), not a workflow-state concept. Worth naming
  explicitly so a future reader who greps the SDK for "icon" doesn't mistake
  this for the answer.

**Conclusion: no state-level icon/image assignment exists in this SDK
version, full stop.** Not a live-vault limitation — the type itself has no
such member. §3.2.E and §8.1's icon question are both closed on this finding;
nothing to add to either schema.

### 9.3 Transition color / state color (§8.1/§8.2) — NOT FOUND, double-confirmed

Same double-check as 9.2, same result: no `Color`/`Colour` member on `IState`,
`IStateAdmin`, `IStateTransition`, or `IWorkflowAdmin` (reflection), and zero
`color`/`colour` string matches anywhere in the real 17,001-character
`LayoutData` blob (the one place besides a dedicated SDK property visual data
could plausibly hide, and it's the same place position and curve data
actually turned out to live — checked, not assumed empty).

**Conclusion: no explicit color assignment exists anywhere in this schema,
for either states or transitions.** Whatever color a diagram shows is either
M-Files Admin's own fixed rendering convention or computed client-side — not
vault-stored data, and not something this project's own canvases could import
even if they wanted to.

### 9.4 Bezier/curve geometry (§8.3) — FOUND, resolved: genuinely stored, not purely client-computed

This is the one the addendum specifically flagged as "could go either way."
It resolved toward the side the Mermaid-canvas precedent argued against:

Each `transitionLayout` entry, read for real off Conformity_CP1, looks like
this (four consecutive real entries, unedited):

```json
{"id":"22","fromGUID":"{EF586350-...}","toGUID":"{90EE3A77-...}","isAutomatic":true,
 "path":[763.81,-297.39, 791.75,-297.63, 819.69,-297.84, 847.60,-298.10]}
{"id":"23","fromGUID":"{EF586350-...}","toGUID":"{D376BBCA-...}","isAutomatic":true,
 "path":[705.64,-317.37, 736.03,-401.32, 787.53,-554.85, 891.14,-620.52]}
```

`path` is a flat array of X/Y coordinate pairs — **every real transition
observed carried exactly 4 points (8 numbers)**, not just start/end. That
rules out "purely computed at render time with no backing data" outright:
real, non-trivial geometry is persisted per transition and retrievable
read-only via the same `GetWorkflowsAdmin()` call Stage 5 already makes.

**What's still genuinely open, flagged rather than guessed:** whether these 4
points are true cubic-Bézier control points (2 anchors + 2 control handles) or
a fixed-length polyline sample of a curve M-Files computes some other way.
Both would produce exactly this shape (`id`/`fromGUID`/`toGUID`/`path` with 4
points) and nothing in the data itself disambiguates them. Settling that needs
either official M-Files documentation of the `LayoutData` format (not found
in this project's existing doc set) or a live test — drag a real curve in
M-Files Admin's workflow diagram editor and see whether the point count or
values change in a way that fingerprints one interpretation over the other.
Not done here — this pass answers "is geometry stored," not "what geometry
model," and the second question doesn't block Stage 1 from capturing the raw
`path` array verbatim (same discipline as everywhere else in this project:
capture what's returned, don't interpret it — §4.5's "byte-faithful" rule
applied to a JSON field instead of a byte blob).

**Bonus, unprompted but free from the same read:** `transitionLayout` entries
carry their own `isAutomatic` boolean — a second, independent source for the
automatic/manual classification §2.3 already resolved via `TriggerMode`. This
doesn't change §2.3's answer or its authoritative source (`TriggerMode`/
`TriggerCriteriaExported` stays authoritative — it's the actual trigger
config; `LayoutData.isAutomatic` is presentation data that could in principle
drift from it), but it's worth capturing alongside `path` in
`conformity_cp1_schema.json` as a cheap cross-check field, not a replacement.

### 9.5 Named ACL resolution (§3.2.F) — bonus finding, same reflection pass

Not part of the addendum's ask, but directly adjacent to what the reflection
pass already had loaded, and it closes an item §5 had flagged as unconfirmed:

`IAccessControlList` (32 members, full list) has **no self-describing
reference back to a Named ACL** — no `IsNamedACL`, `NamedACLID`, or similar.
`INamedACL` (the type `GetNamedACLsAdmin()` already returns) is a separate
wrapper carrying `Name`/`GUID`/`AccessControlList` — the ACL *content* itself
is the same opaque `AccessControlList` type either way, indistinguishable by
type from a one-off inline ACL. **Confirms §3.2.F's suspicion as fact, not
guess: the only resolution mechanism available is a byte-for-byte match**
against `GetNamedAclsAdminAsync()`'s own `AclBase64` list (approach (a) in
§3.2.F) — there is no SDK-level flag that would make this exact. Also
confirmed: both `IStateAdmin.StateACL` and `IStateTransition.AccessControlList`
are real, direct ACL fields distinct from the action-based
`ActionSetPermissionsDefinition` already captured — neither is currently read
by `WorkflowScanner.cs`/`VaultHandle.cs`, both are new capture points for
Stage 1's named-ACL work, not yet wired up.

### 9.6 Summary of this pass

| Item | Finding |
| --- | --- |
| State position | **Found** — `LayoutData.stateLayout[].{x,y}` per state GUID |
| State icon/image | **Not found as stored data — resolved as a derived naming convention instead, see §10** |
| State color | **Not found as stored data — resolved as a derived naming convention instead, see §10** |
| Transition color | **Not found** — same, applies to `IStateTransition` too; no equivalent derived-convention claim reported for transitions |
| Transition curve/Bézier geometry | **Found, stored** — `LayoutData.transitionLayout[].path`, 4-point arrays; Bézier-vs-polyline interpretation still open, capture verbatim regardless |
| Transition automatic/manual (bonus) | Confirmed twice — `TriggerMode` (authoritative) and `LayoutData.transitionLayout[].isAutomatic` (presentation-layer echo) |
| Named ACL resolution (bonus, §3.2.F) | **No exact mechanism exists** — byte-match against `GetNamedAclsAdminAsync()` is confirmed as the only available approach, not a guess anymore |
| Zero-GUID row in `stateLayout`/`transitionLayout` | Real — the workflow's own entry/exit marker, same convention `WorkflowScanner.cs` already filters; Stage 1 must filter it the same way or counts will be off by one |

**Next step, per this document's own stated sequencing:** extraction code
(§3, §4) can now be written with this pass's findings folded in — the schema
sketch in §3.3/§8.5 no longer has open questions blocking it for position,
icon, color, or curve geometry (icon/color's resolution is §10, not "not
found and stuck"). The two items in §5 that remain genuinely open (§3.2.A's
built-in Workflow property ID, §3.2.B/C's HTTP Caller config shape) weren't in
this addendum's scope and are unaffected by this pass.

---

## 10. Presentation-layer addendum — icon/color is a derived naming convention, not stored data

**Sourcing note, read before the rest of this section:** everything in §9 above
was checked directly this session — live reflection against the real SDK, a
live read against the real vault. What follows was **reported by the operator
as "confirmed externally,"** not independently re-verified this session
against a real M-Files Admin rendering or any prior document in this project.
It's recorded at that distinct confidence tier deliberately, not upgraded to
the same footing as §9's findings just because it's plausible and fits — see
`skills.md`'s matching 2026-08-31 entry for why that distinction is kept even
when a report comes from the operator directly.

### 10.1 The claim

State icon and color are not COM-stored fields — **consistent with §9.2/§9.3's
own finding**, not a contradiction of it — they're derived client-side from a
naming-prefix convention on the state name itself, which Stage 1 already
captures. Reported mapping:

| Prefix / pattern | Meaning | Reported icon/color |
| --- | --- | --- |
| `RTE_` / `RTE-` | runtime/execution/rule node | green arrow icon |
| `UPD_` | update/SQL-write node | gray "g" circle icon |
| `Control_` / `Contrôle_` | validation/control-check node | blue gear icon |
| `IN_` / `OUT_` | input/output data marker | (not specified) |
| `WAIT_` | waiting/pause state | (not specified) |
| `WORKFLOW_ERREUR` | error state | (not specified) |
| `END` | terminal node | (not specified) |
| trash/reject-bound states | discard node | (not specified) |
| unprefixed/plain names | generic data or variable state | (not specified) |

### 10.2 What's checkable, and checked, vs. what isn't

**Checkable and genuinely consistent:** the prefix *families* themselves match
real, already-documented Conformity_CP1 state names almost exactly —
`RTE-NewDocument_+_CLEAN_PO`, `RTE_Duplicate`, `RTE_Approval`, `UPD_VendorID`,
`UPD_SQL_CP1`, `UPD_EXPORT_VENDORLIST`, `Control Invoices`, `Contrôle
Apprentissage`, `Control_Before_Move To Approval`, `IN_TO_UPD_CP1`,
`OUT_TO_UPD_CP1`, `WAIT_SQL_RETRY`, `WAIT_SYNCH_CSV`, `WORKFLOW_ERREUR`,
`END`, `Trash` — all real names already in this project's own data
(`CLAUDE.md`'s master 47-state table, `progress.md`'s matching entries). This
is a genuine, verifiable fact, not part of what's unconfirmed here.

**Not independently checked this session:** the specific icon/color assigned
per prefix family. `CLAUDE.md` §4.4 already documents a name-prefix
convention over largely the same prefixes (`SQL_`, `UPD_*_CP1`, `WAIT_SYNCH_CSV`,
etc.) — but for a **different purpose**: classifying a state as
integration-touching (does it read/write the shared SQL tier), not assigning
it a rendering icon. The two conventions share prefixes because both are
reading the same vendor/integrator naming habits, not because one implies the
other — `CLAUDE.md`'s own entry for this addendum flags the distinction
directly so a future reader doesn't treat §4.4's list as confirming this
section's icon/color claims, or vice versa.

### 10.3 What this means for the schema

**No new COM call, no new extraction work.** State names are already captured
by Stage 1's normal walk (§3). This is a **derived/computed lookup table**,
applied by `ProvisioningAI`'s own rendering or regeneration code at
display/generation time — not a field pulled from the vault. Add to
`conformity_cp1_schema.json` (§8.5) as a new, clearly-labeled section:

```json
{
  "presentationLayer": {
    "sourced": "reported-externally-2026-08-31, not independently re-verified",
    "namingConventionRules": [
      { "prefixPattern": "RTE_|RTE-", "meaning": "runtime/execution/rule node", "icon": "green arrow" },
      { "prefixPattern": "UPD_", "meaning": "update/SQL-write node", "icon": "gray g circle" },
      { "prefixPattern": "Control_|Contrôle_", "meaning": "validation/control-check node", "icon": "blue gear" },
      { "prefixPattern": "IN_|OUT_", "meaning": "input/output data marker" },
      { "prefixPattern": "WAIT_", "meaning": "waiting/pause state" },
      { "prefixPattern": "WORKFLOW_ERREUR", "meaning": "error state" },
      { "prefixPattern": "END", "meaning": "terminal node" },
      { "prefixPattern": "(trash/reject-bound)", "meaning": "discard node" },
      { "prefixPattern": "(unprefixed)", "meaning": "generic data or variable state" }
    ]
  }
}
```

Kept as its own labeled sub-object, `sourced` field included verbatim, rather
than merged silently into `stateLayout`/`transitionLayout` (§9.1/§9.4, which
are live-read facts) — so a future reader of the JSON file itself, not just
this doc, can tell which parts came from a live vault read and which came
from a reported convention.

### 10.4 Restated goal — both layers now accounted for

An exact replica means two layers: the **structural/logic layer**
(states, transitions, conditions, triggered actions, named ACLs, workflow
handoffs, cross-vault transfers, add-on dependencies, automatic/manual flag,
and — per §9 — real geometry: `stateLayout`/`transitionLayout`) is COM-sourced
data, captured via Stage 1 as already scoped. The **presentation layer**
(icon/color) is not stored — it's computed from a naming-prefix convention
applied on top of data Stage 1 already has, per this section. Pull layer 1 as
data; apply layer 2 as a rendering/classification rule. No open question
currently blocks Stage 1 from proceeding on either layer — §10.2's caveat
about the *specific* icon/color mapping is a confidence-tier note for
whoever builds against it, not a blocker.

---

## 11. Second-vault discovery pass — Conformity v3.0, reconciliation before Stage 1

**Purpose:** before writing extraction code, prove §9/§10's mechanisms
generalize to a second, structurally different vault — identical checks, no
new methodology. Live, read-only, against `Conformity_V3.03_27_Juin_2026.mfb`
(`{465FACF7-8413-46BF-8DBF-35043EFBC25A}`) — same SSO connect pattern, same
`GetWorkflowsAdmin()`/`LayoutData`/`GetNamedACLsAdmin()`/NVS-type-8 calls
already proven against Conformity_CP1, no writes, no new objects.

**Scoping note found mid-pass, not anticipated:** this vault carries **two**
workflows, not one — `"Conformity"` (ID 101, 47 states/68 transitions, the
vault's own native workflow) and `"📥 Conformity (imported 2026-08-25)"`
(ID 112, 49 states/67 transitions). The second is this project's **own**
artifact — the emoji-prefixed, dated name matches `ProvisioningAI`'s own
Studio/M-Files Flow push naming convention exactly, not a second real business
process. **This reconciliation compares against workflow 101 only** — workflow
112 is a useful edge-case sample (see 11.3) but not a fair basis for
cross-vault comparison, since it reflects this project's own prior push
behavior, not M-Files' or the vendor's.

### 11.1 What generalizes cleanly — same mechanism, zero vault-specific branching needed

| Item | Conformity_CP1 (§9) | Conformity v3.0, workflow 101 | Generalizes? |
| --- | --- | --- | --- |
| `LayoutData` schema (`version`/`stateLayout`/`transitionLayout`/`scale`/`xposition`/`yposition`) | confirmed | **identical top-level shape** | **Yes** |
| `stateLayout[].{GUID,x,y}` | confirmed | 48 entries (1 zero-GUID marker) vs. 47 real states — same off-by-one pattern | **Yes** |
| `transitionLayout[].path`, 4-point arrays | confirmed, every transition | **68/68 transitions, all exactly 4 points** | **Yes** |
| `transitionLayout[].isAutomatic` | present | present on all 68 entries | **Yes** |
| Zero-GUID entry-marker row | found, CP1-specific question raised | **found here too, same convention** — not CP1-specific | **Yes, confirmed general** |
| `TriggerMode`-based automatic/manual split | confirmed | 48 automatic / 20 manual, real split | **Yes** |
| NVS type-8 config read, `"{AppRootNamespace}.VaultApplication"` namespace, `"configuration"` key | proven for `ConformityVaultApplication`, `Docned.SQL.VaultApplication` | **same two namespaces returned real config on this vault too** (9,087 and 8,659 bytes respectively) — identical namespace strings, no vault-specific lookup needed | **Yes** |
| `IStateAdmin.StateACL` / `IStateTransition.AccessControlList` as a real, populated field (not just SDK-present) | field confirmed to exist (§9.5), population rate never checked on CP1 | **47/47 states and 68/68 transitions carry a non-empty ACL** — heavily used, not an edge case | **Confirms the field is worth capturing; CP1's own population rate is now a gap to close, not this vault's problem** |
| 4 real Named ACLs defined (`GetNamedACLsAdmin()`) | mechanism confirmed | 4 named ACLs, real names (`Full control for all internal users`, `Only for me`, etc.) | **Yes, byte-matching has real, non-trivial data to resolve against on this vault too** |

**Conclusion: every mechanism §3/§4/§8/§9 already designed generalizes with
identical code — no per-vault branching found necessary for any of the above.**
This is the strongest possible evidence for the "no hardcoded vault names, no
fork in extraction logic" requirement: two structurally different vaults, same
read mechanism, same field names, same schema shape.

### 11.2 A real schema gap this pass found — `LayoutData` has a fourth state, not three

§9.1's schema only accounted for null vs. a populated JSON blob. This pass's
second workflow (112, the pushed artifact — see the scoping note above) has
`LayoutData` **non-null but an empty string** (`length: 0`) — not valid JSON,
crashed a naive `JsonDocument.Parse` outright. **Stage 1's `LayoutData` read
needs to branch on four states, not two: null (never laid out), empty string
(present but blank — this project's own push path currently produces this),
valid JSON with empty arrays (CP1's own near-empty second workflow, §9.1),
and valid JSON with real data.** A parser that only handles "null or valid
JSON" will throw on real vault data, confirmed live, not theoretical.

### 11.3 Structural differences between the two vaults — flagged as requested

**Cross-vault-transfer configuration: v3.0 has none, CP1 does.** M-Files
Vault Toolbox (v3.4.1) and M-Files Property Calculator are both installed and
`Enabled=true` on v3.0, but **both return empty under the same NVS namespace
that returned real config on CP1** — genuinely no config written, not a wrong
namespace guess (the two namespaces that DID return data on this vault used
the identical namespace strings CP1 already proved). This means §3.2.B's
cross-vault-transfer detection, run against v3.0, would correctly report
"none found" — a valid negative result, not a detection failure. Property
Calculator's empty config is *not* a new divergence — `CLAUDE.md` already
notes it's installed-but-unconfirmed-configured on CP1 too, so this is
consistent, not new. HTTP Caller (v3.4.2, installed, enabled) also returned
empty under its still-unconfirmed guessed namespace — no new information
either way, same open item as §5's list.

**A sixth installed app not previously catalogued for CP1:** "M-Files OLE DB
External Object Type Connector" (`{D230BB76-...}`, v26.3.15779.0, M-Files
Corporation — a first-party M-Files app, not a Groupe CT/vendor add-on).
**Not confirmed as CP1-specific or v3.0-specific** — this pass's own
`GetCustomApplicationsEx2()` enumeration was never re-run against CP1 for
comparison, so absence-from-memory isn't evidence of absence-from-the-vault.
Flagged as an open cross-check, not asserted as a real difference.

**State-count drift from an earlier memory record, methodology-explained, not
alarming:** an earlier session recorded v3.0 at 47 states/67 transitions; this
live read shows 47/**68**. Most likely explanation, not confirmed: the earlier
count may have used a filtered "real transitions only" definition (excluding
the entry-marker transition, the same `FromStateMFilesId==0`/`ToStateMFilesId==0`
convention `WorkflowScanner.cs` already applies), while this pass's own quick
script counted `StateTransitions.Count` unfiltered — a one-transition gap is
exactly consistent with that. Not re-derived carefully enough to assert as
fact; flagged for whoever writes the real Stage 1 code to confirm against
`WorkflowScanner.cs`'s own filtering, not re-guessed here.

### 11.4 The naming-prefix convention (§10) — holds broadly, is not complete

Real buckets, workflow 101's 47 states, using §10.1's rules as literally
reported:

| Bucket | Count |
| --- | --- |
| `RTE_`/`RTE-` | 17 |
| `UPD_` | 9 |
| `Control_`/`Contrôle_` (prefix match only) | 1 |
| `IN_`/`OUT_` | 3 |
| `WAIT_` | 1 |
| `WORKFLOW_ERREUR` / `END` | 0 (neither state name exists on this workflow) |
| trash/reject | 1 |
| **`SQL_`** | **9 — not in §10.1's original list at all** |
| Unmatched by any rule | 6 |

**The broad convention holds — the specific table doesn't cover everything.**
Two concrete gaps, both real and both worth capturing as data, not code:

1. **`SQL_` is a materially significant, un-mapped family.** `SQL_START_*`,
   `SQL_END_*`, `SQL_ERROR_*` — 9 of 47 states (≈19%) on this vault alone.
   §10.1 has no entry for it. Whatever icon/color convention actually applies
   to `SQL_` states needs the same "reported, not independently verified"
   sourcing treatment §10 already established for the other prefixes — not
   guessed here.
2. **A numbered-hub variant of the `Control_`/`Contrôle_` family**: `"1-
   Contrôle facture"`, `"2- Contrôle aprentissage"`, `"3- Contrôle doublon"` —
   a leading digit + dash + space before the same word this vault's own
   `Control_Before_Move To Approval` and CP1's `Contrôle Sous-Total`/`Contrôle
   Apprentissage` already use. A `StartsWith` check misses these entirely (3
   of the 6 unmatched states); a rule that also checks for `Contrôle`/`Control`
   as a substring, not just a prefix, would catch them — but that's a
   classifier-implementation detail, not new information about what the
   underlying convention means.

Remaining unmatched, genuinely vault-specific rather than a missed rule:
`"Set Decoupe Automatique"` (a plain descriptive name, no prefix at all —
same "unprefixed/plain" bucket §10.1 already anticipated), `"Learning =
YES"` (CP1's equivalent state carries a `UPD_` prefix — `UPD_Learning =
YES/NO` — this vault's doesn't; a real, small naming inconsistency, not a
new family), and `"V3.03"` — a state literally named after the vault's own
version string, already flagged in project memory as a disconnected/orphan
marker specific to this vault, not a pattern to generalize at all.

### 11.5 Conclusion — what this means for Stage 1's design

Directly answers the "vault-specific configuration or data, not a fork in the
extraction logic" requirement, with real evidence now behind it rather than a
design preference stated in the abstract:

- **The structural/logic layer's read mechanisms need zero vault-specific
  code.** Every field, namespace string, and JSON shape in §11.1 read
  identically off two structurally different vaults. `WorkflowScanner.cs`'s
  extension for `LayoutData`, ACLs, and NVS config can be written once,
  parameterized only by vault GUID (already how every existing Stage 5 call
  works) — no `if (vaultGuid == ...)` branch needed anywhere in the scan logic
  itself.
- **The presentation-layer naming-convention table is correctly modeled as
  data, not logic — and needs one real correction and one real addition
  before it can be called vault-agnostic:** add a `SQL_` entry (sourced with
  the same "reported, not independently verified" tag §10 already uses), and
  loosen the `Control_`/`Contrôle_` rule from prefix-only to
  substring-or-prefix so the numbered-hub variant doesn't silently fall
  through to "unmatched." Both are table/config edits, not extraction-logic
  forks — consistent with the stated design.
- **§11.2's `LayoutData` empty-string case is a genuine gap Stage 1's parser
  must handle**, found only because this pass ran against real data with a
  wider shape than CP1's own two workflows happened to exercise.

**Status: reconciliation complete. Nothing found in this pass blocks Stage 1
from proceeding**, aside from the two concrete fixes above (both small: a
JSON-parse branch, and a lookup-table edit) and the pre-existing open items
from §5 (built-in Workflow property ID, HTTP Caller's namespace) that this
pass didn't newly resolve either way. `test3` (the empty-vault round-trip
target) remains untouched and out of scope, per instruction — reserved for
after Stage 1 extraction code is written and run successfully against both
Conformity_CP1 and Conformity v3.0.

---

## 12. Description fields (states + transitions) and the blue-dot transition markers — both resolved, both vaults

**Clarification carried in, not new scope:** the original extraction goal was
always the full properties behind every state and transition — every field
across General/Conditions/Actions/Advanced, not conditions and actions in
isolation. §3.1/§3.2 already covered most of it; this section closes the two
specific gaps raised and does a completeness sweep against everything already
reflected in §9, catching several more fields that were captured in the raw
reflection dump but never called out as their own finding.

**Method, same as always:** static reflection (already-loaded assembly, zero
connection) confirmed the field shapes; one live, read-only pass per vault
(Conformity_CP1, then Conformity v3.0's native "Conformity" workflow only —
the pushed-artifact workflow excluded per §11's own scoping note) read real
values. No writes, no new objects, scratch harness deleted after.

### 12.1 Admin description + user description — FOUND, symmetric across states and transitions, and a major bonus finding

`IStateAdmin.Description`/`.UserDescription` and `IStateTransition.Description`/
`.UserDescription` — **confirmed identical field pair on both object types**,
both via reflection (already visible in §9's very first reflection dump,
just never called out as its own finding) and via live read on both vaults.
Answers the addendum's core question directly: transitions do **not** lack
this just because the first example shown was a state.

**Real population rates, live:**

| Vault | State Description | State UserDescription | Transition Description | Transition UserDescription |
| --- | --- | --- | --- | --- |
| Conformity_CP1 | 26/47 (55%) | 0/47 (0%) | 17/65 (26%) | 0/65 (0%) |
| Conformity v3.0 | 26/47 (55%) | **5/47 (11%)** | 19/68 (28%) | 0/68 (0%) |

**A real, dual-vault-confirmed usage difference — `UserDescription` is used
on v3.0 and completely unused on CP1**, even though the field exists
identically on both. This is exactly why the second-vault check mattered here
too, same lesson as §11: a single-vault pass would have reported
`UserDescription` as effectively dead weight; the second vault proved it's a
real, if lightly used, field.

**The standout finding — the addendum's own hypothesis about `SQL_` states is
confirmed, directly, with real text:**

```
SQL_START_GET_VENDOR_ID (v3.0):
  Description: "Trigger: Starts SQL Query Vault application workflow
  "UpdateVendor info" / What it does: / Workflow configuration = "Search
  Vendor & LearningCP1" / Call 1 = Update_Vendor_info / Call 2 =
  Update_Vendor_CP1_Learning"

SQL_ERROR__GET_VENDOR_ID (v3.0):
  Description: "Use case: SQL query fails / Permits to restart query"
  UserDescription: "May be set to Automatic for retry / Not for end user
  unless required"
```

Every `SQL_`-prefixed state sampled on v3.0 carries hand-written,
structured documentation of the exact SQL Query Vault Application workflow
configuration name and call sequence it triggers — precisely what the
addendum predicted, confirmed rather than assumed.

**Unplanned, larger finding: this isn't limited to `SQL_` states.** Several
non-`SQL_` states carry the same kind of direct, human-authored documentation
of exactly what §3.2.A/B/D's join-based detection mechanisms are trying to
derive structurally:

```
RTE_Approval (v3.0):
  "Settings in M-FIles Toolbox / Workflow = MoveToApproval / Set the
  destination Vault = Vision Vault / Object Type = Document / Class =
  Invoice / Destination Workflow = Approbation / Workflow state =
  RTE-NewDocument / ToolsBoxQueryDone = YES"
  UserDescription: "ToolsBoxQueryDone = YES"

Check_Credit (CP1):
  "ConformityVault AddOn / PopulateListWithTextSearch [1] / Search for
  'note de credit' on invoice / Send every invoice with 'note de credit'
  found in property Factures_Mfiles"
```

`RTE_Approval`'s `Description` is a plain-English restatement of exactly the
cross-vault-transfer configuration §3.2.B's NVS join is built to derive —
destination vault, object type, class, destination workflow and state.
`Check_Credit`'s is a plain-English restatement of exactly the add-on-binding
§3.2.D is built to detect. **This doesn't replace the COM-verified join
mechanism** — it's free-form prose, unstructured, not guaranteed current or
complete, and can't be parsed reliably as a data source on its own. But it's
a genuinely valuable **supplementary capture**: Stage 1 should read
`Description`/`UserDescription` verbatim for every state and transition
regardless of what the join mechanism finds, and where both exist for the
same state, present them side by side — the join mechanism's structured
finding as the authoritative signal, the Description text as a human-
readable cross-check that can also catch cases the structured join misses
(e.g. documentation left behind after a config was removed, or written before
one was ever added).

### 12.2 Blue-dot transition markers — RESOLVED: not a distinct COM object

Two independent checks, both negative, same discipline as §9.2/§9.3's
icon/color findings:

- **Assembly-wide type-name sweep** (`Marker`, `Junction`, `Waypoint`, `Dot`,
  `ControlPoint`, `Anchor`, `Vertex`) across the full 1267-type assembly —
  **zero matches.**
- **Re-confirmed `IWorkflowAdmin`'s and `IStateTransition`'s full member
  lists** (the only two places a transition-related object could plausibly
  live) — no separate marker/waypoint collection or sub-object on either.
- **Live corroboration:** every transition on both vaults — 65/65 on CP1,
  68/68 on v3.0 — has **exactly 4 points** in `transitionLayout.path`, with
  zero variation regardless of the transition's own complexity. A genuinely
  discrete, variable-count set of addressable junction objects would be a
  strange thing to fix at exactly 4 across every transition on two
  structurally different vaults; a fixed-size geometric primitive (most
  consistent with a cubic Bézier's 2 anchors + 2 control points, per §9.4's
  still-open Bézier-vs-polyline question) is not.

**Conclusion: option (a) from the addendum — a distinct COM-addressable
object — is ruled out**, confirmed by two independent structural checks, not
assumed. **Option (b) — a rendering of already-captured `path` geometry — is
the far better-supported explanation**, though the exact pixel-level
correlation (which of the 4 points the blue dots visually mark, and whether
M-Files Admin lets a user drag them to edit `path` directly) was not visually
verified against a real M-Files Admin window this pass — a minor residual
unknown, not a blocker, and not the kind of thing that changes what Stage 1
needs to capture (it already captures `path` verbatim).

### 12.3 General completeness sweep — five more fields found, not previously called out

Cross-checking every declared member of `IStateAdmin`/`IStateTransition`
(already in hand from §9's original reflection, re-confirmed this pass)
against what §3.2/§9 actually flagged turned up five real fields that exist,
were visible in the raw dump, but were never named as their own capture
point:

- **`SemanticAliases`** (both states and transitions) — **the highest-value
  find here.** Project memory (2026-08-04 session) documented an unresolved
  open question: an "alias-derivation squash pattern" (`WFS.<Workflow>.<Alias>`
  = state name stripped and squashed) that fit 11 of 13 cases but not all,
  with no SDK-native mechanism ever found — the squash was a guess, not a
  read. `SemanticAliases` may be exactly that SDK-native mechanism, never
  checked because it was never noticed in the reflection output. **Not read
  live this pass** — flagged as the next concrete thing to check, not
  resolved here, since confirming it means reading real values, and this
  pass's scope was the addendum's two specific items plus a naming sweep of
  what's already reflected.
- **`IStateAdmin.InOutPermissions`** — a second, direct ACL field on states,
  distinct from `StateACL` (already captured) and from the action-based
  `ActionSetPermissionsDefinition`. Not yet read live; same treatment as
  `StateACL` needed (capture verbatim, byte-match against `GetNamedACLsAdmin()`
  per §9.5's confirmed-only-mechanism).
- **`IStateTransition.EvaluationOrderNumber`** — determines which of several
  outgoing transitions from one state is evaluated first. This maps directly
  onto `MfilesProperties.md`'s already-implemented `EvaluationPriority`
  concept (§1.6, per `CLAUDE.md`'s 2026-08-11/12 entries) — very likely the
  same underlying SDK field the translator already targets, not a new
  concept to design. Confirming that match is a natural next check, not done
  this pass.
- **`RestrictTransitions`, `CheckInOutPermissions`, `AutomationGUID`,
  `TransitionsRequireEditAccessToObject`** — all confirmed to exist, and all
  sampled at their default/unused value on every single state checked on
  both vaults (`RestrictTransitions=true` always, `CheckInOutPermissions=false`
  always, `AutomationGUID` the all-zero GUID always, on every state sampled).
  Low signal in the data seen so far, but real SDK fields — capture for the
  full-properties completeness goal, flagged honestly as "exists, low
  variance observed" rather than omitted or oversold.
- **Five `*_DEPRECATED` fields on `IStateAdmin`**
  (`AutomaticStateTransitionAllowedByVBScript_DEPRECATED` and its four
  siblings) — the SDK's own naming marks these superseded by the
  transition-level `TriggerMode`/`TriggerCriteria`/`TriggerInDays`/
  `TriggerAllowedByVBScript` fields already captured. Explicitly safe to
  skip, not a silent omission — the SDK itself says so, not an assumption.

### 12.4 Status

**Both addendum items resolved, both vaults checked, per instruction.**
Description/UserDescription: confirmed symmetric, real population data
gathered, the `SQL_` hypothesis confirmed with real text, and a genuinely
valuable supplementary finding beyond what was asked (the same plain-English
documentation pattern also covers workflow-handoff and add-on-binding cases,
not just SQL). Blue-dot markers: confirmed not a distinct COM object via two
independent checks; best-supported explanation is a rendering of already-
captured path geometry. Completeness sweep: five more real fields found,
none blocking, one (`SemanticAliases`) flagged as high-value for a future
pass since it may resolve a standing, unrelated open question from project
memory.

**Folds into Increment 1** alongside `LayoutData` — `Description`,
`UserDescription`, `InOutPermissions`, and the four low-signal-but-real
fields are all direct property reads off objects Stage 1 already visits, not
multi-source joins. `SemanticAliases` and `EvaluationOrderNumber` are
flagged as candidates for the same increment once their actual values are
read live, not deferred as a separate increment by design — just not yet
verified.

---

## 13. Scope-boundary refinement — "capture fully what's in M-Files, don't chase what's outside it" (2026-08-31)

**Phrasing correction, not a scope change.** Several places above (§2.1's
table, §3.1, §3.2.C, §3.3's schema sketch, §7's summary table) used "endpoint
configuration shape only, not the external logic" or similar language for
HTTP Caller / ERP / OCR captures. That phrasing was imprecise and has been
corrected in place at each occurrence — this section states the actual
boundary explicitly so it doesn't get misread again.

**The real boundary:**

- **In scope, captured completely:** anything that lives inside M-Files or an
  add-on's own M-Files-stored configuration. Full add-on name, full bound
  workflow/query/config name, full call sequence where documented (already
  found on `SQL_START_GET_VENDOR_ID` and `RTE_Approval`, §12.1), endpoint
  templates, headers, whatever the vault actually stores. **This is M-Files
  metadata about how an add-on is wired — not external data**, and the same
  byte-faithful, capture-verbatim discipline §3.4/§4.5 already apply to every
  other NVS read applies here too. "Shape only" was never accurate for this —
  §3.4's own mechanism already captures a config's `"configuration"` key
  whole, unfiltered.
- **Out of scope, correctly:** only the behavior on the far side of a
  genuinely external system's own boundary — the SQL Query Vault
  Application's *target database's* internals, what an ERP does with a
  received payload, what an OCR service does with an uploaded document.
  Nothing in M-Files describes that, so there's nothing to extract — this
  isn't a choice to exclude data, it's a fact about where the data doesn't
  exist. `CLAUDE.md` §4.4's own "EXTERNAL — Acomba/Fusion CP1/Info Media...
  NOT discoverable from either tier" language was already drawing the
  boundary correctly at this exact line; only this document's own HTTP
  Caller phrasing needed the fix.

**Sequencing, not permanent exclusion.** Current priority is mastering and
fully capturing the workflow-logic layer well enough to customize and
provision new customer vaults from it. The external-system side (what an ERP
or OCR service actually does with what M-Files sends it) is explicitly not
ruled out — it's a separate, later effort once the core capability above is
solid, not something this correction closes the door on.

**No change to Increment 1's actual scope.** Every field already listed as
in-scope for Increment 1 (§9, §12) was already going to be captured in full —
this section corrects the words describing that, it doesn't add or remove
any field.

---

## 14. `SemanticAliases` — RESOLVED: the real SDK-native mechanism behind the 2026-08-04 open question

**Prompt 1 of the agreed check/build/verify sequence.** Live, read-only,
both vaults, exact values (no summarizing), same discipline as every other
finding in this document. Reflection first (`ISemanticAliases` had never
been reflected before — it turned out to be a single `Value` string, not a
collection, correcting this pass's own first assumption before any live call
was made), then one live pass per vault against the native `"Conformity"`
workflow only.

### 14.1 Population

| Vault | States with non-empty `SemanticAliases` | Transitions with non-empty `SemanticAliases` |
| --- | --- | --- |
| Conformity_CP1 | **47/47 (100%)** | 4/65 |
| Conformity v3.0 | **47/47 (100%)** | 1/68 |

**States: universal, every single one, on both vaults.** Far stronger
coverage than `Description` (55%) or `UserDescription` (0–11%, §12.1).
**Transitions: nearly unused**, and where present, the value is an exact
copy of the transition's own `Name` (e.g. `"Transition - Duplicate=NO"` →
`SemanticAliases.Value == "Transition - Duplicate=NO"`), not an independent
identifier — a real, meaningfully different usage pattern from states, not
partial coverage of the same thing.

### 14.2 Does it explain the two known misfits? Yes — both are real, live data

The 2026-08-04 "alias-derivation squash pattern" (`WFS.<Workflow>.<Alias>` =
state name stripped and squashed) fit 11 of 13 known cases as a guess and
explicitly did not fit two: `WFS.Conformity.ToTrash` and
`WFS.Conformity.Bratravendor`. Both were checked explicitly against this
pass's real output, not assumed either way:

- **`WFS.Conformity.ToTrash`** — **found, real, live.** Assigned to state
  `"RTE_To Trash"` on Conformity_CP1 and `"RTE_To Trash_Ctrl"` on Conformity
  v3.0.
- **`WFS.Conformity.Bratravendor`** — **found, real, live.** Assigned to
  state `"Set__SubTotal"` on Conformity_CP1 — a name bearing **no resemblance
  whatsoever** to "Bratravendor," confirming this isn't a squashing
  transformation gone slightly wrong, it's a fully independent string.

**What this resolves:** both misfits are genuine `SemanticAliases` values,
not guesses that happened to be wrong — the field is real, SDK-native, and
directly readable. The reason the squash-from-current-name heuristic never
fit these two cases is now explained rather than merely observed:
**`SemanticAliases` is set independently of the state's current display
name and does not track renames.** A state renamed after its alias was set
keeps the old alias — `Bratravendor` most plausibly reflects an earlier name
for what's now `"Set__SubTotal"`, though the exact prior name/history isn't
recoverable from this data alone and isn't needed to be: Stage 1 only needs
to capture the value verbatim, not explain its provenance.

**What this does NOT resolve:** whether anything actually *consumes*
`SemanticAliases` at runtime — an add-on binding a state by this alias
rather than by ID or name, a view filter, anything reading `.Value` back.
This pass confirms the field exists and holds real data; it does not confirm
anyone reads it. Genuinely open, not checked here, and not assumed either
way.

**A refinement to the original pattern description, found as a side effect,
not asked for but worth recording:** the middle segment of `WFS.<X>.<Alias>`
is not reliably today's workflow name. Several states on both vaults —
consistently the same set on both, e.g. `RTE_Duplicate`/`RTE_Duplicate1`,
`UPD_DUPLICATE`, `Control Invoices`/`"1- Contrôle facture"` — carry
`WFS.Duplicate.*` rather than `WFS.Conformity.*`, even though both vaults'
workflow is named "Conformity" today. Most likely explanation, not
confirmed: `"Duplicate"` was an earlier name for this workflow (or a
predecessor), and these are its oldest states, aliased before any rename to
"Conformity" — consistent with `Bratravendor`'s own drift-not-squash finding
above. Flagged as an interesting provenance signal visible directly in the
raw data, not something Stage 1 needs to interpret or act on.

### 14.3 Cross-vault stability

Most aliases for states with matching names are **identical** across both
vaults (`"RTE_Approval"` → `"WFS.Conformity.Rteapproval"` on both; `"Trash"`
→ `"WFS.Conformity.Trash"` on both; `"WAIT_SYNCH_CSV"` →
`"WFS.Conformity.Waitsynchcsv"` on both) — a stable, vendor-defined
convention carried consistently across this customer's two deployments, not
arbitrary per-vault data. Where state names differ slightly between vaults
(already known from §11), aliases differ correspondingly rather than staying
identical — consistent, not contradictory.

### 14.4 Schema decision for Increment 1

Capture `SemanticAliases.Value` verbatim, for both states and transitions,
exactly as read — no parsing, no attempt to split `WFS.<X>.<Alias>` into
parts, no squash-derivation logic anywhere (there is nothing left to guess;
the real value is directly readable). Null/empty is a valid, expected result
for the large majority of transitions, not an error case to flag.

---

## 15. Increment 1 — built, tested, live-verified against both vaults (Prompt 2, 2026-08-31)

**Status: complete.** Scope exactly as locked in Prompt 2: `LayoutData`
(3-way branch), `Description`/`UserDescription` (both object types),
`SemanticAliases` (both object types), `InOutPermissions` + the four
low-signal state fields, and the naming-prefix presentation table extended
with `SQL_` and the numbered-hub substring rule. All direct property reads
off objects `WorkflowScanner.cs` already visits — no multi-source joins, no
hardcoded vault/workflow/state name anywhere in the new code.

**Code:** `IMFilesConnector.cs`/`VaultHandle.cs` (new fields on
`WorkflowAdminInfo`/`WorkflowStateAdminInfo`/`WorkflowTransitionAdminInfo`,
read via direct COM property access, all defaulted so no existing call site
broke), `Workflow.cs`/`WorkflowState.cs`/`WorkflowTransition.cs` (new EF
columns, one migration,
`AddWorkflowLayoutDescriptionAliasesIncrement1`), `WorkflowScanner.cs`
(wires the new connector fields through to the new EF columns — no new COM
calls beyond what §3's design already specified). Two new, pure,
connection-free components: `WorkflowLayoutParser` (the null/empty-
string/populated-JSON branch — §11.2's finding turned into a guarded code
path, unit-tested against a literal empty string so the regression can't
silently return) and `PresentationNamingRules` (§10/§13's table, `SQL_` and
the substring-matched `Control_`/`Contrôle_` rule included, the `Sourced`
confidence tag kept in code, not just in docs). One new orchestrator,
`WorkflowJsonExporter`, producing both JSON deliverables from whatever
`WorkflowScanner` already persisted — no new COM calls of its own.

**Tests:** 31 new (`WorkflowLayoutParserTests`,
`PresentationNamingRulesTests`, `WorkflowJsonExporterTests`, plus 3 new
cases in `WorkflowScannerTests`), all against mocks/in-memory SQLite, no
live vault required, matching this project's standing test discipline. Full
suite: **202/202 passing** (this project's test count has grown past the
"131" figure from earlier reports — not a discrepancy, just the current real
number). One real regression caught and fixed along the way: `VaultHandleTests.cs`'s
dynamic test doubles (`FakeWorkflowAdminEntry`/`FakeStateAdminEntry`/
`FakeStateTransitionEntry`) didn't have the new fields at all — 4 tests
failed with `RuntimeBinderException` until the fakes were extended to match,
a real "the fake COM shape has to track the real one" gap, not a flaky test.

**Live verification, both vaults, via the real production connector
(`MFilesComConnector`), not a throwaway script:** ran `WorkflowScanner.ScanAsync`
then `WorkflowJsonExporter.ExportAsync` against Conformity_CP1 and
Conformity v3.0's real, live data. Confirmed by direct inspection of the
real output JSON, not assumed from the code:

- `SQL_START_GET_VENDOR_ID`'s `description` field matches §12.1's live
  finding verbatim ("Workflow configuration = 'Search Vendor &
  LearningCP1'..."), `semanticAliases` = `"WFS.Conformity.StartSqlGetvendorid"`.
- A real transition's `guard.triggerMode` (4) correctly derives
  `isAutomatic: true` in the exported JSON.
- v3.0's schema output: 47 real states in `stateLayout` (the 48th, zero-GUID
  entry-marker row correctly filtered), 68 transitions each with a real
  4-point `path`.
- CP1's `SQL_` state count: **0** — confirmed consistent with CP1's own real
  naming (`UPD_SQL_CP1`/`Fin_UPD_SQL_CP1`, not the `SQL_START_*`/`SQL_END_*`/
  `SQL_ERROR_*` triad v3.0 uses), not a bug in the new code.
- `presentationLayer.sourced` and the `SQL_` rule (present, `icon: null`,
  correctly reflecting it's unmapped) both appear in the real output exactly
  as designed.
- A state's real `InOutPermissionsAclBase64` (CP1): a genuine 48-byte ACL,
  not empty — confirms this field carries real data on real vaults, not
  just in the reflection pass.

**Writes, scoped correctly:** the live run wrote only to this project's own
local SQLite index (`provisioning.db`, via `WorkflowScanner`'s existing
GUID-keyed upsert mechanism — matching every prior Discovery run in this
project's history) and to two temporary JSON files for inspection, both
deleted after verification. Zero writes to either M-Files vault — every call
made was `GetWorkflowsAdmin()`, a read, fully inside V1's read-only boundary.

**Next, per Prompt 3:** a manual review of the real generated JSON for
specific representative states/transitions, before Increment 2 (named-ACL
byte-matching) or Increment 3 (add-on NVS join) add any further complexity.

---

## 16. Post-Increment 1 manual review (Prompt 3) — real output inspected for specific states, both vaults

**Status: complete.** Read-only re-export of the real, committed
`WorkflowJsonExporter` against the already-populated `provisioning.db` — no
new vault connection, exactly matching Prompt 3's own "manual verification
checkpoint, not a coding step" framing.

**A real scope mismatch caught before fabricating anything:**
`SQL_START_GET_VENDOR_ID` does not exist on Conformity_CP1 — confirmed by
grep against the real export (CP1's only `SQL`-bearing state names are
`UPD_SQL_CP1`, `Fin_UPD_SQL_CP1`, `WAIT_SQL_RETRY`), consistent with §11.4's
already-documented naming difference between the two vaults. Substituted
`UPD_VendorID` (CP1's real closest equivalent — same job, vault-specific
naming) rather than invent a match. Full raw JSON for all requested
states/transitions, both vaults, was shown directly to the operator in
chat — not reproduced here verbatim (this section records the findings and
their implications, `progress.md`'s matching entry links back to the
review).

**Four real findings the review surfaced, none visible from a summary:**

1. **`RTE_Approval` and `Trash` share the identical state GUID across both
   vaults** (`{69452ED7-...}`, `{A0C96FC1-...}`). Project memory frames v3.0
   as "delivered fresh by the integrator, not a clone" — shared GUIDs on
   specific states suggests the *workflow itself* may have been
   exported/imported between the two builds independent of a whole-vault
   clone, or some other lineage exists. **Not explained, only observed** —
   flagged for whoever investigates vault provenance next, not resolved
   here.
2. **`Trash.isFinal` differs**: `false` on CP1, `true` on v3.0 — a real
   transition-topology difference (which transitions actually lead
   into/out of `Trash` differs between the vaults), consistent with §11's
   already-documented structural variance, not a new category of problem.
3. **Every state sampled, on both vaults, carried the identical
   `inOutPermissionsAclBase64`.** Flagged in the review as either a genuine
   single default/inherited ACL (plausible) or worth double-checking —
   **this became Prompt 3b, §17 below, which checked it exhaustively.**
4. **CP1's real closest analogue to `SQL_START_GET_VENDOR_ID` is
   `UPD_VendorID`**, not any `SQL_`-prefixed state — a concrete fact for
   whoever designs Increment 2/3 logic that assumes the two vaults name
   equivalent states the same way; they don't, by design/history, not by
   capture error.

**Conclusion:** the review's own goal — confirm the output reads as a
faithful, complete replica of what Increment 1 promised — is met. Nothing
missing that was scoped in, nothing fabricated to paper over the
`SQL_START_GET_VENDOR_ID` absence on CP1.

---

## 17. Full-vault `InOutPermissions` ACL uniformity check (Prompt 3b) — resolved, single answer, both vaults

**Status: complete.** Triggered directly by finding 3 above. Re-exported
via the same real, committed exporter against the already-populated DB —
still no live connection, a read against already-captured JSON, exactly as
requested.

**Every state, every real workflow, both vaults: exactly one distinct
`inOutPermissionsAclBase64` value, no exceptions.**

| Workflow | States | Distinct values |
| --- | --- | --- |
| CP1, `Conformity` | 47 | 1 |
| CP1, `📥 Conformity (imported 2026-08-31)` | 47 | 1 |
| v3.0, `Conformity` | 47 | 1 |
| v3.0, `📥 Conformity (imported 2026-08-25)` | 49 | 1 |

No small-group-vs-rest split anywhere to report — genuinely uniform, not
"mostly uniform with outliers."

**Goes one step further than the minimum finding: the value is
byte-identical across vaults too**, not just uniform within each —
`AAAAAA4AAAAAAAAAAAAAgAAAAIABAAAA/////wAADwAAAAAAAAAAAAAAAIAAAA==` decodes
to the same 46-byte ACL on both CP1 and v3.0, two structurally different
vaults. Stronger than "one default per vault" — consistent with a
vendor/template-level convention that predates either specific deployment,
not something set per-vault.

**Design implication for Increment 2, stated explicitly so it's checkable
later:** byte-matching against `GetNamedAclsAdminAsync()` should be built
and tested expecting **one dominant match across every state on both
vaults**, not a distribution requiring disambiguation logic. If Increment
2's real byte-match ever comes back with more than one distinct Named ACL
name for this value, or a different name per vault for what's the same
bytes, that's a real signal to investigate, not an implementation detail to
shrug off — worth writing as an explicit acceptance check in Increment 2's
own test suite, not left as an informal expectation.

**What this check does NOT cover, flagged rather than assumed:** only
`InOutPermissions`. `StateACL` and `IStateTransition.AccessControlList`
(§9.5's other two flagged-but-uncaptured direct ACL fields, still
Increment 2's own territory) may or may not show the same uniformity —
unknown, not to be assumed identical to this result until checked the same
way once captured.

**Unplanned finding, noted not chased:** CP1 now has a second workflow,
`"📥 Conformity (imported 2026-08-31)"`, dated today, that was not present
in earlier passes this same session. `WorkflowScanner` only ever reads —
it does not create workflows on the vault side — so something else pushed
into Conformity_CP1 live, today, during this session. Flagged for
awareness; not investigated further, out of scope for this ACL check.

---

## 18. CP1 mystery-workflow investigation (Part 1) — resolved; alias-support and add-on structured-field audit (Part 3) — complete

### 18.1 Part 1 — resolved, explained, benign

Investigated `"📥 Conformity (imported 2026-08-31)"` (§17's unplanned
finding) across every channel available before touching CP1 further, per
explicit instruction not to proceed until explained.

- **Conformity_CP1's own vault Event Log** (`EventLogOperations.ExportRange`,
  read-only, logging confirmed enabled): the most recent 500 events
  (2026-08-14 through today) contain **zero events of any kind today other
  than ordinary Login/Logout** — the entire slice holds exactly one
  non-Login/Logout event (`ObjectVersionDestroyed`, 2026-08-14, unrelated).
  Workflow-structure changes evidently generate no vault event-log entry at
  all — extends, rather than contradicts, this project's already-established
  "NVS writes generate zero event-log entries" finding (`CLAUDE.md` §4.5)
  to vault-structure writes generally, not just NVS config.
- **Windows Application Event Log**: real activity found, all of it
  `MFServer` restarting at ~9:04–9:19 AM today and every VAF add-on starting
  back up as a result — ordinary service-restart noise, not a
  workflow-creation event.
- **This project's own push mechanism** (`electron/main.cjs`'s `mfiles:push`
  handler): confirmed it leaves no local trace by design — the payload JSON
  is written to a temp file and explicitly deleted once `push-to-vault.ps1`
  finishes; progress is streamed to the renderer over IPC only, never
  persisted.
- Windows process-creation auditing (Event ID 4688, which would show the
  exact process invocation) could not be checked — `auditpol` required
  elevated privileges unavailable in this session.

**Circumstantial signal, not proof:** every non-`SYSTEM` login in CP1's own
event log, across the whole two-week window, comes from the same machine
(`DESKTOP-DKCS42P\owner`) this session runs on, and the workflow's name
matches this project's own established push-artifact naming convention
exactly (`📥 <Workflow> (imported <date>)`, identical to v3.0's own
2026-08-25 artifact).

**Resolved by direct confirmation, not inference:** asked the operator
directly. **Confirmed: they pushed it themselves.** Benign, explained. No
further investigation needed. `WorkflowScanner`/this project's own read
tooling did not create it — consistent with everything found above.

### 18.2 Part 3 — alias support across all 9 element types, both vaults

**Method:** reflection first (assembly-wide, no connection), then one live
pass per vault reading real `SemanticAliases` population plus the actual
`GetXByAlias` method inventory.

**Structural finding: `SemanticAliases` exists on 8 of 9 types directly** —
`IObjectTypeAdmin`, `IObjectClassAdmin`, `IWorkflowAdmin` (missed in the
original §9 reflection dump, only surfaced now), `IStateAdmin`,
`IStateTransition`, `IPropertyDefAdmin`, `IUserGroupAdmin`,
`INamedACLAdmin` all carry the identical `ISemanticAliases`/`.Value`
mechanism already confirmed for states/transitions (§14). **Value lists are
the one exception** — no `SemanticAliases` property exists on the plain
`IValueList` object at all (confirmed live: reading it threw, on every one
of 29/24 value lists checked on CP1/v3.0). Value-list aliasing instead runs
through a separate, generic mechanism — `IMetadataStructureAliases`
(`IVault`-level, not per-object), which exposes a `StructureAliases`
collection per type across **all nine** types at once (`Class`, `NamedACL`,
`ObjectType`, `PropertyDef`, `StateMetadata`, `StateTransition`,
`UserGroup`, `Valuelists`, `Workflow`) — plus a generic
`GetMetadataStructureItemIDByAlias(MFMetadataStructureItem, alias)`
resolution method, an alternative to the 9 type-specific `GetXByAlias`
calls. **Not yet live-tested** — found via reflection, not yet confirmed to
return real data for value lists specifically; flagged as the concrete next
check before any value-list alias capture gets built.

**All 9 `GetXByAlias` methods named in the request confirmed to exist**,
each on its real host interface: `GetWorkflowIDByAlias`,
`GetWorkflowStateIDByAlias`, `GetWorkflowStateTransitionIDByAlias`
(`IVaultWorkflowOperations`), `GetNamedACLIDByAlias`
(`IVaultNamedACLOperations`), `GetUserGroupIDByAlias`
(`IVaultUserGroupOperations`), `GetObjectClassIDByAlias`
(`IVaultClassOperations`), `GetValueListIDByAlias`
(`IVaultValueListOperations`), `GetPropertyDefIDByAlias`
(`IVaultPropertyDefOperations`), `GetObjectTypeIDByAlias`
(`IVaultObjectTypeOperations`). Structural existence only — none has been
live-called yet to confirm it actually resolves a real alias to a real ID
on either vault; that's the natural next check, not done in this pass.

**Live population, both vaults — a real, clean three-way split:**

| Type | CP1 | v3.0 | Pattern |
| --- | --- | --- | --- |
| Object types | 5/12 | 3/10 | Real usage — `OT.<Name>` (e.g. `OT.Vendor`, `OT.Company`) |
| Classes | 3/14 | 3/12 | Real usage — `CL.<Name>` (e.g. `CL.Invoices`, `CL.Trash`) |
| Property defs | 96/208 (46%) | 89/193 (46%) | Real usage — `PD.<Name>` (e.g. `PD.InvoiceNo`) |
| Workflows/states | 1/1, 47/47 | 1/1, 47/47 | Real usage — `WF.<Name>` / `WFS.<Workflow>.<State>` (§14) |
| Transitions | sparse | sparse | Confirmed unused-by-default (§14) |
| User groups | 0/2 | 0/4 | Field exists, **100% unused** |
| Named ACLs | 0/4 | 0/4 | Field exists, **100% unused** |
| Value lists | 0/29 (property doesn't exist) | 0/24 (property doesn't exist) | Different mechanism entirely, see above |

**This is not a minor detail — it's direct, independent confirmation of the
operator's own schema decision, found in real vendor config, not just
argued for.** SQL Query Vault Application's own live config (read in full
this pass, see §18.3) references vault elements **by alias**, not GUID or
numeric ID, throughout — `Property: "PD.SqlReady"`,
`State: "WFS.Conformity.Workflowerreur"`, `MF_WF_SQL: "WF.Conformity"`. The
add-on vendor already treats alias as the portable, cross-vault-stable
identifier — the same conclusion the operator's schema decision reaches
independently, now with direct vendor-config evidence behind it rather than
only architectural reasoning.

**Named ACLs and user groups being 0% used is worth taking at face value,
not treated as a gap**: the field exists (confirmed via reflection AND a
live, non-throwing read), it's simply never populated on either real vault.
Consistent with §17's own named-ACL finding (a single default ACL
everywhere) — nothing in this vault pair's real data has ever needed a
named, aliased reference to a specific ACL or group.

### 18.3 Add-on structured-field check — one confirmed, one still unconfirmed

**SQL Query Vault Application: CONFIRMED structured, not free text.** Read
the full `"configuration"` NVS value (not just a substring check, per this
pass's explicit ask). Server connection fields are real, distinct, nested
JSON keys — `ConnectionConfig.ServerName`, `ConnectionConfig.Database`,
`ConnectionConfig.AuthenticationMethod`, `ConnectionConfig.Login` — not
prose inside a description field. **A genuinely new fact for this
project**: the server name is `SRV-T450` — this directly answers
`CLAUDE.md` §4.4.3's own open note that "SQL Query Vault Application's own
connection config is a DISTINCT second SQL connection layer" without
previously recording what that second layer's real target was.

**A live credential was read in this config and is being handled per the
standing rule (`CLAUDE.md` §4.4.2: "Credentials found in this config stay
`[REDACTED]` everywhere").** A real login/password pair for the
`SRV-T450`/`MfilesData` connection is present in the live config, identical
on both vaults. Not reproduced here or anywhere else — the field names
(`Login`, `Password`, `AuthenticationMethod`) are structural facts worth
recording; their values are not.

**HTTP Caller: still UNCONFIRMED, not resolved either way.** The guessed
namespace (`Docned.HTTPCaller.VaultApplication.VaultApplication`) returned
no `"configuration"` key on either vault — same result as every prior
attempt (§3.4, §5). This pass does not newly resolve HTTP Caller's config
shape; it remains blocked on decompiling the real assembly to find its
actual namespace, exactly as already flagged.

**Bonus, unplanned:** `WorkflowConfigurations` is a real array with multiple
distinct SQL-workflow-config entries per add-on instance (at least 2 on
CP1, 3 on v3.0, in this pass's own dump) — each with its own
`State`/`MoveToState`/`UpdateOnSuccess`/`UpdateOnFailure` block, all
alias-addressed. Confirms this project's existing add-ons-inventory design
(§3.4/§4) needs to capture the array whole, not assume one config = one
workflow binding.

### 18.4 Status

Part 1: resolved, benign, confirmed by the operator directly. Part 3:
complete for the population/structured-field questions asked; two natural
follow-ups flagged, not yet done — live-testing the 9 `GetXByAlias` calls
against real aliases, and confirming `IMetadataStructureAliases` actually
returns value-list alias data. Neither blocks Increment 2 (Part 2, next).

---

## 19. Increment 2 grounding check — the acceptance-test premise doesn't hold, flagged before writing any code

**Status: investigation complete, code deliberately not started.** Before
implementing byte-matching, checked live what the confirmed-uniform
`InOutPermissions` value (§17) actually resolves to against the real 4
Named ACLs on both vaults, and whether `StateACL`/
`IStateTransition.AccessControlList` are uniform the way `InOutPermissions`
was. Read-only throughout — `GetNamedACLsAdminAsync` and `GetWorkflowsAdmin`
only, no writes.

### 19.1 The result contradicts the acceptance test's own premise

**`InOutPermissions`' known value matches none of the 4 real Named ACLs, on
either vault.** Byte-for-byte, not close-enough:

```
InOutPermissions (both vaults):
  AAAAAA4AAAAAAAAAAAAAgAAAAIABAAAA/////wAADwAAAAAAAAAAAAAAAIAAAA==

Named ACLs, both vaults (identical set on both):
  "Full control for all internal users":
    AAAAAA4AAAAAAAAAAAAAgAAAAIABAAAA/////wAAAwAAAAAAAAAAAAAAAIAAAA==
  "Only for me":
  "Read access for external users, full control for internal users":
  "Read access for internal users, full control for me":
    AAAAAA4AAAAAAAAAAAAAgAAAAIABAAAA/v///wAAAwAAAAAAAAAAAAAAAIAAAA==
    (all three of these are byte-identical to each other)
```

**`StateACL` (47/47 states) and `IStateTransition.AccessControlList`
(65/68 transitions) are each independently uniform** — one distinct value
per field, per vault, same clean pattern as `InOutPermissions` (§17). But
neither field's value matches any Named ACL either, on either vault.

### 19.2 Two distinct findings, not one

1. **The three workflow-level ACL fields resolve to zero Named ACLs, not
   one — consistently, on both vaults.** This isn't "inconsistent," the
   specific bug shape the acceptance test's own wording anticipated ("if it
   resolves to anything other than one consistent name, treat that as a
   bug") — it's a third, distinct outcome the test wasn't written to
   recognize: **zero, consistently.** The workflow's real ACLs are custom
   values, structurally close to (but not identical to) "Full control for
   all internal users" — differing by what looks like a single permission
   flag — not references to any defined Named ACL at all.
2. **Independently, three of the four real Named ACLs are byte-identical
   to each other.** `"Only for me"`, `"Read access for external users,
   full control for internal users"`, and `"Read access for internal
   users, full control for me"` all share the exact same
   `AccessControlListForNamedACL` bytes, on both vaults. This is direct,
   live confirmation of exactly the risk `discovering.md` §9.5/§3.2.F
   already flagged before ever attempting a real match: *"a byte-for-byte
   match... works but silently misclassifies a coincidentally-identical
   inline ACL as a named reference"* — except worse than a coincidence
   between one named and one inline ACL, this vault has three genuinely
   different **names** the byte-matching mechanism could never
   distinguish between even in a case where a match did exist.

### 19.3 What this means before writing Increment 2

The acceptance test as specified — "resolve to a single, consistent Named
ACL name on both vaults, treat anything else as a bug" — can't be met as
literally written, because the real answer is "resolves to no Named ACL on
either vault," which the instruction's own two named outcomes (one
consistent name / inconsistent-treat-as-bug) didn't anticipate as a third
case. **Not fabricating a match to satisfy the letter of the test.**

Genuinely different design paths from here, each legitimate, not decided
here:

- Capture and report `resolvedNamedAcl: null` for all three fields, on
  both vaults — an honest, *consistent* result (matching the spirit of
  "same answer on both vaults," if not the letter of "one name") — and
  write the acceptance test around **that**, i.e. assert the match is
  `null` on both vaults, not assert a specific name.
- Treat "zero matches, consistently" as itself confirming the mechanism
  works correctly on real data that happens to have no named-ACL
  reference — the workflow's ACL genuinely isn't a Named ACL reference,
  and the matcher correctly says so instead of forcing a coincidental
  near-match.
- Separately and regardless of the above: the 3-way Named ACL collision
  needs its own handling — when a byte value *does* match, and multiple
  Named ACL names share those bytes, the resolver needs to report all of
  them (or explicitly flag "ambiguous"), never silently pick one.

**Not proceeding to write Increment 2's code until this is confirmed** —
same discipline as Part 1's own gate, applied here because the premise
changed, not because of a technical blocker.

---

## 20. Increment 2 — built, tested, live-verified against both vaults

**Status: complete.** Resolution confirmed and implemented exactly as
directed after §19's finding: `resolvedNamedAcl` (per field, per state/
transition) is `null` when zero of the vault's real Named ACLs byte-match —
the correct, expected result on today's data, not an error — and any
future match that lands on the confirmed 3-way collision group reports
**all** matching names plus an explicit `ambiguous: true`, never one
silently picked.

**Code, same treatment as Increment 1:** `StateAclBase64`
(`IStateAdmin.StateACL`) and `AccessControlListAclBase64`
(`IStateTransition.AccessControlList`) added to
`IMFilesConnector.cs`/`VaultHandle.cs`/the EF models, captured verbatim,
one new migration (`AddStateAndTransitionAclIncrement2`). A new pure,
connection-free component, `NamedAclResolver` — `Resolve(aclBase64,
namedAclsByName)` returns `null` (no match) or a `NamedAclMatch` carrying
every matching name and an `Ambiguous` flag, deterministically ordered, not
enumeration-ordered. Wired into `WorkflowJsonExporter`, which now also
takes `IRepository<NamedAcl>` and resolves `InOutPermissions`/`StateACL`
(state) and `AccessControlList` (transition) against the vault's own
`NamedAcl` rows at export time — resolution is derived at read time from
two independently-scanned sources (`WorkflowScanner` and the pre-existing
`UsersGroupsAclsScanner`), not baked in at scan time, so it always reflects
current data from both.

**Tests: 210/210 passing (8 new)** —
`NamedAclResolverTests` (pure unit tests: null/empty input, zero matches
using the real confirmed-non-matching value, a clean single match, and the
collision case using synthetic data built from the real confirmed
collision-group bytes, per instruction, since no live data currently
exercises that path); the acceptance test (`[Theory]`, both real vault
GUIDs, seeded with the real 4 Named ACLs and the real confirmed-uniform
workflow ACL value, asserting `null` on all three resolved fields on both
vaults — replacing the earlier single-consistent-name assumption
outright); and a collision test at the full export-pipeline level (not just
`NamedAclResolver` in isolation) proving the JSON output itself reports all
3 names with `ambiguous: true` and never a bare string. One real,
self-authored mistake caught before it shipped: the acceptance test's first
draft used the *original* Conformity's GUID (`{008446DF-...}`) instead of
Conformity_CP1's real GUID (`{F542FB91-...}`) — caught and fixed before
running, not left in.

**Live-verified against both real vaults through the real production
connector and the real, already-populated `UsersGroupsAclsScanner`** (not
a throwaway script) — re-ran `WorkflowScanner` (now capturing the two new
ACL fields) and `UsersGroupsAclsScanner` against both vaults, then the real
`WorkflowJsonExporter`. Confirmed directly in the real output: `RTE_Approval`
and `Trash` on both vaults show `inOutPermissionsNamedAcl: null` and
`stateAclNamedAcl: null`, with `stateAclBase64` genuinely present (captured,
not dropped) — exactly matching §19's finding and the acceptance test's own
assertion. Zero vault writes — every call made was a read
(`GetWorkflowsAdmin()`, `GetNamedACLsAdminAsync()`); the only writes were to
this project's own local SQLite index, via the same upsert mechanism every
prior scan in this project has used.

**Permanent constraint recorded, not just an Increment-2 footnote**:
`CLAUDE.md` §8 (Known Pitfalls) now carries this as a standing rule for any
future byte-matching work in this project — report every matching name,
flag ambiguity, never silently pick one.

**Status at end:** ready to move to either Increment 3 (add-on NVS join
for cross-vault-transfer and add-on-dependency detection) or the alias-
support audit's remaining live checks (the 9 `GetXByAlias` calls against
real aliases, `IMetadataStructureAliases`'s value-list alias data) — both
independent of Increment 2, either order, per instruction.

---

## 21. Increment 3 — add-on NVS join (cross-vault-transfer + add-on-dependency detection), built, tested, live-verified against both vaults, one real bug caught and fixed by the live check itself

**§3.2.B/D's join, built.** This is the piece §4/§7's summary table has called
"New capture — architecturally a join between native state data and add-on
NVS config, not a single field" since the very first draft of this document.
Everything below is new code — `ProvisioningAI.Discovery.Services.AddonNvsJoiner`
(pure, static, no COM) plus `WorkflowScanner.cs` wiring — not a documentation-only
pass.

### 21.1 Live structural investigation before writing any join code

Per this increment's own instruction ("confirm the join correctly surfaces
what's already known to be there before trusting it on unexamined states"),
the real NVS config JSON for all three candidate apps
(`ConformityVaultApplication.VaultApplication`, `Docned.SQL.VaultApplication.VaultApplication`,
`Docned.VaultToolbox.VaultApplication`) was pulled live from both vaults
first — via a throwaway scratch harness, redacted (credentials excluded by
key-name pattern, same standing rule as everywhere else in this project),
deleted after — and read structurally before any join logic was designed.

**Two real binding shapes found, repeated across every config section, never
a section-specific one:**

- **A sibling `"State"` + workflow-reference pair on the same JSON object** —
  either directly (Vault Toolbox's and SQL Query Vault Application's
  top-level `WorkflowConfigurations[i]` entries) or nested one level under a
  `"WorkflowAndState"` key (every `ConformityVaultApplication` section:
  `ChangeClassInWorkflow`, `StringCharacterRemovalIntoNewProperty`,
  `DatabaseTableToCSV`, `PopulateListWithTextSearchs`, ...).
- **`"StartWorkflowAndState"`/`"EndWorkflowAndState"` pairs** — only on
  `ConformityVaultApplication`'s `ChangeWorkfow` entries (the same-vault
  direct-state-jump mechanism CLAUDE.md §4.4.3 already documented from
  Configuration-tree data — `IN_OUT_UPD_CP1`: `IntoUpdCp1`→`OutToUpdCp1`,
  `IN_OUT_CREDIT`: `OutCredit`→`InCredit`).

**A real, live-confirmed correction to §18.3's own "all alias-addressed"
characterization**: `StateRef` values are a genuine MIX — an alias string
(`"WFS.Conformity.Rteapproval"`) in most places, but a bare numeric M-Files
ID (e.g. `"136"`, `"120"`, `"151"`) in several `ConformityVaultApplication`
sections and SQL Query Vault Application's own `MoveToState` field. §18.3's
finding held for the two fields it sampled, not for the config as a whole —
recorded here as the correction, not silently re-asserted.

**Cross-vault detection mechanism, confirmed live:** the same config entry
that carries the `"State"` binding also carries, when the action is a real
cross-vault move, a sibling `"MoveObjectSettings"` block
(`VaultGuid`/`ObjectGuid`/`ClassGuid`/`Workflow`/`WorkflowState` — the
destination, per CLAUDE.md §4.4.3) — or, for a cross-vault *search* (not a
move — duplicate detection), a `"SearchLocations[]"` array **nested one level
deeper**, under a `"SearchForDuplicatesSettings"` wrapper, not a direct
sibling the way `MoveObjectSettings` is. `MoveObjectSettings` itself carries
no vault display name — a first pass over the whole config document collects
every `{VaultGuid,Name}` pair found inside any `SearchLocations` entry
(confirmed live: `"Approbation"` only ever appears there) and backfills it
onto any `MoveObjectSettings` match on the same GUID.

### 21.2 A real bug, caught only because the increment's own instruction demanded checking a named example, not just building and moving on

The first implementation required a literal `"Workflow"` sibling next to
`"State"` before treating an object as a binding. Building it against the
Vault Toolbox and `ConformityVaultApplication` examples first, it looked
complete — those two apps' configs both use `"Workflow"`. **Running it live
against both real vaults (the increment's own required step) surfaced that
SQL Query Vault Application's own top-level `WorkflowConfigurations[i]`
entries use `"MF_WF_SQL"`, not `"Workflow"`, for the identical role** — the
JSON key differs by add-on even though the value (`"WF.Conformity"`) and the
semantic role are the same. The first live run against CP1 showed the exact
symptom: 25 bindings found, 25 resolved, zero from `Docned.SQL.VaultApplication` —
a clean-looking run that was silently missing an entire add-on. This would
not have been caught by unit tests alone (the synthetic tests were written
from the same two confirmed-`"Workflow"` examples the code was); it surfaced
specifically because the increment's instructions required live-checking a
named SQL_-prefixed example against real data, not just any example.

**Fixed**: the walk now accepts either `"Workflow"` or `"MF_WF_SQL"` as the
workflow-reference sibling. A third binding shape was added the same pass,
found in the same SQL Query Vault Application data: a nested
`"UpdateOnFailure.State"` — the add-on's own same-workflow redirect target on
a SQL call failure (confirmed live: both `"Search Vendor & LearningCP1"` and
`"CP1_DATA"` redirect to `WFS.Conformity.Workflowerreur` on failure) — the
same class of fact as `ChangeWorkfow`'s Start/EndState, this add-on's own
naming for it. Re-running live after the fix: **CP1 went from 25/25 found to
29/29 found/resolved; v3.0 from 25/25 to 31/31** — the SQL_-prefixed states
now correctly show up (`UPD_VendorID`, `UPD_SQL_CP1`, `WORKFLOW_ERREUR` on
CP1; `SQL_START_GET_VENDOR_ID`, `SQL_START_ SET_CREDIT_OR_INVOICE`,
`SQL_ERROR__GET_VENDOR_ID`, `SQL_ERROR_ SET_CREDIT_OR_INVOICE`,
`SQL_ERROR_UPDATE_CP1`, `SQL_START_UPDATE_CP1` on v3.0). A regression test
(`AddonNvsJoinerTests.FindBindings_SqlQueryVaultApplicationShape_MF_WF_SQL_SiblingKey_StillMatches`)
locks this in using the exact real field names.

### 21.3 Live verification against both vaults — matches every prior hand-derived finding independently

Run through the real, production `WorkflowScanner`/`AddonNvsJoiner`, the real
`MFilesComConnector`, against both real vaults, into a throwaway SQLite file
(scratch harness, deleted after):

**Both vaults resolve 100% of found bindings — no found-but-unmatched
binding on either vault today** (CP1: 29 found, 29 resolved; v3.0: 31 found,
31 resolved). This closes a standing open flag from §18.3 ("one entry's
state is given as `WFS.Conformity.Testupdsqlcp1`, not yet cross-checked
against the confirmed 47-state list — flagged, not resolved"): it resolves
cleanly to the state named `UPD_SQL_CP1` — its alias just doesn't match its
display name, same lesson as §14's `ToTrash`/`Bratravendor` misfits.

**Independently reproduces prior hand-derived findings, via a completely
different mechanism (structured NVS join vs. either Configuration-tree
screenshots or hand-read `Description` prose) — cross-validation, not a
repeat of the same check:**
- `RTE_Approval`'s cross-vault transfer resolves with the full 5-field
  destination cluster (`VaultGuid`, `ObjectGuid`, `ClassGuid`, `Workflow`,
  `WorkflowState`) exactly matching skills.md's earlier decompile-derived
  finding — and, confirmed live, the two vaults carry **different** clusters
  (CP1 → `{281953C0-...}`/`{5012788D-...}`/`{C9B5E231-...}`; v3.0 →
  `{D0A1AE54-...}`/`{62350A05-...}`/`{F1C725D5-...}`), matching CLAUDE.md
  §4.4.3's design statement that this whole cluster changes together per
  deployment.
- `UPD_EXPORT_VENDORLIST` (CP1) resolves to *both* the live `CP1_DATA` export
  and the disabled `"Update CSV For CP1 (Disable)"` Sage50 sibling — exactly
  matching skills.md's `Sage50IMPExport` finding ("bound to the same state as
  the live `DatabaseTableToCSV` export").
- `IN_TO_UPD_CP1`/`OUT_TO_UPD_CP1` and `OUT_CREDIT`/`IN_CREDIT` resolve as the
  two `ChangeWorkfow` start/end pairs, exactly matching skills.md's
  `ChangeWorkfow` finding (`IN_OUT_UPD_CP1`, `IN_OUT_CREDIT`).
- `WORKFLOW_ERREUR` (CP1) resolves as the `UpdateOnFailure.State` target of
  *both* `"Search Vendor & LearningCP1"` and `"CP1_DATA"` — exactly matching
  skills.md's finding.

**A genuinely new finding, not previously documented**: v3.0's Vault Toolbox
config has cross-vault `MoveToArchive[1]`/`MoveToArchive[2]` actions (bound
to `Rte_Archive_Ctrl`/`Rte_Archive_Ctrl[2]`) that **do not exist on CP1** —
a real structural difference between the two vaults' Toolbox configs, not
previously flagged. Consistent with CLAUDE.md §4.4.1's "Archive may be a
FOURTH VAULT... noted for future scope" — here it shows up as a real,
already-configured Vault Toolbox action on v3.0, worth a look in a future
session, not pursued further this pass (out of this increment's scope).

**Confirmed null on transitions, on both vaults, as expected rather than
assumed:** zero transitions matched any add-on binding on either vault — the
"Transition"/"MF_ST_TRANS_SQL" GUID fields seen in the raw config are shared
across multiple unrelated actions (confirmed: identical value on both
`MoveToApproval` and `MoveToStatement`), not a per-transition identifier, so
they were correctly never used as a join key. The lookup still runs
symmetrically on transitions in code (not skipped) — this is a fact about
this vault's current data, not a guarantee assumed to hold on every vault.

**Deliberately out of scope, not silently pretended to be covered:**
M-Files Property Calculator's own real state bindings (confirmed to exist —
`SET_CREDIT_NEGATIF`'s rules literally read `"Basic: State =  SET_CREDIT_NEGATIF; ..."`)
are embedded inside a free-text rule/condition `Name` string, not a
structured field — left out rather than force-fit with prose parsing.
`Docned.HTTPCaller.VaultApplication` stays excluded, unchanged from Part 3
(§18.3) — its config shape is still unconfirmed.

### 21.4 What was built

- `AddonNvsJoiner` (`ProvisioningAI.Discovery.Services`) — pure, static,
  recursive JSON walk, no COM, fully unit-tested against literals mirroring
  the real confirmed shapes (structure only; no credential fields appear in
  any of these shapes, so nothing needed redacting in the tests either).
- `WorkflowState`/`WorkflowTransition` gained two new nullable JSON columns
  each — `AddonDependenciesJson` (same-vault add-on bindings: namespace +
  action name, a pointer into a future add-ons inventory JSON, deliberately
  never the add-on's own settings) and `CrossVaultTransfersJson` (the subset
  with a differing destination `VaultGuid`, with the structured
  object/class/workflow/state fields where the binding is a real move).
  New migration `AddAddonNvsJoinIncrement3`.
- `WorkflowScanner.cs` reads the three known-config-bearing namespaces once
  per vault (not once per state), builds an alias/MFilesId lookup table, and
  resolves each already-scanned state/transition against it — a malformed
  or absent add-on config is logged and skipped, never thrown, since a
  third-party add-on's config isn't a project invariant the way an
  unresolved built-in-value-list GUID is. `WorkflowScanResult` gained
  `AddonBindingsFound`/`AddonBindingsResolved` so a found-but-unmatched
  binding is visible in the scan's own logging, not silently dropped.
- `WorkflowJsonExporter` surfaces both fields verbatim on every state and
  transition (`addonDependencies`/`crossVaultTransfers`) — no new resolution
  logic at export time, since Increment 3's join runs once at scan time.
- `IMFilesConnector.cs`'s `GetNamedValuesAsync` doc comment, stale since
  before §4.4.2's correction (it still said "not reachable through this or
  any other public COM/REST API found"), updated per this section's own
  earlier instruction to stop citing the pre-correction finding.
- 223/223 tests passing (13 new: 8 `AddonNvsJoinerTests` covering every
  confirmed binding/cross-vault shape plus the `MF_WF_SQL` regression, 5
  `WorkflowScannerTests` covering the end-to-end wiring including the
  found-but-unresolved and no-add-on-configured paths).

### 21.5 Status

Increment 3 complete: built, unit-tested, and live-verified against both
real vaults through the real production connector/scanner, with one real
bug (the `MF_WF_SQL` sibling-key miss) caught and fixed by the live check
itself, not left latent. Not yet done, explicitly out of scope for this
increment per its own instruction: pulling the add-on configuration's own
settings (server names, endpoints, connection strings) into an add-ons
inventory JSON — now that this join confirms exactly which states point at
which named config entries, that inventory extraction is the natural next
piece, scoped separately.

---

## 22. Add-ons inventory JSON — built, tested, live-verified against both vaults; Status-column and Custom Agents investigated separately; a real connector filter bug and a real false-ambiguity bug both caught and fixed

**Context restated, since it changes how several apps are read this phase**:
Conformity is a preflight — invoices run through vendor/duplicate/credit/PO
checks before Vault Toolbox transfers a compliant one to Approbation, where
it's actually acted on. SQL Query Vault Application, credit-check, and
duplicate-check add-on configs are core business logic (the conformity
checks the vault is named for), not incidental integration detail — treated
that way throughout this section.

### 22.0 Status-column discrepancy — investigated, not resolved to a single confident answer

Live, via the corrected `GetCustomApplicationsAsync` (§22.1 below), both SQL
Query Vault Application and HTTP Caller for M-Files show **`Enabled=True`
on both vaults**, confirmed stable across 5 consecutive reads each — the
live COM API does not reproduce a "Disabled" operational state for either
app on either vault. The one real, differentiating signal found is
`LicenseStatus` (`GetCustomApplicationLicenseStatus`, also confirmed stable
across 5 reads, not flaky): SQL Query Vault Application = 1 (NotNeeded) on
both vaults; HTTP Caller = 4 (Valid) on CP1 but **2 (NotInstalled) on
v3.0**. Full enum, reflected live against the real SDK (correcting this
project's own earlier partial citation of it): `0=Unknown, 1=NotNeeded,
2=NotInstalled, 3=Installed, 4=Valid, 5=Invalid, 6=FormatError, 7=Trial,
8=GracePeriod`.

**Not resolved to a single confident cause**: this project has no way to
read M-Files Admin's own rendered UI directly, so the Status column's exact
text/logic can't be independently confirmed from here. Most plausible
reading of the evidence: Admin's "Status" column most likely surfaces
license/registration state, not the `Enabled` operational flag — a
"NotNeeded" or "NotInstalled" license status could reasonably render as
something other than a clean "OK"/enabled indicator, which is consistent
with a `Disabled`-looking Status without the app being operationally
disabled. This is a hypothesis grounded in the live data, not a verified
fact — recommend the operator confirm directly which vault/app they were
viewing and what the column literally says, since the two apps show
*different* LicenseStatus values from each other and (for HTTP Caller)
between vaults.

### 22.1 A real, pre-existing correctness bug in this project's own connector — the Server-type filter silently excluded a whole category of installed apps

Live enumeration via `GetCustomApplicationsEx2` with every combination of
`MFCustomApplicationType`/`MFExtApplicationPlatform` found something the
Server-type-only filter this project's `VaultHandle.GetCustomApplicationsAsync`
has used since it was first written has **always** hidden: passing
`MFCustomApplicationTypeUnspecified` (0) instead of `...Server` (2) returns
every app the Server filter returns **plus** a real, additional set —
`M-Files Custom Agents`, `M-Files Aino`, `M-Files Metadata Agent`, `M-Files
Metadata Agent at Scale`, `M-Files Compliance UI` — confirmed present on
both vaults, identically. Confirmed via `GetCustomApplication(id)` directly
that each of these apps' own `.ApplicationType` property reads `2` (Server)
when checked directly — so `GetCustomApplicationsEx2`'s own type parameter
does not simply filter by matching against the returned object's
`ApplicationType`, despite what the parameter name implies. Root cause not
fully explained from outside the SDK; the reproducible, actionable fact is
confirmed on both vaults: Unspecified is a strict superset, never a
different view, of what Server returns.

**This is why "M-Files Custom Agents" was never found in any prior session
in this project** (§4.4.2's task-queue-based fifth-app discovery, the
Part 3 add-on structured-field audit, Increment 3's own namespace
selection) — every one of them enumerated apps via the same Server-filtered
call. **Fixed**: `VaultHandle.GetCustomApplicationsAsync` now passes
Unspecified. `IMFilesConnector.cs`'s doc comment updated to match. No test
broke — the existing unit test's fake COM shape ignores the filter
parameters entirely, same as the real API's own behavior once corrected.

### 22.2 Add-on version/status inventory, both vaults — sanity check as instructed

| App | CP1 Version | CP1 Enabled/License | v3.0 Version | v3.0 Enabled/License |
|---|---|---|---|---|
| SQL Query Vault Application | 3.4.2 | True / NotNeeded(1) | 3.4.2 | True / NotNeeded(1) |
| HTTP Caller for M-Files | 3.4.2 | True / Valid(4) | 3.4.2 | True / NotInstalled(2) |
| M-Files Vault Toolbox | 3.2.1 | True / NotNeeded(1) | 3.4.1 | True / NotNeeded(1) |
| ConformityVaultApplication | 3.4.3 | True / NotNeeded(1) | 3.4.3 | True / NotNeeded(1) |
| M-Files Property Calculator | 25.3.65 | True / NotNeeded(1) | 26.5.74 | True / NotNeeded(1) |
| M-Files OLE DB External Object Type Connector | 26.3.15779.0 | True / NotNeeded(1) | 26.3.15779.0 | True / NotNeeded(1) |
| M-Files Custom Agents | 1.0.5.0 | True / NotInstalled(2) | 1.0.5.0 | True / NotInstalled(2) |

Same installed-app SET on both vaults, as the prompt anticipated — **but
Vault Toolbox and Property Calculator are on genuinely different versions
per vault** (3.2.1→3.4.1, 25.3.65→26.5.74), consistent with v3.0 being a
later, separately-maintained build, not a clone. Confirms the prompt's own
"add-ons are shared, configuration is not" framing needed a small
amendment: even the add-on *binaries themselves* aren't always identical
across the two vaults, only the same-named product family is.

### 22.3 The three investigated-separately apps

**HTTP Caller for M-Files.** Real, confirmed-correct NVS namespace found
via decompile (its `appdef.xml`'s `<class>` element, byte-exact, no
guessing): `Docned.HTTPCaller.VaultApplication` — **one `.VaultApplication`
suffix, not two.** This corrects §3.4/§18.3's own earlier guess
(`Docned.HTTPCaller.VaultApplication.VaultApplication`), which blindly
applied the `{AppRootNamespace}.VaultApplication` pattern on top of a class
name that already ends in `VaultApplication` — always returning empty as a
result, for a reason unrelated to whether the app is actually configured.

Decompiling `Docned.HTTPCaller.dll` confirms `VaultApplication : ConfigurableVaultApplicationBase<Configuration>`
— the identical mechanism as every other confirmed config-bearing app — and
its `Configuration`/`WorkflowConfiguration`/`WebServiceCall` schema is
**fully structured, not free text**: `WorkflowConfiguration.{Name, Enabled,
Workflow (MFIdentifier), State (MFIdentifier), UpdateOnSuccess}` uses the
identical `[MFWorkflow]`/`[MFState]`-attributed alias-addressed pattern
AddonNvsJoiner's convention already expects; `WebServiceCall.{EndPoint
(string), Method (int enum GET/POST/PUT/DELETE/PATCH), Headers
(List<Header{Name,Value}>), Authorization (string, references a named
Authorization block), BodyConfiguration}` are all typed fields, decompiled
and confirmed, not guessed. Endpoint URL, HTTP method, and headers are all
structured fields — directly answers this section's own ask.

**But: live read against the corrected namespace returns ZERO keys on
BOTH vaults** — no `"configuration"` entry exists at all. This directly
contradicts this phase's own stated premise that HTTP Caller has
"confirmed, live, working bindings in the current workflow" — flagged
precisely rather than force-fit: per everything this project can read
(NVS config, and by extension AddonNvsJoiner's join, which needs that
config to find anything), **HTTP Caller is installed and licensed
(variably) but has never been configured on either vault** — its
`WorkflowConfigurations` list is empty, meaning zero bindings, structurally
guaranteed rather than just empirically absent today. If a live binding
exists by some other mechanism this project hasn't found, that mechanism
isn't the standard NVS config path every other confirmed app uses.

**M-Files Custom Agents (v1.0.5.0).** Namespace confirmed the same way,
via decompiled `appdef.xml`: `MFiles.Aino.Custom.Agents.VaultApplication`.
Decompiling `MFiles.Aino.Custom.Agents.dll` confirms `VaultApplication :
ConfigurableVaultApplicationBase<Configuration>` (same mechanism again) —
but **live read is also empty on both vaults**: zero `AgentAction` entries
configured.

**Answering (a)/(b)/(c) from this phase's own instruction directly:**
- **(a) Not wired in — and, more precisely, could not be wired in via the
  same NVS-join mechanism even if configured.** Its `AgentAction` schema
  (`Name`, `Description`, `Guid`, `Prompt`) carries **no `State`/`Workflow`
  field of any kind** — confirmed via decompile, not inferred from the
  empty config. Its own doc comment states the binding is architecturally
  **inverted** from every other add-on studied in this project: "Stable
  identifier used to reference this agent action **from workflow state
  metadata**" — i.e. a state's own metadata is meant to point AT an
  `AgentAction.Guid`, not the add-on's config pointing at a state the way
  ConformityVaultApplication/SQL app/Vault Toolbox all do. AddonNvsJoiner's
  convention (look for a State+Workflow sibling inside the add-on's own
  config) structurally cannot find this even if `Actions` were populated.
- **(b) Installed but unused** — confirmed, not assumed: `Enabled=True` on
  both vaults (once the §22.1 filter bug was fixed), `LicenseStatus=
  NotInstalled(2)` on both, zero configured Actions.
- **(c) Configuration surface, reported structurally regardless of current
  usage** — genuinely relevant to this project's own AI-customization
  interest, not just a completeness exercise:
  - `AgentAction{Name, Description, Guid, Prompt}` — `Prompt` is a
    `PlaceholderTextEx<PromptPlaceholders>`, a natural-language instruction
    template with placeholder-expansion support, meant to be triggered from
    a workflow state.
  - `AuthenticationConfiguration` shows this is a **cloud-AI-backed**
    feature, not a local rule engine: OAuth against
    `https://login.m-files.com`, a Management API at
    `https://mfmgmtapiprod.cloudvault.m-files.com`, subscription/client-ID
    driven. M-Files' own official mechanism for invoking an AI agent from a
    workflow state already exists as a shipped product feature — a
    genuinely relevant reference point for this project's own eventual
    AI-driven customization work, distinct in approach (cloud LLM agent
    invocation vs. this project's own native-M-Files-logic generation
    goal) but aimed at a similar point in the workflow lifecycle.

**M-Files OLE DB External Object Type Connector.** `appdef.xml`'s own
`<application-object>` shape (not `<extension-objects>`) already hinted at
a different mechanism; decompiling `MFiles.EOT.OleDb.dll` confirms it:
`Application : ExternalObjectTypeApplication` — a different SDK
extensibility surface entirely, **not** `ConfigurableVaultApplicationBase<T>`.
It does reference `NamedValueStorageOperations` internally (confirmed in
the decompiled source) but not via the "configuration"-key
`ConfigurationStorageInVault` pattern the other apps use. **Not
config-bearing via NVS in the sense this phase cares about** — its real
per-connection settings are the object-type-level External Database
Connection properties already captured via `IObjectTypeAdmin` (CLAUDE.md
§4.4's six object-type connections), a different, already-existing
mechanism, not duplicated here.

### 22.4 Add-ons inventory export — built, tested, live-verified

**`AddonInventoryExporter`** (new, `ProvisioningAI.Discovery.Services`) —
unlike `WorkflowJsonExporter`, needs a **live** `IVaultHandle`: Increment 3
deliberately stored only the pointer (namespace + action name) on each
state/transition, never the add-on's own settings, so getting the actual
content means reading the same NVS namespaces again at export time.

- Collects the DISTINCT `(namespace, actionName)` pairs actually referenced
  by any already-scanned state/transition's `AddonDependenciesJson`/
  `CrossVaultTransfersJson` (Increment 3's own output — the index, per this
  phase's own instruction).
- For each referenced namespace, re-reads its live NVS config and re-runs
  `AddonNvsJoiner.FindBindings` — reused as-is, not duplicated — grouping
  results by `ActionName`.
- A referenced name resolves to its FULL config-entry JSON, credential-
  redacted (`AddonNvsJoiner.RedactedRawText`, a new public method — the
  same redaction convention this project's scratch harnesses have used
  informally now made permanent, since this is production output, not a
  throwaway dump).
- An entry present in the add-on's own config but NOT referenced by any
  scanned state/transition is listed under `unreferencedConfigEntries`, by
  name only — never extracted, per this phase's own explicit instruction.
- HTTP Caller / Custom Agents / OLE DB Connector are handled separately
  (`investigatedApps`) rather than through the generic mechanism above,
  since none currently has an Increment-3-resolved binding to key off.

**A real false-positive bug, caught only by inspecting the actual live
output, not by the synthetic tests alone**: the first version grouped
candidates by `ActionName` alone and flagged >1 candidates under one name
as `ambiguousName: true` — matching the ACL-collision precedent's own
"never silently pick one" discipline. Live output against CP1 showed 29
"referenced" entries where only 25 real ones exist: SQL Query Vault
Application's `"Search Vendor & LearningCP1"` and `"CP1_DATA"` each
produce TWO `AddonNvsJoiner` candidates from the exact same underlying
JSON object — one for the entry's own trigger `State`, one for its nested
`UpdateOnFailure.State` redirect (§21's own convention C) — which share an
`ActionName` and an **identical** `ConfigEntryJson`, not two different
entries. The synthetic collision test (`AddonInventoryExporterTests.
ExportAsync_AmbiguousActionName...`) only exercised one binding rule per
entry, so it never exposed this. **Fixed**: candidates are now deduplicated
by `(ActionName, ConfigEntryJson)` before grouping — only a genuinely
*different* `ConfigEntryJson` under the same name counts as ambiguous. A
new regression test locks this in using the real SQL Query Vault
Application shape. Post-fix, the only real ambiguous names left are
vendor-side naming collisions, confirmed genuinely different entries:
`ConformityVaultApplication`'s `"Trash-OtherDoc"` (2 entries, CP1 —
skills.md's already-documented copy-paste bug) and `"Trash"` (3 entries,
v3.0 — new, not previously documented, plausibly the same reused-generic-
action-name pattern at larger scale on the newer build).

**Live-verified through the real production `WorkflowScanner`/
`AddonInventoryExporter`/`MFilesComConnector` against both real vaults**,
producing real `addons.json` output for each (not committed to the repo —
generated output, not source, same treatment as `conformity.json`/
`conformity_cp1_schema.json`'s own not-yet-built-CLI status):
- CP1: 25 referenced entries, 0 unreferenced, 2 genuinely ambiguous
  (`Trash-OtherDoc`). v3.0: 26 referenced, 0 unreferenced, 3 genuinely
  ambiguous (`Trash`).
- SQL Query Vault Application's referenced entries confirm the ask
  directly: `ConnectionConfig = {ServerName: "SRV-T450", Database:
  "MfilesData", AuthenticationMethod: "1", Login/Password: [REDACTED]}` —
  structured fields, not free text (matches §18.3's original finding,
  now captured through the targeted, referenced-only path rather than a
  full dump); named call sequence captured verbatim (`SQLCalls[].Name`:
  `"UpdateVendor"`, `"CP1_DATA"`).
- Vault Toolbox's `MoveToApproval` entry confirms real content beyond
  `CrossVaultTransfersJson`'s 5 destination fields exists: a 14-row
  `Mapping` array, `UpdateOnSuccess`, `Transition`, `TaskType`,
  `arrayElementGuid` — directly answering this phase's "confirm whether
  anything beyond what Increment 3 already captured exists" (yes).
- Zero credential leakage confirmed by direct grep of both output files
  — every `Login`/`Password` field reads `"[REDACTED]"`, nothing else.
- **230/230 tests passing** (7 new — `AddonNvsJoinerTests`' own 8 tests are
  unaffected by this phase's changes; the 7 new ones are all
  `AddonInventoryExporterTests`, covering referenced/unreferenced/
  ambiguous/no-config-at-all paths plus the dedup regression test).

### 22.5 Status

Complete: connector filter bug fixed and verified, Status-column
investigated (hypothesis offered, not asserted as fact — genuinely
unresolvable from this project's own read surface alone), Custom Agents
investigated and reported structurally regardless of current non-use,
HTTP Caller's namespace corrected and its emptiness reported precisely
against the phase's own stated premise, add-ons inventory export built and
live-verified against both vaults independently, one false-ambiguity bug
caught and fixed by inspecting real output. Not done, and explicitly out
of scope for this phase: M-Files Property Calculator's free-text-embedded
state bindings remain unstructured (confirmed, not newly resolved — same
finding as §21's own scoping) — parsing that prose into structured data
would be its own, separate piece of work, not attempted here.

---

## 23. Targeted recheck (2026-09-01) — HTTP Caller contradiction, newly-visible add-ons, Custom Agents re-check

Read-only throughout; both vaults; the app list and every NVS read below
were re-pulled fresh, not recalled from §22's own data.

### 23.1 HTTP Caller contradiction — not resolved in HTTP Caller's favor

Two independent evidence sources were searched exhaustively for anything
that would corroborate an HTTP-based external call on either vault:

- **Every non-empty `Description`/`UserDescription` on both vaults, read in
  full, by hand** (141 states + 192 transitions on CP1, 96 + 134 on v3.0) —
  not a keyword filter (a first pass using keywords including "REST"
  produced false positives matching inside "Rest**art**" and was discarded
  in favor of reading everything). **Zero** mentions of HTTP, a webhook, a
  web service call, an endpoint, or any ERP-lookup language exist anywhere
  in either vault's admin-authored text. Every real external-integration
  description found (`RTE_Approval`'s Vault Toolbox settings,
  `SQL_START_GET_VENDOR_ID`'s SQL Query Vault Application call sequence,
  `Check_Credit`'s `PopulateListWithTextSearch`) names a **different**
  add-on, never HTTP Caller.
- **Every state/transition name** on both vaults, checked for "Acomba",
  "Procore" (the two ERP names CLAUDE.md §4.4 already documents as real
  integration targets), "Http", "Webhook", "API", "Endpoint", "Web" — zero
  matches on either vault.
- **HTTP Caller's own NVS config, re-read fresh** at its confirmed-correct
  namespace (`Docned.HTTPCaller.VaultApplication`) — still empty on both
  vaults, unchanged from §22.3.

**Conclusion, reported precisely rather than resolved either way**: this
project has no data source — native state actions, admin descriptions, or
the add-on's own config — that names or implies an HTTP Caller binding
anywhere on either vault. The prior "confirmed, live, working bindings"
characterization for HTTP Caller specifically cannot be corroborated from
anything this project can independently read. This does not disprove it —
M-Files Admin's own Configuration-tree UI is a real data source this
project has never been able to reach via COM/REST (CLAUDE.md §4.4.2), so a
binding visible only there would be invisible to every check above — but
nothing found this session supports it either. Flagged as genuinely
unresolved, not asserted as either confirmed or false.

**No specific state was identified**, because none exists in the data this
project can read — so the follow-up question ("what's actually driving
that behavior today, if not HTTP Caller") has no target state to answer it
for. Every state/transition that plausibly touches an external system
(vendor lookups, CP1 sync, cross-vault transfer) already resolves cleanly
to SQL Query Vault Application or Vault Toolbox, confirmed structurally via
Increment 3 — there is no orphaned external-call-shaped state left over
that would need a different explanation.

### 23.2 Newly-visible add-ons — none newly referenced; one real config found and characterized, zero new bindings

**The installed-app list itself is unchanged from §22.2** — same 14 apps,
same `Enabled=True` on all of them, same versions, on both vaults. Nothing
new was installed or newly enabled between the two sessions as far as this
project's own enumeration can tell.

Checked anyway, per instruction, since four of those fourteen were never
individually joined in §22 (only investigated as a group via the corrected
enumeration fix): **AP Extension Configurator, M-Files Aino, M-Files
Metadata Agent, M-Files Metadata Agent at Scale.** Namespaces confirmed via
decompiled `appdef.xml` + base-class checks (not guessed):

- **AP Extension Configurator** (`Docned.AP.Extension.VaultApplication`,
  `ConfigurableVaultApplicationBase<Configuration>` — same mechanism as the
  four already-joined apps) — **has real, live configuration on both
  vaults** (11.4KB CP1, 12.2KB v3.0), never actually read in this project
  before despite CLAUDE.md §4.4.2 flagging it by name as one of the
  Configuration-tree items originally believed unreachable. `AddonNvsJoiner`
  correctly found **zero** State/Workflow-shaped bindings in it — confirmed
  by inspecting its real top-level shape (`InvoiceClass`, `Tabs`,
  `Localisation`, `UIConfigurations`), which is a property-panel/UI-layout
  schema for the Invoice class, structurally unrelated to workflow state
  binding. Zero bindings is the correct result here, not a join gap.
- **M-Files Aino** (`MFiles.Aino.AinoCore`, also
  `ConfigurableVaultApplicationBase<AinoConfiguration>`) — NVS empty on
  both vaults.
- **M-Files Metadata Agent** (`MFiles.AinoMetadata.AinoMetadataApplication`,
  `LicensedVaultApplication<LicenseContentBase>` — a different base class)
  and **M-Files Metadata Agent at Scale**
  (`MFiles.AinoMetadataBulk.Application`,
  `BatchProcessorApplication<AmbConfiguration>` — also different) — both
  checked anyway rather than assumed unreachable from the base-class
  difference alone; both NVS empty on both vaults.
- **M-Files Compliance UI** — confirmed, from the package contents alone
  (a `QMS_UI/` folder of plain JS/CSS/HTML, no compiled DLL), the same
  no-compiled-code shape as `AP Extension Refonte`'s already-documented
  finding — cannot be NVS-config-bearing, not decompiled further.
- **M-Files Compliance Kit** — not investigated this pass (131MB package,
  time-boxed out); its `Enabled=True`/`LicenseStatus=Valid(4)` status is
  unchanged from §22.2, and nothing in this session's evidence suggests a
  workflow-state binding worth the cost of pulling it apart. Flagged as
  genuinely not checked, not silently assumed empty.

**No newly-found bindings to report** — the only new NVS content found
(AP Extension Configurator) is real but structurally out of this join's
scope, and the run-out-of-scope for this pass (Compliance Kit) is disclosed
rather than left silently unchecked.

### 23.3 Custom Agents — still zero, unchanged

Re-read live at the confirmed namespace
(`MFiles.Aino.Custom.Agents.VaultApplication`): **still empty on both
vaults** — no `"configuration"` key exists, meaning `Actions` is still
unset/zero. No change from §22.3. Per instruction, no attempt was made to
design a join for the inverted binding direction, since nothing changed to
motivate it.

### 23.4 Status

All three recheck items closed with a definite, live-verified answer on
both vaults: HTTP Caller's contradiction stays genuinely unresolved (not
force-resolved either way) with the full evidentiary search now exhausted;
no newly-referenced add-on bindings exist, and the one real new config
found (AP Extension Configurator) is now correctly characterized rather
than left as a bare "0 bindings" result; Custom Agents confirmed unchanged
at zero configured Actions. Nothing in this recheck required a code
change — no bug found this pass, only investigation.

---

## 24. Approbation reachability + HTTP Caller confirmation — narrow manual check, resolves §23.1

**Explicit scope, per instruction: reachability + one confirmation read only — no workflow/state/transition extraction, no add-on join, no code changes.**

- **Reachable.** `GetOnlineVaults()` on the same server, same SSO connect
  pattern used for both Conformity vaults, lists one vault matching
  "Approbation" by name: `Approbation_Acomba-Construction.mfb`,
  `{281953C0-E341-4A7A-9CB7-9D6DF0099154}` — the same GUID `RTE_Approval`'s
  own `CrossVaultTransfersJson` already names as the destination on
  Conformity_CP1 (§21.3). Login succeeds with the identical
  `LogInAsUserToVault` call, no different credentials or endpoint needed.
- **HTTP Caller has real, non-empty NVS config there** — 6.4KB at the same
  confirmed namespace (`Docned.HTTPCaller.VaultApplication`), containing at
  least one populated `WebServiceCalls[].EndPoint` (a
  `%PROPERTY_{...}%`-indirected template, consistent with the dynamic
  per-company patterns already seen elsewhere in this project — not
  printed here beyond confirming it's real, per instruction not to
  enumerate).

**This resolves §23.1's "HTTP Caller contradiction" without contradiction,
rather than confirming or disproving the original claim on the vault this
project has been reading.** HTTP Caller's bindings are real — they live on
the **receiving side** (Approbation), not on Conformity, which is exactly
where §1A's own architecture note would put onboarding/receiving-side
logic: a distinct phase from Conformity's own preflight checks. CLAUDE.md
§2.4's matching bullet is marked RESOLVED, not deleted — the original
Conformity-only finding (empty on both Conformity vaults) still stands
and isn't contradicted by this.

**Deliberately not pursued further, per instruction**: Approbation's own
workflow/states/transitions, the full add-on NVS join, and HTTP Caller's
specific bound states on Approbation are all out of scope for this check —
this is a scope-decision input, not a start of Approbation extraction.

---

## 25. Export-metadata standard — added to workflow.json and addons.json, applied retroactively to both Conformity vaults

**A project-wide naming/versioning standard, not a one-off.** Every vault's
JSON export now carries a top-level `exportMetadata` block with exactly
five fields, same names/shape across both files — see CLAUDE.md §4.8 for
the full standard and rationale. Summarized here with the live evidence:

- `vaultName` — exact, verbatim, as `GetOnlineVaults()` returns it. Live
  confirmation this pass (not assumed) that the two Conformity vaults
  **don't share a naming pattern**: CP1's raw name is `"Conformity_CP1"`
  (no `.mfb` suffix at all), v3.0's is the full
  `"Conformity_V3.03_27_Juin_2026.mfb"`. This is exactly why the field has
  to stay exact-verbatim rather than a shortened/normalized label — a
  shortening scheme that worked for one vault would have been wrong for
  the other.
- `projectOrCompany` — `"Conformity"` for both vaults today (same
  pre-production project); reserved for a real customer name once
  customer-specific vaults exist.
- `vaultBuildLabel` — `"CP1"` / `"V3.03"`, a short, deliberately-separate
  tag from `vaultName` (readability vs. exact identity — see CLAUDE.md
  §4.8).
- `schemaVersion` — `"1.0"` for both files today, versioned independently
  per file (`WorkflowJsonExporter.SchemaVersion` /
  `AddonInventoryExporter.SchemaVersion`), not one shared pipeline version.
- `extractedAt` — ISO-8601, `DateTimeOffset.ToString("O")`, the export
  run's own timestamp.

**Implementation**: `ExportMetadataFields` (new file) is the single source
of truth for the five field-name string constants, referenced by both
exporters so they cannot drift apart. `WorkflowJsonExporter.ExportAsync`
and `AddonInventoryExporter.ExportAsync` both gained two new required
parameters (`projectOrCompany`, `vaultBuildLabel`) and one optional
(`extractedAt`, defaults to `DateTimeOffset.UtcNow`, injectable so tests
can assert an exact value) — a real, deliberate breaking change to both
public signatures, acceptable because neither exporter has a production
caller yet (every existing caller is a test, all updated).

**Scope boundary, deliberate at the time — SUPERSEDED same day, see below.**
Originally only workflow.json (BehaviorJson) and addons.json got this
block — the request that established this standard named exactly two
files. `WorkflowJsonExporter`'s SchemaJson output (position/layout data)
was flagged as an open question rather than silently added or silently
left out. Kept here for the record; §25.1 below extends it.

**Live-verified against both real vaults through the real production
pipeline** (`WorkflowScanner` → `WorkflowJsonExporter`/
`AddonInventoryExporter`, throwaway SQLite file, deleted after) —
retroactively regenerating both vaults' `workflow.json`/`addons.json` with
the new metadata block present and correct on all four files. `vaultName`
confirmed live via a fresh `GetOnlineVaults()` call in the same run, not
carried over from an earlier session's memory. **236/236 tests passing**
(6 new — 4 in `WorkflowJsonExporterTests` covering all five fields, a
different-project/build-label case proving nothing is hardcoded, and the
`extractedAt`-omitted default path; 2 in `AddonInventoryExporterTests`
covering the same five fields plus a structural cross-file check that
both exporters produce byte-identical field names, not just
conventionally-matching ones).

### 25.1 Extended to SchemaJson the same day — all three artifacts now covered

The operator confirmed SchemaJson should carry the identical block too.
`WorkflowJsonExporter.SchemaVersion` renamed to `BehaviorSchemaVersion`
(workflow.json's own schema version) and a new `LayoutSchemaVersion`
constant added (SchemaJson's own, independent version) — both `"1.0"`
today, deliberately two separate constants rather than one shared value,
so BehaviorJson and SchemaJson can diverge the moment either document's
real shape changes. `ExportAsync` now computes one `extractedAt` timestamp
per call and builds two separate `JsonObject` metadata instances from it
(a `JsonNode` can only be attached to one parent at a time in
`System.Text.Json`, so `behaviorRoot`/`schemaRoot` each need their own
object even though the values are identical except `schemaVersion`).

**Live-verified again against both real vaults, all three files
regenerated fresh through the real production pipeline.** Confirmed
directly (not assumed from the shared `ExportMetadataFields` source): all
three files' `exportMetadata` blocks carry **byte-identical field names**
on both vaults —
`[extractedAt, projectOrCompany, schemaVersion, vaultBuildLabel, vaultName]`
in every one of the six files checked (workflow.json + SchemaJson +
addons.json, × 2 vaults). BehaviorJson and SchemaJson (produced by the
same `ExportAsync` call) share one `extractedAt` value; addons.json,
produced by a separate call, gets its own — expected, not a bug.

**237/237 tests passing** (1 net new over §25's original 236 — one test
flipped from "SchemaJson does NOT carry the block" to "SchemaJson carries
all five fields," matching the fixed timestamp/value pattern the
BehaviorJson test already used; a new test confirms BehaviorJson and
SchemaJson each read their own independently-declared schema-version
constant rather than one shared field).

---

## 26. Vault-identity strings in structured config values — scan only, no fixes, a real premise correction found

**Scope, per instruction: report only.** No code changes, no renames, no
fixes. Every add-on-bound state/transition on both vaults (Increment 3's
own `AddonDependenciesJson`/`CrossVaultTransfersJson`), cross-referenced
against each bound entry's FULL config content (reusing
`AddonInventoryExporter` exactly as it already exists — no new production
code needed for this scan) and against the same rows' admin
`Description`/`UserDescription`.

### 26.1 The premise needs correcting before the numbers mean anything

The prompt's own example — `SQL_START_GET_VENDOR_ID`'s config name
`"Search Vendor & LearningCP1"` and call name
`Update_Vendor_CP1_Learning` — was read as the **source vault's own
identity** leaking into config. Live data on **both** vaults contradicts
that reading directly: **v3.0 (not the CP1 vault) has its own,
independently-configured entries carrying the identical "CP1" token** —
`Docned.VaultToolbox.VaultApplication`'s `"Export CP1"` action exists on
v3.0 too, with `ExportObjectSettings.BaseFileName = "%OBJID%_CP1.pdf"`
(hardcoded "CP1", no property indirection); v3.0 has its own
`ConformityVaultApplication` entries named `"CP1-VendorAdress"`,
`"CP1-VendorName"`, `"CP1-VendorID"`, `"IN_OUT_UPD_CP1"`, and even a bare
entry literally named `"CP1"`. **"CP1" in these strings does not mean
"the Conformity_CP1 vault" — it means the CP1/Compliance Kit shared SQL
integration product** (CLAUDE.md §4.4's own already-established term: "the
CP1 / Compliance Kit layer, NOT the vault"), which both vaults integrate
with identically, by design. Renaming it during provisioning would be
**wrong**, not just unnecessary — it would break the identifier the
shared SQL tier's own consumers expect, since "CP1" isn't a per-vault
label at all.

**No `V3.03`/`V3` token was found anywhere in either vault's structured
config, zero hits on either vault.** `vaultBuildLabel: "V3.03"` is this
project's own external convention (§25), not something the vendor's add-on
config ever names internally.

**No other vault-identity-looking token turned up beyond `CP1`** — the
scan's own eyeball pass over every hit found nothing novel; every
hardcoded/parameterized value already matches skills.md's existing full
census (`SRV-T450`, `MfilesData`, `Master_DATA_CP1`/`VendorsCP1`, the
`%PROPERTY_{...}%` indirection patterns) — this scan corroborates that
census from a different angle (a systematic string walk vs. the earlier
manual read-through) rather than finding anything it missed.

### 26.2 Numbers, both vaults, live-verified

| | CP1 | v3.0 |
|---|---|---|
| Referenced config entries (Increment 3's own index) | 24 | 24 |
| Entries with a `CP1` token in a structured value | 12 (50%) | 12 (50%) |
| Bound states | 18 | 24 |
| Bound states with a structured-value hit | 8 (44%) | 12 (50%) |
| Bound transitions | 0 | 0 |

Zero transitions — consistent with §21/§23's already-established finding
that no add-on binding in this vault's data ever targets a transition
directly.

### 26.3 Where the token appears — genuinely scattered, not confined to the config name

At least **10 distinct field shapes** carry a `CP1` hit across the two
vaults, not just the top-level entry `Name`:

- `Name` (the config/call name itself) — the majority, but far from all.
- `ChangeWorkflowName` (mirrors `Name` on `ChangeWorkfow` entries).
- `ConnectionConfig.TableName` — a literal SQL table name
  (`"Master_DATA_CP1"`, CP1 vault).
- `ConnectionConfig.DatabaseServer`/`ServerName`/`Database` — **not a
  hardcoded literal, a `%PROPERTY_{...}%` indirection expression whose
  referenced *property name itself* contains "CP1"**
  (`PD.CP1Sqlservername`, `PD.CP1Sqldbname` — v3.0 only). A real,
  structurally different case from every other hit: this one can't be
  fixed by editing the config value at all — the identity token lives in
  the vault's own property-definition name, one layer deeper.
- `ExportObjectSettings.BaseFileName` — a filename template, both vaults.
- `SQLCalls[].Name` — a secondary call name nested inside the top-level
  entry (`"Update_Vendor_CP1_Learning"`, `"Update Vendor CP1"`).
- `SQLCalls[].CommandText` — **raw SQL text**, both vaults (table names
  `VendorsCP1`, `Master_DATA_CP1` embedded directly in a MERGE statement).
- `SQLCalls[].Result.Mapping[].Name` — human-readable result-column
  labels (`"CP1 Vendorname"`, `"CP1 Addresse"`, v3.0 only).
- `UpdateOnFailure.Value` — a **human-readable error message string**
  (`"SQL ERROR : UPDATE CP1"`, CP1 vault only), not an identifier at all.

**A real structural difference between the two vaults' otherwise
identically-named entries, found by this scan and not previously
documented**: CP1 vault's `"Search Vendor & LearningCP1"` uses **hardcoded**
`ServerName`/`Database` literals with no "CP1" text in them at all
(matches §22.4's earlier finding, `SRV-T450`/`MfilesData`); v3.0's own
`"Search Vendor & LearningCP1"` (same name, same add-on, independently
configured) uses the **dynamic property-indirection** form instead, and
that form's *property name* carries "CP1." Same entry name, two genuinely
different underlying mechanisms — confirms these are independently
authored per-vault instances, not clones, consistent with this project's
standing "not a version history" framing for the two Conformity vaults.

**Also found, not previously flagged**: `"CP1_DATA"` exists as **two
distinct entries under two different add-on namespaces on the CP1 vault**
(`Docned.SQL.VaultApplication.VaultApplication` — a full SQL MERGE call —
and `ConformityVaultApplication.VaultApplication` — a simpler
DatabaseTableToCSV-style entry) — a real naming collision across
namespaces, not ambiguous in the Increment-2/3 technical sense (different
namespace = different key, correctly kept separate) but a genuine
human-readability hazard worth knowing about.

### 26.4 Cross-reference against admin description — duplication is the exception, not the rule

The prompt's own motivating example (`SQL_START_GET_VENDOR_ID`) has "CP1"
in **both** the structured config and the free-text description — live
data shows this is **not representative**:

| | CP1 | v3.0 |
|---|---|---|
| Bound states with structured hit | 8 | 12 |
| ...of which description ALSO has the token | 1 (12.5%) | 1 (8.3%) |
| ...of which description does NOT | 7 (87.5%) | 11 (91.7%) |
| Structured hit missing but description has it | 0 | 0 |

**The motivating example is the unusual case, not the pattern.** On both
vaults, the overwhelming majority of bound states with an identity token
in their structured config carry **no echo of it in the admin
description at all** — an operator reading only the Description field
would miss the token entirely in ~90% of cases. No case was found on
either vault where the description carries the token but the structured
config doesn't.

### 26.5 What this means for Stage 2 (flagged, not decided — no design work done here)

- The scan itself confirms the underlying mechanical concern is real: if
  a rename were ever needed, it would have to reach at least 10 different
  field shapes, including raw SQL text and a case where the token lives
  in a *property definition name* rather than a config value — none of
  that is a simple, single-field substitution.
- But §26.1's correction changes *what* the concern should be about: most
  of what this scan found is **shared product/tier naming that should NOT
  be renamed per customer** (`CP1` = the Compliance Kit integration layer,
  present identically on every vault that uses it), not source-vault
  identity that WOULD need renaming. Conflating the two would risk
  "fixing" something that was never broken.
- Whether ANY genuine per-vault identity leakage exists in these fields
  (as opposed to shared-product naming) is not established by this scan
  and would need its own, separate investigation — not attempted here,
  out of this scan's explicit report-only scope.

---

## 27. Iris — a third, independent Conformity-pattern vault, from a diagram only, NOT live-verified

**Source and confidence tier, stated up front so nothing below is
mistaken for live-verified fact:** a colleague provided a PNG export of a
third, independent vault (Iris-based OCR vendor, real customer examples
seen in the diagram: "Construction Albert," "Côté Expert"). **No COM
connection was made, no live vault was reached — this is entirely
structural inference from a static image**, the same "reported
externally, not independently re-verified" confidence tier this document
already uses elsewhere (§10) for information that didn't come from a
live SDK/COM check. Everything in this section is read off a diagram, not
confirmed against a real vault. **No further investigation into Iris was
performed or is planned** — this is a documentation task only, per
instruction.

### 27.1 Workflow shape — converges on the same validation skeleton as CP1 and v3.0

Overall shape, as drawn: document intake → vendor ID → duplicate check →
credit check → a central `"Control Invoices"`-style hub → branch by
PO/no-PO/statement/other-doc → an approval handoff
(`Control_Before_Move_To_Approval` → `RTE_Approval`). This is the same
skeleton CP1 and v3.0 both implement, independently. **A third,
independently-built vault converging on the identical validation
sequence is real supporting evidence that the core workflow logic is
vendor-independent** — the same conclusion §11.5 already drew from CP1
vs. v3.0 alone, now backed by a third data point rather than two.

### 27.2 "Xtract" — Iris's own integration-layer naming, playing the role "CP1" plays for Process Fusion

Iris's vendor-specific integration/OCR layer is named `"Xtract"` in its
own state names, structurally parallel to how `"CP1"` names the Process
Fusion/Compliance Kit layer on CP1 and v3.0 (§26.1's already-established
finding: `CP1` is a shared product name, not a vault identity). As drawn:
`UPD_To_Xtract PADS`, `UPD_To Xtract PROD`, `RTE_Xtract`,
`UPD_Xtract Learning = YES`/`NO`, `UPD_Xtract_SQL`, `UPD_Xtract_CSV`,
`UPD_XTRACT_DBMANAGER`, `UPD_ExportFileToLearning`. **No `"CP1"` token
appears anywhere in Iris's diagram** — consistent with §26.1's finding
that `CP1` names a specific vendor's product, not a generic role every
vault shares; Iris's equivalent role has its own, differently-named
vendor product behind it.

### 27.3 Credit-note handling — same function, different vendor-specific naming, French-labeled

Iris's states for this function, as drawn: `Contrôle Note de Crédit`,
`UPD_Convert_Sign`, `Check_Note_de_credit`, `UPD_KEEP_VALUE` — versus
CP1/v3.0's `RTE_CREDIT_POSITIF`/`SET_CREDIT_NEGATIF`. Same functional
role (credit-note detection and sign handling), entirely different
naming convention, partly French-labeled where CP1/v3.0's equivalent
states are not. Consistent with the pattern already established across
CP1 vs. v3.0 (naming varies per vault/integrator; functional role does
not) — now confirmed (at this section's own diagram-only confidence
tier) to hold across a third, differently-integrated vault too.

### 27.4 Deployment type — noted at a high level only, not investigated

Process Fusion/CP1's OCR layer is cloud-hosted; Iris's is local/
on-premises. **Recorded as a single fact, not investigated further** —
per instruction, this project does not look into either vendor's actual
connection mechanism, protocol, or internals; that stays outside this
project's own boundary (CLAUDE.md §4.4.1's "capture that an external
call exists and its general shape, never what happens on the far side of
it," already established for HTTP Caller/webhook-style calls generally).
The one reason this fact is worth recording at all: **a future "vendor
module" concept (if Stage 2 ever adopts one) may need to accommodate more
than one connection shape — cloud vs. local — not assume every vendor
module looks the same on the wire.** Flagged as a design consideration
for a future phase, not a finding this project has investigated or a
decision made now.

### 27.5 Explicitly unconfirmed, pending live access — which is unlikely

None of the following is visible from a diagram, and none is claimed
here: structured config field values (config names, call names,
`ConnectionConfig` contents, or any other structured string a live NVS
read would show — the exact thing §26 just scanned for on CP1/v3.0),
admin `Description`/`UserDescription` text, actual add-on configuration
content, exact call sequences, or any GUID/alias identity. **Live access
to Iris is unlikely** — the colleague's own context is that Iris is
being phased out. If live access ever becomes available, everything in
§27.1–27.4 should be re-verified the same way CP1/v3.0's own findings
were, before being treated as more than structural inference.

### 27.6 Status

Documentation only, per instruction — no code changes, no live
connection attempted or planned, no further Iris investigation scoped.
CLAUDE.md updated (§4.4.1) to record `"Xtract"` as Iris's parallel
integration-layer naming and to log the three-vault convergence as
supporting evidence for Stage 2's generic-base-plus-swappable-vendor-
module direction — explicitly not a new active workstream. Conformity
CP1/v3.0 remain the sole extraction/mastery focus; no scope expansion to
Iris, Approbation, or vendor-integration design follows from this entry.

---

## 28. Write-mechanism proof-of-concept — fabricated data, Conformity_CP1 only, fully reverted, live-verified

**Explicit human authorization obtained before running** — this is a real
write to a live production vault. CLAUDE.md §1A scopes V1 as read-only
with one different, already-named exception (the COM emitter, Decision
8); this test doesn't match that exception, so explicit confirmation was
obtained via `AskUserQuestion` before any write call, per this session's
own judgment that a durable-instructions mismatch on a hard-to-reverse
action needs a fresh confirmation, not an assumption of carryover
authorization from Decision 8 or from the 2026-08-01 Phase 1/2 writes
(§4.5) alone.

### 28.1 Target entry, confirmed before writing

`Docned.SQL.VaultApplication.VaultApplication`'s NVS `"configuration"`
value, `WorkflowConfigurations[0]` — `Name: "Search Vendor & LearningCP1"`
(the entry behind `UPD_VendorID`/`SQL_START_GET_VENDOR_ID`, already fully
characterized in §18.3/§22.4/§26). Live-read before touching anything:
`ConnectionConfig.ServerName = "SRV-T450"`, `.Database = "MfilesData"` —
confirmed to match the already-documented values before proceeding;
the script aborts if a live mismatch is found, rather than writing
against a stale assumption.

**Fields fabricated**: `ConnectionConfig.ServerName` →
`"TEST-FAKE-SERVER-01"`, `ConnectionConfig.Database` →
`"TestCo_Fake_DB"`. No third "fake table name" field was fabricated —
this specific, already-characterized entry has no distinct `TableName`
field (it addresses its target via inline `CommandText` SQL against a
view, `View_FOUR`); rather than touch `CommandText` (which reads more as
workflow *logic* than *config identity*, and the instruction explicitly
excluded touching logic), the fabrication stayed to the two
unambiguous connection-identity fields. `Login`/`Password` were never
read into any output, never touched, and never written — this test
exercises structural-value writing only, deliberately staying away from
the credential fields entirely.

### 28.2 Method — dry run first, then the real write, then immediate revert

A **dry-run pass ran first**: computed the exact text replacement and a
full structural diff against the real, live-read original — with NO
write call made at all — specifically to catch any logic error against
real data before risking a live write. Only after that output was
reviewed and confirmed correct did the write proceed.

Before writing: a structural diff (a recursive walk of both JSON trees,
comparing every leaf) confirmed the intended edit changed **exactly** the
2 targeted fields and nothing else — the same discipline §4.5's original
Destination-Vault-GUID patch used ("confirmed exactly the 7 intended byte
spans changed and zero bytes changed anywhere else"), applied here
before the write, not just after.

**Self-maintained audit log** (per §4.5's own "mandatory, not optional"
requirement — this vault generates zero event-log trail for NVS writes):
timestamp, vault GUID, namespace/key, before/after SHA-256 hash, the
intended change, and the human authorization, all printed at write time;
this section is that record's permanent home.

### 28.3 Result — write landed exactly, revert landed byte-exact, independently re-confirmed

- Write: read-back after the write was **byte-identical** to the intended
  modified text (SHA-256 match) — confirms `SetNamedValuesIfUnmodified`
  is byte-faithful, same as plain `SetNamedValues` (§4.5), now confirmed
  for this method specifically too.
- Post-write structural diff against the original: **exactly 2 fields**
  changed, both at the intended paths — nothing else in the entry, and
  nothing in any other entry, moved.
- Revert: wrote the pristine original text back (captured before any
  edit, byte-for-byte), read back, confirmed **byte-identical** to the
  original (SHA-256 match).
- **Independently re-confirmed from a separate process** (a fresh
  PowerShell session, its own COM connection, run after the C# test
  process had already exited) — read the live NVS value again, computed
  its SHA-256 by hand, confirmed it matches the pristine original's hash,
  and confirmed `ServerName`/`Database` read back as `"SRV-T450"`/
  `"MfilesData"` — the real values, not the fabricated ones. Conformity_
  CP1 is confirmed to be in exactly the state it was in before this test
  started.
- The one local artifact this test created (a backup copy of the
  pristine original, saved to disk before editing, as an extra safety
  net) was deleted immediately after the test completed — it contained
  the same live credential pair already flagged and redacted everywhere
  else in this project (skills.md's "SECURITY NOTE"), so it was never
  printed to any log and was not allowed to persist.

### 28.4 What the write actually required — reported precisely, per instruction

- **COM interface/method**: `IVaultNamedValueStorageOperations.SetNamedValuesIfUnmodified(MFNamedValueType, string Namespace, NamedValues NamedValues, NamedValues ExpectedValues)` — chosen over the plain `SetNamedValues` (used in the 2026-08-01 Phase 1/2 writes) for its optimistic-concurrency guard: the write only lands if the value currently stored still matches `ExpectedValues` (the value this test had just read). **A genuinely new finding, not previously documented**: this method exists and works; it was never tried in the earlier Phase 1/2 writes.
- **A real, first-encountered COM-interop wrinkle, not seen on any read-only work**: constructing the *write-side* value requires a genuinely different code path than every prior read. Every read in this project goes through pure late-bound `dynamic` COM calls. For the write, calling a `set_Value("configuration", text)` method directly (the interop-generated .NET name reflection shows for this member) **throws `RuntimeBinderException`** under late-bound `dynamic` dispatch — IDispatch's `DISPATCH_PROPERTYPUT` doesn't bind to that method name via the DLR's ComBinder. What works: `dynamic nv = new NamedValuesClass(); nv.Value["configuration"] = text;` — **indexer-assignment syntax**, not a method call. Confirmed live, this pass — this is worth remembering for any future write code in this project, since a naive attempt (calling `set_Value` directly, matching how the reflected member name reads) fails, and the fix isn't obvious from the reflection output alone.
- **Alias or GUID used to target the entry? Neither — a structural finding, not just an implementation detail.** The NVS layer itself is addressed by `(namedValueType=8, namespace string, key="configuration")` — none of which is an alias or a GUID in the M-Files object-identity sense; the namespace is a fixed string naming the add-on's own `VaultApplication` class. **The COM layer has no concept of "one entry inside the blob" at all** — `"configuration"` is one opaque string value, read and written whole. Targeting "Search Vendor & LearningCP1" specifically happened entirely client-side, in this test's own script, by matching its `"Name"` field after parsing — the same thing `AddonInventoryExporter`/`AddonNvsJoiner` already do for reading. There is no COM-level selectivity below the whole-blob level to find or use.
- **Lock, checkout, or special permission needed beyond read-only work? None encountered — but genuinely not distinguished from "my account already has both read and write rights."** No document checkout occurred (this isn't a document-level operation). No explicit lock API was called anywhere. The only extra step taken was this test's own choice to use the optimistic-concurrency variant (`SetNamedValuesIfUnmodified`) rather than the plain `SetNamedValues` every prior write in this project used — a client-side safety choice, not something the server required. **Flagged, not claimed as general fact**: this test's Windows SSO identity already has broad admin-level access in this environment (confirmed by every read AND both write increments succeeding without any permission prompt) — whether a *more restricted* identity could still perform this same write is genuinely unknown and wasn't tested.
- **Atomic or could partially fail? Atomic by construction, at the NVS layer.** `SetNamedValues`/`SetNamedValuesIfUnmodified` write the entire `"configuration"` string value in one call — there is no partial-field-write capability at the COM/NVS level. Either the whole new string lands, or (if the optimistic-concurrency check fails, or the call throws) nothing changes. All of the "which field, which entry" targeting happens client-side, before the write call, on a value that's already a complete, valid replacement for the whole blob — consistent with, and reconfirming, §4.5's own "`SetNamedValues` is byte-faithful — it does not normalize or re-serialize" platform fact.

### 28.5 Status

Complete. Conformity_CP1 confirmed, independently, to be in its exact
pre-test state. No other vault touched. No workflow, state, transition,
or ACL write attempted or made — SQL Query Vault Application config,
one entry, two fields, fabricated values only, exactly as scoped. This
is a mechanism proof, not a design decision about Stage 2's own write
architecture — what CLAUDE.md §4.5 already requires (plan/apply,
approval record, rollback, self-maintained audit logging) still applies
in full to any future, non-test write.

---

## 29. Metadata-card extraction — the last uncaptured "exact replica" piece, built, tested, live-verified against both vaults (2026-09-01)

**Scope-defining finding, confirmed via exhaustive .NET reflection against
the installed SDK (Interop.MFilesApi.dll, 26.8.16330.5) before any code was
written, then re-confirmed against real live data — reported precisely
rather than force-fit, same discipline as every other absence finding in
this document:** M-Files' COM API has **no per-class "hidden" flag, no
per-class property display order, no per-class default value, and no
per-class conditional-visibility rule anywhere.** `IAssociatedPropertyDef`
(the class↔property join Increment/Task A's `ClassProperty` scan already
captures) exposes exactly two members — `PropertyDef` and `Required` — full
stop, confirmed by dumping every property/method on the type. A card's
required-ness is genuinely the only class-bound override this SDK models;
everything else the request asked for (read-only, hidden, order, default,
conditional visibility) either doesn't exist at all or exists at a
*different* scope than "per class." What's real, at the scope it actually
lives at:

- **read-only** → NOT class-scoped. `IObjectType.ReadOnlyPropertiesDuringInsert`/
  `ReadOnlyPropertiesDuringUpdate` (each an `IDs` collection of property-def
  IDs) is the only structural read-only mechanism found — scoped to the
  OBJECT TYPE, shared by every class on that type. Confirmed live on both
  vaults' "Document" object type (owner of the "Invoices" class): both
  collections genuinely empty (`Count=0`) — a confirmed-empty result, not a
  lookup failure.
- **hidden** → confirmed absent everywhere. Not captured; nothing to capture.
- **display order** → confirmed absent everywhere (`IStateTransition.
  EvaluationOrderNumber`, `IFolderListingColumn.Position`, and
  `IAutomaticValue.CalculationOrderNumber` are the only "order"-named
  members anywhere in the assembly, and all three are unrelated — workflow
  transition evaluation order, view-column position, and automatic-value
  calculation chaining, respectively, none of them a metadata-card concept).
- **default value** → NOT class-scoped. The closest real mechanism is
  per-PROPERTY `AutomaticValueType`/`AutomaticValue` (vault-wide, not
  per-class). A real, previously-undocumented COM-interop gotcha caught
  live: `IPropertyDef.AutomaticValue` is a plain, always-null-in-practice
  **String** — NOT the rich object; the actual computed-value content
  (`ANVCode`/`ANSIncrement`/`CVSExpression`/`CVVCode`/
  `CalculationOrderNumber`) lives on `PropertyDefAdmin.AutomaticValue`
  (`IAutomaticValue`), reached via `PropertyDefOperations.
  GetPropertyDefAdmin(id)` — the same admin-object pattern already used for
  semantic aliases elsewhere in this project. Confirmed live on both
  vaults' "VendorInformation"/"Vendor information" properties
  (AutomaticValueType=1, CalculatedWithPlaceholders): real `CVSExpression`
  content using the vault's own `%PROPERTY_{...}%` placeholder syntax — the
  *same* indirection syntax already documented in this project's add-on
  NVS config findings (§21/§22), now independently confirmed as a
  vault-wide M-Files convention, not something specific to VAF add-on
  config.
- **conditional visibility** → NOT class-scoped. The closest real mechanism
  is per-PROPERTY `DependencyPD`/`DependencyRelation` (0=Nothing,
  1=AutomaticFilling, 2=Filtering) — a lookup-filtering/auto-fill
  relationship between two property definitions, vault-wide, not a card
  visibility toggle. A second real gotcha caught live: `IPropertyDef.
  OwnerPropertyDef` (the richer sub-object for this same relationship)
  **throws** ("Dependency relation must be MFDependencyRelationAutomaticFilling")
  unless the property's own relation is specifically AutomaticFilling — so
  the flat `DependencyPD`/`DependencyRelation` fields are the only safe,
  unconditional way to capture this, and that's what the built scanner uses.

**Built**: `PropertyDefInfo`/`ClassInfo` (`IMFilesConnector.cs`) extended
with the above fields, all confirmed live to read safely (no throw) except
where noted; a new `ObjectTypeAdminInfo` DTO + `IVaultHandle.
GetObjectTypeAdminInfoAsync` for the one genuinely class-adjacent read-only
mechanism; a new `MetadataCardExporter` (live-read pattern, same as
`AddonInventoryExporter` — the richer fields were never persisted by
Stage 3/4's own scanners, so there's nothing to read from the DB for them;
Workflow/ValueList/ObjectType GUID resolution DOES use already-scanned DB
data, same GUID-first discipline as every other exporter). Classes are
scoped to "used by objects in the vault's workflow" via `WorkflowMFilesId
!= 0` — confirmed live this correctly narrows 14 real classes down to
exactly 1 ("Invoices") on Conformity_CP1.

**A second real gap caught only by live-checking real data, not by
reflection alone**: a lookup property's `ValueList` ID can point at a TRUE
value list OR at a real OBJECT TYPE used as a lookup source — M-Files
models both the same way under the hood (the same fact `ValueListInfo`'s
own doc comment already states for Stage 2's value list scan). The first
version of the exporter checked only the `ValueList` DB table and silently
under-resolved the majority of Conformity_CP1's own customer-specific
lookup bindings (`Vendor`→106, `Company`→114, `Conformity`→119 — all
object-type IDs, not value-list IDs) as `resolved: false`. Fixed: falls
back to the `ObjectType` table, tagging the result `isRealObjectType`
either way so a consumer always knows which kind of thing a binding
actually points at.

**246/246 tests passing** (9 new in `MetadataCardExporterTests` — 8 from
the first pass, +1 for the ObjectType-fallback fix's own regression test —
up from 237 before this task; `VaultHandleTests`' fake COM shapes needed
extending too, since they simulate the real dynamic-dispatch surface
`VaultHandle` reads against, and the new dynamic member reads would
otherwise throw against those fakes).

**Live-verified against both real vaults** (a throwaway scratch harness
using the real production `MFilesComConnector`/scanners/exporter — not a
fake — against a temp SQLite DB seeded by running Stage 2/4/5's real
scanners first, since the shared `provisioning.db` file didn't hold rows
for either Conformity_CP1 or Conformity_V3.03 at the time this ran).
**Structural differences found between CP1 and v3.0's "Invoices" card,
same discipline as every other cross-vault comparison in this document:**

- **`namePropertyDef` differs**: CP1's Invoices class uses a custom text
  property, `DocName`, as its title; v3.0's uses the M-Files **built-in**
  "Document name" property instead — a genuine per-vault authoring
  difference, not a naming variant of the same field.
- **Property sets differ substantially** (51 associated properties on
  both, but largely non-overlapping names — e.g. CP1's `Sub-Total`/
  `Invoice No`/`Purchase Order` vs. v3.0's `Subtotal`/`Invoice no`/
  `Purchase order`, plus v3.0-only fields like `Holdback`/`Holdback
  amount`/`Holdback subtotal`/`Require Splitting`/`CreditDoc` with no CP1
  counterpart) — consistent with this project's already-established "not
  a clone" framing for this vault pair, not a new finding on its own, but
  now confirmed at the metadata-card layer specifically, not just the
  workflow layer.
- **Object-type-used-as-lookup GUIDs mostly match, one doesn't**:
  `Company`'s and `Vendor`'s object-type GUIDs are byte-identical across
  both vaults (`{1D7DD9E3-...}`, `{3824444B-...}`) — real evidence for
  GUID stability on these two, consistent with CLAUDE.md §2.4's existing
  "GUID stability across vault clones is CONFIRMED (copy path)" finding.
  `Conformity`'s object-type GUID does NOT match between vaults
  (`{F48F3A8C-...}` on CP1 vs. `{22FD1444-...}` on v3.0) — a genuine
  divergence, not investigated further here (out of this task's scope).
- **A dependency relationship exists on v3.0 that CP1 doesn't have**:
  v3.0's `Vendor` property carries a real `Filtering` dependency on its
  own `Company` property (values of one filtered by the other); CP1's
  `Vendor` property carries no dependency at all. `Company`'s own
  `Filtering` dependency on a built-in property (`DependencyPD=-106`,
  unresolved — a built-in, not among either vault's own scanned property
  defs) is present and identical on both vaults.
- **`objectTypeCard`'s read-only sets are empty on both vaults** — a
  confirmed-same-and-empty result, not a difference.
- Both vaults' custom lookup properties (`Vendor`/`Company`/`Conformity`)
  resolve correctly against their respective object types post-fix;
  built-in value lists (`Created by`/`Last modified by`→Users(6),
  `Class groups`→Classes(2)) remain unresolved on both — expected, since
  Stage 2's own value-list scan deliberately excludes built-ins, not a
  gap this task's scope calls for closing.

No writes to either vault at any point — read/extraction only, exactly as
scoped. `metadata_card.json` carries the same `exportMetadata` block
(`vaultName`/`projectOrCompany`/`schemaVersion`/`vaultBuildLabel`/
`extractedAt`) as `workflow.json`/the layout export/`addons.json`,
confirmed structurally identical field names via the shared
`ExportMetadataFields` constants, same as every other exporter.

---

## 30. Is captured SQL raw or templated? — decompiled, not inferred; both CP1 and v3.0 use the same M-Files-SDK-standard placeholder mechanism (2026-09-01, Conformity only)

**Method**: rather than guess from data shape alone, downloaded SQL Query
Vault Application's and HTTP Caller's real installed packages via the
already-established, documented, read-only extraction mechanism
(`CustomApplicationManagementOperations.DownloadCustomApplicationBlockBegin`/
`DownloadCustomApplicationBlock`, same as CLAUDE.md §4.4.2's original
MAJOR CORRECTION work) and decompiled the real assemblies
(`Docned.SQL.VaultApplication.dll`, `Docned.HTTPCaller.dll`, plus the core
`MFiles.VAF.dll` SDK itself) to real C# source. Both vaults' installed
packages are byte-identical (confirmed via matching download sizes:
3,007,334 bytes for SQL Query Vault Application, 3,640,778 bytes for HTTP
Caller, on both CP1 and v3.0) — the execution mechanism below is therefore
one confirmed fact applying identically to both vaults, not two separate
findings that happened to match.

### 30.1 What actually executes the SQL — confirmed from real code, not inferred

`Docned.SQL.VaultApplication.dll`'s `ExecuteSQL` method (both vaults, same
compiled code):

```csharp
string text = <ServerName/Login/Password/Database interpolated into a
               plain ADO.NET connection string>;
ObjVerEx objVerEx = new ObjVerEx(JobVault, latestObjVer);
text = objVerEx.ExpandPlaceholderText(text);          // connection string
using (SqlConnection sqlConnection = new SqlConnection(text))
{
    string text2 = objVerEx.ExpandPlaceholderText(sQLCall.CommandText); // SQL text
    text2 = text2.Replace('#', '%');                  // restore escaped literal '%'
    sqlConnection.Open();
    SqlCommand sqlCommand = new SqlCommand(text2, sqlConnection);
    // TaskType 1 -> ExecuteReader(); TaskType 2 -> ExecuteNonQuery()
}
```

**Both the connection string (Server/Login/Password/Database together) and
`CommandText` are run through `ObjVerEx.ExpandPlaceholderText()` before
anything reaches `SqlCommand`.** This is not a proprietary step this
vendor invented — `ExpandPlaceholderText` is a public, documented method
on `MFiles.VAF.Common.ObjVerEx`, part of the **standard M-Files VAF SDK**
itself (confirmed by decompiling `MFiles.VAF.dll` directly and finding its
XML doc comments: "Returns a list of ObjVerEx from M-Files placeholders
referencing Real Objects. Supports: id number and {alias} referencing.").
The SDK's own placeholder grammar is large and general-purpose — `%PROPERTY_n%`,
`%OLDPROPERTY_n%`, `%OBJTITLE%`, `%OBJID%`, `%TIMESTAMP%`,
`%FOREACH(...)%`, `%RELATEDFROMOBJECT_n%`, `%COUNT(...)%`,
`%PREVIOUSVERSION_n.PROPERTY_n%`, and more — this add-on only ever uses
one small corner of it (see §30.2).

**Execution itself is plain ADO.NET, `System.Data.SqlClient`, with zero
SQL parameterization** — confirmed by an exhaustive text search of the
decompiled source: no `SqlParameter`, no `.Parameters.Add` anywhere. The
fully-expanded string becomes `SqlCommand`'s `CommandText` directly, via
string interpolation/replacement, not bound parameters. Noted precisely
because it's a real property of the execution path (a classic
SQL-injection-shaped pattern if any expanded property value ever contains
attacker-controlled content), though not itself the question this task
was scoped to answer.

**A real, code-confirmed gotcha with direct Stage 2 relevance: not every
field that CONTAINS placeholder syntax is actually EXPANDED.**
`sQLCall.DebugMode` is compared literally, unexpanded, six separate times
in the decompiled source (`if (sQLCall.DebugMode == "YES")`) — never
passed through `ExpandPlaceholderText`. v3.0's live config (§30.3) sets
`DebugMode` to `%PROPERTY_{PD.Conformity}.PROPERTY_{PD.Cp1sqldebugswitch}%`
— a well-formed placeholder token — but since this field is never
expanded before the `== "YES"` check, that comparison can **never** be
true; debug logging is structurally inert on v3.0 regardless of what the
referenced property actually holds. Whether this is an authoring mistake
or simply an abandoned attempt at making the field dynamic wasn't
determined (out of this task's scope) — reported as a fact about the code
path, not a claim about intent. The practical lesson for any future
config-reading work in this project: **presence of `%PROPERTY_{...}%}`
syntax in a field is not proof that field is placeholder-aware** — only
ServerName/Login/Password/Database (via the shared connection string) and
CommandText are confirmed expanded in this add-on; every other config
field must be checked against the actual code path before assuming the
same.

### 30.2 HTTP Caller — code-confirmed to use the identical mechanism, even though its Conformity config is empty

`Docned.HTTPCaller.dll`'s request-building code (decompiled):

```csharp
string endPoint = call.EndPoint;
endPoint = objVerEx.ExpandPlaceholderText(endPoint);
...
content = objVerEx.ExpandPlaceholderText(content);              // request body
string text3 = objVerEx.ExpandPlaceholderText(item8.TextKey);   // form field name
string text4 = objVerEx.ExpandPlaceholderText(item8.TextValue); // form field value
string value = objVerEx.ExpandPlaceholderText(header.Value);    // request header
```

Then a standard `RestClient`/`RestRequest` (RestSharp, a real HTTP client
library — confirmed present in the extracted package, not a bespoke raw
socket implementation) sends the request via `client.Execute(restRequest)`.
**Confirmed directly from code: EndPoint, request body, every header
value, and every multipart form field all pass through the exact same
`ObjVerEx.ExpandPlaceholderText` call SQL Query Vault Application uses.**
This answers the "even though empty in Conformity" question definitively
from the code itself, since there is no live data to observe it in
(§23/§24 already established HTTP Caller's config is empty on both
Conformity vaults and only populated on Approbation — not re-investigated
here per this task's own Conformity-only scope).

### 30.3 Placeholder-pattern inventory — live-rescanned, both vaults, systematic regex sweep (not just the one known example)

A fresh live pull of `Docned.SQL.VaultApplication.VaultApplication`'s NVS
config on both vaults (2026-09-01), then a systematic regex sweep of
every string leaf in the parsed JSON for any percent-delimited,
brace-delimited, dollar-delimited, or hash-delimited token — not just the
already-known `%PROPERTY_{...}%` form. **Result: exactly one placeholder
family is actually used anywhere in this add-on's config on either
vault** — `%PROPERTY_{alias}%`, and its chained/indirected form
`%PROPERTY_{alias1}.PROPERTY_{alias2}%` (resolve alias1 on the triggering
object, then alias2 on *that* object). No bare numeric-ID form appears
inside SQL Query Vault Application's own config (a numeric-ID form,
`%PROPERTY_1094%...`, was found elsewhere in this project — a *different*
mechanism, a PropertyDef's own `AutomaticValue.CVSExpression`, §29 — not
this add-on's config). No `$VAR$` form (a `$\w+$`-pattern
`AddVariableToString` helper class exists in the decompiled source but
has **zero call sites found anywhere in the DLL** — defined, never used;
flagged as dormant, not asserted as active). No literal `#token#` form in
current config either (the code's `#`→`%` post-substitution exists to let
CommandText *escape* a literal SQL `%` wildcard so `ExpandPlaceholderText`
doesn't misinterpret it as a placeholder delimiter — supported by the
code, simply not exercised by any CommandText captured this pass).

**Full token inventory, this pass, both vaults:**

| Alias resolves to | Field(s) it appears in | CP1 | v3.0 |
|---|---|---|---|
| `PD.Iriscreditorid` | top-level `CommandText` (`View_FOUR` lookup) | yes | yes |
| `PD.Cp1vendorid` | `SQLCalls[].CommandText` (vendor lookup/merge) | yes | yes |
| `PD.Cp1vendorname` | `SQLCalls[].CommandText` (merge target column) | yes | yes |
| `PD.Cp1vendoraddress` | `SQLCalls[].CommandText` (merge target column) | yes | yes |
| `PD.VendorList` → `PD.Dcoupeautomatique` (chained) | `SQLCalls[].CommandText` (merge target column) | yes | yes |
| `PD.Databaseservername`, chained off a raw GUID (`{A78D84F2-CC6B-4D40-8A56-656F0AD67805}`) | `ConnectionConfig.ServerName` | yes | no |
| `PD.Conformity` → `PD.CP1Sqlservername` (chained) | `ConnectionConfig.ServerName` | no | yes |
| `PD.Conformity` → `PD.CP1Sqldbname` (chained) | `ConnectionConfig.Database` | no | yes |
| `PD.Conformity` → `PD.Cp1sqldebugswitch` (chained) | `DebugMode` (never actually expanded — §30.1) | no | yes |
| `PD.Subtotal`, `PD.Creditdoc` | `CommandText` (a third, credit-note-related `WorkflowConfigurations` entry) | no | yes |
| `PD.InvoiceNo` | `CommandText` (same credit-note entry, second `SQLCalls[]`) | no | yes |

**A real structural difference between the two vaults' otherwise
equivalent "resolve the SQL server dynamically" mechanism**: CP1 chains
off a **raw object GUID** (`{A78D84F2-...}`) as the outer reference; v3.0
chains off the **alias** `PD.Conformity` for the same semantic role (the
Company/Conformity object holding the per-tenant SQL server name). Same
intent, two different authoring styles — independent evidence (alongside
§26's finding) that these are independently-authored per-vault config
instances, not a shared template.

**Config has visibly changed since earlier captures in this project**:
CP1's config length here (3,533 chars) differs from the earlier
byte-count on record (3,625 bytes, §28/§22.4), and v3.0 now carries a
**third** `WorkflowConfigurations` entry (credit-note-related,
`PD.Subtotal`/`PD.Creditdoc`/`PD.InvoiceNo`) not documented in any earlier
increment. The CommandText for this new entry reads as genuinely
in-progress/draft content, not finished production SQL — e.g. `-- Remplace
ces variables par les valeurs dynamique[s]` ("replace these variables
with dynamic values") and `-- Exemple de valeur avec espaces et
caractères ind[irects]` ("example value with spaces and indirect/special
characters") are French-language comments addressed to a human editor,
consistent with active, ongoing authoring rather than a settled pattern.
Not investigated further — flagged, not chased, consistent with this
project's standing "someone else's in-progress work observed live" pattern
(the same "CP1 mystery workflow, operator confirmed they pushed it
themselves" precedent, §2.3). Worth a fresh read before relying on this
entry specifically in any future work.

**A separate, tangential finding worth flagging for a future session, not
chased here (out of this task's Conformity-SQL-only scope):**
`PD.Iriscreditorid` appearing, live, identically, in both vaults' own SQL
Query Vault Application config is the first LIVE, verified evidence tying
this project's earlier diagram-only "Iris" documentation (§27, explicitly
flagged at a lower confidence tier, "not independently re-verified") to
something concretely present in Conformity's own real config — not proof
Iris itself is reachable or relevant, just a real property alias name
that happens to overlap. Recorded here as an observation, not expanded
into new Iris investigation, per this task's explicit scope boundary.

### 30.4 Answer, per vault, as requested

- **Conformity_CP1**: **mixed — some CommandText entries are standard SQL
  with zero placeholders (fully portable as literal text); most
  CommandText entries and the vendor-lookup connection's `ServerName` DO
  contain `%PROPERTY_{...}%` tokens and are placeholder/templated** — not
  portable as literal text outside M-Files' own execution context. Not
  "unconfirmed" — the execution mechanism itself is fully confirmed from
  decompiled code.
- **Conformity_V3.03**: same conclusion, **mixed**, with a wider surface —
  `ServerName`, `Database`, and (non-functionally, per §30.1's DebugMode
  finding) `DebugMode` are all placeholder-driven on the connection level,
  in addition to CommandText. Not "unconfirmed."
- **HTTP Caller, both vaults**: config itself is genuinely empty
  (unconfirmed BY DATA — nothing to observe), but the mechanism it *would*
  use, if populated, is **confirmed BY CODE** to be the identical
  `ExpandPlaceholderText` pipeline — not a separate or unknown mechanism.

**Direct Stage 2 implication, as the prompt anticipated**: for any
CommandText/ConnectionConfig field that uses this alias form, per-customer
substitution genuinely does mean "the alias resolves to a different
property value on the new customer's object" — the SQL/connection-string
*text itself* does not need to change at all, since it never names a
literal server/vendor/company value directly, only an alias to be
resolved at execution time against whichever object triggers it. This
holds specifically for fields confirmed to pass through
`ExpandPlaceholderText` (§30.1's list) — a field containing placeholder
syntax that ISN'T on that list (DebugMode being the concrete, now-proven
example) would need its own literal edit, since placeholder syntax there
is decorative, not functional.

---

## 31. The reuse-proof plan's core mechanism — a "Conformity"-class anchor object already carries the per-company SQL backend pointer (2026-09-01, read-only, feeds `company-b-provisioning-plan.md`)

While scoping the operator's reuse-proof prompt (build-the-plan-first,
per the operator's own explicit choice — no writes performed), a targeted
live check confirmed exactly what §30.3's `%PROPERTY_{A78D84F2-...}.
PROPERTY_{PD.Databaseservername}%` chained placeholder resolves through:
the **"Conformity" class itself** (ID 17, ObjectType 119 — not captured by
`metadata_card.json`, since that scan is deliberately scoped to classes
with a workflow assigned, and Conformity has none) carries two real
properties: `DatabaseServerName` (alias `PD.Databaseservername`) and
`DatabaseName` (alias `PD.Databasename`), confirmed live via
`ClassOperations.GetObjectClass(17).AssociatedPropertyDefs`.

This means SQL Query Vault Application's dynamic `ServerName` resolution
isn't just "some property somewhere" — it's a genuine, already-built
per-company anchor object pattern: an invoice's own "Conformity" lookup
property points at one of these objects, and that object's
`DatabaseServerName`/`DatabaseName` is what actually gets substituted into
the connection string at execution time, per invoice. Onboarding a new
company, for whichever `SQLCalls[]` entries already use this indirection,
is therefore a normal vault **object** create + property set — not an NVS
config edit — a smaller, lower-risk action than the write-test in §28
exercised, though still a real write needing the same plan/apply
discipline (CLAUDE.md §4.5).

**Left open, not resolved this pass** (execution-time verification, not a
documentation gap): a fresh live re-pull for this same check found *both*
of Conformity_CP1's current `WorkflowConfigurations` entries using the
dynamic form for `ServerName` — apparently different from an earlier
session's recorded finding of one hardcoded `SRV-T450` entry, consistent
with §30.3's own "config has visibly changed since earlier captures" note.
Also left open: `WorkflowConfigurations[0]` in the fresh pull carries both
a bare top-level `CommandText` *and* its own `SQLCalls[]` array with a
different `CommandText` — a schema shape not yet reconciled against the
decompiled `WorkflowConfiguration`/`SQLCall` classes (§30's own decompile
work). Neither ambiguity blocks writing the plan; both are recorded as
required re-checks before the plan's own write step (if needed at all)
executes — see `company-b-provisioning-plan.md` §3 and §5 for the exact
gating language.

No writes performed. Full plan: `company-b-provisioning-plan.md` (repo
root) — this section is the supporting evidence, not a duplicate of the
plan itself.

**Same day, follow-up: field-by-field cross-reference confirms the
"Conformity" class has exactly two custom properties, only one of which is
functionally load-bearing — no company name/address/phone field exists on
it at all.** Live-dumped the full property list (already partially shown
above): `DatabaseServerName`/`DatabaseName` are the only two non-built-in
properties; the rest (title, timestamps, ACL fields) are M-Files system
properties, not customer-configurable. Cross-referenced both against
§30.3's exhaustive placeholder sweep: `DatabaseServerName` is genuinely
referenced (both `SQLCalls[0].ConnectionConfig.ServerName` entries chain
through it); `DatabaseName` is **not referenced anywhere** in SQL Query
Vault Application's config — `ConnectionConfig.Database` is the hardcoded
literal `"MfilesData"` on both entries, never a placeholder. Not
investigated further why `DatabaseName` exists on the class or what (if
anything) reads it — out of scope, per instruction, rather than
speculated into a specific alternative use.

**Also checked live, for comparison (v3.0 is not Company A, so this is
context, not a plan requirement)**: v3.0 has no "Conformity" class at all.
Its equivalent anchor is a purpose-built class, `CP1_Conformity_Settings`
(ID 38), reached via the Invoice's own `PD.Conformity` lookup property —
which resolves to a *different* PropertyDef (ID 1346) than the GUID CP1's
config chains through, confirming these are independently-built
mechanisms, not the same property reused. That class carries three custom
properties (`CP1_SQL_SERVER_NAME`, `CP1_SQL_DB_NAME`, `CP1_SQL_DEBUG_MODE`)
— unlike CP1, **both** server *and* database name are placeholder-driven
on v3.0 (its `Database` field is not a hardcoded literal); `CP1_SQL_DEBUG_MODE`
is referenced by a placeholder token too, but per §30.1's already-confirmed
finding, `DebugMode` is never actually expanded by the code, so it's
present but functionally inert on v3.0 as well, same as everywhere else
this field appears.

`company-b-provisioning-plan.md` §3.1-§3.3 now reflects this precisely —
the plan's own field requirement dropped from "two properties" to exactly
one (`DatabaseServerName`), with `DatabaseName` explicitly marked
not-load-bearing rather than silently left in as an assumed requirement.

---

## 32. Executing the plan, part 1 — the isolated vault is real, live, and verified; a genuine hardcoded-production-credential dependency found in the process (2026-09-01, later same day)

**Per explicit operator go-ahead ("this is explicit go-ahead for creating new vault infrastructure, the first action of this kind in the project"), a full vault-level copy of Conformity_CP1 was created — the first write/infrastructure action this project has taken beyond the single narrow §28 write-test.**

### 32.1 Method — `CopyVault` failed; `BackupVault`+`RestoreVault` with explicit impersonation succeeded

`IServerVaultManagementOperations.CopyVault` (the one-call clone operation, reached via an administrative connection, `ConnectAdministrative`) failed with a genuine Firebird engine error: `"Database restore failed... Cannot attach to services manager - user name and password are required while attaching to the services manager."` No new vault was registered — confirmed via `GetVaults()` before and after, still exactly 4 vaults — so this failed cleanly, not partially.

**Root cause, isolated by testing the two halves separately**: a plain `BackupVault` call (source=Conformity_CP1, writing a local `.mfb` file) succeeded immediately (24.6s, 256.8MB, zero risk to the source — a backup only reads). The failure is specific to the **restore** step, and specific to **`CopyVaultJob`**, which has no `Impersonation` field at all. `RestoreJob` (the manual two-step equivalent) does. Retrying via `BackupVault` + `RestoreVault` with `Impersonation.ImpersonationType = MFImpersonationTypeExtAccount` (2) — reusing the already-authenticated connection's identity rather than supplying a separate stored credential this project doesn't have — **succeeded**: restore completed in 62.1s.

A second, smaller obstacle on the same call: `RestoreJob`/`VaultProperties` does not auto-assign a fresh GUID the way `CopyVault` implies it might — the first restore attempt (with `VaultProperties.VaultGUID` left unset) failed with `"A vault with unique ID {F542FB91-...} already exists"` (the backup file embeds the source vault's own GUID). Fixed by explicitly generating a fresh GUID client-side (`Guid.NewGuid()`) and assigning it to `VaultProperties.VaultGUID` before the restore call.

**New, standing lesson for any future vault-copy work in this project**: the atomic `CopyVault` API and the two-step `BackupVault`+`RestoreVault` APIs are not interchangeable on this server — only the two-step path currently works, because only `RestoreJob` exposes the `Impersonation` field this server's Firebird configuration requires, and only the two-step path lets the caller assign a fresh target GUID explicitly.

### 32.2 Verification — the new vault is genuinely isolated and structurally complete; Conformity_CP1 is untouched

New vault: **`CompanyB_ConformityClone`**, GUID `{A2D76B2D-D36A-4378-B7D4-D0C34A3EBF6B}` — confirmed live, online, registered as a fifth vault alongside the existing four. Structural check: 14 classes (matches CP1 exactly, including "Invoices" and "Conformity"), 14 custom applications installed (matches CP1's own count), SQL Query Vault Application present with its NVS config intact byte-for-byte (3,625 chars, same length as CP1's, containing the same real markers). **Conformity_CP1 itself reconfirmed unchanged after the whole operation** — still 14 classes, its own SQL config still exactly 3,625 chars — the restore only ever wrote to the new GUID's own data folder, never touched the source.

### 32.3 Fresh re-verification (as the plan required before writing anything) — and a major correction to the test-scenario choice

Re-pulled CP1's live SQL Query Vault Application config fresh, immediately before any further action, and confirmed **both known `SQLCalls[].ConnectionConfig.ServerName` entries are still dynamic/placeholder-driven**, exactly as `company-b-provisioning-plan.md` assumed — **no NVS write is needed** for this reuse proof; the plan's optional §5-step-5 fallback does not apply.

**A significant, previously-undiscovered structural fact, found only by reading the FULL entry (not just the regex-matched placeholder substrings §30.3's sweep captured)**: `WorkflowConfigurations[0]` ("Search Vendor & LearningCP1", bound to state `WFS.Duplicate.Updvendorid`) carries **two separate SQL operations, not one** — a top-level `ConnectionConfig`/`CommandText` pair (querying `View_FOUR` for `PD.Iriscreditorid`, mapping the result onto the invoice's `PD.VendorList`/`Vendor` lookup), *and* the already-known nested `SQLCalls[0]` (querying `view_fournisseur` for `PD.Cp1vendorid`, the dynamic, redirectable one). **The top-level call's `ConnectionConfig` is a hardcoded literal — `ServerName: "SRV-T450"` — with a real login and password (credential redacted per this project's standing rule, never printed beyond this one read, the file it was read into deleted immediately after).** This resolves §3's earlier "left open" schema question (a bare top-level `CommandText` alongside a populated `SQLCalls[]` array is real, confirmed structure, not a misreading) — but it also means **triggering state `WFS.Duplicate.Updvendorid` would attempt a real connection to production `SRV-T450` first, before ever reaching the dynamic, Company-B-redirectable call** — not a viable test path for this proof, since it depends on an unrelated, hardcoded, production-credentialed connection that has nothing to do with Company B's isolation.

**Corrected test-scenario choice**: `WorkflowConfigurations[1]` ("CP1_DATA", state `WFS.Conformity.Testupdsqlcp1`) has **no top-level `ConnectionConfig`/`CommandText` at all** — only the nested `SQLCalls[0]` (the `MERGE` into `Master_DATA_CP1`, fully dynamic `ServerName`, no hardcoded dependency). This is the scenario the rest of the execution uses instead of the originally-assumed "Search Vendor" state.

Property aliases resolved, fresh, for the fields this MERGE actually reads (confirmed live, not assumed from name similarity): `PD.Cp1vendorid` → `CP1-VendorID` (ID 1132), `PD.Cp1vendorname` → `CP1-VendorName` (ID 1130), `PD.Cp1vendoraddress` → `CP1-VendorAddress` (ID 1131), `PD.VendorList` → `Vendor` (ID 1064, a lookup), chained to `PD.Dcoupeautomatique` → `Découpe_Automatique` (ID 1145, a property on the linked *Vendor* object, not the invoice itself).

### 32.4 SQL backend — resolved by operator direction; then a second, bigger architectural finding

`DESKTOP-DKCS42P` (this machine) has a running named SQL Server instance, `MSSQLSERVER01`, already hosting the pre-existing local-dev `MfilesData` database CLAUDE.md §2.3 already documents. `SQLEXPRESS` (a second, cleaner-separation instance) stayed stopped — starting it needs local-admin elevation this session's shell doesn't have (a confirmed UAC split-token restriction), and the operator's own attempt to start "SQL" started `MSSQLSERVER01` again (already running) rather than `SQLEXPRESS`. **Per the operator's explicit direction ("just use MSSQLSERVER01"), reuse of the existing `MfilesData` database was accepted** — the hardcoded literal database-name constraint (§3.2) means genuine separation would need a different *server*, not a different *database name*; a same-name-different-server split (`SQLEXPRESS`) was floated but the operator chose to proceed with what's already running instead.

### 32.5 A second, bigger architectural finding — the "Conformity" class is an EXTERNALLY-CONNECTED object type, not a normal vault object

Attempting to create the anchor object (`IVaultObjectOperations.CreateNewObjectEx`, ObjectType 119) failed immediately: `"This object type uses a connection to an external database. You cannot create new objects of this type, because the administrator has not specified an INSERT INTO statement for the object type."` — a genuinely different, previously undocumented-at-this-level fact: **"Conformity" is one of CLAUDE.md §4.4's own already-known "six object-type External Database Connections,"** confirmed live via `IObjectType.External = True` and `IObjectTypeAdmin`: `SelectStatement: SELECT * FROM [MfilesData].[dbo].[Conformity]`, `InsertIntoStatement`/`UpdateStatement`/`DeleteStatement` all empty (read-only sync from M-Files' side — the object type can display externally-sourced rows as objects, but the client/API has no configured way to write new ones back).

**A genuinely convenient side-effect of this**: the connection string (read with its credential segment redacted before printing, per standing rule) shows this external connection already points at `Data Source=DESKTOP-DKCS42P\MSSQLSERVER01;Initial Catalog=MfilesData`, using Windows Integrated Security — no stored password — confirming CP1's own already-documented local repointing (CLAUDE.md §2.3's 2026-08-01 entry) carried over intact into the vault clone. The anchor object, once created, needs to be a **row inserted directly into `[MfilesData].[dbo].[Conformity]` via SQL**, not a normal M-Files object-creation call — M-Files will pick it up as a real object on the next external-source refresh (`RefreshExternalObjectType`).

**Blocked here, not worked around**: the session's own Windows login (`DESKTOP-DKCS42P\Owner`) has no permission on the `MfilesData` database itself — confirmed live, `sqlcmd` against it fails with `"Login failed... Cannot open database"` even though `sys.databases` (a server-level, not per-database, view) could list its name earlier. The M-Files Server's own service identity clearly has access (it's what the external connection actually uses), but the interactive session driving this investigation does not. Needs either the operator granting this session's Windows account read/write access to that database, or the operator running the one INSERT statement themselves once the target row's exact values are agreed.

### 32.6 Anchor object created and confirmed — with one real timing gotcha along the way

The operator granted DB access, then ran the insert directly: `INSERT INTO dbo.Conformity (DatabaseServerName, DatabaseName, TableNameMASTERDATA, ObjectID) VALUES (N'DESKTOP-DKCS42P\MSSQLSERVER01', N'MfilesData', N'Master_DATA_CP1', N'1')` — the table was empty before this (0 rows), confirmed live.

Picking this row up as a real M-Files object needed `RefreshExternalObjectType(119, ...)` — a first attempt used refresh-type `0`, which the `MFExternalDBRefreshType` enum confirms is `None`, a genuine no-op (not discovered until reflecting on the enum directly rather than guessing the int value). Retried with `2` (`Full`). **A real timing gotcha, not a mechanism failure**: reading the object's properties immediately after the refresh call, inside the same short-lived script, showed a stale cached value (the object's *original*, pre-repointing production server name, `TERGOS-MFILES01\SQLEXPRESS` — evidently a value this same object had cached from a much earlier sync against Conformity_CP1's original connection, before the local repointing, carried into the vault clone). A fresh process run moments later read the object cleanly at Version 3 with the correct, just-inserted value (`DESKTOP-DKCS42P\MSSQLSERVER01`) — the refresh had actually worked; the first read-back simply raced ahead of it. Lesson for any future work in this project driving an external-object-type refresh then immediately reading the result: don't trust an in-process read taken right after the refresh call as proof of failure — re-check from a fresh connection before concluding the refresh didn't take.

**Confirmed, final state**: `CompanyB_ConformityClone` now has a real "Conformity"-class object, `ObjID(Type=119, ID=1)`, `DatabaseServerName` = `DESKTOP-DKCS42P\MSSQLSERVER01`, `DatabaseName` = `MfilesData`. Resolved for the handoff: the target state is **`UPD_SQL_CP1`** (ID 151, workflow **`Conformity`**, ID 103, alias `WFS.Conformity.Testupdsqlcp1`) — found by matching `SemanticAliases` directly rather than guessing a display name from the alias string (the two don't resemble each other at all here, another instance of this project's own standing "don't derive a name from an alias, read it" lesson). The Invoice-side property to point at the new anchor is literally named **"Conformity"** (ID 1153) — CP1 never aliased it (unlike v3.0's `PD.Conformity` alias, §3.3), so no alias lookup was possible or needed for it; a same-named-property alias-lookup attempt for `"PD.Conformity"` correctly returned "not found" on this vault, confirming that fact rather than exposing a bug.

---

## 33. Template-stability probe — Iris vs. CompanyB_ConformityClone, live GUIDs across two real independent deployments (2026-09-02)

**Correction, on the record, superseding §27's diagram-only framing**: `Conformity2.0-20250128Iris.mfb` ("Iris") is now a genuinely attached, live, reachable vault — `{2595E3F6-7A1B-477D-AFAF-26D3A809F9A0}`, confirmed via `GetOnlineVaults()`. §27's "not independently accessed... live access is unlikely, it is being phased out" no longer holds; someone attached a real copy since that entry was written. First login attempt failed with a genuine, expected permission error (`"You do not have a user account in this document vault"` — confirmed live, distinct from server-level enumeration per §4.3's own already-documented "enumerate vs. log in are different permission checks" rule); resolved once the operator added the Windows account as a vault user. No writes to Iris at any point — read-only throughout.

**Method**: Stages 1-4 (`VaultIdentityScanner`, `ValueListScanner`, `PropertyDefScanner`, `ObjectTypeClassScanner`), unmodified, run against Iris and `CompanyB_ConformityClone` into two separate scratch SQLite files — never the real archive DB. `CompanyB_ConformityClone` is a full vault-level backup/restore of Conformity_CP1 (§32.1) — its internal structural GUIDs are therefore identical to CP1's own by construction; comparing against it is comparing against CP1, not an independently-authored third deployment. Recorded here precisely so the result below isn't mistaken for "two independently-built vaults happened to agree."

**Counts**: Iris — 181 properties, 4 value lists (post-exclusion), 11 object types, 13 classes. CompanyB (=CP1) — 202 properties, 6 value lists, 12 object types, 14 classes.

**Property Definitions**: 162 name-matched pairs, 158 GUID-match, **4 GUID-mismatch**: `CompanySQL`, `Conformity`, `DatabaseName`, `DatabaseServerName`. Every mismatch is part of the same mechanism — the per-company SQL-redirect anchor §31/§32 built Company B's whole reuse-proof on.

**Value Lists**: 4 name-matched pairs, **4/4 GUID-match**, zero mismatches — genuinely stable here.

**Object Types**: 10 name-matched pairs, 9 match, **1 mismatch** (`Conformity`, same property as above at the object-type level). Iris has `Xtract` with no CompanyB counterpart; CompanyB has `Approver`/`CP1` with no Iris counterpart.

**External=True sub-table — a real correction to this task's own premise, not silently reconciled**: neither vault has 5 External=True object types; **both have 4**. Iris: `Company`, `Vendor`, `Conformity`, `Xtract` (not `CP1` — Iris's own naming for the same structural role). CompanyB: `Company`, `Vendor`, `Conformity`, `CP1`. **`Approver` is not External=True on either vault**, contrary to the task's assumption. Name-matched pairs among the External set: 3 (`Company`, `Vendor`, `Conformity`) — 2 match (`Company`, `Vendor`), 1 mismatches (`Conformity`). `CP1` (CompanyB) vs `Xtract` (Iris) don't name-match — same structural role under vendor-specific naming, independent live confirmation of §4.4.1's diagram-only "Xtract" finding: it's real, not just something a colleague's PNG claimed.

**Headline result**: every GUID mismatch found, at both the property and object-type level, lands on the exact same thing — the "Conformity" anchor and its `DatabaseServerName`/`DatabaseName` properties. This is the mechanism Company B's provisioning plan (§31) is built on, and the specific claim §31 flagged as needing verification ("if the template is stable, these should still GUID-match by name... a mismatch here would be the more consequential finding, since it'd mean per-client onboarding can't rely on GUID-stable external-type wiring") — **confirmed, on one real independent deployment, that this specific claim does NOT hold.** Value Lists and 2 of 3 matched External object types (`Company`, `Vendor`) stay stable; the SQL-redirect anchor specifically does not.

**Direct implication for `company-b-provisioning-plan.md` and any future onboarding automation**: a provisioning tool cannot assume the "Conformity" property/object-type GUID is portable across customer deployments — it must be resolved fresh per target vault (by name/alias, not a hardcoded GUID), exactly the §4.1 GUID-first-with-name-fallback discipline this project already mandates for this reason, now with a concrete, real example of why it matters rather than a theoretical one. This does not invalidate §31/§32's plan — Company A there is CP1 specifically, using CP1's own live-verified values — but it means the plan's mechanism does not automatically generalize to a third vault without re-resolving the anchor's GUID fresh.

## 34. Restore-path GUID stability — live Iris vs. its own restored clone, closing CLAUDE.md §2.4's open item (2026-09-02, later same day)

**Closes the restore-path gap Task A (2026-07-26) explicitly left open**: Task A confirmed GUID stability for the *copy* path only — no lineage sibling existed at the time to test *restore*. One now exists: `Conformity2.0-20250128Iris2.mfb` (`{84A65FA9-B274-4885-8C29-A490F44EDD8C}`), a new-identity restore of the same Iris backup, confirmed as a direct lineage sibling of live Iris (`{2595E3F6-7A1B-477D-AFAF-26D3A809F9A0}`).

**A real, minor timing gotcha, not a data problem**: the restored vault didn't appear in `GetOnlineVaults()` on the first check immediately after being told it existed (`LogInToVaultAsync` against its given GUID failed cleanly with `"The specified document vault does not exist"` — a different, more specific error than the earlier permission-denied case, correctly indicating non-existence rather than access restriction). A second check moments later found it fully attached and reachable — the restore just hadn't finished registering yet. Consistent with §32.6's own "don't trust an immediate read as proof of failure" lesson, one level up (vault registration, not object property sync).

**Method**: same Stages 1-4, unmodified, into fresh scratch SQLite files. Live Iris was re-scanned fresh alongside the restored clone rather than reusing §33's own captured data — that data's raw per-item detail wasn't persisted between turns (only a summary was reported back), so a fresh, complete re-scan was the reliable choice over reconstructing from a partial summary.

**Counts**: identical on both sides before any comparison even ran — 181 properties, 4 value lists, 11 object types, both vaults.

**Result: 100% GUID match, 100% name coverage, zero mismatches, in all three categories.**

| Category | Name-matched pairs | GUID match | GUID mismatch |
|---|---|---|---|
| Property Definitions | 181 | 181 | 0 |
| Value Lists | 4 | 4 | 0 |
| Object Types | 11 | 11 | 0 |

Zero "only in one vault" entries anywhere — genuinely complete overlap, not just a high match rate.

**Conclusion — CLAUDE.md §2.4's open item is now resolved**: restore preserves structural GUIDs (Property Definitions, Value Lists, Object Types) exactly the way copy does. GUID-first keying is confirmed safe for restore-based clones, not just copy-based ones — on this one real test case (N=1 restore, one source vault), the same epistemic tier every other "confirmed on a first real example" finding in this project carries until a second independent case is checked.

## 35. COM-driven programmatic invoice creation thread, closed for now (2026-09-08)

Not part of this document's own Stage 1/Stage 2 extraction-and-generation scope — logged here only because it used the same Iris/CompanyB_ConformityClone vaults and the same live-COM methodology as §§27–34. Full detail, every attempt, every error, and the fix sequence: CLAUDE.md §2.4 (not duplicated here).

**Summary:** two real bugs in `CreateNewSFDObject` were found and fixed via a static reflection pass against the installed `Interop.MFilesApi.dll` — an argument-marshaling error (the 3rd parameter is a real `SourceObjectFile` COM object, not a bare path string) and a Workflow-persistence gap (fixed by setting `Workflow` in the initial property array rather than a follow-up `SetPropertiesEx`, which the 2026-09-02 session found didn't stick). With both fixed, real-file object creation now works end-to-end on both vaults. **Remaining gap, not implemented:** initial State isn't auto-assigned when Workflow is set at creation — needs the same explicit `CheckOut`→`SetProperty`(State)→`CheckIn` cycle the 2026-08-01 write-protocol session already proved out. The 4 dry-run test objects this produced (Iris 1604/1605, CompanyB_ConformityClone 5448/5449) were destroyed and verified deleted; both vaults are clean.

## 36. Guard-badge data-driven confirmation + capture-pipeline genericity review (2026-09-08, report-only)

Relevant to this document's own generic-capability premise ("§7 Summary — what's confirmed vs. what's new" and the Stage 1/Stage 2 generic-across-any-workflow goal) — checked directly rather than assumed, ahead of the demo. Full detail: CLAUDE.md §2.3/§2.4, `progress.md`'s matching entry (not duplicated here).

**Guard badge (Studio, frontend):** confirmed genuinely data-driven — `applyGuardBadges` gates purely on `isRenderable(parseCondition(t.conditions))`, a live transition field, not a name check or static default. **But it reads the wrong layer for the "6 states with a non-trivial guard" claim** (2026-07-27 finding) — that's a state-level VBScript *precondition*, while the badge reads transition-level automatic *trigger* conditions, and Studio's own pull path never captures state-level guard data at all. Live cross-check: 0 of the 6 states' real gated transitions show a badge. Real category mismatch, not a bug in either mechanism — flagged in CLAUDE.md §2.4 for an explicit demo-framing decision.

**Capture-pipeline genericity (backend, relevant to whether Stage 1/2 truly generalize beyond Conformity):** core guard/action capture (`WorkflowScanner.cs:210-289`) and `WorkflowLayoutParser.cs` are confirmed fully generic — unconditional, live-data-driven, zero hardcoded vault-specific names/GUIDs/counts. Two adjacent features remain intentionally Conformity-specific, both already disclosed elsewhere in this project, reconfirmed rather than newly found: `IntegrationTouchingSubstrings` (§4.4's naming convention — an informational flag only, never gates capture) and `AddonNamespacesForNvsJoin` (Increment 3's 3-app allowlist, §21 above — scoped to the NVS-join feature only). Neither affects whether guard/action/layout data itself gets captured for a new, unseen vault — that core path checks out as generic.

**Not pursued further** — the actual demo path is manual, UI-driven invoice creation through the real M-Files desktop client, unaffected by any of this thread's COM-path gaps. Revisit the state-cascade step only if COM-driven creation becomes a real product requirement later.

## 37. Icon-data and Designer-theme SDK questions — both closed, confirmed-absent (2026-09-08, report-only)

Directly relevant to §9/§10's own icon/color findings above — re-checked rather than left as an inherited assumption, since this project's own presentation-layer naming convention (§10) depends on there being no real SDK-native icon field to prefer instead.

**Icon data: reconfirms §9 exactly, not a regression.** Exhaustive member dump of `IState`, `IStateAdmin`, `IStateTransition`, `IWorkflow`, `IWorkflowAdmin` against the real installed `Interop.MFilesApi.dll` — every property and method on each — found zero icon/image/color-related members. `STATE_ICON_RULES` (the frontend's name-prefix heuristic, Studio and M-Files Diagram both) is the correct, final approach: there is no real per-state icon field anywhere in the SDK to integrate against instead.

**A secondary AI's suggested pseudocode was checked and debunked, kept here as a concrete reference case.** Proposed: `state.GetIconAsPNG(size: 32)` / `state.Icon`, reached via `vault.ValueListOperations.GetValueListByType(MFBuiltInValueListWorkflows)`. Checked each piece individually:
- `GetIconAsPNG` — real, but only on `IValueListItem`/`IObjectType`, never a workflow state.
- `Icon` (`Byte[]`) — real, but only on `IValueListItem`/`IObjectType`/`IVaultConnection`/`IVaultProperties`, never a workflow state.
- `IconID` (`String`) — real, but only on `IObjectVersion`/`IExternalView`/`IExtensionAuthenticationTarget`, never a workflow state.
- `GetValueListByType` — does not exist anywhere in the assembly under that name.

Every term is genuine SDK vocabulary, attached to the wrong object. The lesson for this project's own future SDK-surface questions: a suggestion built from real names doesn't mean it's checked — verify against the actual assembly the same way §4.4.2's Configuration-node boundary and this entry both did, not by how plausible the vocabulary sounds.

**Designer theme/style: confirmed absent.** Full assembly sweep (1267 types) for anything named Theme/Style/Font/Designer/Canvas — zero matches. Screenshot-measurement is the only available method for visual fidelity work; there is no SDK alternative to eventually swap in.

## 38. Parallel-edge spacing — generic bend-offset fix, built and live-verified (2026-09-08)

Distinct question from general tangling (the separately-scoped, multi-session lane-reuse port, not touched here): specifically, does Mermaid render true duplicate same-endpoint transition pairs with visible separation, and if the built-in behavior is insufficient, can a low-risk fix be added to Studio's post-render DOM layer (`buildLayoutModel`/`redrawEdge`)?

**Frequency, measured against the real 64-transition CP1 import:** grouping by `(from, to)` finds exactly 2 true duplicate pairs — `RTE_Duplicate → RTE_NotDuplicate` and `Contrôle Apprentissage → RTE_CP1_` — 4 of 64 transitions, 6.3%. Not a common shape in this vault, but the fix below is keyed on the pair pattern itself, not this vault's specific names.

**Mermaid does not render duplicates at zero separation, but the separation is visually marginal.** Live geometry check on the real `RTE_Duplicate → RTE_NotDuplicate` pair, pre-fix: two distinct `path.transition` elements, different `d` attributes, midpoints `{626.13, 1082.23}` and `{715.47, 1084.70}` — ~89px apart, not an exact overlap. A live screenshot of the pair, though, showed both dashed paths running close together for most of their span and only clearly diverging near the endpoints — at a glance the two transitions read as one line, not two.

**The visually worse case in the same import — `Control Invoices`, a real 10-outgoing-edge hub — is NOT a parallel-edge problem and this fix does not touch it.** Its crossing/overlapping lines run between *distinct* `(from, to)` pairs (`RTE_InvoicesWithoutPO`, `RTE_InvoicesPO`, `RTE_CP1`, plus several converging incoming edges) — none share an endpoint pair with another, so there is no shared key to hash a duplicate-group offset on. This is the general-tangling/lane-reuse problem already identified in the Auto-arrange investigation above and left to that separately-scoped effort.

**Fix built as generic pipeline logic, not a Conformity-specific patch.** `buildLayoutModel` (`src/components/CommandCenter.jsx`) groups every rendered edge by its `(fromId, toId)` key (state-name-derived, vault-agnostic). Any group of 2+ real transitions sharing an endpoint pair gets a default perpendicular bend point — offset evenly around the pair's straight-line midpoint, magnitude 36 SVG units per step — written into the *same* `bendPos` map the app already populates from user-dragged edge bends (`t.bend`). A stored user bend always wins; the generic default only fires when no explicit bend exists. This reuses `redrawEdge`'s already-proven quadratic-curve rendering (the same mechanism manual edge-drag bends use) rather than adding new path-geometry code — the new code is the endpoint-grouping and offset computation only.

**Live-verified against the real CP1 import, zero regressions:**
- `RTE_Duplicate → RTE_NotDuplicate`'s two transitions now render as genuinely distinct curved arcs (`Q744.79,1124.35 411.02,1152.06` vs. `Q740.23,1088.65 411.02,1145.61` — different control points, visibly separated in a follow-up screenshot), not near-coincident lines.
- Dash/solid split re-measured at 43 dashed / 22 solid — exact match to the pre-existing baseline; guard badges (blue dots) still correctly positioned on the new curved paths, since badge/tooltip/hitbox code all reads the `layoutModel` returned *after* `buildLayoutModel`/`applyManualLayout` run, off the actual mutated path geometry, not a stale pre-bend shape.
- Node count (48) and rendered transition-path count (65, including the initial-state marker arrow) unchanged.
- One false alarm during verification: an early sanity pass showed 0 dashed / 65 solid, traced to the verification script checking too soon after the pull (a script race condition, not an app regression) — a re-run with a longer wait and `getComputedStyle` confirmed the correct 43/22 split.

Full detail: `progress.md`'s matching entry, CLAUDE.md §2.3.

Both questions are closed. Full detail: CLAUDE.md §2.3, `progress.md`'s matching entry.

## 39. Built-in value lists 8 (States) and 17 (State transitions) ARE real per-item icon sources — confirmed live, reopening and resolving §9.2's "icon/image NOT FOUND" from a different angle (2026-09-09)

§9.2 concluded no icon field exists directly on `IState`/`IStateTransition` — still true, and not contradicted here. What's new: M-Files Admin's real "Change Icon..." button on the built-in **States** value list (VL ID 8, confirmed already in code as `MFilesBuiltInValueListIds.States`) and **State transitions** value list (VL ID 17, `MFBuiltInValueListStateTransitions`) means workflow states/transitions are *dual-represented* as `IValueListItem` entries — and `IValueListItem.Icon`/`.GetIconAsPNG(w,h)` (confirmed real via static reflection against the installed `Interop.MFilesApi.dll` before any live call, same discipline as every other SDK claim in this file) return real, non-empty, per-item-varying image data for most items.

**VL 8 (States), live against Conformity_CP1's real "Conformity" workflow — 36 of 47 real states carry retrievable icon data, forming 6 distinct color/icon families, not the near-uniform look a first screenshot glance suggested:**

| Real color (pixel-sampled from decoded PNGs) | Icon shape | States |
|---|---|---|
| Gray `#757575` | gear+refresh | all 10 sampled `UPD_` states |
| Green `#3A8B5A` (olive) | right-arrow | 6 `RTE_` states |
| Green `#07A04D` (bright) | right-arrow | 10 `RTE_` states — two real shades exist, distinguishing cause not identified |
| Blue `#0071C5` | people/group | every "Control ..." **and** "Contrôle ..." state (6) — confirmed byte-identical icon bitmap between the English and accented-French spellings |
| Blue `#0071C5`, different icon | clock/history | `WAIT_SYNCH_CSV` |
| Red `#D54453` | X | `Trash`, `RTE_To Trash` |
| Gold `#F6B100` | pencil-on-square | `Set__SubTotal` (a name matching no prefix rule) |

11 of 47 states have no icon at all (`END`, `Fin_UPD_SQL_CP1`, `IN_TO_UPD_CP1`, `OUT_TO_UPD_CP1`, `Check_Credit`, `test_123`, `SET_CREDIT_NEGATIF`, `OUT_CREDIT`, `IN_CREDIT`, `WORKFLOW_ERREUR`, `WAIT_SQL_RETRY`) — coverage is real but partial.

**The doubling explained:** every real state/transition name in VL 8/VL 17 appears exactly twice with two different `ItemGUID`s and two different numeric IDs — one entry always icon-populated, the other always empty. Root cause, confirmed live via `IWorkflowAdmin`: this vault has **two workflows**, "Conformity" (the real production one, `ownerId=103` on VL 17's items) and **"Conformity - Copy"** (a duplicate, `ownerId=116`) — the Copy's states/transitions share the same names but nobody ever assigned it icons. This closes an open question from the earlier probe and is the same explanation for both value lists.

**Direct comparison against `STATE_ICON_RULES` (both canvases' own name-prefix heuristic) found two clean, real disagreements, not edge cases:** the heuristic assigned blue to both `UPD_` and `RTE_`; real M-Files renders `UPD_` gray (matching the same gray family the heuristic already reserved for `SQL_`/`OUT_TO_`) and `RTE_` green (never blue). Two smaller gaps: the heuristic's `/control/i` regex doesn't match the accented "Contrôle" spelling despite it being confirmed the identical icon, and no rule existed for `WAIT_` at all. All four were corrected in both `LiveTranslationView.jsx` (right panel) and `CommandCenter.jsx` (Studio, under an explicit narrow lock exception) the same day — see progress.md's matching entries for the fixes and their own live-verification.

**VL 17 (State transitions), live against the same real workflow — 13 of 130 live items carry icon data, forming 7 distinct icons, richer variety than VL 8 within a smaller sample:** a red X (trash-bound transitions, byte-identical to VL 8's Trash icon), a plain green arrow, a gold/orange arrow (shared across 3 differently-named "send to another doc type" transitions — icons are reused across multiple transitions, not unique per item), a blue stacked-documents icon (data-splitting transitions), a blue circular-refresh icon (Process Fusion send transitions), and two *mirrored* red arrows (one right-pointing, one left-pointing) both attached to transitions literally named identically ("Mettre montant en négatif") — direction, not just name, distinguishes the icon assignment.

**The "yellow-square correlates with VBScript" hypothesis is refuted, not confirmed.** All 10 real `TriggerAllowedByVBScript`-guarded transitions in the primary "Conformity" workflow have zero icon data — not a yellow square, not any icon. The closest thing to "yellow" found (the gold/orange arrow) belongs to 3 transitions that are all `vbGuard=False`.

**"Export Values..." (the Admin grid's own export feature) has no COM equivalent** — confirmed via a full reflection sweep of every `*ValueList*` interface for any Export/Import-named method, zero found. Since the feature is generic across ordinary customer value lists with no icon concept at all, it's almost certainly a text/column export — inferred, not independently verified like everything else here.

Live-verification method for all of the above: static reflection first (confirm real signatures before any live call, the project's own standing discipline), then a live probe against Conformity_CP1 saving each retrieved PNG to a local scratch folder and visually decoding it — not just measuring byte length, which would have missed that content genuinely differs per state despite `.Icon`'s raw byte length being suspiciously constant (17542 bytes) across every populated item (a fixed-size bitmap container, pixel data varies, length doesn't).

## 40. Real Mermaid rendering and M-Files Admin's exact saved LayoutData are mutually exclusive — a hard architectural constraint, not a preference (2026-09-09)

Surfaced mid-implementation while rewriting `LiveTranslationView.jsx`'s M-Files Diagram panel to use genuine Mermaid.js instead of its own hand-rolled dagre-position + bezier/lane edge router (see progress.md's matching entry for the full rewrite). Mermaid.js always computes its own node layout internally on render — there is no public API to pin arbitrary pre-computed (x,y) coordinates per node. This panel's existing "default" mode does exactly that when a workflow has real M-Files Admin `LayoutData` (`layoutFromRealData`), and that capability was independently proven exact on 2026-09-08 (a coordinate-delta check across 1,081 state pairs came back at exactly 1.0000 ratio against real M-Files units, not a dagre approximation).

**Resolved with the operator, not decided unilaterally:** the exact-position custom renderer stays, permanently, for the one case it exists to serve — `layoutMode === 'default'` with real `LayoutData` present. Real Mermaid rendering now runs for every other case (Auto-Layout, Wide Layout, or any workflow with no real saved layout at all). The two rendering paths are not merging; they solve genuinely incompatible requirements (exact real positions vs. Mermaid's own superior, but self-computed, routing).
