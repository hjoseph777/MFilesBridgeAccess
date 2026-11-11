# PRD: M-Files Workflow Bridge

| | |
|---|---|
| Version | 1.8 (replaces 1.7) |
| Date | 2026-11-11 |
| Status | Source of truth, confirmed by Harry |
| Owner | Harry Joseph |
| Active repo | `C:\Users\Owner\Xerox\MFilesBridgeAccess` |
| Archive (frozen) | `C:\Users\Owner\Xerox\ProvisioningAI` |
| Readers | Harry, and the VS Code AI that carries out the steps |

**How to use this document.** Sections 1 to 10 say what is being built and the rules. Section 11 is the phase plan, with numbered steps and acceptance tests. Sections 12 and 13 tell the VS Code AI how to work. Section 4 is the register of established facts and decisions: read it before starting any step. Do not rediscover a fact or reopen a decision listed there.

**Status tracking.** This document does not track progress. Progress, open items, and investigation history go in `docs/PROGRESS.md`. When an item is resolved, it is removed from the open list there. This document changes only when a requirement or a decision changes.

---

## 1. Purpose

Build a bridge that lets AI customize existing AP vaults in M-Files, safely. Almost every project starts from a restored copy of a past vault, so the main flow is:

```
inspect the vault -> compare with the request -> propose a scoped plan
-> approve -> apply supported changes -> read back -> test
```

The bridge reads a vault's workflows, metadata, metadata card, and add-in configuration, so that AI can explain them, find errors, and propose changes. It writes only what it explicitly supports, and reports everything else as needing scoping.

Creating a workflow from a prompt or a pasted PRD, visible on the M-Files Admin canvas, is the demonstration and a fallback. The demonstration covers the M-Files certification solution and similar basic workflows (Phase D). Designing and building full, complex workflows from a prompt is a later expansion (Phase 5).

## 2. Goals and non-goals

### 2.1 Goals

| # | Goal |
|---|---|
| G1 | **Design by prompt.** A prompt or pasted PRD becomes a complete workflow in M-Files: states, transitions, conditions, actions, aliases, properties, value lists, object types, classes, and the class-to-workflow association. Objects that already exist are reused. Missing ones are created. |
| G2 | **Read any workflow.** Export an existing vault's workflows, with all logic layers and dependencies, into one blueprint. |
| G3 | **Troubleshoot.** Detect errors in an existing or proposed workflow, and simulate the route a sample invoice takes. |
| G4 | **Streamline.** Let AI propose changes to an existing workflow. Show the changes as a plan. Apply them only after approval. |
| G5 | **Stay safe.** Every write is previewed, approved, logged, and reversible. |
| G6 | **One core, five interfaces.** The same core serves an MCP server, a Claude plugin, the UIX canvas, a React app, and a VAF add-in, built in that order. |
| G7 | **Paste to canvas.** Pasting a prompt or PRD into a Claude chat connected to the bridge produces the workflow on the Admin canvas, after a plan the person approves. Proven by a live demonstration (Phase D). |
| G8 | **Reason with the card and the add-ins.** AI can read, map, explain, and recommend on a vault's metadata card and add-ins, and customize their settings to meet a requirement, reusing what the vault already has. It does not change the add-ins themselves. Reading is built early and writing last (Phase 9, parts A and B). |
| G9 | **Customize existing vaults.** The primary goal. On a restored copy of a past vault: inspect, compare with the request, plan, approve, apply, read back, and test. Goals G2 to G5 and G8 serve this one. G1 and G7 are the demonstration and a later expansion. |

### 2.2 Non-goals

- Installing or licensing add-ins. Harry installs them. The bridge checks that they are present and refers to them. Changing an add-in's configuration is allowed only in Phase 9 part B, on `test`, by plan and approval.
- Reading or decompiling add-in code. The bridge records where and why an add-in is used, not how it works inside.
- Changing or improving the add-ins themselves (their code or design). The AI uses the add-ins a vault already has and customizes their settings.
- The SQL database behind the vault. It is treated as a black box. The calls the workflow makes to it are recorded.
- Intake, OCR, and extraction (CP1 Fusion, IrisXtract), the transfer between vaults, and posting to the ERP.
- Copying a vault unchanged. Restoring a backup, or M-Files' own structure export and import, already does that. The native export is an optional input to the blueprint, not a copy mechanism the bridge replaces.
- M-Files Aino. It works on document content and metadata, not on vault configuration.
- Property Calculator. It is installed on Conformity but switched off and unused.
- Writing to any production or client vault.

### 2.3 Scope boundary

The bridge provisions and changes vault configuration. It is not end-to-end AP automation: intake, OCR, add-in behaviour, and ERP posting stay outside it.

"Complete workflow" in G1 and FR-11 means the supported AP profile: the fields in section 8 that the reference vaults actually use. Conformity sets the first profile (Appendix A), then Approbation (Phase 4), then Acme (step 4.7). Anything outside the profile is refused with `E_UNSUPPORTED`. The describe command is the authority on what is supported at any moment.

### 2.4 Four levels of capability

| Level | What AI does | Where it is built |
|---|---|---|
| 1. Understand | Reads and explains the whole vault: workflows, metadata, access, metadata card, add-ins, and how they depend on each other | Phase 1 and Phase 9 part A |
| 2. Analyze | Dependencies, where-used, impact ("what breaks"), enforcement trace, and differences between vaults | Phase 1 (steps 1.9, 1.10) and Phase 9 part A |
| 3. Recommend | For a requirement, gives a resolution path: the ways to meet it, the one recommended, the reason, and the evidence | Phase 6 (step 6.5) and Phase 9 part A |
| 4. Customize | Reconfigures and extends what the vault already has, through a plan a person approves: workflows, metadata card, add-in settings, mappings, validation rules | Phase 6 for workflows; Phase 9 part B for the card and add-in settings |

Each level is useful without the next. Levels 1 and 2 deliver value before the bridge can write anything.

Not in scope at any level: rewriting add-in source code, designing replacement add-ins, or acting as a software development environment.

---

## 3. Background

Every AP deployment follows the same pipeline:

```
Invoice intake
      |
      v
OCR and extraction (CP1 Fusion or IrisXtract)
      |
      v
Conformity vault      one workflow; the pre-flight check
      |               on the invoice; same in every deployment
      v
Approbation vault     at least three workflows; the AP rules
      |               and approvals; differs per customer
      v
Replicator vault  ->  customer's ERP
```

Conformity is the base case. It does not change between deployments, so a bridge that can export and rebuild Conformity covers most of what any deployment needs. Approbation adds two things: several workflows in one vault, and rules that vary per customer.

### 3.1 The seven layers of a vault

A vault is more than its workflows. This is the scope the bridge works against, and the phase that covers each layer.

| # | Layer | Contents | Phase |
|---|---|---|---|
| 1 | Structure | Object types, classes, properties, value lists | 2 |
| 2 | Workflows | States, transitions, conditions, actions, aliases | 1, 2 |
| 3 | Access | Permissions, named ACLs, users, groups | 2 (step 2.10) |
| 4 | Presentation | Layout, icons, metadata card, views, workspace tabs | D and 7 (layout, icons); 9A (read card), 9B (write card) |
| 5 | Configuration | Add-in configuration, parameters, secrets | 9A (read), 9B (write) |
| 6 | Code | Vault scripts, where add-ins are used (not add-in code) | 1, 2 (step 2.7) |
| 7 | Outside | SQL database, ERP, OCR, intake | Out of scope |

---

## 4. Established facts and decisions

Each fact below was confirmed by a test, a live read-only query, or Harry. The source is given. If a step seems to contradict one of these, stop and report it. Do not re-investigate.

### 4.1 The write path

| # | Fact | Source |
|---|---|---|
| F1 | A workflow written through the M-Files COM admin API appears on the Admin canvas and behaves like a hand-drawn one. Moving boxes, saving, and reopening all work normally. | Tests on `test`, 2026-11-10 |
| F2 | The canvas is a view of stored data. Positions live in the workflow's `LayoutData`, a JSON string (version "1.8") with `stateLayout` (state GUID, x, y) and `transitionLayout`. | Readback tests |
| F3 | Admin redraws transition paths when the diagram is saved. `transitionLayout` is empty until the first save in Admin. | Workflow 110 readback |
| F4 | `xposition` and `yposition` in `LayoutData` are the canvas pan offset, not state positions. They change when someone pans the view. Exclude them from any comparison. | Workflow 110, fingerprint change |
| F5 | Solid lines are manual transitions. Dashed lines are automatic ones. | Observed in Admin; confirmed by Harry |
| F6 | Admin's Save keeps canvas edits. Discard reverts unsaved edits. | Harry's test |
| F7 | REST is not used for admin writes. The COM API is the route for vault structure. | Project notes |

### 4.2 The bridge today

| # | Fact | Source |
|---|---|---|
| F8 | `scripts/create-workflow-from-spec.ps1` validates a spec, prints a dry-run plan, and creates the workflow with `-Apply`. Dry run is the default. | Repo, tests |
| F9 | It writes: workflow shell; state name and description; transition name, description, from, and to; trigger mode 0 (manual); mode 4 with a property condition; mode 4 with a days-to condition; modes 6 and 7 (assignment completed or rejected); property definitions (text, integer, floating, date); state positions. | Coverage report |
| F10 | It does not write: state preconditions or postconditions, any state action, aliases, user descriptions, the technical flag, permissions, electronic signatures, evaluation order, script-gated transitions, value lists, object types, classes, class-to-workflow links, users, or groups. | Coverage report |
| F11 | It refuses an automatic transition that has no condition. | Script, by design |
| F12 | Create, rollback of a workflow, and rollback of a property all work, with a name check before each delete, and each writes an audit folder under `rollback/`. | Round trips, workflows 111 and 112 |
| F13 | Exit codes: 0 on success, including dry runs. 1 on any failure, including an invalid spec or a duplicate name. | Tests |
| F14 | All `.ps1` files are pure ASCII with no BOM. `scripts/check-ascii.ps1` enforces this and is the pre-commit hook. Windows PowerShell 5.1 misreads BOM-less UTF-8. | Encoding report |
| F15 | The repo has no reader script yet. Readbacks so far used inline read-only queries. | Verification report |
| F16 | Nothing in `MFilesBridgeAccess` has been committed. | Harry |
| F17 | M-Files allows deleting a property that an automatic transition condition still uses. It leaves a dangling reference and gives no error. Roll back the workflow first, then the property. | Property-first test |

### 4.3 The `test` vault and the environment

| # | Fact | Source |
|---|---|---|
| F18 | `test` is the only vault the bridge may write to. `docs/ARCHITECTURE.md` names it as the permitted target. | Harry; architecture doc |
| F19 | Workflow 110 "Demotest" exists: 7 states, 9 transitions, two automatic transitions on Contract Amount (property 1027), below 5,000 and at or above 5,000. | Readback |
| F20 | No bridge-built workflow on `test` (workflow 110 and later) is attached to a class. Classes 34 and 35 are linked, as forced, to the Acme workflows 108 and 107, which were on `test` before the bridge work. A document can only enter a workflow through a class that uses it, or by being placed in it by hand. | Admin screenshot; Harry; leftover check (step 0.1), 2026-11-11 |
| F21 | Demotest has no entry transition from "(no state)". | Admin screenshot |
| F22 | M-Files version 26.10.16562.7. `Interop.MFilesAPI` 7.0.0.0. | Reflection check |

### 4.4 The Conformity vault (CONFORMITY_3.05, workflow 101)

| # | Fact | Source |
|---|---|---|
| F23 | The vault has one workflow, with 45 states and 70 transitions. | Live read, matches the VaultDNA repull |
| F24 | All 45 states have aliases, for example `WFS.Conformity.*`. The Conformity vault application finds states by alias. | Live read |
| F25 | Usage counts are in Appendix A. The largest items the bridge cannot write are aliases (45 states), set-properties actions (19 states), automatic transitions with no criteria (19), script-gated transitions (5), and preconditions (4 states). | Live read |
| F26 | Not used anywhere in the workflow: notifications, PDF conversion, set-permissions actions, postconditions, electronic signatures, separate assignments, transition aliases. | Live read |
| F27 | Add-ins attributed to the workflow's states: ConformityVaultApplication, Vault Toolbox, SQL Query. | VaultDNA |
| F28 | The hand-off to Approbation is the Vault Toolbox "Move to Approval" action. | Earlier live investigation |
| F29 | Property Calculator is installed but switched off, and nothing in the workflow refers to it. | Live read, 2026-11-10 |
| F30 | Its business purpose is the pre-flight check on incoming invoices: vendor checks, duplicate detection, credit checks, and PO matching. | Harry |
| F31 | The Conformity vaults (CP1, V3.03, V3.05) are separate builds with different add-in sets. | Earlier investigation |

### 4.5 Existing assets to reuse

| # | Fact | Source |
|---|---|---|
| F32 | Working COM write calls for preconditions, classes with a workflow link, value lists, users and groups, ACLs, permissions, and assignment actions exist in `ProvisioningAI/scripts/build-acme-solution.ps1`. Line numbers are in Appendix B. They were checked by reflection against the 26.10 interop. | Locate report |
| F33 | That script is unsafe to run. Every write after line 136 runs without `-Apply`, and it has no rollback. Read it; never run it. | Locate report |
| F34 | Read code for classes, value lists, conditions, ACLs, and actions exists in `VaultHandle.cs` and `pull-from-vault.ps1` in ProvisioningAI. | Locate report |
| F35 | VaultDNA already holds a full capture of Conformity's logic. Use it as a cross-check for the export. | Earlier work |
| F36 | The Mermaid translator in ProvisioningAI produces a plan only. It has no apply step. | Scoping report |
| F37 | The UIX canvas in `uix/workflow-canvas/` only displays a spec. It reads nothing from a vault and writes nothing. | Canvas README |

### 4.5a How projects start, and the native tools

| # | Fact | Source |
|---|---|---|
| F38 | Almost every project starts from a restored full backup of a past vault, which is then customized. A project is almost never built from nothing. | Harry |
| F39 | Typical per-customer changes: approval layers and approvers, amount thresholds, ERP connection, OCR choice (IDP or CP1 Fusion), data from another vendor through an API, metadata card changes, groups, extra properties. | Harry |
| F40 | The metadata card and the add-in configuration are the most time-consuming part of customization. | Harry |
| F41 | The metadata card editor has a regular tab and an Advanced tab showing the plain JSON. Harry sometimes has AI edit the JSON and pastes it back after making the selections in the regular tab. | Harry; M-Files configurations editor guide |
| F42 | Metadata card configuration works at the user-interface level only. It can hide properties, add required and optional properties, and set defaults, tooltips, and groups. M-Files states it must not be used as a restriction: property permissions and workflow preconditions do that. A rule can be filtered by class, by object type, and by conditions on lookup properties, including Workflow (property 38) and Workflow state (property 39). Only lookup properties work as conditions. A read-only setting for groups is reported in M-Files course material but is not verified. None of this is verified on 26.10. | M-Files user guide (Metadata card configuration); M-Files community; Sana review |
| F43 | M-Files Export Structure exports the selected structure elements; optionally value list contents, view display settings, and workspace tab configurations. Metadata card configurations are exported as they are, so references should use aliases or GUIDs. Imported cards appear only after an Admin restart or Ctrl+F5. The page does not say whether workflows are included, or what the file format is. | M-Files user guide, Export structure |
| F44 | A community report on copying a cloud vault structure: no preview of the package before import, no backup or restore, some properties lost. Advice given: unique aliases on every element. | M-Files community thread |
| F45 | No M-Files MCP server and no workflow-provisioning repository was found. The official VAF samples (Event Tracing, Simple Configuration, Complex Configuration) cover configuration only. | Web search, 2026-11-11 |
| F46 | In the Configurations editor, each add-in has its own configuration with its own Advanced-tab JSON. The metadata card is one of them. | Harry |
| F47 | The supported method is the drill-down, which hides the JSON. Harry sometimes writes or pastes JSON directly, including JSON edited by AI, and checks afterward that it works. | Harry |
| F48 | M-Files course material says the order of states can affect which state is the first one. Not verified through the API. | Sana review, 2026-11-11 |
| F49 | An outside review by Sana (M-Files' AI) found no source for: where card configuration is stored, whether the API reads and writes it, whether Export Structure includes workflows, why some add-in configuration is denied, and the numeric trigger and condition codes. These stay as items to test, not to look up. | Sana review, 2026-11-11 |
| F50 | The public M-Files API reference lists trigger modes 0 none, 1 relative time, 4 criteria fulfilled, 5 allowed by script, 6 assignment complete, 7 assignment rejected; and condition types 1 to 6 as in Appendix C, plus 7 to 12 and 15 to 17. Type 14 is not on that list. The reference is for API version 23.11. | developer.m-files.com, COM API reference |
| F51 | Hypothesis, not tested: the VAF library class `VaultConfigurationDomainOperations` can read the metadata card configuration and each registered add-in configuration as JSON (`GetMetadataCardConfigurationDomain`, `GetRegisteredConfigurationDomains`, `LoadConfiguration`). An M-Files respondent cautions that other applications do not expect their configuration to be read or edited this way. No write route was shown. | M-Files community thread; Sana review |
| F52 | Named Value Storage types carry rights: `MFSystemAdminConfiguration` is admin-readable and writable by system administrators only; `MFAdminConfiguration` is admin read and write. Saving card configuration has been reported to need full control of the vault. | developer.m-files.com; M-Files community |
| F53 | Harry reports that the Acme certification workflows on `test` were built by prompting the AI, partly through the legacy script `build-acme-solution.ps1`. Other Acme objects, such as classes 34 and 35 and their forced workflow links, were on `test` from earlier certification work. How much of the solution the prompt run built is therefore not established. Phase D and step 4.7 settle it on a clean vault. | Harry; leftover check (step 0.1), 2026-11-11 |

### 4.6 M-Files rules already learned

These are in Appendix C. They are facts, not suggestions.

### 4.7 Decisions

Made by Harry. Do not reopen them in a step report. Raise a concern separately if one of them blocks a step.

| # | Decision |
|---|---|
| D1 | This PRD is the source of truth for the project. |
| D2 | The blueprint is the single format. The AI writes blueprints, and only the bridge writes to M-Files. |
| D3 | Conformity is the reference case and the only export target until Phase 3 passes. |
| D4 | The bridge writes only to `test`. |
| D5 | Harry installs all required add-ins. They will be installed on `test` before Phase 3. |
| D6 | Property Calculator is out of scope. |
| D7 | Scripts are stored as separate files beside the blueprint, never inline. Secrets inside them are replaced by named placeholders. |
| D8 | Real secret values live only in a local file that is never committed. |
| D9 | The blueprint has a formal schema file, and everything is validated against it. |
| D10 | Every command returns a machine-readable result as well as text, with fixed error codes. |
| D11 | The bridge is a set of separate commands, one per job, not one growing script. |
| D12 | Code and customer data are kept apart. Customer blueprints never go in the tool repo. |
| D13 | Workflow diagrams use M-Files' own icons. |
| D14 | Interfaces are built in this order: MCP server, Claude plugin, UIX canvas, React app, VAF add-in. |
| D15 | The core stays in PowerShell on the COM API until Phase 3 passes. A port to C# is decided at the start of Phase 8. |
| D16 | ProvisioningAI is a frozen archive. It is kept, not deleted, and never changed. |
| D17 | Nothing is committed until Harry says so. |
| D18 | Rollback order is workflow first, then property. |
| D19 | User and permission testing comes after the structure and logic work. Admin is used for builds and for testing that transitions fire. |
| D20 | The SQL database that Conformity calls will be reachable from `test` for Phase 3. |
| D21 | CONFORMITY_3.05 is the single reference version of Conformity. |
| D22 | The first visible proof is the paste-to-canvas demonstration (Phase D), built on `test` with only the capabilities the describe command lists. It starts once steps 2.1 to 2.3 pass and runs alongside the rest of Phase 2. |
| D23 | Writing metadata card and add-in configuration is the last phase (Phase 9, part B). Reading them (part A) comes early (decision D31). The read-only add-in usage map (FR-5) stays in Phase 1. |
| D24 | A project starts from a restored backup. Native structure export is an optional input only. Change in place is first-class: Phase 6 steps 6.5 to 6.7 follow the Phase 3 gate directly, ahead of Phases 4 and 5. |
| D25 | Add-in and card profiles are inferred from the configuration JSON and where it is used. Harry corrects the draft. There is no interview unless a gap remains. |
| D26 | Harry does not call the project a success until the Acme solution is replicated from a blueprint on a clean vault that Harry names (step 4.7). |
| D27 | Card and add-in changes are made in the drill-down vocabulary: the AI picks recorded choices and the bridge generates the JSON (drill-down mode). Writing or pasting JSON directly is allowed (paste mode), but only after the checks in FR-41. The AI never hand-writes JSON that skips those checks. A rule flagged as unrecognised is pasted only after Harry confirms it by name, and the confirmation is recorded in the audit folder. Never in an unattended run. |
| D28 | Regular-user and approver testing is a required step (3.7a), run after the structure and logic pass, as decision D19 sets. |
| D29 | The demonstration supports a fixed profile, listed in Phase D. Anything outside it is declined in the session. |
| D30 | The product is AI-assisted customization of existing AP vaults (goal G9). Creating workflows from a prompt is the demonstration and a fallback. Full, complex design by prompt (Phase 5) is a later expansion. The Conformity rebuild and the Acme replication are proofs that the bridge writes correctly. |
| D31 | Phase 9 is split. Part A is read-only (capture, profiles, checks, comparison) and follows Phase 1. Part B is writing, and stays last, after the route, round trip, diff, approval, and rollback are proven for each configuration type. |
| D32 | The demonstration content is the M-Files certification solution (Acme) requirements and similar basic workflows, built through prompting within the demo profile. |
| D33 | The add-ins themselves are not changed or improved. AI understands them, uses the ones a vault already has, and customizes them to meet a requirement. Customize means reconfigure and extend existing components: change a setting, turn on a feature of an installed add-in that is not yet used, and combine it with a workflow condition and a card rule. No new add-in is created. |
| D34 | Reuse first. Before proposing anything new, AI checks what the vault already has, including installed add-ins. Recommendations prefer, in order: what the vault already has, native M-Files features, new components. Each is labelled as a recommendation and gives its evidence. |
| D35 | The AI understands the intent. The bridge knows each configuration format and makes the change. The AI does not need to know every add-in's JSON format. |

---

## 5. Definitions

| Term | Meaning |
|---|---|
| Vault | An M-Files repository. A vault can hold one workflow or several. |
| Blueprint | One JSON file that describes a vault's workflows and everything they depend on. It is the single format every part of the system reads and writes. |
| Bridge | The code that turns a blueprint into M-Files objects, safely. Also called the smart connector. |
| Command | One job the bridge does, with defined inputs and outputs: export, compare, trace, preflight, plan, apply, rollback, describe, check, simulate. |
| Export | Reading a vault and saving it as a blueprint. Read-only. |
| Preflight | Comparing a blueprint with a target vault to see what exists, what differs, and what is missing. Read-only. |
| Plan | The list of what the bridge would reuse, create, change, or refuse. Shown before any write. |
| Apply | Carrying out an approved plan. |
| Readback | Reading the result from the vault and comparing it with the blueprint. |
| Rollback | Removing or restoring what an apply changed. |
| Capability | One kind of thing the bridge can write, for example "state aliases". |
| Logic layers | The parts of a workflow that carry business rules: conditions, actions, scripts, and aliases used by add-ins. |
| Placeholder | A named marker such as `{{SQL_CONNECTION}}` that stands in for a secret. |

---

## 6. Design principles

1. **The blueprint is the centre.** The AI writes blueprints. The bridge writes to M-Files. The AI never calls M-Files directly.
2. **Vault-level from the start.** A blueprint describes a vault: shared metadata once, then a list of workflows. Conformity has one entry in that list. Approbation has at least three.
3. **Reuse or create.** For every object, look it up by name or alias. Reuse it if it exists and matches. Create it if it is missing. Report it if it exists but differs. Never rely on IDs, because IDs differ between vaults.
4. **Nothing silent.** Every item in a blueprint is either written and read back, or refused with a named reason. Nothing is skipped without a message.
5. **Plan, approve, apply.** No write happens without a plan that a person has seen.
6. **Every write is logged and reversible.**
7. **Facts over memory.** Every API member is checked by reflection against the installed interop before use.
8. **One source for the capability list.** The bridge itself reports what it can write. Prompts and documents take that list from the bridge. Nobody writes it by hand.
9. **Built for the interfaces from day one.** Each job is its own command, each command returns a machine-readable result, and the blueprint is checked against one schema. The plugin and the React app then need no M-Files logic of their own.
10. **Small blueprints.** Scripts and other large text live in separate files, so the blueprint stays small enough for an AI to read whole.
11. **Guidance is not enforcement.** The metadata card guides the user. Preconditions, permissions, and forced workflows enforce the process. Every requirement is labelled as guidance or as a rule, and a rule is never implemented in the card alone.

---

## 7. Architecture

```
  Prompt or pasted PRD        Existing vault
          |                         |
          v                         v
   AI (master prompt)         export (read-only)
          |                         |
          +----------+--------------+
                     v
       BLUEPRINT  (one folder per vault:
       blueprint.json + script files)
                     |
     +---------------+----------------+
     |               |                |
     v               v                v
   check          simulate       presentation
  (errors)        (routes)       (layout, icons)
                     |
                     v
              BRIDGE COMMANDS
      preflight -> plan -> (approve)
      -> apply -> readback -> audit
      rollback        describe
                     |
                     v
             M-Files (COM admin API)
        shown on the Admin canvas and in the client
```

### 7.1 Commands

Each command is its own script in `scripts/`, with shared code in `scripts/lib/`. Each one takes named inputs, returns the result format in Appendix E, and sets an exit code.

| Command | Script | Writes to a vault |
|---|---|---|
| export | `bridge-export.ps1` | No |
| preflight | `bridge-preflight.ps1` | No |
| plan | `bridge-plan.ps1` | No |
| apply | `bridge-apply.ps1` | Yes |
| rollback | `bridge-rollback.ps1` | Yes |
| describe | `bridge-describe.ps1` | No |
| check | `bridge-check.ps1` | No |
| simulate | `bridge-simulate.ps1` | No |
| compare | `bridge-compare.ps1` | No |
| trace | `bridge-trace.ps1` | No |

`create-workflow-from-spec.ps1` stays in place and unchanged in behaviour until step 2.1 replaces it. The first MCP server arrives in Phase D as a thin layer over these commands.

Each command becomes one tool in the MCP server, and one action in the plugin and the React app.

### 7.2 Repo layout

```
MFilesBridgeAccess/
  scripts/            commands, lib/, check-ascii.ps1
  schema/             blueprint-1.0.schema.json
  blueprints/
    conformity-3.05/
      blueprint.json
      scripts/        one file per vault script
  rollback/           audit folders
  local/              never committed: secrets.json
  docs/               PRD.md, ARCHITECTURE.md, BLUEPRINT.md,
                      PROGRESS.md, reference/
  uix/workflow-canvas/
```

Customer blueprints are stored outside this repo (decision D12).

### 7.3 Implementation language

PowerShell on the COM API, as today, until Phase 3 passes. The decision to port the core to C# is taken at the start of Phase 8. The blueprint, the schema, the commands, and the result format do not change when the core is ported.

---

## 8. The blueprint

The final format is set in Phase 1, from what the Conformity export needs. This outline fixes the shape.

```json
{
  "blueprintVersion": "1.0",
  "source": { "vault": "", "exportedAt": "", "mfilesVersion": "" },
  "addins": [
    { "name": "", "version": "", "enabled": true,
      "usedAt": [ { "where": "", "runsWhen": "", "touches": [],
                    "purpose": "", "basis": "stated|inferred" } ],
      "profile": { "whatItDoes": "", "inputs": [], "outputs": [],
                   "calledBy": [], "callsTo": [], "dependsOn": [],
                   "ifChanged": "", "customizationPoints": [],
                   "alternatives": [], "whenToUse": "",
                   "basis": "stated|inferred" },
      "configFile": "" }
  ],
  "valueLists":  [ { "key": "", "name": "", "aliases": [], "items": [] } ],
  "objectTypes": [ { "key": "", "name": "", "aliases": [] } ],
  "properties":  [ { "key": "", "name": "", "aliases": [],
                     "dataType": "", "valueList": "" } ],
  "classes": [
    { "key": "", "name": "", "aliases": [], "objectType": "",
      "properties": [], "workflow": "",
      "workflowMode": "none|default|forced" }
  ],
  "usersAndGroups": [ { "group": "", "members": [] } ],
  "metadataCards": [
    { "key": "", "appliesTo": { "class": "", "objectType": "" },
      "rules": [ { "filter": {}, "behavior": {} } ],
      "sourceFile": "" }
  ],
  "workflows": [
    { "key": "", "name": "", "aliases": [], "description": "",
      "states": [
        { "key": "", "name": "", "aliases": [], "description": "",
          "userDescription": "", "technical": false, "icon": "",
          "position": { "x": 0, "y": 0 },
          "preconditions": [], "postconditions": [],
          "actions": [], "permissions": [] }
      ],
      "transitions": [
        { "key": "", "name": "", "from": "", "to": "",
          "description": "",
          "trigger": { "mode": "", "criteria": [], "daysTo": null,
                       "script": { "file": "", "sha256": "" } },
          "evaluationOrder": null, "permissions": [] }
      ]
    }
  ],
  "parameters":   [ { "name": "", "value": "", "usedBy": [] } ],
  "placeholders": [ { "name": "", "usedBy": [] } ]
}
```

Rules:

1. **Schema.** `schema/blueprint-1.0.schema.json` defines the format. Every command validates a blueprint against it before doing anything else. The AI's output is validated against the same file.
2. **Version.** `blueprintVersion` is checked first. A command refuses a blueprint with a newer major version than it knows.
3. **Keys.** Every workflow, state, transition, property, value list, class, and object type has a `key` that is unique within its parent and does not change when the display name changes. References inside the blueprint use keys. `from` and `to` on a transition are state keys.
4. **Names and aliases.** Objects are matched in a vault by alias first, then by name. Source IDs may be kept in a comment field for tracing only.
5. **Workflows.** `workflows` is always a list, even with one workflow.
6. **Scripts.** A script is stored as its own file in the blueprint folder's `scripts/` subfolder. The blueprint holds the file name and a SHA-256 checksum. A command refuses a blueprint whose script file is missing or does not match its checksum.
7. **Secrets.** Every blueprint and script file is scanned for passwords, keys, tokens, and connection strings before it is saved. A match is replaced with a named placeholder, listed under `placeholders`, and reported by name only. The export command saves the real value to `local/secrets.json` and nowhere else.
8. **Placeholder values.** At apply time, values come from `local/secrets.json`, which is never committed. Apply refuses to start if any placeholder has no value.
9. **Parameters.** `parameters` holds the values that change per customer, such as an approval threshold. Phase 4 defines them. Parameters are not secrets.
10. **Stable output.** The same vault exported twice produces the same blueprint and the same script files, apart from the export time. Lists are written in a fixed order.
11. **Card and add-in fields.** `profile`, `configFile`, and `metadataCards` are defined in Phase 9 part A, and the export fills them from then on. Apply refuses them with `E_UNSUPPORTED` until part B (principle 4).
12. **Card source.** A card is stored as structured fields plus the source JSON file. The structured fields are generated from and back to that JSON by the reader and generator (FR-36), using the recorded choices in `schema/choices/`. The same applies to each add-in's configuration.

---

## 9. Functional requirements

### 9.1 Export (G2)

| ID | Requirement |
|---|---|
| FR-1 | Export all workflows in a vault, or one named workflow, to a blueprint folder. Read-only. |
| FR-2 | Capture every state and transition field listed in section 8, including full action definitions, condition definitions, script text, aliases, evaluation order, and icons. |
| FR-3 | Capture the dependencies: every property, value list, object type, class, user, and group the workflows refer to. |
| FR-4 | Capture which classes use each workflow, and whether the workflow is default or forced. |
| FR-5 | Build the add-in usage map: which add-ins are installed, where each is used, when it runs, what it touches, and its purpose marked "stated" or "inferred". Do not read add-in code. |
| FR-6 | Mark anything unreadable as "Unknown" with the reason. |

### 9.2 Preflight and plan (G5)

| ID | Requirement |
|---|---|
| FR-7 | Compare a blueprint with a target vault and report each item as: exists and matches, exists but differs, or missing. Include add-ins: each one in the usage map must be installed and enabled. |
| FR-8 | Produce a plan listing each item as reuse, create, change, or refuse, with the reason for each refusal. |
| FR-9 | The describe command reports the bridge's own capability list and the schema version, in a form a prompt can include. |
| FR-42 | A plan carries an id, a checksum of the blueprint, the target vault, and a fingerprint of the vault objects it touches. Apply accepts only an approved plan id. It refuses with `E_PLAN_STALE` if the blueprint, the target vault, or the fingerprint has changed since the plan was made. A fresh plan is then required. |
| FR-44 | The compare command takes two blueprints, for example a baseline vault and a customer vault, and reports what was added, removed, or changed, matched by alias and key. It covers every layer the export captures, and lists Unknown items separately. Read-only. |

### 9.3 Build (G1)

| ID | Requirement |
|---|---|
| FR-10 | Apply a plan in dependency order: value lists, object types, properties, workflows, then classes with their properties and workflow link, then permissions. |
| FR-11 | Write every field in section 8 that Conformity or an AP workflow uses. Appendix A sets the priority. |
| FR-12 | Read back after every apply and report any difference from the blueprint. |
| FR-13 | Write an audit folder for every run that changes a vault, including rollbacks. |
| FR-14 | Roll back what a run created, in reverse dependency order. Refuse to delete anything that other objects still depend on, or that the bridge did not create. |
| FR-15 | Stop at the first failure, record exactly what was created, and wait for a decision. |
| FR-43 | For a change to an existing object, the audit folder holds the value before the change, so a run that stops partway can be restored, not only rolled back. |

### 9.4 Design by prompt (G1)

| ID | Requirement |
|---|---|
| FR-16 | A master prompt turns a prompt or pasted requirements into a valid blueprint. |
| FR-17 | The AI starts from a template blueprint where one fits (Conformity, later Approbation) and changes only what the request needs. |
| FR-18 | The AI labels each element as Confirmed, Assumption, Recommendation, or Open question, and asks when a material fact is missing. |
| FR-19 | The AI may only use capabilities the describe command reports. A request beyond them is declined with the reason. |
| FR-20 | Together with the blueprint, the AI produces a readable diagram of the workflow for review. |

### 9.5 Troubleshoot and streamline (G3, G4)

| ID | Requirement |
|---|---|
| FR-21 | The check command runs a fixed list of checks on a blueprint and reports each finding with its location. Minimum checks: unreachable state; state with no way out that is not an end state; automatic transitions from one state whose criteria overlap; a value range no criterion covers; automatic transition with no criteria; state with no alias where the vault's add-ins rely on aliases; "required" check that allows empty values; reference to a property, value list, class, or add-in that does not exist; property never used; no entry transition; evaluation-order ties; leftovers from the source vault after a clone (names, unused properties or classes, add-in settings pointing at another server). |
| FR-22 | The simulate command takes sample metadata values and walks the blueprint, showing the route. Where a script or add-in decides the outcome, it asks for the outcome or marks it unknown. It never touches a vault. |
| FR-23 | AI can propose changes to an exported blueprint. The plan command shows the difference from the live workflow. |
| FR-24 | The bridge can apply approved changes to an existing workflow, not only create new ones. It exports the workflow first, and that export is the restore point. |
| FR-45 | The trace command answers "where is this used" and "what breaks if this changes" for any property, class, value list, state, alias, or add-in. It lists every workflow, state, transition, condition, action, script, card rule, and add-in setting that refers to it. It works on the blueprint with plain code. Unknown areas are listed as not searched. |
| FR-46 | Enforcement trace. For a requirement such as "Vendor Number is mandatory", the trace command shows where it is enforced today (workflow precondition, permission, metadata card, script, add-in) and where it is not, for example for objects that arrive through an API and never see the card. |
| FR-47 | Resolution path. When more than one approach meets a requirement, the AI lists the options, recommends one in the order set by decision D34, and gives the reason and the evidence from the vault or the blueprint library. A recommendation is never presented as a finding. |
| FR-48 | Before proposing a new component, the AI lists the existing vault components that could meet the requirement, including installed add-ins, their customization points, and features that are installed but not yet used. |

### 9.6 Presentation

| ID | Requirement |
|---|---|
| FR-25 | Apply layout rules when positions are not given: main path left to right, even spacing, rejection and exception states on a separate row, as few crossing lines as possible. |
| FR-26 | Set state icons from M-Files' own icon set, by a consistent rule per state type. |
| FR-27 | The canvas view draws any blueprint, shows automatic conditions on the lines, and can highlight a simulated route. |

### 9.7 Foundations for the interfaces (G6)

| ID | Requirement |
|---|---|
| FR-28 | Every command validates its blueprint against the schema file and stops with a clear error if it fails. |
| FR-29 | Every command returns a result in the format in Appendix E, with `-Json`, and readable text without it. Both carry the same information. |
| FR-30 | Every failure has an error code from the list in Appendix E. The text of a message may change. The code may not. |
| FR-31 | Each command can be run on its own, with no hidden state carried from an earlier command. Everything a command needs is in its inputs and in the files it is pointed at. |
| FR-32 | Scripts are stored as separate files with checksums, and secrets are placeholders, as set out in section 8. |
| FR-33 | No command prompts for input. A command either runs with the inputs given or fails with an error code, so an interface can drive it. |

### 9.8 Paste-to-canvas demonstration (G7)

| ID | Requirement |
|---|---|
| FR-34 | A Claude client that can run a local MCP server, connected to the bridge's MCP server, takes a pasted prompt or PRD and calls describe, plan, and apply. The plan is shown and the person approves it before anything is written. The workflow then appears on the Admin canvas, laid out readably with no manual tidying, and rollback removes it. |

### 9.9 Metadata card and add-ins (G8)

| ID | Requirement |
|---|---|
| FR-35 | Read the metadata card configurations of a vault into the blueprint as structured fields (filter and behavior), with the source JSON kept beside it. |
| FR-36 | A card reader (JSON to fields) and generator (fields to JSON) exist, driven by a dictionary of recorded drill-down choices (each choice and the JSON it produces). The generator refuses a choice that is not in the dictionary. For every sample file, read then generate gives the original after normalising. This is tested offline. |
| FR-37 | For each add-in in the usage map, the AI drafts a profile from its configuration and where it is used: what it does here; its inputs (properties it reads) and outputs (properties it updates); what calls it (workflow, state, transition, script); what it calls outside (SQL, API, ERP, by name only); what it depends on; what breaks if it is altered or removed; its customization points (the settings meant to change per customer); alternatives seen in other vaults; and when to use it. Each line is marked stated or inferred. |
| FR-38 | Capture each add-in's own configuration (its Advanced-tab JSON) into the blueprint. Secrets become placeholders. Anything unreadable is marked Unknown with the reason. |
| FR-39 | The check command covers the card and the add-ins: a card rule that refers to a missing property or class; a card that hides a field a precondition needs; a requirement placed in the card that belongs in a precondition or permission; an add-in setting that refers to a state alias or property that does not exist; an add-in setting that points at a server or database that differs from the target. |
| FR-40 | Apply card and add-in configuration changes on `test` by plan and approval, in drill-down mode or paste mode, with a before and after diff. Changes that reach an outside system (ERP, SQL, API) are never applied unattended. |
| FR-41 | Paste mode check, run before any JSON is pasted: (1) it parses; (2) every rule matches a recorded choice, and any rule that does not is flagged as unrecognised and held until Harry confirms it by name; (3) every property, class, and alias it names exists in the vault; (4) a before and after diff is shown. After the paste and save, the bridge reads the configuration back and reports any difference from what was intended. The look in the M-Files client stays a manual check by Harry. |
---

## 10. Safety and operating rules

These apply to every phase and every run.

1. **Vaults.** The bridge writes only to `test`. Reference vaults such as CONFORMITY_3.05 are read-only. No other vault is a write target until Harry names it. The clean vault for the Acme replication (step 4.7) is named by Harry (Q8).
2. **Writes on `test`.** Creating objects the current step calls for is allowed. Changing or deleting anything the bridge did not create needs Harry's approval first.
3. **Dry run is the default.** A write needs the apply or rollback command, run on purpose.
4. **Legacy scripts.** Never run `build-acme-solution.ps1`, `test-acme-solution.ps1`, or `push-to-vault.ps1`.
5. **ProvisioningAI is frozen.** Read it. Never change it.
6. **Credentials.** Never print, log, or store a password, key, or token. Record login names only. Scan every audit folder and blueprint folder.
7. **Secrets file.** `local/` is listed in `.gitignore` before anything is put in it. Never copy its contents into a report, a blueprint, or an audit folder.
8. **Logins.** Reuse existing server logins. Never create, enable, or change one.
9. **Add-ins.** Harry installs them. Never install, remove, enable, or disable one. Never reconfigure one before Phase 9 part B. In part B, add-in configuration may be written on `test` only, by plan and approval, never unattended. Turning on a feature inside an installed add-in's configuration is a configuration change. It is not the same as enabling the add-in.
10. **Customer data.** No customer blueprint, customer name, or customer rule is stored in this repo.
11. **Git.** No commit, push, or `git add` unless Harry asks.
12. **Encoding.** `.ps1` files stay pure ASCII with no BOM. Run `scripts/check-ascii.ps1` after every edit.
13. **Names, not IDs.** Look everything up by alias or name.
14. **Reflection first.** Check every API member against `Interop.MFilesAPI.dll` before using it.
15. **Stop on surprise.** On any unexpected result, stop, report, and wait.
16. **Documents.** Do not edit this PRD or `docs/ARCHITECTURE.md` unless Harry asks.

---

## 11. Phases

Each phase has an entry condition, numbered steps, deliverables, and an exit gate. A phase is finished only when every acceptance test in its gate passes. Harry approves the move to the next phase.

**Order of work.** 0, 1, then 2 with 9A and D alongside it (9A is read-only and needs only Phase 1; D starts after steps 2.1 to 2.3), 3, then 6 (steps 6.5 to 6.8 first), 4, 7, 8, then 5 (expansion), and 9B last. Phases keep their numbers. The numbers are labels, not the order. The minimum working product is Phases 0 to 2 plus Phase D: export, validate, plan, apply, read back, and roll back one supported workflow on `test`.

### Phase 0: Clear the ground

**Purpose:** close the loose ends that could distort later results, and set up the layout.

| Step | Action |
|---|---|
| 0.1 | Read-only check of `test` for objects a past dry run of `build-acme-solution.ps1` may have created or changed (object types, value lists, classes, named ACLs, groups, Acme workflows). Report matches. Clean nothing. |
| 0.2 | Harry decides what to do with any leftovers found. |
| 0.3 | Harry rotates the two test-user passwords that sit in plain text in the archive (`CLAUDE.md` line 341, `docs/encoding-check-report.md` line 328). |
| 0.4 | Save this PRD as `docs/PRD.md`. Create `docs/PROGRESS.md` with the current open items. |
| 0.5 | Create the folders `schema/`, `blueprints/`, `scripts/lib/`, and `local/`. Add `local/` to `.gitignore`. |
| 0.6 | Harry decides whether to make the first commit of `MFilesBridgeAccess`. |

**Exit gate:** 0.1 reported, 0.2 decided, and 0.5 done. The other steps do not block Phase 1.

### Phase 1: Export and blueprint

**Purpose:** read Conformity completely and fix the blueprint format. Nothing is written to any vault.

**Entry:** read access to CONFORMITY_3.05 and `test`. Step 0.5 done, so `local/` exists and is ignored by git.

| Step | Action |
|---|---|
| 1.1 | Create `scripts/bridge-export.ps1`, read-only, reusing the read patterns in `VaultHandle.cs` and `pull-from-vault.ps1`. It returns its result in the Appendix E format. |
| 1.2 | Export CONFORMITY_3.05 to `blueprints/conformity-3.05/`, covering everything in FR-1 to FR-6. Scripts go in separate files with checksums. Secrets become placeholders. |
| 1.3 | Cross-check the counts against Appendix A and against VaultDNA. Explain every difference. |
| 1.4 | Report how the 19 automatic transitions with no criteria are driven. Give the actual trigger mode of each one. The 365-day value is on all 70 transitions, so it does not explain them. Look for what else moves objects out of those states, such as the Conformity vault application acting on state aliases. |
| 1.5 | Report how a state's icon is stored and which API member holds it. |
| 1.6 | Write `schema/blueprint-1.0.schema.json`, and `docs/BLUEPRINT.md` with one example of every field. Validate the Conformity export against the schema. |
| 1.7 | Create `scripts/bridge-preflight.ps1`. Run it for the Conformity blueprint against `test`. |
| 1.8 | Produce the coverage table: for each kind of content, the count in Conformity and whether the bridge can write it (yes, no, partly). |
| 1.9 | Create `scripts/bridge-compare.ps1` (FR-44). Test it on the Conformity blueprint against itself, and against a copy with planted changes. |
| 1.10 | Create `scripts/bridge-trace.ps1` (FR-45, FR-46) for the layers the export covers so far. Test it on the Conformity blueprint: pick five properties and three state aliases, and compare the where-used lists with a manual check. |

**Deliverables:** the export and preflight commands, the Conformity blueprint folder, the schema file, `docs/BLUEPRINT.md`, the preflight report, the coverage table.

**Exit gate:**

- AT-1.1: the export holds 45 states and 70 transitions, or the difference is explained.
- AT-1.2: two exports in a row are identical apart from the export time.
- AT-1.3: every alias, action, condition, and script in Appendix A's counts is present.
- AT-1.4: the secret scan finds nothing left in the blueprint folder. Every secret found is a placeholder and is reported.
- AT-1.5: the add-in usage map lists each add-in with where, when, and purpose.
- AT-1.6: no vault was written to.
- AT-1.7: the blueprint validates against the schema file.
- AT-1.8: every script file matches the checksum in the blueprint.
- AT-1.9: both commands return results in the Appendix E format.
- AT-1.10: compare reports no difference for a blueprint against itself, and finds every planted change in an edited copy.
- AT-1.11: the trace command's where-used lists for the test items match the manual check.

### Phase 2: Give the bridge the logic layers

**Purpose:** extend the bridge until it can write everything in the Conformity blueprint.

**Entry:** Phase 1 gate passed. The coverage table sets the final order. The order below is the starting plan.

Each step adds one capability and follows the lifecycle in section 12. One capability per run.

| Step | Capability | Why this position |
|---|---|---|
| 2.1 | Split the bridge into the plan, apply, rollback, and describe commands. They read a blueprint, validate it against the schema, and return Appendix E results. Convert the old specs to blueprints, then retire `create-workflow-from-spec.ps1`. Everything it does today must still work. | Everything after depends on it |
| 2.2 | Workflow and state aliases; transition evaluation order | Used by every state; small; no dependencies |
| 2.3 | Value lists and items; property definitions of every data type Conformity uses, including lookups | Conditions and actions need the properties to exist |
| 2.4 | State preconditions and postconditions (property conditions) | Reuses the condition builder the bridge already has |
| 2.5 | Set-properties actions | 19 states |
| 2.6 | Automatic transitions with no criteria | 19 transitions; rule set by the finding in step 1.4 |
| 2.7 | Script-gated transitions, including placeholder values from `local/secrets.json` | 5 transitions; script text reviewed before the first write |
| 2.8 | Remaining state fields: assign to user, delete, user description, technical flag | Low counts |
| 2.9 | Object types, and classes created with their properties and workflow link (none, default, or forced) | Needed before a document can enter the workflow |
| 2.10 | Permissions on states and transitions, named ACLs, and mapping of existing users and groups | Only if step 1.2 shows real restrictions, not defaults |
| 2.11 | State icons | Depends on the finding in step 1.5 |
| 2.12 | Refusal of anything unsupported (principle 4), and a describe command whose list matches what was built | Closes the phase |

**Exit gate:**

- AT-2.1: every capability passed its four lifecycle paths on `test`.
- AT-2.2: the coverage table shows "yes" for every kind of content Conformity uses, or Harry has accepted the exception in writing.
- AT-2.3: a blueprint containing an unsupported item is refused with a named reason, an error code, and exit code 1.
- AT-2.4: the earlier tests still pass: Demotest duplicate check, bridge-test round trip, encoding check.
- AT-2.5: every command returns Appendix E results, and every failure carries an error code from the list.
- AT-2.6: apply refuses to start when a placeholder has no value, and no secret value appears in any audit folder.
- AT-2.7: class entry test. A new object created in a class linked to a bridge-built workflow enters it in the expected first state. Tested for a default link and for a forced link. With a forced link, the user cannot remove or change the workflow. The test records whether state order affects the first state (F48).
- AT-2.8: automatic-routing test on `test`. An amount below the threshold, exactly at it, above it, and empty each end in the expected state. Two overlapping criteria follow the evaluation order. A value that no criterion covers stays where it is.

### Phase D: Paste-to-canvas demonstration

**Purpose:** show live, to Michel and the team, that a prompt or PRD pasted into a Claude chat produces a complete workflow on the M-Files Admin canvas. Built on `test` only.

**Entry:** steps 2.1, 2.2, and 2.3 passed. Harry has chosen the Claude client (Q9).

**Demo profile (decision D29).** The demonstration supports exactly: one or more workflows; states with name, description, alias, and position; transitions that are manual, or automatic with property criteria; evaluation order; property definitions; value lists; the basic layout; and rollback. Nothing else. A request outside this profile is declined (AT-D.5). The class link that lets an object enter the workflow is written by the bridge only if step 2.9 has passed. Otherwise Harry links the class by hand in Admin before the session, and the demonstration says so.

**Note.** A Claude chat in a web browser cannot reach a vault on Harry's machine by itself. The bridge's MCP server must run on the machine that reaches M-Files, and the Claude client must be one that can run a local MCP server. Which client is not verified.

| Step | Action |
|---|---|
| D.1 | Build a minimal MCP server over the commands: describe, plan, apply, rollback. It passes the Appendix E results through unchanged. Apply takes only an approved plan id and refuses a stale plan (FR-42). |
| D.2 | Write the first version of Master Prompt v3: Part A fixed rules, Part B inserted from the describe command. Phase 5 extends it. |
| D.3 | Implement the basic layout rule (FR-25): main path left to right, even spacing, rejection and exception states on a separate row. |
| D.4 | Prepare the demo requirement: the M-Files certification solution (Acme) requirements pasted as a PRD, and one similar basic AP workflow (decision D32). The AI builds what the demo profile supports and lists by name what it left out. Because the Acme workflows already exist on `test`, the demo builds under a name prefix or on the clean vault (Q12). Harry approves the content. |
| D.5 | Rehearse three times on `test`: paste, read the plan, approve, apply, open the Admin canvas, show the workflow in the client, roll back. Time each run. |
| D.6 | Record one clean rehearsal as a fallback for the live session. |

**Exit gate:**

- AT-D.1: pasting the demo prompt produces a plan, and after approval the workflow appears on the Admin canvas with no manual step.
- AT-D.2: the canvas is readable with no manual tidying.
- AT-D.3: nothing is written before the plan is approved.
- AT-D.4: rollback returns `test` to its state before the run.
- AT-D.5: a request beyond the listed capabilities is declined with the reason, in the same session.
- AT-D.6: three rehearsals in a row pass.
- AT-D.7: if a class is linked, one sample object below the threshold and one at or above it end in the expected states.

### Phase 3: Rebuild Conformity on `test`

**Purpose:** prove the bridge on the real case.

**Entry:** Phase 2 gate passed. Harry has installed the required add-ins on `test` (decision D5), and the SQL database is reachable from `test` (decision D20).

| Step | Action |
|---|---|
| 3.1 | Preflight the Conformity blueprint against `test`. Confirm every add-in in the usage map is installed and enabled. Harry confirms the SQL database is reachable from `test`; the bridge holds no database credentials and does not test the connection itself. Resolve every "exists but differs" item with Harry. |
| 3.2 | Run the plan command. Harry reviews the plan. |
| 3.3 | Apply. |
| 3.4 | Export the rebuilt workflow from `test`. |
| 3.5 | Compare the two blueprints after normalising. Ignore only: IDs, GUIDs, the canvas pan offset, redrawn transition paths, and the export time. |
| 3.6 | Open the rebuilt workflow in Admin. Harry checks it by eye and saves the diagram. |
| 3.7 | Functional check: run sample invoices through the main routes on `test`, with the add-ins and the SQL database active, and compare with the expected states. Include the routes that query the database. |
| 3.7a | After 3.7 passes, repeat the main routes as a regular user and as an approver, not as Admin: who can create, move, approve, reject, and view. Administrator access can hide permission problems. |
| 3.8 | Roll back the rebuild, then confirm `test` matches its state before step 3.3. |

**Exit gate:**

- AT-3.1: the comparison in 3.5 shows no differences, or every difference is on a list Harry has accepted.
- AT-3.2: the rebuilt workflow opens and saves in Admin without error.
- AT-3.3: the functional check in 3.7 passes for the agreed routes.
- AT-3.4: rollback leaves `test` as it was.
- AT-3.5: the regular-user run in 3.7a matches the expected access, or every difference is on a list Harry has accepted.

**This gate is the main milestone of the project.**

### Phase 4: Several workflows in one vault (Approbation)

**Purpose:** handle a vault with at least three workflows, and separate what is common from what varies per customer.

**Entry:** Phase 3 gate passed. Open questions Q1 and Q7 answered. Step 4.7 also needs Q8 answered.

| Step | Action |
|---|---|
| 4.1 | Export the Approbation vault to one blueprint folder with all its workflows, stored outside this repo. |
| 4.2 | Report what the workflows share (properties, value lists, classes, add-ins) and any links between workflows, such as an action that moves an object into another workflow. Report the approval model in use: ordinary workflow assignments or separate assignment objects, whether one approver or all approvers are needed, and what a rejection does (Q11). |
| 4.3 | Extend the bridge for anything Approbation uses that Conformity did not. Same lifecycle as Phase 2. |
| 4.4 | Rebuild Approbation on `test` and compare, as in Phase 3. Build order across workflows comes from their dependencies. |
| 4.5 | Identify the values that change per customer (thresholds, approvers, routing rules) and move them to `parameters`. |
| 4.6 | Prove the parameters: rebuild with a second set of values and confirm only the expected items change. |
| 4.7 | Replicate the Acme solution (8 workflows, built earlier on `test`): export it to a blueprint, then rebuild it from that blueprint on the clean vault Harry names (Q8), then compare. This needs the object type, class, and permission capabilities from steps 2.9 and 2.10. |

**Exit gate:**

- AT-4.1: all Approbation workflows export, rebuild, and compare clean.
- AT-4.2: shared objects are created once, not once per workflow.
- AT-4.3: a change to one parameter changes only the items that use it.
- AT-4.4: the Acme solution rebuilt on the clean vault compares clean against the source, and Harry accepts it (decision D26).

### Phase 5: Design by prompt, expanded

**Purpose:** expand design by prompt from the demo level (Phase D) to full, complex workflows. This is a later expansion, not the main product flow (decision D30).

**Entry:** Phase 3 gate passed. Phase 4 is needed only for Approbation-style requests.

| Step | Action |
|---|---|
| 5.1 | Write Master Prompt v3. Part A is fixed: role, the four jobs (design, review, simulate, build), the safety rules, the labelling rule, the M-Files rules in Appendix C, and the layout and icon rules. Part B is inserted from the describe command: the blueprint schema and the capability list. |
| 5.2 | Validate the AI's blueprint against the schema file before it reaches the plan command. Send schema errors back to the AI to correct. |
| 5.3 | Add the template step: start from the Conformity or Approbation blueprint when the request fits. |
| 5.4 | Test with three prompts: a small AP approval, a change to a template ("add a second approver above 10,000"), and a request that needs something unsupported. |
| 5.5 | For each, run plan, approval, apply, readback, and rollback on `test`. |

**Exit gate:**

- AT-5.1: the first two prompts produce valid blueprints that build on `test` and read back clean.
- AT-5.2: the third prompt is declined with the reason, and nothing is built.
- AT-5.3: every assumption the AI made is labelled in its output.

### Phase 6: Troubleshoot and streamline

**Purpose:** use the blueprint to find errors and to improve existing workflows.

**Entry:** Phase 1 gate passed for the check and simulate commands. Phase 3 gate passed for changes to live workflows. Steps 6.5 to 6.8 are taken straight after Phase 3, ahead of Phases 4 and 5 (decision D24).

| Step | Action |
|---|---|
| 6.1 | Build the check command (FR-21). |
| 6.2 | Run it on the Conformity blueprint. Harry reviews each finding as a real issue or accepted by design. Accepted findings go on an exceptions list so they are not reported again. |
| 6.3 | Build the simulate command (FR-22). |
| 6.4 | Write scenario files for the main Conformity routes and run them. Compare with the functional check from step 3.7. |
| 6.5 | Add change proposals (FR-23): the AI edits a blueprint, and the plan command shows the difference from the live workflow. Each proposal starts with an impact check (FR-45). Where more than one approach meets the requirement, the AI lists the options and recommends one (FR-47, FR-48). |
| 6.6 | Add update of an existing workflow (FR-24), with the pre-change export as the restore point. Test the restore path first, on a copy, before change in place is enabled: make a change, stop it partway on purpose, restore, and compare. |
| 6.7 | Prove it on a copy on `test`: apply one approved change, read back, then restore. |
| 6.8 | First change tests on a restored copy of a past vault on `test`: change an amount threshold, and add an approval level (a state, its transitions, and the routing). The card and add-in side of these changes is done in Phase 9. |

**Exit gate:**

- AT-6.1: the check command finds every error planted in a test blueprint.
- AT-6.2: simulated routes match the real routes from step 3.7.
- AT-6.3: a change applied to an existing workflow reads back correctly, and the restore returns it to its earlier state.
- AT-6.4: the two tests in step 6.8 apply, read back, and restore cleanly.
- AT-6.5: a change stopped partway on purpose is restored to the earlier state, and a stale plan is refused with `E_PLAN_STALE`.

### Phase 7: Presentation

**Entry:** Phase 3 gate passed.

| Step | Action |
|---|---|
| 7.1 | Complete the layout rules (FR-25). The basic version exists from Phase D. |
| 7.2 | Implement the icon rule (FR-26), using M-Files' own icons. |
| 7.3 | Update the canvas to draw any blueprint and highlight a simulated route (FR-27). |

**Exit gate:** a workflow built without given positions is readable in Admin without manual tidying, and Harry accepts the look.

### Phase 8: Interfaces

**Entry:** Phase 6 gate passed. The master prompt from Phase D is used until Phase 5 extends it.

| Step | Action |
|---|---|
| 8.1 | Decide whether to port the core to C#. |
| 8.2 | Complete the MCP server started in Phase D. One tool per command in section 7.1, passing the Appendix E result through unchanged. |
| 8.3 | Claude plugin, using the MCP server and Master Prompt v3. |
| 8.4 | UIX canvas. |
| 8.5 | React app. |
| 8.6 | VAF add-in. |

**Exit gate, per interface:** it can run the full sequence (design or export, check, plan, approve, apply, readback, rollback) using only the shared commands, and it holds no M-Files logic of its own.

### Phase 9: Metadata card and add-in configuration

This is where most customer work is spent. The phase has two parts (decision D31). Step numbers are kept from earlier versions, so they are not in sequence.

#### Part A: Read (read-only, early)

**Purpose:** make the inspect and compare flow cover the metadata card and the add-ins. Nothing is written to any vault.

**Entry:** Phase 1 gate passed.

| Step | Action |
|---|---|
| 9.1 | Harry supplies the Advanced-tab JSON for the metadata card and for each add-in he actually uses (one per add-in), from past vaults, with secrets removed. The Conformity add-ins come first. The samples are used as test cases. |
| 9.2 | Read-route probe, read-only. First test the VAF route in F51 on 26.10: does it return the card and each add-in's configuration as JSON? It is a hypothesis until this passes. Then check Named Value Storage. Check the rights of the login used (F52). Record for each configuration type: readable or not, by which route, and whether a write route appears to exist. Stop and report if access is denied. |
| 9.4 | Draft an add-in profile for each add-in in the usage map from its configuration and where it is used (FR-37), including inputs, outputs, what calls it, what it calls, and its customization points. Each line is marked stated or inferred. Harry corrects the drafts. |
| 9.5 | Extend the export to capture cards, add-in configuration, and profiles into the blueprint (FR-35, FR-38). Secrets become placeholders. Anything unreadable is marked Unknown with the reason. |
| 9.6 | Add the card and add-in checks to the check command (FR-39), as far as they can run on the JSON as read. |
| 9.10 | Run compare (FR-44) on two captured vaults, a baseline and a customized one, and report the card and add-in differences. |
| 9.11 | Extend the trace command (FR-45, FR-46) to card rules and add-in settings, so where-used, impact, and enforcement answers cover them. |

**Exit gate, part A:**

- AT-9.2: the export of a restored copy holds the cards and add-in configuration, with unreadable parts marked Unknown and the reason.
- AT-9.3: the check command finds every card and add-in error planted in a test blueprint.
- AT-9.5: no secret value appears in any blueprint, result, or audit folder.
- AT-9.6: each add-in has a profile that Harry has reviewed, with every line marked stated or inferred.
- AT-9.8: the compare report on two vaults lists the card and add-in differences, and Harry confirms it matches what he knows was customized.
- AT-9.9: no vault was written to.
- AT-9.10: for three test questions (where a property is used, what breaks if an add-in is removed, where a mandatory field is enforced), the trace output matches what Harry knows of the vault.

#### Part B: Write (last)

**Purpose:** let AI customize the metadata card and add-in settings to meet a requirement, under control. The add-ins themselves are not changed (decision D33).

**Entry:** part A gate passed. Phase 6 steps 6.5 to 6.7 passed (change in place is proven for workflows). For each configuration type, a write route or the paste fallback is identified.

| Step | Action |
|---|---|
| 9.3 | Record the drill-down choices: Harry makes one selection at a time in the editor, and the Advanced-tab JSON is saved before and after each one. The difference is the JSON that choice produces. Build the choice dictionary in `schema/choices/` from these pairs, for the card first and then for each add-in, starting with each add-in's customization points. Define the structured fields (filter and behavior). Write the reader and the generator. Run the offline round trip on every sample. No vault is touched. |
| 9.7 | Write side, on `test` only (FR-40). In drill-down mode the bridge generates the JSON from recorded choices. In paste mode it runs the FR-41 check first. Write through a route proven in step 9.2. If there is no supported write route, the bridge produces the JSON and the before and after diff, and Harry pastes it into the Advanced tab and saves in Admin, then the bridge reads it back. Changes that reach an outside system are plan and approval only. A configuration type gets write support only after its route, round trip, diff, approval, and rollback are each proven. |
| 9.8 | Change tests on a restored copy on `test`: add a property to the card; add an approval layer that touches the state, the transition, the card, and the add-in settings together; change an amount threshold that appears in both the workflow and the add-in configuration. |
| 9.9 | Extend the master prompt with the card and add-in rules, and the card and add-in capability lists from describe. |

**Exit gate, part B:**

- AT-9.1: every sample passes the offline round trip, and the generator refuses a choice that is not in the dictionary.
- AT-9.4: the three change tests in step 9.8 read back as expected, with a diff showing only the expected changes, and restore cleanly.
- AT-9.5: no secret value appears in any blueprint, result, or audit folder.
- AT-9.7: paste mode flags a planted malformed rule, an unrecognised rule, and a reference to a missing property, and the read back after a paste reports no difference from the intended JSON.

---

## 12. Capability lifecycle

Every capability added in Phase 2 or Phase 4 goes through these steps, in this order.

1. **Blueprint.** Confirm the field exists in the schema file and in `docs/BLUEPRINT.md`, with an example.
2. **Source.** Find the working call in the archive (Appendix B). Read it. Port only the call.
3. **Reflection.** Check every member against the interop. Stop if one does not resolve.
4. **Plan.** The plan shows the new item. Nothing is written.
5. **Validation.** A bad value fails before the bridge connects, with an error code and exit code 1.
6. **Apply.** Writes to `test` and produces an audit folder.
7. **Readback.** The value read from the vault matches the blueprint. Check the value, not only that it is present.
8. **Rollback.** Removes what was created. Refuses if something else depends on it.
9. **Describe.** The capability appears in the describe command's list.
10. **Regression.** The earlier tests still pass.
11. **Report.** Use the template in Appendix D, with the diff.

A capability is done only when steps 4, 6, 7, and 8 all pass.

---

## 13. Working method for the VS Code AI

- Read section 4 before starting. Treat the facts as settled and the decisions as made.
- Work one step at a time, in phase order. Do not start a step whose entry condition is not met.
- Before any write, state which step it belongs to.
- When a step is finished, report with Appendix D and stop. Harry starts the next step.
- If something is unclear, or a fact in section 4 looks wrong, stop and ask. Do not guess vault names, user names, API members, or paths.
- Mark claims as verified only when you ran the check. Otherwise write "not verified".
- Keep new findings out of this PRD. Put them in the step report. Harry decides what becomes an established fact.

---

## 14. Definition of done

| Goal | Done when |
|---|---|
| G2 Read | Phase 1 gate passed |
| G1 Build | Phase 3 gate passed for Conformity, Phase 4 gate for Approbation |
| G1 Design by prompt | Demo level: Phase D gate passed. Expanded: Phase 5 gate passed |
| G3 Troubleshoot | Phase 6 tests AT-6.1 and AT-6.2 passed |
| G4 Streamline | Phase 6 test AT-6.3 passed |
| G5 Safety | Section 10 held in every run, with audit folders to show it |
| G6 Interfaces | Phase 8 gate passed for each interface |
| G7 Paste to canvas | Phase D gate passed |
| G8 Card and add-ins | Reading: Phase 9 part A gate passed. Writing: part B gate passed |
| Acme replicated | Phase 4 test AT-4.4 passed, accepted by Harry (decision D26) |
| G9 Customize existing vaults | Tests AT-6.3 and AT-6.4 passed for workflows; Phase 9 part A gate passed for inspection; part B gate passed for card and add-in changes |

---

## 15. Risks and unknowns

| # | Risk or unknown | How it is handled |
|---|---|---|
| R1 | What drives the 19 automatic transitions with no criteria is unknown. The bridge refuses them today. | Step 1.4 answers it before step 2.6 |
| R2 | A rebuilt Conformity may not work with the Conformity vault application even if the comparison is clean. | Step 3.7, with the add-ins installed and the database reachable |
| R3 | The contents of the ACL entries on Conformity's states and transitions are unread. They may be defaults. | Step 1.2; decides step 2.10 |
| R4 | Two add-in configuration types on Conformity returned "Access denied" through the API. | First check the rights of the login used (F52). Then Harry pastes the Advanced-tab JSON from the Admin editor if it is visible there; otherwise marked Unknown |
| R5 | A legacy code comment says `UpdateObjectClassAdmin` drops changes to a class's property list on 26.10. Not verified here. | Step 2.9 creates classes complete in one call, and tests it |
| R6 | Two `IObjType` members (`RealObjectType`, `AccessControlList`) could not be checked by reflection. | Recheck in step 2.3 before use |
| R7 | Changing a live workflow can strand objects that sit in a state being removed. | Step 6.6: the plan lists objects in each affected state and refuses by default |
| R8 | Whether the Admin canvas shows custom state icons is unknown. | Step 1.5 |
| R9 | The archive and the active repo can drift apart. | The archive is frozen; all changes go to `MFilesBridgeAccess` |
| R10 | Scope growth before the core works. | Nothing in Phases 4 to 9 starts before the Phase 3 gate, except the check and simulate commands and Phase D (on `test` only, using only listed capabilities) |
| R11 | Earlier work found that a class's property list did not read back reliably through the API. | Recheck in step 2.9; if it holds, the class readback is confirmed in Admin |
| R12 | A script rebuilt from a placeholder must match the original exactly once the value is put back. | Step 2.7 compares the rebuilt script with the source, without printing the value |
| R13 | The secret scan can miss a secret in an unusual form. | Harry reviews the script files once after the first export, before any commit |
| R14 | Splitting the bridge into commands could break behaviour that works today. | Step 2.1 keeps the old script until the new commands pass the same tests |
| R15 | A Claude chat in a browser cannot reach a vault on Harry's machine. The demonstration needs a local MCP server and a client that can run one. | Q9; Phase D entry condition |
| R16 | A card configuration can be valid JSON and still hide the wrong field or apply to the wrong class. | Reader and generator round trip (9.3), the card checks (9.6), and a before and after diff on every change |
| R17 | An add-in profile inferred from configuration can state a purpose that is wrong. | Every profile line is marked stated or inferred, and Harry reviews the drafts (9.4) |
| R18 | A restored backup can carry leftovers from the source project: old names, unused objects, settings pointing at another server. | The leftover check in FR-21 |
| R19 | The card or an add-in setting may have no supported write route through the API. | Step 9.2 finds out; the fallback in 9.7 is an edited JSON and a diff that Harry pastes in |
| R20 | Existing JSON may hold rules that no recorded drill-down choice produces (hand-edited, or from a newer M-Files version). | The reader flags them as unrecognised (`E_UNRECOGNISED`); the generator never rewrites them silently |
| R21 | The first state of a workflow may depend on state order as well as on the entry transition (F48). | AT-2.7 tests it and records the result |
| R22 | No outside source confirms the card storage location, the API route to card and add-in configuration, or what Export Structure contains (F49). | Settled only by tests: step 9.2 and a trial export |
| R23 | Approbation may use separate assignment objects or parallel approvals. An assignment class cannot be created through the API (Appendix C, rule 17). | Step 4.2 reports the approval model; Q11 |
| R24 | The VAF read route (F51) comes from a community post, is untested on 26.10, and M-Files cautions against reading other applications' configuration this way. | Step 9.2 tests it read-only first; it stays a hypothesis until then; no write through it without a separate decision by Harry |
| R25 | An AI recommendation ("use this add-in", "this approach is better") can read like a fact when it is a general opinion. | Decision D34 and FR-47: every recommendation is labelled, ordered by the reuse-first rule, and gives its evidence |

---

## 16. Open questions for Harry

Question numbers are not reused.

| # | Question | Needed by |
|---|---|---|
| Q1 | Which Approbation vault is the reference, and where is it (vault name, server)? | Phase 4 |
| Q4 | Master Prompt v2 says Mermaid is the source of truth for a design. This PRD makes the blueprint the source of truth and the diagram a view of it. Confirm the change. | Phase 5 |
| Q5 | Is changing existing workflows in place (FR-24) in scope as described, on `test` copies only until you say otherwise? Decision D24 assumes yes. | Phase 6 |
| Q6 | For Demotest's automatic-transition test: use a dedicated test class as recommended, or the Document class? | Before that test runs |
| Q7 | Where should customer blueprints be stored, given they must stay out of this repo? | Phase 4 |
| Q8 | Which clean, empty vault is the write target for the Acme replication (step 4.7)? | Step 4.7 |
| Q9 | Which Claude client will run the demonstration, given that it must be able to run a local MCP server on the machine that reaches M-Files? | Phase D |
| Q10 | Which past vaults will you take the card and add-in JSON samples from (step 9.1), and which drill-down choices do you use most (step 9.3)? | Phase 9 |
| Q11 | How do approvals work in Approbation: ordinary workflow assignments or separate assignment objects, one approver or all, and what does a rejection do? | Phase 4 |
| Q12 | For the demonstration, the Acme workflows already exist on `test`. Build the demo under a name prefix on `test`, or on the clean vault from Q8? | Phase D |

---

## Appendix A: What Conformity uses

Counts from the live read of CONFORMITY_3.05, workflow 101.

| Item | Count | Bridge today |
|---|---|---|
| States | 45 | Yes |
| State aliases | 45 of 45 | No |
| State admin descriptions | 26 | Yes (not read back) |
| State user descriptions | 5 | No |
| Technical states | 1 | No |
| States with property preconditions | 4 (7, 6, 3, and 1 conditions) | No |
| States with set-properties actions | 19 (one sets 6 values) | No |
| States with assign-to-user | 2 | No |
| States with delete action | 1 | No |
| Transitions | 70 | Yes |
| Manual transitions (mode 0) | 23 | Yes |
| Automatic with criteria (mode 4) | 23 | Yes |
| Automatic with no criteria (mode 4) | 19 | Refused by design |
| Script-gated (mode 5) | 5 | No |
| Transition descriptions | 20 | Yes |
| Non-default evaluation order | 10 | No |
| ACL entries | On all states and transitions; contents unread | No |
| Layout entries | 46 states, 70 transition paths | States yes; paths are drawn by Admin |

All 70 transitions carry a 365-day value. It is a default and does not set the 19 criteria-less transitions apart.

Not used in Conformity: postconditions, advanced conditions, notifications, PDF conversion, set-permissions actions, script actions on states, separate assignments, archiving, electronic signatures, transition aliases, days-to triggers, assignment triggers (modes 6 and 7).

## Appendix B: Where the working calls are

All write calls are in `ProvisioningAI/scripts/build-acme-solution.ps1`. Read only. Never run it.

| Capability | Lines | Guarded by `-Apply` |
|---|---|---|
| State preconditions | 336 to 341; saved at 376 and 396 | No |
| Class with properties and workflow link | 243 to 262 | No |
| Value lists and items | 142 to 157 | No |
| Users and groups (maps existing logins) | 93 to 132 | Yes |
| ACL helper | 69 to 79 | No |
| Object type permissions | 171 to 175 | No |
| Named ACLs | 288 to 293 | No |
| Workflow, state, and transition permissions | 301, 302, 318, 374 | No |
| Set-permissions action | 331 to 333 | No |
| Assignment actions | 326 to 328, 355 to 356, 368 to 369 | No |

Read code, for the export command:

| What | Where |
|---|---|
| Classes, their properties, forced workflow | `VaultHandle.cs` 183 to 216 |
| Value lists and items | `VaultHandle.cs` 44, 75 |
| Preconditions and postconditions | `VaultHandle.cs` 731 to 764; `pull-from-vault.ps1` 190 to 195 |
| ACLs and action definitions | `VaultHandle.cs` 333, 390, 517 to 543, 791 to 893 |
| Users and groups | `VaultHandle.cs` 442, 470 |

Members identified from the live object model, with no existing write code. Verify each by reflection before use:

| Capability | Member |
|---|---|
| State aliases | `IStateAdmin.SemanticAliases.Value` |
| Set-properties action | `ActionSetProperties`, `ActionSetPropertiesDefinition.Properties` |
| Script-gated transition | `TriggerAllowedByVBScript` |
| Assign to user | `AssignedTo`, `Title`, `Class`, `DeadlineInDays` |

## Appendix C: M-Files rules already learned

Learned on M-Files 26.10.

**Workflows**

1. There is no "initial state" flag. `StateFlag = 1` means technical state. A workflow's start is defined by an entry transition from "(no state)" (`FromState = 0`) with permissions for the people who create objects. M-Files course material adds that state order can affect which state is first. Not verified through the API; tested in AT-2.7.
2. An automatic transition on criteria is trigger mode 4. "All assignments completed" is mode 6. "Assignment rejected" is mode 7. Script-gated is mode 5. Mode 1 is relative time (transition after a set period). Mode 0 is none. These match the public API reference (F50); confirm by reflection on 26.10.
3. Modes 6 and 7 fire only if the state has an assignment action.
4. "Required" is condition type 2 (not equal) against empty. Type 14 lets empty required fields through. Type 14 is not on the public API reference list (F50); check it by reflection before relying on this.
5. Condition type codes: 1 equals, 2 not equal, 3 greater, 4 less, 5 greater or equal, 6 less or equal.
6. If two automatic criteria miss a value, such as an empty amount, the object stays where it is.
7. A workflow can exist without a class. It is used only when a class links to it, or when it is set on an object by hand. A class can make it the default or force it.
8. Anything created through the API is usable only by its owner until permissions are set.
9. State action definitions read back as null. Build a new object for each action and assign it.

**Metadata**

10. New properties are not searchable until that is set.
11. A new object type creates its lookup property automatically, as multi-select.
12. Calculated values go in `AutomaticValue.CVSExpression`.
13. Optional `TypedValue` parameters take `$null`.
14. Deleting a property that a condition still uses succeeds and leaves a dangling reference.

**Not possible through the API; plan a manual step in Admin**

15. Setting a custom property as a class's name.
16. Setting a class's default object permissions.
17. Creating an assignment class.

**PowerShell and COM**

18. `Where-Object` returns a single object, not an array, when one item matches. Wrap it in `@( )`.
19. Return M-Files collections with a leading comma, and discard `.Add()` results.
20. Rebuild collections and assign them whole.
21. Variable names are case-insensitive. Avoid `$pid`. Write `"${id}:"`, not `"$id:"`.
22. `exit 0` inside `try` still runs the outer `finally`.

## Appendix D: Step report template

```markdown
# Step <phase.step>: <title>

| # | Check | Result (PASS / FAIL / REFUSED / NOT RUN) | Evidence |
|---|-------|------------------------------------------|----------|

## Changes made
Files changed, with the diff. Vault objects created or removed, with IDs.

## Reflection results
Member, resolved (yes or no).

## Blockers

## Not verified
What could not be checked, and why.

## Needs approval
Next actions, listed but not performed.
```

## Appendix E: Command result format

Every command returns this structure with `-Json`. Exit code 0 when `ok` is true, 1 otherwise.

```json
{
  "command": "plan",
  "ok": true,
  "bridgeVersion": "",
  "blueprintVersion": "1.0",
  "vault": "test",
  "startedAt": "",
  "items": [
    { "kind": "state", "key": "", "name": "",
      "action": "reuse|create|change|refuse|delete|none",
      "reason": "" }
  ],
  "errors": [
    { "code": "", "message": "", "where": "" }
  ],
  "warnings": [],
  "auditFolder": ""
}
```

Rules:

- `items` lists every object the command looked at, with what it did or would do.
- `errors` is empty when `ok` is true.
- `auditFolder` is set only by commands that wrote to a vault.
- No secret value ever appears in a result.

Error codes. New codes may be added. Existing codes are never renamed or reused.

| Code | Meaning |
|---|---|
| `E_SCHEMA` | The blueprint does not match the schema |
| `E_VERSION` | The blueprint version is newer than the bridge supports |
| `E_VAULT_NOT_ALLOWED` | The target vault is not a permitted write target |
| `E_CONNECT` | Could not connect or log in to the vault |
| `E_DUPLICATE` | An object with that name already exists and cannot be reused |
| `E_DIFFERS` | An object exists but does not match the blueprint |
| `E_MISSING_DEPENDENCY` | The blueprint refers to an object that is not in the blueprint or the vault |
| `E_ADDIN_MISSING` | A required add-in is not installed or not enabled |
| `E_UNSUPPORTED` | The blueprint uses something the bridge cannot write |
| `E_SCRIPT_FILE` | A script file is missing or does not match its checksum |
| `E_SECRET_MISSING` | A placeholder has no value in the local secrets file |
| `E_NAME_CHECK` | A rollback target's name does not match what was expected |
| `E_IN_USE` | A rollback or change was refused because other objects depend on the target |
| `E_NOT_OURS` | The target was not created by the bridge |
| `E_READBACK` | The value read back does not match the blueprint |
| `E_API` | The M-Files API returned an error; the message carries the detail |
| `E_UNRECOGNISED` | Card or add-in JSON holds a rule that no recorded choice produces. Reported as a warning in paste mode, never silently rewritten |
| `E_PLAN_STALE` | The blueprint, the target vault, or the vault objects changed after the plan was made |

## Appendix F: Changes from version 1.2

- Goals G7 (paste to canvas) and G8 (card and add-ins) added.
- New Phase D (demonstration) and Phase 9 (card and add-in configuration, last). Order of work stated in section 11.
- New section 3.1 (seven layers) and 4.5a (how projects start, native tools). New facts F38 to F45. New decisions D22 to D26.
- Change in place moved ahead of Phases 4 and 5. First change tests added (step 6.8).
- Acme replication added as step 4.7 and a definition-of-done item.
- Leftover check added to FR-21. Functional requirements FR-34 to FR-40 added.
- Blueprint outline gains add-in profiles and metadata cards, fixed in Phase 9.
- Safety rules 1 and 9 amended. Risks R15 to R19 and open questions Q8 to Q10 added.

## Appendix G: Changes from version 1.3

- New facts F46 and F47 (each add-in has its own Advanced-tab JSON; direct JSON paste is used and checked afterward). New decision D27.
- Card and add-in changes work in the drill-down vocabulary through a dictionary of recorded choices (FR-36, step 9.3, `schema/choices/`).
- New paste-mode check (FR-41), with read back after the paste. FR-38 and FR-40 amended.
- Step 9.1 asks for one Advanced-tab JSON per add-in. Steps 9.3 and 9.7 amended. New test AT-9.7.
- Risk R4 amended. Risk R20 and error code `E_UNRECOGNISED` added. Q10 amended.

## Appendix H: Changes from version 1.4

Made after the outside review by Sana, 2026-11-11.

- F42 corrected: card rules can be filtered by workflow and workflow state through lookup-property conditions; the card works at the user-interface level only. Facts F48 and F49 added.
- New section 2.3 (scope boundary and supported AP profile). New principle 11 (guidance is not enforcement).
- Decision D27 tightened: an unrecognised rule needs Harry's confirmation by name. Decisions D28 and D29 added.
- Plans are bound to the blueprint, the vault, and the vault state (FR-42, `E_PLAN_STALE`). Partial updates can be restored (FR-43, step 6.6, AT-6.5).
- New tests: class entry (AT-2.7), automatic routing at the boundaries (AT-2.8), regular-user run (step 3.7a, AT-3.5), demo routing (AT-D.7).
- Phase D now has a fixed demo profile. Step 4.2 reports the approval model. Risks R21 to R23 and question Q11 added.
- Not adopted: narrowing the interface list (decision D14 stands). The review's report of a password and connection string in the PRD was checked: the PRD text holds none.

## Appendix I: Changes from version 1.5

- Product focus changed to AI-assisted customization of existing AP vaults (section 1, goal G9, decision D30). Prompt-to-canvas is the demonstration; full design by prompt (Phase 5) is a later expansion.
- Phase 9 split into part A (read-only, early) and part B (write, last). Decisions D23 amended, D31 added. New step 9.10 and tests AT-9.8 and AT-9.9.
- New compare command (FR-44, step 1.9, AT-1.10).
- Demonstration content is the M-Files certification solution and similar basic workflows (D32, step D.4, Q12).
- Research results added: F50 (numeric codes), F51 (VAF read route, a hypothesis), F52 (storage rights). F53 records that the certification solution was already built once by pasting its PRD. Appendix C rules 2 and 4, step 1.4, and risk R4 amended. Risk R24 added.
- Order of work updated. Phase 8 no longer waits for Phase 5.

## Appendix J: Changes from version 1.6

- Add-in scope clarified: the add-ins themselves are not changed; AI understands, uses, and customizes their settings (D33, goal G8, section 2.2).
- Four levels of capability added: understand, analyze, recommend, customize (section 2.4). Customize means reconfigure and extend existing components (D33). The recommendation is called a resolution path (FR-47).
- New trace command: where-used, impact, and enforcement trace (FR-45, FR-46, steps 1.10 and 9.11, tests AT-1.11 and AT-9.10).
- Recommendations: options, reuse-first order, and evidence (D34, FR-47, FR-48, step 6.5, risk R25).
- Add-in profile extended with inputs, outputs, called by, calls to, customization points, and alternatives (FR-37, section 8, step 9.4).
- Decision D35 records the split: AI understands the intent; the bridge knows the configuration format.

## Appendix K: Changes from version 1.7

Corrections from the leftover check (step 0.1) and the VS Code AI's report, 2026-11-11.

- F20 corrected: classes 34 and 35 are linked, as forced, to the Acme workflows 108 and 107. Only the bridge-built workflows have no class link.
- Appendix A corrected: the 365-day value is on all 70 transitions and does not identify the 19 criteria-less ones. Step 1.4 reworded to match.
- F53 tightened: part of the Acme solution was on `test` before the prompt run, so what the run built is not established.
