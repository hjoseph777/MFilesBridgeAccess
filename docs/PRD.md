# PRD: M-Files Workflow Bridge

| | |
|---|---|
| Version | 2.1 (replaces 2.0) |
| Date | 2026-11-12 |
| Status | The single source of truth (Harry, 2026-11-12). Older versions are removed. Kept as `docs/PRD.md` |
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
| G10 | **Understand the integrations.** AI can read, map, explain, and analyze the SQL calls a vault makes, the Replicator flow that keeps the Replication vault current, and the calls from Approbation to the ERP (Vision first), so that a change to a workflow, a card, or an add-in is judged with the data behind it. Read-only. The bridge never writes to SQL, the ERP, or the Replicator service. Built late (Phase 10). |

### 2.2 Non-goals

- Installing or licensing add-ins. Harry installs them. The bridge checks that they are present and refers to them. Changing an add-in's configuration is allowed only in Phase 9 part B, on `testVault`, by plan and approval.
- Reading or decompiling add-in code. The bridge records where and why an add-in is used, not how it works inside.
- Changing or improving the add-ins themselves (their code or design). The AI uses the add-ins a vault already has and customizes their settings.
- Writing to the SQL database, the ERP, or the Replicator service, and changing or building any of them. They are described and analyzed read-only (goal G10, Phase 10). The bridge records them. It does not build or change them.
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

Every AP deployment follows the same pipeline. Each stage after the intake is its own vault with its own role:

```
Invoice intake            (upstream, out of scope)
      |
      v
OCR and extraction        (CP1 Fusion or IrisXtract; upstream, out of scope)
      |
      v
Conformity vault          VALIDATION
      |                   one workflow; the pre-flight check on the invoice
      v
Approbation vault         BUSINESS PROCESS
      |                   at least three workflows; the AP rules and approvals
      v
Replicator vault          INTEGRATION
      |
      v
Customer ERP              Current targets: Vision (first), Acomba, Maestro,
                          Avantage.
                          Further ERPs are added as the work proceeds
                          (see the ERP list below).
```

The three vaults are separate vaults. Each has a different job, and each has a different amount of customer variation:

| Vault | Role | Customer variation | Link to the ERP |
|---|---|---|---|
| Conformity | Validation | Very low. A largely Xerox standard design with minimal customer variation. The versions are separate builds (CP1, V3.03, V3.05: F31) | None stated. Makes SQL calls (F54) |
| Approbation | Business process | High. Customer-specific AP rules and approvals | Calls the ERP and SQL (F57) |
| Replicator | Integration | Low, working position. Not verified | To be confirmed at step 10.2 (F56, F65) |

The result is two groups of work:

- **Xerox standard components.** Conformity, and most of the Replicator vault. A bridge that can export and rebuild Conformity covers much of what any deployment needs. Conformity is the base case and the reference case (D3).
- **Customer-specific component.** Approbation: several workflows in one vault, and rules that vary per customer.

**ERP list (placeholder).** The ERP is the customer's system and sits outside the vaults. The list below is the working list and grows as the work proceeds. Adding an ERP means adding a row here and a line in the changelog. It does not change the scope rules (D36: read-only map, the bridge never writes to the ERP).

| ERP | Status | Notes |
|---|---|---|
| Vision | Target, first, the focus | Called by Approbation (F57) |
| Acomba | Target, scoped after Vision (Q16) | Reached by a different route from SQL (F57, not verified) |
| Maestro | Target (Harry, 2026-11-13) | Route, calling vault and scope not yet described. Scoped with Harry after Vision, like Acomba |
| Avantage | Target (Harry, 2026-11-13) | Avantage Construction. Route, calling vault and scope not yet described. Scoped with Harry after Vision, like Acomba and Maestro |
| ConstructBuy | Placeholder, future | Not a target today |
| Jonas Construction Software | Placeholder, future | Not a target today |
| Microsoft Dynamics 365 Business Central | Placeholder, future | Not a target today |
| SAP Business One | Placeholder, future | Not a target today |
| Acumatica Construction Edition | Placeholder, future | Not a target today |
| Sage 300 (ACCPAC) | Placeholder, future | Not a target today |
| Microsoft Dynamics GP | Placeholder, future | Not a target today |
| Oracle NetSuite | Placeholder, future | Not a target today |
| JD Edwards | Placeholder, future | Not a target today |
| Epicor | Placeholder, future | Not a target today |
| Infor CloudSuite | Placeholder, future | Not a target today |
| CGSI / Gestion 3X | Placeholder, future | Not a target today |
| Further ERPs | Placeholder | Add a row when Harry names one |

The placeholder rows come from two lists Harry gave on 2026-11-13: ERPs used in Quebec construction, and ERPs common in Quebec generally. Duplicates are not repeated. The remark that these are common in Quebec is Harry's and is not verified here. An ERP moves from placeholder to target only when Harry says so.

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
| 7 | Outside | SQL database, Replicator service and Replication vault, ERP (Vision first, then Acomba, Maestro and Avantage; others added later), OCR, intake | Read-only map for SQL, Replicator and Vision: 10. Writing to any of them, and OCR and intake: out of scope |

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
| F14 | All bridge `.ps1` files are pure ASCII with no BOM. `scripts/check-ascii.ps1` enforces this and is the pre-commit hook. Windows PowerShell 5.1 misreads BOM-less UTF-8. The checker skips the frozen reference tools `IngestionPropertiesMfiles` and `IngestionPropertyDeploy`. They are Harry's own tools, contain non-ASCII text, and are never edited or run by the bridge (decision D11). | Encoding report; Harry, 2026-11-12 |
| F15 | The repo has no reader script yet. Readbacks so far used inline read-only queries. | Verification report |
| F16 | Nothing in `MFilesBridgeAccess` has been committed. | Harry |
| F17 | M-Files allows deleting a property that an automatic transition condition still uses. It leaves a dangling reference and gives no error. Roll back the workflow first, then the property. | Property-first test |

### 4.3 The office vaults and the environment

| # | Fact | Source |
|---|---|---|
| F18 | `testVault` is the only vault the bridge may write to. `docs/ARCHITECTURE.md` names it as the permitted target. Its GUID must be recorded before any write. | Harry, 2026-11-12; architecture doc |
| F19 | Workflow 110 "Demotest" exists on the earlier `test` vault: 7 states, 9 transitions, two automatic transitions on Contract Amount (property 1027), below 5,000 and at or above 5,000. | Readback |
| F20 | No bridge-built workflow on `test` (workflow 110 and later) is attached to a class. Classes 34 and 35 are linked, as forced, to the Acme workflows 108 and 107, which were on `test` before the bridge work. A document can only enter a workflow through a class that uses it, or by being placed in it by hand. | Admin screenshot; Harry; leftover check (step 0.1), 2026-11-11 |
| F21 | Demotest on the earlier `test` vault has no entry transition from "(no state)". | Admin screenshot |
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
| F54 | Conformity makes 7 SQL calls in 3 groups, all stated in the converted VaultDNA files: vendor lookup and update (GET_VENDOR_ID, states 116 and 193), credit or invoice and clean invoice number (SET_CREDIT_OR_INVOICE, states 171 and 194), and upsert of vendor CP1 (UPDATE_CP1, states 173 and 195). Some are inline T-SQL scripts. The database is MfilesData2, where the company table has a LOGREPLICATOR field with the value `\Replicator_LOG`. The SQL text is in `docs/reference/conformity-dna/`. | VaultDNA (Confidence as marked there) |
| F55 | The Conformity to Approbation handoff is done by the M-Files Vault Toolbox "Move to Approval" action at state 101 (RTE_Approval). There is no "Replicator" state in the vault. | VaultDNA, 2026-09-21 |
| F56 | Harry states that the Replicator is a service outside the vault. It keeps the Replication vault current, every 24 hours or pushed immediately when a customer is added or deleted in the ERP. The Replication vault is used instead of a cache. ReplicationV2 and ReplicationV3 are the same thing, V3 being the improved version. This is not verified: ReplicationV3 has not been examined (VaultDNA ACT-008), and VaultDNA ACT-010 had read the Replication family as utility vaults. Harry's statement is the working position until step 10.2 reads the vault. | Harry, 2026-11-12 |
| F57 | Harry states that Approbation calls the ERP and connects to SQL. The ERPs are Vision (the focus) and Acomba. Acomba is reached by a different route from SQL (Harry's words: "control media"). The Acomba route is not described further and is not verified. | Harry, 2026-11-12 |
| F58 | Client servers sit inside the client's network. Harry reaches them by RDP with full access. Client vaults can be read and exported that way. This is a fact about access, and it is why the bridge works from exports and restored copies (decision D24). | Harry, 2026-11-12 |
| F59 | The Acme certification solution was built on Harry's home computer, through the legacy script and prompting. The office computer is clean: M-Files was uninstalled and is being set up fresh, and development is to be done there. The office `testVault` is new, with its own GUID. | Harry, 2026-11-11 and 2026-11-12 |
| F60 | The MCP server `mfiles-bridge` 0.1.0 runs on the office computer, and Claude calls it from the Claude desktop app. It has one read-only tool, `bridge_status`, which returns versions, the repo path, whether the legacy script is present, and `writesEnabled: false`. Python 3.13, `mcp` 2.3.0 (class `MCPServer` in `mcp.server.mcpserver`; version 2 renamed `FastMCP`), stdio, virtual environment outside OneDrive. | Test, 2026-11-12 |
| F61 | At the office, only `create-workflow-from-spec.ps1` exists. The describe, export, compare, preflight, check, simulate, plan, apply, rollback, and trace scripts are not present. Node and npm are not installed. Python, pip, PowerShell 7.7, and Windows PowerShell 5.1 are. | Environment inventory, 2026-11-12 |
| F62 | Harry's M-Files Vault Manager 1.7.0 (a GUI over his property and class ingestion engine) reads a vault (properties, classes, dependencies, security, compare, VaultDNA). It writes properties and classes through five steps: add a list, check, review the plan, confirm by typing the names, done. A class that cannot take all its properties is skipped, never half-created. It deletes only properties it created. Its "Object +" area is marked "Coming later". Neither it nor the ingestion script creates object types, value lists, or the class-to-workflow link. Its guard is a blocklist, and it has no rollback beyond deleting its own properties. | Screenshots and tool reports, 2026-11-12 |
| F63 | API traps found in the ingestion tool: `AddPropertyDefAdmin` needs an explicit `$null` second argument; `RemovePropertyDefAdmin` takes five arguments; `ObjectClassAdmin.AssociatedPropertyDefs` reads only the title property, so memberships are read through `GetObjectClass`; `UpdateObjectClassAdmin` replaces the whole association list; the collection is 1-based and `Add(-1, $assoc)` appends. External-source (database-backed) object types are refused. Validated on M-Files 26.9; the office has 26.10. | Tool reports |
| F64 | The office write target is the vault named `testVault` (capital V). The name lookup is case-sensitive: `testvault` returned "not found", and `testVault` was found with the GUID `{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}` matching the one recorded in `docs/PROGRESS.md`. Vault login and read access were not yet tested when this was recorded. | Copilot step report; Harry, 2026-11-12 |
| F65 | Harry states (2026-11-13) that the Replicator is a separate vault, like Conformity and Approbation, with the role of integration, and that its customer variation is very low. This is not verified. It sits beside F56, which describes the Replicator as a service outside the vault that keeps a Replication vault current, and the Section 3 diagram earlier said Replicator vault. Whether the Replicator vault and the Replication vault are the same vault is an open question until step 10.2 reads the vault. Harry also names three ERP targets: Vision (the focus), Acomba, Maestro and Avantage (Maestro and Avantage added 2026-11-13 as targets; their routes and scopes are not yet described). Twelve further ERPs (ConstructBuy, Jonas Construction Software, Dynamics 365 Business Central, SAP Business One, Acumatica Construction Edition, Sage 300 (ACCPAC), Dynamics GP, Oracle NetSuite, JD Edwards, Epicor, Infor CloudSuite, CGSI / Gestion 3X) are future placeholders, not targets. | Harry, 2026-11-13 |

### 4.6 M-Files rules already learned

These are in Appendix C. They are facts, not suggestions.

### 4.7 Decisions

Made by Harry. Do not reopen them in a step report. Raise a concern separately if one of them blocks a step.

| # | Decision |
|---|---|
| D1 | This PRD is the source of truth for the project. |
| D2 | The blueprint is the single format. The AI writes blueprints, and only the bridge writes to M-Files. |
| D3 | Conformity is the reference case and the only export target until Phase 3 passes. |
| D4 | The bridge writes only to `testVault`. |
| D5 | Harry installs all required add-ins. They will be installed on `testVault` before Phase 3. |
| D6 | Property Calculator is out of scope. |
| D6a | Narrow exception to D6 (Harry, 2026-11-21): read-only discovery and analysis of Property Calculator v2 may run before the Phase 1 gate to establish its configuration location, read path, schema, validation capability and write feasibility. This exception permits the relevant read-only investigation without satisfying the Phase 9 part A entry condition; it does not waive that condition for other work. It authorizes no vault or configuration writes, add-in reconfiguration, unchanged save, mutation or rollback. The safety rules in section 10 remain in force. Any implementation or live modification requires its own scope and approval. |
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
| D20 | The SQL database that Conformity calls will be reachable from `testVault` for Phase 3. |
| D21 | CONFORMITY_3.05 is the single reference version of Conformity. |
| D22 | The first visible proof is the paste-to-canvas demonstration (Phase D), built on `testVault` with only the capabilities the describe command lists. It starts once steps 2.1 to 2.3 pass and runs alongside the rest of Phase 2. |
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
| D36 | The SQL, Replicator and ERP integrations are in scope as a read-only map (goal G10, Phase 10). The bridge never writes to SQL, the ERP, or the Replicator service. |
| D37 | The first pass covers Conformity's SQL calls, the Replication vault, and Approbation's calls to Vision. Acomba is scoped separately after that (Q16). |
| D38 | The bridge holds no database credentials. Harry supplies a read-only login, or a schema extract (tables, columns, keys, types), and the SQL text. The AI sees structure and query text only, never row data (FR-53). |
| D39 | Phase 10 follows Phase 1 and Phase 9 part A. It does not delay Phase D, Phase 3, or Phase 6. |
| D40 | The React version is the hypothetical candidate for a scoping rehearsal on a finished or provisioned project. It follows Phase 10, because it needs the integration map. The development environment is the office computer for now and may change. |
| D41 | The demonstration runs in the Claude desktop app, with a local MCP server and the Fable model. Harry tests it first. He rehearses three times and records a fallback. |
| D42 | The blueprint library is kept in a separate shareable folder outside this repo: one folder per project, dated exports, secrets scanned out, never hand-edited. |
| D43 | The office computer is the development environment. Its `testVault` is new and replaces the earlier `test` as the permitted write target. Harry records its GUID in `docs/PROGRESS.md` before any write. |
| D44 | The immediate focus is the Phase D demonstration to Michel: the Acme certification requirements pasted as a PRD become a workflow on the Admin canvas. The prompt is delivered as a sequence of step prompts, so each step can be checked before the next. |
| D45 | Workflow design wording. The AI identifies the document classes the requirements specify, such as Service Agreement and Non-Disclosure Agreement (NDA), and proposes a needed class that is not specified. It designs the workflow for each class: states, transitions, routing, and approval rules. During deployment, the bridge associates each workflow with its class and verifies it by readback. To a business audience this is "the Service Agreement follows the Service Agreement workflow". The class-to-workflow link is not a design topic, but it is required and tested engineering work (FR-56). The word "assignment" is used only for an M-Files assignment. |
| D46 | Source labels and two approvals. Every item the AI proposes is labelled Extracted (the requirements state it), Derived (stated indirectly), or Designed (left open), with its evidence. Derived and Designed items need approval before a blueprint is produced. The demonstration has two approvals: the design, then the plan. Master Prompt v3.3, section A9, holds the modeling rules. |
| D47 | The structure layer is complete before the demonstration (Harry, 2026-11-12). Build order: value lists, object types, property definitions, workflows, then classes with their properties and workflow link. A lookup to an object type needs the object type first, so step 2.3 covers lookups to value lists only and step 2.9 is split (section 11, Phase 2). |
| D48 | Structure tools are create-only first. An update tool is added only after a spike shows a safe way, because updating a class replaces its whole association list (F63). A class is created with its properties and workflow link in one call, all or nothing. |
| D49 | The demonstration claims only what `testVault` has verified, and rollback only for components that have been tested. `docs/stepsTodemo.md` is the route to the demonstration. It holds the capability tracker, the tool contract, and the test log, with the machine and vault named for every proof. This document does not track progress. |
| D50 | The structure spike in step 2.9.1 may run before the Phase 1 gate and before step 6a (Harry, 2026-11-12). Limits: items named with the prefix `ZZ_SPIKE_` only; the target is `testVault` only, looked up by name and then checked against its recorded GUID; Harry types the vault name to confirm before any write; dry run by default; cleanup of everything it created, with counts before and after; the spike script is not part of the bridge and writes nothing else. Reason: the demonstration timeline, and the spike's results decide the design of steps 2.9.2 to 2.9.4 and the structure tools. This decision changes no requirement, and Phase 1 still gates every other Phase 2 step. |
| D51 | Two further throwaway spikes are allowed on `testVault`, under the same limits as D50 (Harry, 2026-11-12). (a) A data-type spike: one `ZZ_SPIKE_` property for each data type the Acme solution needs, with alias readback and a duplicate-name test, created, read back, and deleted. (b) A workflow and link spike: a throwaway workflow `ZZ_SPIKE_Workflow` (two states, one manual transition) created with `create-workflow-from-spec.ps1` and rolled back with that script's rollback mode, used to test the class `Workflow` and `ForceWorkflow` members in default and forced mode. Part (b) also serves as the office proof in step 6a. These spikes change no requirement, and the Phase 1 gate still applies to every other Phase 2 step. |
| D52 | The demo track (steps 5, 7, 8, 9 of docs/stepsTodemo.md and a read-only vault_status MCP tool) may run before the Phase 1 gate and before steps 2.1 to 2.3 (Harry, 2026-11-12). Limits: the target is testVault only, looked up by name, then checked by GUID; dry run by default with typed confirmation; each bridge command carries its own guard; apply accepts only an approved plan bound to vault state (FR-42); the schema is a minimal blueprint-1.0 subset that step 1.6 later extends and does not replace; no Conformity vault is touched; the Phase 1 gate still applies before Phase 3 and later phases; every step logs a PROGRESS.md entry. Narrow extension approved by Harry, 2026-11-17: demo Step 10a, slice 1, may also proceed before those prerequisites. This permits offline implementation and later human-run, read-only discovery on testVault only, with the same name and GUID check. Read names, types, counts and structural links only. Exclude object data, real-person user names, logins, configuration values, add-in inventory and VAF inventory. The read-only discovery command needs no approval file or provisioning guard. All write guards stay closed. This extension changes no other phase gate. Narrow extension approved by Harry, 2026-11-18: demo Step 11b may also proceed before those prerequisites. It permits a ZZ_SPIKE_ blueprint with two workflows, three classes and one property to be checked, planned, approved, applied, read back, discovered (read-only) and rolled back on testVault only, through the existing step 8 pipeline, to validate read-only workflow discovery. Same guards, same journal, same rollback, same name and GUID check as the rest of D52. No entry transition, no users, no groups, no permissions, no add-ins. This extension changes no other phase gate. Narrow extension approved by Harry, 2026-11-18: demo Step 12a (offline impact analysis over saved read-only discovery output) may proceed before those prerequisites. It reads only files that the discovery command wrote under local\discovery\, makes no vault or server connection and no vault write, and may write the two local impact output files. This extension changes no other phase gate. Narrow extension approved by Harry, 2026-11-18: demo Step 13b may also proceed before those prerequisites. It permits the ZZ_SPIKE_ blueprint blueprints\spikes\implicit-class-properties.json to be checked, planned, approved, applied, read back, discovered (read-only) and rolled back on testVault only, through the existing step 8 pipeline, to validate properties on an object type's implicit class. Same guards, same journal, same rollback, same name and GUID check as the rest of D52. No users, groups, permissions or add-ins. This extension changes no other phase gate. Narrow extension approved by Harry, 2026-11-18: demo Step 13b3 may proceed before those prerequisites for offline implementation and testing of only `scripts\spikes\diag-class-associations.ps1` and the implicit-class association rollback-order change in `scripts\bridge-apply.ps1`. The diagnostic is read-only, resolves the class by name, and may write its redacted output only under `local\discovery-diag\`; Harry runs it. The rollback change applies only when the implicit class and parent object type are journal-owned and the same rollback removes that object type; it records that the association goes with the parent object type and removes the object type before the bridge-owned property. Apply behavior, journal format, and other phase gates do not change. Narrow extension approved by Harry, 2026-11-19: demo Step 15a may proceed before those prerequisites for offline implementation and a later human-run testVault cycle of a ZZ_SPIKE_ workflow with one notification action on one state and one empty ZZ_SPIKE_ group declared in the same blueprint. The bridge creates and journals the group and removes it only after removing the workflow. This is an exception to D55(c) only for this group and combined plan; other D55 controls remain. The plan is bound to the recorded testVault name and GUID, dry run remains the default, and writes require typed testVault confirmation plus apply and rollback approvals. Use the legacy IStateAdmin notification members and verify them by readback. Unsupported action types must be configured by hand. This extension changes no other phase gate. Narrow extension approved by Harry, 2026-11-19: demo Step 14c may proceed before those prerequisites for offline implementation and fake-adapter testing of rolled-back journal readback only. In `scripts\bridge-apply.ps1`, readback checks that every journal item is absent when status is `rolledBack`; an absent `implicitClass`, `implicitPropertyDef` or `ownerPropertyDef` whose parent object type has `removedAt` is reported as `removed with parent`; a present item is a mismatch. Journal format, write behavior and all other phase gates remain unchanged. Narrow extension approved by Harry, 2026-11-19: demo Step 15b may run offline implementation and a later human-run testVault cycle that proves notification delivery. Scope: the Step 15a workflow and notification; the ZZ_SPIKE_ recipient group with exactly one existing vault user as member, named in the blueprint (no login or user is created, changed or deleted); one ZZ_SPIKE_ class on the Document object type bound to that workflow; and one ZZ_SPIKE_ test object without files, created by a spike script with its own typed testVault approval, moved by the manual transition, and destroyed with all versions in rollback before the structure rollback. The spike script writes a journal and destroys only the object it created. Server notification and e-mail settings are checked by Harry in M-Files Admin and are never read or changed by the bridge. Delivery is confirmed by Harry from the recipient mailbox. No message content or e-mail address appears in a report. This extension changes no other phase gate. Narrow extension approved by Harry, 2026-11-19: demo Step 15b Stage A may run offline implementation and a later human-run call on testVault of IVaultNotificationOperations.SendCustomNotification to one existing vault user named at run time (not in the repository), with no substitute users, no external recipients and fixed ZZ_SPIKE_ subject and body. Dry run is the default; the send needs a typed testVault confirmation. No vault structure, content, user, login or server setting is created, changed or deleted. Delivery is confirmed by Harry from the mailbox; no message content or e-mail address appears in a report. This extension changes no other phase gate. Narrow extension approved by Harry, 2026-11-21: demo Step 17d may run offline implementation and testing of fixed-group state permissions and transition permissions, and a narrow correction of two confirmed collection defects. Scope: (a) optional `states[].permissions` and `transitions[].permissions` in the blueprint, schema and checker, with group principals only, resolved by name; (b) a reuse-only mode for a declared group that refuses a missing group; (c) plan, apply, journal, readback and rollback for the owned workflow of a ZZ_SPIKE_ spike blueprint, behind a closed scope guard like the one for the Step 15a notification; (d) the correction of two defects in `scripts\bridge-plan.ps1` (malformed checker error list) and `scripts\bridge-apply.ps1` (class association comparison and readback), each with a focused offline regression. No property-based principal, no automatic transition, no precondition, no assignment, no user, login or group creation or change, no add-in or configuration write, no vault or server connection. A later human-run testVault cycle of the approved ZZ_SPIKE_ blueprint (check, plan, approve, apply, readback, discovery, rollback, readback, discovery) needs its own decision. The existing gates stay unchanged: checker 22 of 22 and planner 20 of 20 byte-identical to wp0-run-2. This extension changes no other phase gate. Narrow extension approved by Harry, 2026-11-21: demo Step 17e-prep2 may run offline implementation and fake-adapter testing, and a later human-run testVault cycle, of a groups-only security plan that creates exactly two empty ZZ_SPIKE_ user groups, `ZZ_SPIKE_Permission_Readers` and `ZZ_SPIKE_Permission_Editors`, declared in `blueprints\spikes\state-permissions-groups.json`. Scope: (a) a closed scope guard in `scripts\bridge-apply.ps1`, opened by an explicit switch, that accepts only a plan of exactly these two `userGroup` create items with no members and no other item; (b) apply, journal, readback and rollback for that plan; rollback removes each group only when it is journal-owned, its name matches, and it has no members, otherwise it keeps the group and reports; (c) the same name and GUID check, dry-run default, `bridge-approve.ps1` approval with typed testVault, and SECURITY CHANGES section as the rest of D52 and D55. Reuse the proven `AddUserGroupAdmin` and `RemoveUserGroupAdmin` calls from Step 15a. No membership, user, login, permission, workflow or metadata change in this plan; no change to the Step 15a, PersonGroup or Step 17d paths. This extension changes no other phase gate; checker 22 of 22 and planner 20 of 20 stay byte-identical to wp0-run-2. Narrow extension approved by Harry, 2026-11-21: demo Step 17e may run a human-run testVault cycle of the approved ZZ_SPIKE_ blueprint `blueprints\spikes\state-permissions.json` (check, plan, approve, apply with `-OpenPermissionGuard`, readback, discovery, rollback, readback, discovery), with the two `ZZ_SPIKE_Permission_` groups reused and unchanged. Same guards, journal, rollback, name and GUID check as the rest of D52. No property-based principal, no automatic transition, no precondition, no user, login, group or membership change. This extension changes no other phase gate. Narrow extension approved by Harry, 2026-11-21: demo Step 17e-fix may run offline implementation and testing of (a) a read-only diagnostic `scripts\spikes\diag-workflow-acl.ps1` that resolves testVault by name and then by its recorded GUID, resolves workflow `ZZ_SPIKE_WF_Permissions` by name, and reads the `StateACL` of each of its states and the `AccessControlList` of each of its transitions member by member, reporting for each call whether it succeeded, the returned type name, the entry count, the principal IDs and the permission values; it writes its output only under `local\discovery-diag\`, contains no user names or configuration values, and writes nothing to the vault or server; and (b) the correction of `Get-WorkflowPermissionSnapshot` in `scripts\bridge-apply.ps1` so that it reads the ACL shape the server returns, with an offline regression test on that shape. Amended by Harry, 2026-11-21, after the diagnostic: the correction in (b) may instead be made at the readback call site in `Test-WorkflowReadback` (the state `StateACL` or transition `AccessControlList` is read by direct assignment, so that PowerShell does not unroll the enumerable ACL), with an offline regression test that feeds an enumerable ACL. After Harry confirms M-Files Admin is online, the diagnostic and `bridge-apply.ps1 -Readback` for plan 382b3f8c may be run against testVault. No change to apply, journal format, rollback or any other path, and no vault write. This extension changes no other phase gate; checker 22 of 22 and planner 20 of 20 stay byte-identical to wp0-run-2. Narrow extension approved by Harry, 2026-11-21: demo Step 17f may run offline implementation and fake-adapter testing, and a later human-run testVault cycle, of the workflow state 'Set permissions' action for one ZZ_SPIKE_ spike blueprint. Scope: (a) an optional `states[].actions` entry of type `setPermissions` in the blueprint, schema and checker, with fixed group principals resolved by name (read, edit, delete and change-permissions values Allow, Deny or NotSet) and an optional `discardAutomaticPermissions` Boolean; (b) plan, apply, journal, readback and rollback for the owned workflow of that blueprint, behind a closed scope guard opened by an explicit switch, writing only `IStateAdmin.ActionSetPermissions` and `IStateAdmin.ActionSetPermissionsDetailedDefinition` (`Permissions`, `DiscardsAutomaticPermissions`), each member checked by reflection first; (c) readback that reads the action and its ACL back from the server, with the ACL read by direct assignment (Step 17e-fix pattern), and a check of what the server stores in `ActionSetPermissionsDefinition`. The groups are the two `ZZ_SPIKE_Permission_` groups, reused (mode reuse) after the proven groups-only plan creates them in its own plan, and removed by that plan's rollback after the workflow. No property-based principal or pseudo-user, no object or document creation, no enforcement test, no write of `StateACL` or `InOutPermissions`, no other action type, no user, login or membership change. Enforcement on a test object and property-based principals (ACME 1.3.8) each need their own decision. Same name and GUID check, dry-run default, console approval with typed testVault, and journal as the rest of D52. This extension changes no other phase gate; checker 22 of 22 and planner 20 of 20 stay byte-identical to wp0-run-2. Narrow extension approved by Harry, 2026-11-22: demo Step 17g may run offline implementation and fake-adapter testing, and a later human-run testVault cycle, of automatic workflow transitions with one property-value criterion, for one ZZ_SPIKE_ spike blueprint. Scope: (a) the existing `transitions[].automatic` and `transitions[].condition` (`property`, `operator`, `value`) blueprint fields, with checker rules that the property is declared or resolved by name, is Integer or Floating, the value is a number of that type, the operator is one of `>`, `<`, `>=`, `<=`, `=`, `!=`, and no `function` or `trigger` is used; (b) plan, apply, journal, readback and rollback for the owned workflow of that blueprint, behind a new closed scope guard opened by an explicit switch, writing only `IStateTransition.TriggerMode` (`MFASTModeCriteriaFulfilled`) and `IStateTransition.TriggerCriteria` (one `SearchCondition`: property-value `Expression`, `MFConditionType`, `TypedValue` of the property's data type), each member checked by reflection first; fixed-group transition permissions are reused unchanged from Step 17d; (c) readback that reads the mode and the criterion back from the server and compares property, operator, data type and value, with any collection read by direct assignment (Step 17e-fix pattern). The blueprint holds one ZZ_SPIKE_ Floating property created by the plan, one ZZ_SPIKE_ workflow with four states, two automatic and two manual transitions, and the two `ZZ_SPIKE_Permission_` groups reused (mode reuse) after the proven groups-only plan creates them; rollback removes the workflow, then the property, then the groups plan is rolled back. No object or document creation, no runtime routing test, no class, no entry transition, no state action, no state precondition, no `daysTo` or assignment trigger, no `EvaluationOrderNumber` write, no property-based principal, no user, login or membership change. Runtime routing on a test object needs its own decision. Same name and GUID check, dry-run default, console approval with typed testVault, and journal as the rest of D52. This extension changes no other phase gate; checker 22 of 22 and planner 20 of 20 stay byte-identical to wp0-run-2; the existing workflow, permission, groups and Set-permissions guards are not changed. Narrow extension approved by Harry, 2026-11-22: demo Steps 18b and 18c may proceed before those prerequisites. An existing entry transition was read on testVault (Harry's throw-away Admin workflow, 2026-11-22 09:44) and returned by `IWorkflowAdmin.StateTransitions` with `FromState` 0, correlated with the Admin view. Step 18b may implement and test offline only a guarded entry transition for one newly created `ZZ_SPIKE_` workflow with two `ZZ_SPIKE_` states and one `ZZ_SPIKE_` entry transition (`blueprints\spikes\entry-transition.json`). The complete plan contains no other items, ordinary transitions, state actions, users, groups, permissions, add-ins or configuration. The observed marker is taken from that read, not assumed from the DLL or fixture. Step 18c may run the approved blueprint through check, vault-bound plan, approval, apply, readback, read-only discovery, separately approved rollback, readback and discovery on testVault only, looked up by name and checked by the recorded GUID. Dry run remains default; each live write requires its own single-use approval and typed testVault confirmation. Journal and rollback own only the new workflow and its children; foreign changes are never removed without Harry's approval. M-Files Admin must be confirmed online before each vault-connected operation. Stop on any mismatch; prove final structure equals the starting state. This extension changes no other phase gate; checker 22 of 22 and planner 20 of 20 stay byte-identical to wp0-run-2. Narrow extension approved by Harry, 2026-11-22: demo Step 17h may run offline implementation and fake-adapter testing, and a later human-run testVault cycle, of workflow state preconditions that require property values, for one ZZ_SPIKE_ spike blueprint. Scope: (a) an optional `states[].preconditions` array in the blueprint, schema and checker, each entry `{ property, operator }` with the property declared in the blueprint and resolved by name and the operator `isNotMissing` only; (b) plan, apply, journal, readback and rollback for the owned workflow of that blueprint, behind a new closed scope guard opened by an explicit switch, writing only `IStateAdmin.Preconditions` (`PropertyConditions = true`, `PropertyConditionsDefinition` with one `SearchCondition` per entry: property-value `Expression`, `MFConditionTypeIsNotMissing`, `TypedValue` set to null of the property's data type), each member checked by reflection first; (c) readback that reads the preconditions back from the server and compares the enabled flag, count, property, operator and data type, with collections read by direct assignment (Step 17e-fix pattern). The blueprint holds two ZZ_SPIKE_ Date properties created by the plan and one ZZ_SPIKE_ workflow with two states and one manual transition; rollback removes the workflow, then the properties. No object or document creation, no enforcement test, no other operator, no postcondition or VBScript condition, no group, permission, state action, class, user, login or membership change. Enforcement on a test object needs its own decision. Same name and GUID check, dry-run default, console approval with typed testVault, and journal as the rest of D52. This extension changes no other phase gate; checker 22 of 22 and planner 20 of 20 stay byte-identical to wp0-run-2; the existing guards are not changed. Narrow extension approved by Harry, 2026-11-22: demo Step 17i may run offline implementation and fake-adapter testing, and a later human-run testVault cycle, of a workflow state 'create separate assignment' action with fixed-group assignees and an automatic transition triggered by assignment completion, for one ZZ_SPIKE_ spike blueprint. Scope: (a) an optional `states[].actions` entry of type `createAssignment` (`title`, optional `description`, `assignees` as fixed group names resolved by name, reuse-only) in the blueprint, schema and checker, and the existing `transitions[].condition.trigger` value `allAssignmentsCompleted` only; (b) plan, apply, journal, readback and rollback for the owned workflow of that blueprint, behind a new closed scope guard opened by an explicit switch, writing only `IStateAdmin.ActionCreateSeparateAssignment` and `ActionCreateSeparateAssignmentDefinition` (`Title`, `Description`, `AssignedTo`) and `IStateTransition.TriggerMode` (`MFASTModeAssignmentComplete`), each member checked by reflection first; (c) readback of the action and assignees from the server (collections by direct assignment, Step 17e-fix pattern) and of the trigger mode, and a read-only observation of the default assignment class's `AnyAssigneeCompletes`. The groups are the two `ZZ_SPIKE_Permission_` groups, reused after the proven groups-only plan creates them. Rejection is a manual transition back to draft (Harry's decision D3, labelled deviation from ACME 1.3.5). No approval-type assignment, no rejection trigger, no property-based assignee, no deadline, no monitors, no object or assignment creation, no change to any assignment class, user, login or membership. Runtime behaviour on objects needs its own decision. Same name and GUID check, dry-run default, console approval with typed testVault, and journal as the rest of D52. This extension changes no other phase gate; checker 22 of 22 and planner 20 of 20 stay byte-identical to wp0-run-2; the existing guards are not changed. Narrow extension approved by Harry, 2026-11-22: demo Step 17j may run offline implementation and fake-adapter testing, and a later human-run testVault cycle, of automatic workflow transitions with one date criterion using the days-to function, for one ZZ_SPIKE_ spike blueprint. Scope: (a) the existing `transitions[].condition` fields `property`, `function` (`daysTo` only), `operator` and `value`, with checker rules that the property is declared once as Date and the value is an integer; (b) plan, apply, journal, readback and rollback for the owned workflow of that blueprint, behind a new closed scope guard opened by an explicit switch, writing only `IStateTransition.TriggerMode` (`MFASTModeCriteriaFulfilled`) and `IStateTransition.TriggerCriteria` (one `SearchCondition` whose `Expression` is set by `SetPropertyValueExpression` with a `DataFunctionCall` set by `SetDataDaysTo`, an `MFConditionType`, and an Integer `TypedValue`), each member checked by reflection first; the Step 17g criteria path stays unchanged for plain property criteria; (c) readback that reads the mode and criterion back from the server and compares property, data function, operator, data type and value. The blueprint holds one ZZ_SPIKE_ Date property created by the plan and one ZZ_SPIKE_ workflow with three states and two automatic transitions; rollback removes the workflow, then the property. No state action, group, permission, object or document creation, no timing test, no user, login or membership change. Firing on objects needs its own decision. Same name and GUID check, dry-run default, console approval with typed testVault, and journal as the rest of D52. This extension changes no other phase gate; checker 22 of 22 and planner 20 of 20 stay byte-identical to wp0-run-2; the existing guards are not changed. Narrow extension approved by Harry, 2026-11-22: demo Step 17k may run offline implementation and fake-adapter testing, and a later human-run testVault cycle, of common views for one ZZ_SPIKE_ spike blueprint. Scope: (a) an optional top-level `views` array in the blueprint, schema and checker: each view with a ZZ_SPIKE_ name, `common` true, property-value conditions on the workflow state or on a blueprint property (values resolved by name), and at most one grouping level on a blueprint lookup property; (b) plan, apply, journal, readback and rollback behind a new closed scope guard opened by an explicit switch, writing only `IVaultViewOperations.AddView` with `IView.Name`, `Common`, `ViewType` (normal), `SearchConditions` and `Levels` (`ExpressionEx` with a property-value `Expression`), each member checked by reflection first, and `RemoveView` in rollback for journal-owned views only; (c) readback of each view by ID with `GetView`, comparing name, common flag, conditions and grouping level, and after rollback that each view ID is absent. The blueprint holds one ZZ_SPIKE_ value list with items, one ZZ_SPIKE_ lookup property, one ZZ_SPIKE_ workflow with four states and one manual transition, and two ZZ_SPIKE_ views; rollback removes the views first, then the workflow, property and value list. People fields stay Employee lookups (Harry's decision D1 (c)); the 'My Service Agreements' view is a later step and a labelled deviation. No 'current user' condition, no folder UI state or column settings, no view permissions, no object creation, no change to any existing view. Same name and GUID check, dry-run default, console approval with typed testVault, and journal as the rest of D52. This extension changes no other phase gate; checker 22 of 22 and planner 20 of 20 stay byte-identical to wp0-run-2; the existing guards are not changed. Amended by Harry, 2026-11-22, after the Step 17k live apply: the bridge property create path sets `IPropertyDef.ObjectsSearchableByThisProperty` to true for every property it creates (the M-Files Admin default), checked by reflection first, and readback compares it. This applies to all blueprints, not only spikes; it changes no other field, guard or phase gate. Properties the bridge did not create are never changed. Checker 22 of 22 and planner 20 of 20 stay byte-identical to wp0-run-2. Narrow extension approved by Harry, 2026-11-22: demo Step 17l may run offline implementation and fake-adapter testing, and a later human-run testVault cycle, of automatic property values for one ZZ_SPIKE_ spike blueprint. Scope: (a) an optional `propertyDefs[].automaticValue` with type `autoNumber` (increment) or `placeholders` (an expression whose property names are declared in the blueprint) and an optional `classes[].nameProperty`, in the blueprint, schema and checker; (b) plan, apply, journal, readback and rollback behind a new closed scope guard opened by an explicit switch, writing only `IPropertyDef.AutomaticValueType`, `IPropertyDefAdmin.AutomaticValue` (`ANSIncrement` or `CVSExpression`), `IPropertyDef.UpdateType` as the server requires, and the class `NamePropertyDef`, each member checked by reflection first; (c) readback of the automatic value type, increment or expression and the class name property. The blueprint holds ZZ_SPIKE_ properties, one ZZ_SPIKE_ value list and one ZZ_SPIKE_ class on the Document object type, all created by the plan; rollback removes the class, then the properties, then the list. No VBScript, no default value, no lookup filter, no object creation, no change to existing properties or classes. Same name and GUID check, dry-run default, console approval with typed testVault, and journal as the rest of D52. This extension changes no other phase gate; checker 22 of 22 and planner 20 of 20 stay byte-identical to wp0-run-2; the existing guards are not changed. |
| D53 | One further throwaway spike is allowed on testVault, under the same limits as D50 (Harry, 2026-11-12): a ZZ_SPIKE_ class on a ZZ_SPIKE_ custom object type (RealObjectType true), created, read back (the class's object type, associated properties with required flags, workflow link), and removed in reverse order with counts asserted. It may run before the Phase 1 gate. The spike script is not part of the bridge. |
| D54 | Section 3 classifies the pipeline by role: Conformity is validation, Approbation is the business process, Replicator is integration. Conformity is described as largely a Xerox standard design with minimal customer variation, and Approbation as the customer-specific component. The ERP list in Section 3 is a placeholder that grows: Vision first, then Acomba, Maestro and Avantage, all four being targets; other ERPs are added when Harry names them. Adding an ERP does not change D36 or D37 (Harry, 2026-11-13). | Harry, 2026-11-13 |
| D55 | Demo track, user provisioning (Harry, 2026-11-15). The target for the Acme demo is that the bridge provisions what an approved plan lists, and Harry creates nothing by hand in M-Files Admin after approval. Vault level: user groups and group memberships follow the standard blueprint, plan, approval, apply, readback and rollback pipeline, with a SECURITY CHANGES section in the plan and their own approval wording. Server level: on the server that hosts `testVault` only, the bridge may create the login accounts and vault users that an approved plan lists, when they do not already exist. Conditions: (a) the plan first checks whether each login and vault user exists, reuses those that do, and marks each item REUSE or CREATE; (b) nothing is created without Harry's approval in the console (`bridge-approve.ps1`, typed vault name); a plan display or a chat reply is never an approval; (c) security changes are a separate plan from metadata and workflow changes, with the counts in the approval wording; (d) no password, key or token enters a blueprint, plan, journal, log, report or the repo (rule 6), and the credential method is designed and approved before any spike; (e) every API member is checked by reflection first (rule 14); (f) rollback removes only the logins, vault users and memberships the bridge created, from the journal; an existing login is never enabled, changed or deleted; (g) environment governance (whether the server is shared, license seats and capacity) belongs to the administrator and is not a bridge check or a gate; amended by Harry on 2026-11-17: the `testVault` server is Harry's local development and demonstration server and is not shared; (h) the capability is design only until Harry approves its design, and it is presented as bridge-supported only after apply, readback and rollback are proven on the tested M-Files version. If it is not proven before the demo freeze, Harry creates the users by hand and says so openly. Not included: authentication configuration, password policy, identity provider settings, vault creation, and any other server or vault. The Acme requirements (`docs/ACME-REQUIREMENTS.md`, section 1.2) name eight people and their roles; they do not state how logins are created. To be revisited for vault re-use and AI-assisted provisioning. | Harry, 2026-11-15 |
| D56 | Purpose of the Acme demonstration (Harry, 2026-11-16; widened the same day). Two things are kept apart. (1) The Acme business requirements (`docs/ACME-REQUIREMENTS.md`) are the scenario. (2) The demonstration objective is wider than the scenario: to show how an AI-driven MCP Bridge can understand, expose, validate, plan and administer an M-Files solution through natural language, across the M-Files platform, in one conversational interface and one approval-controlled pipeline (analyze, plan, validate, present the change plan, administrator approval, execute, verify, report). Acme is the primary demonstration vehicle because its requirements exercise several domains at once (security, metadata structure, workflows, user experience). The demonstration is not limited to what the requirements text names: metadata card analysis, add-in discovery, VAF application analysis, property calculator analysis, configuration discovery, dependency mapping and impact analysis may be demonstrated where available. Target demo capability, user provisioning (under D55, conditions unchanged): the AI detects missing users, prepares a security plan, the administrator approves, the bridge creates the login accounts, vault users and memberships, and validates the result. Status: not implemented, maturity level 0, planned; demonstration time may be extended for it (Harry). Labelling rule: every capability shown or named carries its maturity level from the coverage tracker in `docs/stepsTodemo.md`: 0 discovered, 1 blueprintable, 2 plannable, 3 applied once, 4 readback and rollback proven. Nothing is represented as a supported provisioning capability unless proven by implementation and validation (level 4); a read-only capability is shown as working only after it has been run and its output checked. A chat reply is never the approval; `bridge-approve.ps1` is. These maturity levels are not the four levels of capability in section 2.4. The domain map is `docs/VISION-FULL-COVERAGE.md`. | Harry, 2026-11-16 |
| D57 | Demo extension (Harry, 2026-11-16). The Acme demonstration is no longer tied to a fixed date. Readiness is capability-based: the demonstration continues to evolve until it consistently demonstrates the administration, creation, verification and automation scenarios in the approved requirements. No capability is presented as fully operational until its planning, approval, execution, verification and rollback have been validated by testing (maturity level 4). User and login provisioning stay in scope; login account creation is not deferred for schedule reasons and is implemented when it meets the same approval-controlled, verifiable and recoverable standard as every other capability. User provisioning is a chain, not one capability: login account, vault user, association of the two, group memberships, permissions and roles; each link has its own maturity level. The domains the demonstration is to prove: security and user provisioning, login account management, vault user management, group and membership administration, metadata structure management, workflow administration, application and add-in management, configuration intelligence and analysis, approval-controlled automation. Effect on earlier text: the date-based parts of D55 and D56 ("demo freeze", extended demonstration time) are superseded; the D55 hand-creation fallback applies only if Harry chooses to demonstrate before a link is proven, and is then stated openly. Not changed: the eight D55 conditions, and every rule in section 10; "application and add-in management" is read within rule 9 (no install, remove, enable or disable) until Harry changes that rule. The chain, the rollback dependency rules and the vault-user acceptance tests are in `docs/ACME-FEATURES-DESIGN.md`, section "User provisioning chain". | Harry, 2026-11-16 |
| D58 | User provisioning: build order, dispositions and demo credentials (Harry, 2026-11-16). Build order: (1) membership management; (2) vault user creation on an existing login; (3) login account creation; (4) vault user creation on a newly created login; (5) end-to-end provisioning (create login, create vault user, associate, assign memberships); (6) verification; (7) rollback validation. A created login alone is not the proof point; the full chain is. Dispositions are in scope for reconciliation, not creation only: login accounts `Create`, `Skip`; vault users `Create`, `Update`, `Skip`; memberships `Add` (create), `Remove`, `Retain` (skip). `Skip` means the item exists and is already correct, so nothing changes; it never means an item that could not be handled, which still fails the plan. `Update` and `Remove` act on items the bridge did not create, so each one is listed item by item in the SECURITY CHANGES plan with its before and after, the journal keeps the before state, and rollback restores it. An existing login account is still never enabled, changed or deleted (D55 condition f). Demo and testing credentials only: the login identifier is the person's first initial and last initial in lower case (Harry Joseph gives `hj`); two people with the same initials fail the plan. Initial password: see D60 (demo formula; replaces the earlier "generated by the bridge" and "typed by the administrator" wording). Production credential generation, password policy, lifecycle management and identity integration are out of scope. Every write still needs the console approval. | Harry, 2026-11-16 |
| D59 | Demo boundary and execution model (Harry, 2026-11-16). (1) Boundary. The primary objective of the Acme demonstration is to validate and showcase MCP Bridge administrative capabilities, not to deliver a production-ready identity management solution. It is a controlled proving ground: workflows, approval patterns, verification methods and reconciliation logic proven here may later inform reusable vault provisioning and AI-assisted deployment. Demonstration-specific security decisions (temporary password handling, credential entry mechanism, demo login identifiers and similar accommodations) are not promoted to production architecture; future AI-assisted provisioning gets its own security review, requirements and architecture. (2) How demo design decisions are judged: ability to demonstrate bridge capability; safety within the controlled demo environment; administrator approval and oversight; verification and auditability; ease of demonstrating end-to-end administration. A design is not rejected only because it would be insufficient for a production platform. Production-hardening concerns are recorded separately as future provisioning-platform considerations (`docs/ACME-FEATURES-DESIGN.md`), unless they directly affect the safety of the demo environment. (3) Execution model. The approved requirement for login provisioning is: the administrator requests it; the bridge generates an execution plan; the administrator reviews the plan; the administrator supplies the initial password during the approval-controlled execution; the bridge creates the login account, creates the associated vault user, assigns memberships and permissions, verifies the result and reports status. Where execution happens and how the password reaches the bridge (chat-initiated tool, bridge-opened prompt, console, script host or other) is an implementation detail, not a requirement. Running the apply in a local console is not required. The preferred experience is end-to-end conversational and approval-controlled, without a chat-to-console handoff, unless a verified technical limitation of the M-Files API or the bridge architecture is found. Not changed: D55 conditions, D58 password handling (used once, not persisted, logged, displayed or retained), section 10 rules, and the approval act (`bridge-approve.ps1`). | Harry, 2026-11-16 |
| D60 | Demo credential handling (Harry, 2026-11-16). Demo-only credential convention. Not intended for production use. For the Acme demonstration and controlled testing, login creation is part of the user provisioning workflow and uses two formulas. Login identifier: first initial plus last initial, lower case (Harry Joseph gives `hj`, Bill Ward gives `bw`). Temporary password: the same formula, first initial plus last initial, lower case. Demo-only convention: the user is expected to change the password after first login if required. It is a demo simplification, not the future AI provisioning model. During plan generation the bridge displays, per person, the proposed login identifier, the vault user, the memberships and the calculated temporary password, followed by Allow or Decline. On Allow the bridge creates the login account, creates the vault user, associates the two, assigns memberships and verifies the result. On Decline nothing is changed. No password prompt or console entry is needed. This supersedes the password sentences of D58 and step 4 of the execution model in D59. Exception created by this decision, limited to these calculated demo passwords on the server that hosts `testVault`: they may appear in a plan and in the conversation, as an exception to section 10 rule 6 and to D55 condition (d). Every other secret stays under rule 6. The bridge does not write the password to the journal or to a log; it is recalculated when needed. Not changed: the other D55 conditions (g was amended on 2026-11-17 and is no longer a gate), D55 f, and the approval act, which stays `bridge-approve.ps1` as in D59 until Harry changes it. Two people with the same initials fail the plan. Future AI-assisted provisioning, reusable vault deployment and production implementations decide their own credential generation, approval and security models (D59). | Harry, 2026-11-16 |
| D61 | Disable-based person rollback (Harry, 2026-11-17). Superseded by D62 (section 4.8) on 2026-11-19; its disable rules are carried over into D62 as the default and fallback path. | Harry, 2026-11-17 |
| D63 | Config control Phase 2B, Metadata Card Configuration writes (Harry, 2026-11-19). Narrow extension: demo track Config control Phase 2B may run offline implementation and human-run testVault cycles of a spike script in `scripts\spikes\` that writes Metadata Card Configuration through the server's built-in configuration domain (`MFiles.VaultSettings.BuiltInVaultExtensionMethod`, domain `MetadataCard`, operations named by `GetDomain`). testVault only (name, then GUID check). Dry run by default. Each write needs a typed `testVault` in an interactive console and Harry's per-run approval. Before each write, a before-image is saved under `local\` and the live configuration hash must still match it. Rollback saves the before-image. Scope: additive changes only, with `ZZ_SPIKE_` names (`ZZ_SPIKE_PG`, `ZZ_SPIKE_Rule`), referring only to bridge-created items by alias. No direct NVS write, no other domain, no other vault, no bridge MCP tool. Configuration text is never printed or copied into a report. This extension changes no other phase gate. Plan: `docs/programmatic_Config_controlPhase2B-WritePlan.md`. | Harry, 2026-11-19 |
| D64 | Config control, SQL Query Vault Application configuration writes (Harry, 2026-11-21). Narrow extension and a narrow exception to section 10 rule 9 for this spike only: demo track may run offline implementation and human-run testVault cycles of a spike script in `scripts\spikes\` that writes the SQL Query Vault Application configuration through that add-in's own configuration domain (Domains entry `Docned.SQL.VaultApplication.MFEventHandlerVaultExtensionMethod`, operations named by `GetDomain`: `GetConfiguration`, `SaveConfiguration`). The add-in is not installed, removed, enabled, disabled or upgraded. testVault only (name, then GUID check). Dry run by default. Each write needs a typed `testVault` in an interactive console and Harry's per-run approval. Before each write, a before-image is saved under `local\` and the live configuration hash must still match it. Rollback saves the before-image. Scope: one `WorkflowConfiguration` named `ZZ_SPIKE_SQL`, `Enabled` off, bound only to a bridge-created `ZZ_SPIKE_` workflow and state by name; one `SQLCall` with Windows authentication, no `Login`, no `Password`, and a placeholder server and database; no query is executed. Section 10 rule 6 applies in full: no credential is written, printed, logged or stored, and a before-image that holds a credential stops the run. No direct NVS write, no other add-in, no other domain, no other vault, no bridge MCP tool. Configuration text is never printed or copied into a report. This extension changes no other phase gate. | Harry, 2026-11-21 |
| D65 | Config control, Property Calculator v2 configuration writes (Harry, 2026-11-21). Narrow extension and a narrow exception to section 10 rule 9 for this spike only, on the pattern of D64: demo track may run offline implementation and human-run testVault cycles of a spike script in `scripts\spikes\` that writes the Property Calculator v2 configuration through that add-in's own configuration domain (Domains entry `ConsultingPropertyCalculator.MFEventHandlerVaultExtensionMethod`, operations named by `GetDomain`: `GetConfiguration`, `Validate`, `SaveConfiguration`). The add-in is not installed, removed, enabled, disabled or upgraded. testVault only (name, then GUID check). Dry run by default. Each write needs a typed `testVault` in an interactive console and Harry's per-run approval. Before each write, a before-image is saved under `local\` and the live configuration hash must still match it; the starting configuration is expected to be `{}`. Amendment (Harry, 2026-11-22): the starting configuration may instead hold only the add-in default members `Settings` and `Logging` (no `Classes` and no other member); each such member must be carried unchanged (content-equal) into the candidate, the bridge adds only `Classes`, and the save is read back and compared with the candidate. Harry's approval of building on these defaults counts as the rule 3 approval for this spike. Rollback saves the before-image. Scope: one class rule named `ZZ_SPIKE_PC`, bound by name to a `ZZ_SPIKE_` class created by the bridge pipeline in its own plan, with one automatic value property that writes a fixed text expression into a `ZZ_SPIKE_` text property created by the same plan. The rule is inert: the class holds no objects and the spike creates none. `Validate` may be called on the candidate configuration before the save. No automatic state transition, no e-mail, no object update, no command execution, no other rule, no direct Named Value Storage write, no other add-in, no other domain, no other vault, no bridge MCP tool. Configuration text is never printed or copied into a report. Order: bridge plan for the class and property first; then the spike save, readback and rollback to the before-image; then the bridge rollback of the class and property. This extension changes no other phase gate. | Harry, 2026-11-21 |

---

### 4.8 D62: Person rollback - disable by default, delete when bridge-created and validated

Harry approves this amendment on 2026-11-19. It replaces D61 (2026-11-17), whose disable rules are carried over below.
For the D55 demo track, rollback acts only on journal-owned person accounts.
The default action is disable. Delete is used only when every delete condition below is met.

Ownership (required for any action):
Ownership requires `bridgeCreated`, `priorAbsence` and `rollbackOwned`.
The recorded and current human names must match and start with `ZZ_SPIKE_`.
Never act on the operator's own accounts or an unowned account.

Disable (default, and fallback for any failed delete condition):
Disable the vault user first.
Disable its server-wide login only when no other enabled vault user uses it.
Unknown use keeps an enabled login enabled.
Never re-enable either account.

Delete (only when all conditions hold, checked per account):
(a) The account was created by the plan being rolled back.
(b) The current vault-user to login association matches the journal.
(c) Every group membership of the vault user is bridge-added and journal-owned. An unknown or non-owned membership keeps the person on the disable path.
(d) The login has no active session.
(e) No other vault user on any vault of the server uses the login. Unknown counts as used.
(f) The D62 spike has passed on the tested M-Files version (see Gate).

Deletion order (top down, from the highest-level reference to the lowest: groups, vault user, login):
1. Remove memberships: remove every group membership of the vault user, then validate that no membership remains.
2. Remove the vault user: delete it from the vault, then validate that it no longer exists or is in the deleted state.
3. Remove the login: delete the server login, then validate that it no longer exists.
Memberships are removed before the vault user is deleted. The vault user is deleted before its login.
Validation runs after each step. The next step starts only when the previous validation passed.
The order is never inverted. It is the order of the existing recovery engine.

Fallback, recorded in the journal:
If step 1 fails or its validation fails, stop deleting for that person and disable the vault user and the login.
If step 2 fails or its validation fails, disable the vault user and the login.
If step 2 passed and the login fails a delete condition, or step 3 fails or its validation fails, disable the login.
Each fallback records `disabledFallback` with the failed step and the reason.
A partial delete is never retried or reversed automatically. Never undelete an account during rollback.

Plan and approval: the rollback plan lists each person with the intended action (DELETE or DISABLE) and the fallback DISABLE.
Execution still needs separate, single-use console approval, typed `testVault` confirmation and the explicit provisioning guard.
Dry run remains the default.

Journal and readback: keep journal entries, IDs and audit history.
Record per account the outcome `deleted` with `removedAt`, `disabled`, or `disabledFallback` with the reason.
Readback treats a deleted login as matched when absent, and a disabled account as matched when it exists and is disabled.
Readback of a deleted vault user follows the behavior proven in the D62 spike.

Re-creation: a later plan for the same person must not reuse an earlier bridge-owned record by undelete until the D62 spike shows how IDs and provenance behave; until then such a plan fails rather than undeletes.

Gate: delete becomes available only after one isolated `ZZ_SPIKE_` spike on `testVault` proves create, validate, delete, readback and re-creation. Until then rollback disables only.
Accounts disabled under D61 stay journal-owned and may be deleted under these conditions by their own rollback-approved plan.

This amendment overrides only the person-deletion wording and owned-login modification prohibition in D55(f), D58 and section 10 rule 8, for journal-owned accounts.
Pre-existing logins and vault users remain unchanged.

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
  "valueLists":  [ { "key": "", "name": "", "aliases": [], "items": [],
                     "source": "extracted|derived|designed", "evidence": "" } ],
  "objectTypes": [ { "key": "", "name": "", "pluralName": "", "aliases": [],
                     "source": "extracted|derived|designed", "evidence": "" } ],
  "properties":  [ { "key": "", "name": "", "aliases": [], "dataType": "",
                     "lookup": { "kind": "valueList|objectType", "target": "",
                                 "multi": false, "filter": "" },
                     "source": "extracted|derived|designed", "evidence": "" } ],
  "classes": [
    { "key": "", "name": "", "aliases": [], "objectType": "",
      "properties": [ { "property": "", "required": "no|always|fromState",
                        "fromState": "" } ],
      "workflow": "", "workflowMode": "none|default|forced",
      "source": "extracted|derived|designed", "evidence": "" }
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

13. **Dependency order.** Every reference resolves to an item earlier in this order: value lists, object types, properties, workflows, classes. An item that refers to something missing is an error (D47).
14. **Source labels.** Items from a design by prompt carry `source` and `evidence` (D46). They are kept in the blueprint for review. A reader that exports a vault leaves them empty.
15. **Class properties and filters.** A class lists each property with a required flag. `fromState` names the state from which it is required, and that rule belongs to the workflow. A lookup `filter`, such as "only members of a group", is refused with `E_UNSUPPORTED` until describe lists it.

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
| FR-55 | A class is created with all its properties and its workflow link in one call. If any property cannot be added, nothing is created for that class and it is reported as skipped (D48). |
| FR-56 | The bridge sets the class-to-workflow link (none, default, or forced) during apply. Readback must show the workflow on the class. A missing link marks the class as failed, even if the class and the workflow both exist (D45). |
| FR-57 | Structure tools are create-only (D48). An existing item is reused. An existing item that differs is reported, never changed. An external-source object type is refused with the reason (F63). |
| FR-59 | The compare after apply covers value lists, object types, properties, classes with their property lists and required flags, and the class-to-workflow link. A deliberate mismatch must be caught. |

### 9.4 Design by prompt (G1)

| ID | Requirement |
|---|---|
| FR-16 | A master prompt turns a prompt or pasted requirements into a valid blueprint. |
| FR-17 | The AI starts from a template blueprint where one fits (Conformity, later Approbation) and changes only what the request needs. |
| FR-18 | The AI labels each element as Confirmed, Assumption, Recommendation, or Open question, and asks when a material fact is missing. |
| FR-19 | The AI may only use capabilities the describe command reports. A request beyond them is declined with the reason. |
| FR-20 | Together with the blueprint, the AI produces a readable diagram of the workflow for review. |
| FR-58 | The AI labels every proposed structure item Extracted, Derived, or Designed, with its evidence. Derived and Designed items need approval before a blueprint is produced (D46). |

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
| FR-40 | Apply card and add-in configuration changes on `testVault` by plan and approval, in drill-down mode or paste mode, with a before and after diff. Changes that reach an outside system (ERP, SQL, API) are never applied unattended. |
| FR-41 | Paste mode check, run before any JSON is pasted: (1) it parses; (2) every rule matches a recorded choice, and any rule that does not is flagged as unrecognised and held until Harry confirms it by name; (3) every property, class, and alias it names exists in the vault; (4) a before and after diff is shown. After the paste and save, the bridge reads the configuration back and reports any difference from what was intended. The look in the M-Files client stays a manual check by Harry. |
### 9.10 Integrations: SQL, Replicator, ERP (G10)

Read-only. Scope by level: Understand (describe each flow), Analyze (where-used and impact, including stale data), Recommend (options, reuse first), Customize (vault-side settings only, by plan and approval, on `testVault`). Out of scope: building or changing the Replicator service, writing to SQL or the ERP.

| ID | Requirement |
|---|---|
| FR-49 | Integration map. For each SQL call a vault makes, record: where it fires (state, transition, add-in, script); its inputs (properties it reads); its outputs (properties it sets); the tables and columns it touches; the target database; whether it reads or writes; and what the workflow does if it returns nothing or fails. Every line is marked stated or inferred. The same record is kept for each call from Approbation to the ERP. |
| FR-50 | Replication flow record. Record the source (ERP), the service, the schedule (24 hours), the push trigger, the target (Replication vault), what is replicated, what reads it, and what the freshness limit means for the workflow. Anything not read stays Unknown. |
| FR-51 | Extend the trace command (FR-45, FR-46) to SQL calls and replicated data, so it answers: which states depend on a lookup; what happens when the lookup finds nothing; what a change to a property or alias affects in a SQL call; and what happens when a customer is added or deleted in the ERP before the Replicator has run. |
| FR-52 | Extend the check command (FR-39) to the map: a SQL call that names a property or alias that does not exist; a call whose target database differs from the target environment; an error route that has no exit; a lookup that has no empty-result route. |
| FR-53 | Data handling. The AI and the bridge work from query text, schema extracts, and configuration only. No row data, no credential, and no connection string enters a blueprint, a result, a report, or an audit folder. Placeholders such as `{{SQL_CONNECTION}}` are used. The secret scan (R13) covers the integration map. |
| FR-54 | Boundary. The bridge does not write to SQL, the ERP, the Replicator service, or the Replication vault's source data. A change that reaches them is a described recommendation, and Harry makes it by other means. |

---

## 10. Safety and operating rules

These apply to every phase and every run.

1. **Vaults.** The bridge writes only to `testVault`. Reference vaults such as CONFORMITY_3.05 are read-only. No other vault is a write target until Harry names it. The clean vault for the Acme replication (step 4.7) is named by Harry (Q8).
2. **Writes on `testVault`.** Creating objects the current step calls for is allowed. Changing or deleting anything the bridge did not create needs Harry's approval first.
3. **Dry run is the default.** A write needs the apply or rollback command, run on purpose.
4. **Legacy scripts.** Never run `build-acme-solution.ps1`, `test-acme-solution.ps1`, or `push-to-vault.ps1`.
5. **ProvisioningAI is frozen.** Read it. Never change it.
6. **Credentials.** Never print, log, or store a password, key, or token. Record login names only. Scan every audit folder and blueprint folder. One exception, demo only: the calculated temporary passwords of D60 may appear in a plan and in the conversation.
7. **Secrets file.** `local/` is listed in `.gitignore` before anything is put in it. Never copy its contents into a report, a blueprint, or an audit folder.
8. **Logins.** Reuse existing server logins. Never enable or change one, and never delete one the bridge did not create. Creating a login account or a vault user is allowed only under D55: the demo track, the server that hosts `testVault`, by plan and Harry's approval, never unattended. Everywhere else, never create one. A login or vault user the bridge created is disabled on rollback, or deleted under D62.
9. **Add-ins.** Harry installs them. Never install, remove, enable, or disable one. Never reconfigure one before Phase 9 part B. In part B, add-in configuration may be written on `testVault` only, by plan and approval, never unattended. Turning on a feature inside an installed add-in's configuration is a configuration change. It is not the same as enabling the add-in.
10. **Customer data.** No customer blueprint, customer name, or customer rule is stored in this repo.
11. **Git.** No commit, push, or `git add` unless Harry asks.
12. **Encoding.** Bridge `.ps1` files stay pure ASCII with no BOM. Run `scripts/check-ascii.ps1` after every edit. The frozen reference tools named in F14 are not edited and are skipped by the check.
13. **Names, not IDs.** Look everything up by alias or name.
14. **Reflection first.** Check every API member against `Interop.MFilesAPI.dll` before using it.
15. **Stop on surprise.** On any unexpected result, stop, report, and wait.
16. **Documents.** Do not edit this PRD or `docs/ARCHITECTURE.md` unless Harry asks.
17. **Integrations.** SQL, the ERP, and the Replicator service are read-only for the bridge and the AI. Use a read-only login that Harry supplies, or a schema extract. Never print or store row data, a password, or a connection string. Stop and report if a call would write.

---

## 11. Phases

Each phase has an entry condition, numbered steps, deliverables, and an exit gate. A phase is finished only when every acceptance test in its gate passes. Harry approves the move to the next phase.

**Order of work.** 0, 1, then 2 with 9A and D alongside it (9A is read-only and needs only Phase 1; D starts after steps 2.1 to 2.3), 3, then 6 (steps 6.5 to 6.8 first), 4, 7, 8, then 5 (expansion), and 9B last. Phase 10 (read-only) follows 9A and runs alongside the later phases without delaying D, 3, or 6. Phases keep their numbers. The numbers are labels, not the order. The minimum working product is Phases 0 to 2 plus Phase D: export, validate, plan, apply, read back, and roll back one supported workflow on `testVault`.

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

**Entry:** read access to CONFORMITY_3.05 and `testVault`. Step 0.5 done, so `local/` exists and is ignored by git.

| Step | Action |
|---|---|
| 1.1 | Create `scripts/bridge-export.ps1`, read-only, reusing the read patterns in `VaultHandle.cs` and `pull-from-vault.ps1`. It returns its result in the Appendix E format. |
| 1.2 | Export CONFORMITY_3.05 to `blueprints/conformity-3.05/`, covering everything in FR-1 to FR-6. Scripts go in separate files with checksums. Secrets become placeholders. |
| 1.3 | Cross-check the counts against Appendix A and against VaultDNA. Explain every difference. |
| 1.4 | Report how the 19 automatic transitions with no criteria are driven. Give the actual trigger mode of each one. The 365-day value is on all 70 transitions, so it does not explain them. Look for what else moves objects out of those states, such as the Conformity vault application acting on state aliases. |
| 1.5 | Report how a state's icon is stored and which API member holds it. |
| 1.6 | Write `schema/blueprint-1.0.schema.json`, and `docs/BLUEPRINT.md` with one example of every field. Validate the Conformity export against the schema. |
| 1.7 | Create `scripts/bridge-preflight.ps1`. Run it for the Conformity blueprint against `testVault`. |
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

**Entry:** Phase 1 gate passed. The coverage table sets the final order. The order below is the starting plan. The one exception is the step 2.9.1 spike, which may start earlier under decision D50.

Each step adds one capability and follows the lifecycle in section 12. One capability per run.

| Step | Capability | Why this position |
|---|---|---|
| 2.1 | Split the bridge into the plan, apply, rollback, and describe commands. They read a blueprint, validate it against the schema, and return Appendix E results. Convert the old specs to blueprints, then retire `create-workflow-from-spec.ps1`. Everything it does today must still work. | Everything after depends on it |
| 2.2 | Workflow and state aliases; transition evaluation order | Used by every state; small; no dependencies |
| 2.3 | Value lists and items; property definitions of every data type Conformity uses, including lookups to value lists. Lookups to object types wait for step 2.9.3. | Conditions and actions need the properties to exist, and a lookup needs its target first |
| 2.4 | State preconditions and postconditions (property conditions) | Reuses the condition builder the bridge already has |
| 2.5 | Set-properties actions | 19 states |
| 2.6 | Automatic transitions with no criteria | 19 transitions; rule set by the finding in step 1.4 |
| 2.7 | Script-gated transitions, including placeholder values from `local/secrets.json` | 5 transitions; script text reviewed before the first write |
| 2.8 | Remaining state fields: assign to user, delete, user description, technical flag | Low counts |
| 2.9.1 | Reflection, then a spike on `testVault`. Reflection (read-only) lists the Interop members for value lists, object types, and the class workflow link. The spike creates one throwaway value list, object type, value-list property, lookup property, and class with its workflow link, reads each back, and deletes them. It also tests delete for each, so the rollback claim is known (Q19). Traps are written down. No bridge code is written before this passes. The spike may run before the Phase 1 gate (D50). | The calls are unverified (R32) |
| 2.9.2 | Object types, create-only, built from the proven calls. Reuse an existing object type, never duplicate, refuse an external-source one. | A lookup and a class need it |
| 2.9.3 | Property definitions that look up an object type, with single or multi select | Needs 2.9.2 |
| 2.9.4 | Classes created with their properties, required flags, and workflow link (none, default, or forced), in one call, all or nothing (FR-55, FR-56). Compare after apply (FR-59). | Needed before a document can enter the workflow |
| 2.10 | Permissions on states and transitions, named ACLs, and mapping of existing users and groups | Only if step 1.2 shows real restrictions, not defaults |
| 2.11 | State icons | Depends on the finding in step 1.5 |
| 2.12 | Refusal of anything unsupported (principle 4), and a describe command whose list matches what was built | Closes the phase |

Steps 2.9.1 to 2.9.4 are finished before Phase D (D47). Value lists, object types, and classes are written in the order of D47, with the tool contract in `docs/stepsTodemo.md`.

**Exit gate:**

- AT-2.1: every capability passed its four lifecycle paths on `testVault`.
- AT-2.2: the coverage table shows "yes" for every kind of content Conformity uses, or Harry has accepted the exception in writing.
- AT-2.3: a blueprint containing an unsupported item is refused with a named reason, an error code, and exit code 1.
- AT-2.4: the earlier tests still pass: Demotest duplicate check, bridge-test round trip, encoding check.
- AT-2.5: every command returns Appendix E results, and every failure carries an error code from the list.
- AT-2.6: apply refuses to start when a placeholder has no value, and no secret value appears in any audit folder.
- AT-2.7: class entry test. A new object created in a class linked to a bridge-built workflow enters it in the expected first state. Tested for a default link and for a forced link. With a forced link, the user cannot remove or change the workflow. The test records whether state order affects the first state (F48).
- AT-2.8: automatic-routing test on `testVault`. An amount below the threshold, exactly at it, above it, and empty each end in the expected state. Two overlapping criteria follow the evaluation order. A value that no criterion covers stays where it is.
- AT-2.9: structure test on `testVault`. An Acme-shaped blueprint (a value list, an object type, a value-list property, a lookup property to an object type, a class with its properties and a forced workflow link) is applied in dependency order and read back. A second run changes nothing. A class with a property that cannot be added is skipped with nothing created. A missing link at readback is reported as failed. A planted mismatch is caught. An existing item that differs is reported and left unchanged. An external-source object type is refused.

### Phase D: Paste-to-canvas demonstration

**Purpose:** show live, to Michel and the team, that a prompt or PRD pasted into a Claude chat produces a complete workflow on the M-Files Admin canvas. Built on `testVault` only.

**Entry:** steps 2.1, 2.2, 2.3, and 2.9 passed (D47). The Claude client is the Claude desktop app, and it runs the local MCP server (decision D41, F60).

**Demo profile (decision D29).** The demonstration supports exactly: one or more workflows; states with name, description, alias, and position; transitions that are manual, or automatic with property criteria; evaluation order; property definitions; value lists; object types and classes with their properties and workflow link, once step 2.9 has passed; the basic layout; and rollback of what has been tested. Nothing else. A request outside this profile is declined (AT-D.5). The class link that lets an object enter the workflow is written by the bridge only if step 2.9 has passed. Otherwise Harry links the class by hand in Admin before the session, and the demonstration says so.

**Note.** A Claude chat in a web browser cannot reach a vault on Harry's machine by itself. The bridge's MCP server must run on the machine that reaches M-Files, and the Claude client must be one that can run a local MCP server. The chosen client is the Claude desktop app (decision D41). Harry tests it first.

| Step | Action |
|---|---|
| D.1 | Build the MCP server over the commands: describe, check, plan, apply, rollback. It passes the Appendix E results through unchanged. Apply takes only an approved plan id and refuses a stale plan (FR-42). It starts as a read-only status server (F60). Describe, check, and plan are added next. Apply and rollback are added only after step 2.9 passes, and only for `testVault`. |
| D.2 | Write the first version of Master Prompt v3: Part A fixed rules, Part B inserted from the describe command. Phase 5 extends it. |
| D.3 | Implement the basic layout rule (FR-25): main path left to right, even spacing, rejection and exception states on a separate row. |
| D.4 | Prepare the demo requirement: the M-Files certification solution (Acme) requirements pasted as a PRD, and one similar basic AP workflow (decision D32). The AI builds what the demo profile supports and lists by name what it left out. The Acme workflows remain on the earlier `test` vault; the demo targets `testVault`, as approved by Harry. Harry approves the content. Harry pastes the Acme requirements, and they are converted into a sequence of step prompts (decision D44), saved in `docs/DEMO-PROMPTS.md`. Each step produces something Harry can check before the next. The AI works by Master Prompt v3.3 (D46): it extracts, derives, and designs with source labels, Harry approves the design, the blueprint is produced from the approved design only, and Harry approves the plan before apply. |
| D.5 | Rehearse three times on `testVault`: paste, read the plan, approve, apply, open the Admin canvas, show the workflow in the client, roll back. Time each run. |
| D.6 | Record one clean rehearsal as a fallback for the live session. |

**Exit gate:**

- AT-D.1: pasting the demo prompt produces a plan, and after approval the workflow appears on the Admin canvas with no manual step.
- AT-D.2: the canvas is readable with no manual tidying.
- AT-D.3: nothing is written before the plan is approved.
- AT-D.4: rollback returns `testVault` to its state before the run.
- AT-D.5: a request beyond the listed capabilities is declined with the reason, in the same session.
- AT-D.6: three rehearsals in a row pass.
- AT-D.8: the design tables show a source label and evidence on every item, and nothing is written to a blueprint before Harry approves the Derived and Designed items.
- AT-D.7: if a class is linked, one sample object below the threshold and one at or above it end in the expected states.

### Phase 3: Rebuild Conformity on `testVault`

**Purpose:** prove the bridge on the real case.

**Entry:** Phase 2 gate passed. Harry has installed the required add-ins on `testVault` (decision D5), and the SQL database is reachable from `testVault` (decision D20).

| Step | Action |
|---|---|
| 3.1 | Preflight the Conformity blueprint against `testVault`. Confirm every add-in in the usage map is installed and enabled. Harry confirms the SQL database is reachable from `testVault`; the bridge holds no database credentials and does not test the connection itself. Resolve every "exists but differs" item with Harry. |
| 3.2 | Run the plan command. Harry reviews the plan. |
| 3.3 | Apply. |
| 3.4 | Export the rebuilt workflow from `testVault`. |
| 3.5 | Compare the two blueprints after normalising. Ignore only: IDs, GUIDs, the canvas pan offset, redrawn transition paths, and the export time. |
| 3.6 | Open the rebuilt workflow in Admin. Harry checks it by eye and saves the diagram. |
| 3.7 | Functional check: run sample invoices through the main routes on `testVault`, with the add-ins and the SQL database active, and compare with the expected states. Include the routes that query the database. |
| 3.7a | After 3.7 passes, repeat the main routes as a regular user and as an approver, not as Admin: who can create, move, approve, reject, and view. Administrator access can hide permission problems. |
| 3.8 | Roll back the rebuild, then confirm `testVault` matches its state before step 3.3. |

**Exit gate:**

- AT-3.1: the comparison in 3.5 shows no differences, or every difference is on a list Harry has accepted.
- AT-3.2: the rebuilt workflow opens and saves in Admin without error.
- AT-3.3: the functional check in 3.7 passes for the agreed routes.
- AT-3.4: rollback leaves `testVault` as it was.
- AT-3.5: the regular-user run in 3.7a matches the expected access, or every difference is on a list Harry has accepted.

**This gate is the main milestone of the project.**

### Phase 4: Several workflows in one vault (Approbation)

**Purpose:** handle a vault with at least three workflows, and separate what is common from what varies per customer.

**Entry:** Phase 3 gate passed. Open question Q1 answered. Blueprint storage is decided (D42). Step 4.7 also needs Q8 answered.

| Step | Action |
|---|---|
| 4.1 | Export the Approbation vault to one blueprint folder with all its workflows, stored outside this repo. |
| 4.2 | Report what the workflows share (properties, value lists, classes, add-ins) and any links between workflows, such as an action that moves an object into another workflow. Report the approval model in use: ordinary workflow assignments or separate assignment objects, whether one approver or all approvers are needed, and what a rejection does (Q11). |
| 4.3 | Extend the bridge for anything Approbation uses that Conformity did not. Same lifecycle as Phase 2. |
| 4.4 | Rebuild Approbation on `testVault` and compare, as in Phase 3. Build order across workflows comes from their dependencies. |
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
| 5.5 | For each, run plan, approval, apply, readback, and rollback on `testVault`. |

**Exit gate:**

- AT-5.1: the first two prompts produce valid blueprints that build on `testVault` and read back clean.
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
| 6.7 | Prove it on a copy on `testVault`: apply one approved change, read back, then restore. |
| 6.8 | First change tests on a restored copy of a past vault on `testVault`: change an amount threshold, and add an approval level (a state, its transitions, and the routing). The card and add-in side of these changes is done in Phase 9. |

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
| 9.7 | Write side, on `testVault` only (FR-40). In drill-down mode the bridge generates the JSON from recorded choices. In paste mode it runs the FR-41 check first. Write through a route proven in step 9.2. If there is no supported write route, the bridge produces the JSON and the before and after diff, and Harry pastes it into the Advanced tab and saves in Admin, then the bridge reads it back. Changes that reach an outside system are plan and approval only. A configuration type gets write support only after its route, round trip, diff, approval, and rollback are each proven. |
| 9.8 | Change tests on a restored copy on `testVault`: add a property to the card; add an approval layer that touches the state, the transition, the card, and the add-in settings together; change an amount threshold that appears in both the workflow and the add-in configuration. |
| 9.9 | Extend the master prompt with the card and add-in rules, and the card and add-in capability lists from describe. |

**Exit gate, part B:**

- AT-9.1: every sample passes the offline round trip, and the generator refuses a choice that is not in the dictionary.
- AT-9.4: the three change tests in step 9.8 read back as expected, with a diff showing only the expected changes, and restore cleanly.
- AT-9.5: no secret value appears in any blueprint, result, or audit folder.
- AT-9.7: paste mode flags a planted malformed rule, an unrecognised rule, and a reference to a missing property, and the read back after a paste reports no difference from the intended JSON.

### Phase 10: Integration map (SQL, Replicator, ERP)

Read-only. This is the slow, detailed work where AI is expected to save the most time: reading SQL, mapping tables to properties, and tracing what depends on what. Nothing is written to any vault, database, or service (decision D36).

**Entry:** Phase 1 gate passed and Phase 9 part A gate passed, because the map links to the add-in profiles (step 9.4). Step 10.1 may be run earlier as a pilot, outside the bridge, from the VaultDNA files alone.

**First pass (decision D37):** Conformity's SQL calls, the Replication vault, and Approbation's calls to Vision. Acomba comes after.

| Step | Action |
|---|---|
| 10.1 | Pilot. Give the AI the SQL text of the 7 Conformity calls (in `docs/reference/conformity-dna/`). For each, it states what it reads, what it writes, which properties it sets, and what the workflow does if it returns nothing. Harry corrects the answers. The result shows how much schema the AI needs. |
| 10.2 | Read-only export of the Replication vault (V3) by the same method as the Conformity export: object types, classes, properties, workflows, add-ins and their configuration, and the vaults or add-ins that read from it. Record what it stores. This settles F56 and R29. |
| 10.3 | Describe the Replicator flow with Harry (FR-50): owner, where it runs, what it replicates, poll or push, the 24-hour run, the immediate push, and what happens on failure. Anything not read stays Unknown. |
| 10.4 | Supply the schema extract for MfilesData2 (tables, columns, keys, types, no rows) from a read-only login. Build the Conformity integration map (FR-49), linked to states, transitions, and add-in profiles. |
| 10.5 | Extend the export and the blueprint to carry the integration map and the Replicator record. Secrets become placeholders. Unreadable parts are marked Unknown with the reason. |
| 10.6 | Extend trace (FR-51) and check (FR-52). Test them on the Conformity map. |
| 10.7 | Repeat 10.4 to 10.6 for Approbation's calls to Vision. Record whether the calls go to SQL directly or through a service (Q15). |
| 10.8 | Extend the master prompt: the integration map becomes an input in Part B, and the AI cites it when it recommends a change. |
| 10.9 | Scope Acomba separately (Q16). Decide after step 10.7 whether it joins Phase 10. |

**Exit gate:**

- AT-10.1: each of the 7 Conformity calls has a map entry that Harry has reviewed, with every line marked stated or inferred.
- AT-10.2: the Replication vault export was read-only, and Harry confirms what it stores and what reads it.
- AT-10.3: for three questions, the trace output matches what Harry knows: which states depend on the vendor lookup; what happens when the lookup returns nothing; what happens when a customer is added or deleted in the ERP before the Replicator has run.
- AT-10.4: no row data, credential, or connection string appears in any blueprint, result, or audit folder.
- AT-10.5: no vault, database, or service was written to.
- AT-10.6: the Vision calls for Approbation have map entries that Harry has reviewed.

---

## 12. Capability lifecycle

Every capability added in Phase 2 or Phase 4 goes through these steps, in this order.

1. **Blueprint.** Confirm the field exists in the schema file and in `docs/BLUEPRINT.md`, with an example.
2. **Source.** Find the working call in the archive (Appendix B). Read it. Port only the call.
3. **Reflection.** Check every member against the interop. Stop if one does not resolve.
4. **Plan.** The plan shows the new item. Nothing is written.
5. **Validation.** A bad value fails before the bridge connects, with an error code and exit code 1.
6. **Apply.** Writes to `testVault` and produces an audit folder.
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
| G10 Integrations | Phase 10 gate passed, with Harry's review of each map entry |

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
| R10 | Scope growth before the core works. | Nothing in Phases 4 to 9 starts before the Phase 3 gate, except the check and simulate commands and Phase D (on `testVault` only, using only listed capabilities) |
| R11 | Earlier work found that a class's property list did not read back reliably through the API. | Recheck in step 2.9; if it holds, the class readback is confirmed in Admin |
| R12 | A script rebuilt from a placeholder must match the original exactly once the value is put back. | Step 2.7 compares the rebuilt script with the source, without printing the value |
| R13 | The secret scan can miss a secret in an unusual form. | Harry reviews the script files once after the first export, before any commit |
| R14 | Splitting the bridge into commands could break behaviour that works today. | Step 2.1 keeps the old script until the new commands pass the same tests |
| R15 | A Claude chat in a browser cannot reach a vault on Harry's machine. The demonstration needs a local MCP server and a client that can run one. | D41; Harry tests the client first; Phase D entry condition |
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
| R26 | Replicated data can be up to 24 hours old unless the Replicator is pushed. A lookup can miss a customer that was just added, or find one just deleted. | FR-51 and AT-10.3 make the window visible in every impact answer |
| R27 | The AI can misread what a table or column means in the ERP without the schema, or when a column has been reused. | Schema extract (step 10.4); every line is marked stated or inferred; Harry reviews |
| R28 | Customer data could leak through query results or connection strings. | D38 and FR-53: structure and query text only; secret scan covers the map |
| R29 | The role of the Replication vault is unverified. VaultDNA ACT-010 read it as a utility vault. Harry says it replaces a cache. | Step 10.2 reads it before any map line depends on it |
| R30 | Phase 10 is large and slow because of the number of queries and tables. | The first pass is limited to Conformity, the Replication vault, and Vision. Acomba waits (D37) |
| R31 | Client servers are reached only by RDP. The bridge may not run in a client network. | Work is done on exports and restored copies (D24, F58) |
| R32 | The value list, object type, and class-to-workflow link calls are unverified. The class readback was unreliable in earlier work (R11). Updating a class can silently remove associations (F63). | Step 2.9.1 reflects first, then spikes on `testVault`; tools are create-only (D48); readback names every property |
| R33 | The more the AI infers live, the more the output varies between runs and models. | Master Prompt v3.3 section A9, source labels, the design approval (D46), three rehearsals, and a recorded fallback |

---

## 16. Open questions for Harry

Question numbers are not reused.

| # | Question | Needed by |
|---|---|---|
| Q1 | Which Approbation vault is the reference, and where is it (vault name, server)? | Phase 4 |
| Q4 | Master Prompt v2 says Mermaid is the source of truth for a design. This PRD makes the blueprint the source of truth and the diagram a view of it. Confirm the change. | Phase 5 |
| Q5 | Is changing existing workflows in place (FR-24) in scope as described, on `testVault` copies only until you say otherwise? Decision D24 assumes yes. | Phase 6 |
| Q6 | For Demotest's automatic-transition test: use a dedicated test class as recommended, or the Document class? | Before that test runs |
| Q8 | Which clean, empty vault is the write target for the Acme replication (step 4.7)? | Step 4.7 |
| Q10 | Which past vaults will you take the card and add-in JSON samples from (step 9.1), and which drill-down choices do you use most (step 9.3)? | Phase 9 |
| Q11 | How do approvals work in Approbation: ordinary workflow assignments or separate assignment objects, one approver or all, and what does a rejection do? | Phase 4 |
| Q12 | For the demonstration, use `testVault`; the earlier `test` vault remains unchanged. | Resolved by Harry, 2026-11-12 |
| Q13 | Which Replication vault does Conformity use, what does it hold, and what reads it? | Step 10.2 |
| Q14 | Who owns and runs the Replicator service, and where? What does it replicate (customers, vendors, both; which fields)? Does the ERP push, or does the service poll? What does Conformity do when a lookup finds nothing? | Step 10.3 |
| Q15 | Which Approbation vault calls Vision, and does it use SQL directly or a service? Can you supply a read-only login or a schema extract, and the SQL text? | Step 10.7 |
| Q16 | Acomba: confirm the connection route (F57) and that it stays out of the first pass. | Step 10.9 |
| Q18 | One writer: port the proven Vault Manager functions into the bridge as commands, so the demonstration has one plan and one writer? The Vault Manager stays as it is. | Step 2.9.2 |
| Q19 | Rollback scope: does the demonstration cover classes and object types, or the workflow only? The spike result decides what can be claimed. | Step 2.9.1 |
| Q20 | Demonstration scope for D26: structure and workflow states, transitions, and criteria only (docs/ACME-REQUIREMENTS-MAP.md Tier A), or more? | Before step 2.9.4 |
| Q21 | How is `testVault` returned to a clean state between rehearsals: rollback, or a fresh vault from a backup? | Step D.5 |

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
  "vault": "testVault",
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

---

## Appendix L: Changes from version 1.8

Added at Harry's instruction, 2026-11-12, after discussing the SQL integration, the Replication vault, and the ERP calls.

- New goal G10 (understand the integrations) and new section 9.10 with FR-49 to FR-54.
- Section 2.2: the SQL non-goal changed from "black box" to "read-only, never written". Section 3.1, layer 7, updated to match.
- New facts F54 to F58: Conformity's SQL calls, the Vault Toolbox handoff, the Replicator service and Replication vault as Harry describes them (not yet verified), Vision and Acomba, and RDP access to client servers.
- New decisions D36 to D39: read-only scope, first pass (Conformity, Replication vault, Vision), no credentials in the bridge, and Phase 10 placement.
- New Phase 10 (steps 10.1 to 10.9, gate AT-10.1 to AT-10.6), after Phase 9 part A, not delaying D, 3, or 6.
- New safety rule 17. New risks R26 to R31. New questions Q13 to Q17. New definition-of-done row for G10.
- Not changed: Q7 and Q9 answers, the shared blueprint folder, and the other environment items listed as pending after v1.8. Harry has not asked for them.

---

## Appendix M: Changes from version 1.9

Added at Harry's instruction, 2026-11-12.

- New decisions D40 to D44: the React version as the scoping-rehearsal candidate, the demonstration client (Q9 answered), the shared blueprint folder (Q7 answered), the office computer as the development environment with a new `test` vault, and the immediate focus on the Phase D demonstration with step prompts.
- New fact F59: where the Acme solution was built, and that the office computer is clean.
- Step D.4 now says the Acme requirements are converted into step prompts, saved in `docs/DEMO-PROMPTS.md`. The Phase D entry condition and the notes that cited Q7 and Q9 now cite decisions.
- Questions Q7, Q9, and Q17 are resolved and removed from section 16. Question numbers are not reused.
- Not changed: Q8 and Q12 (the clean vault and the demo vault name) stay open. The office vault GUID is not in this document: Harry records it in `docs/PROGRESS.md`.

## Appendix N: Changes from version 2.0

Added at Harry's instruction, 2026-11-12. This version is the single source of truth. Older versions are removed.

- New facts F60 to F63: the MCP server runs at the office, what the office repo lacks, what Harry's Vault Manager does and does not do, and the API traps from his ingestion tool.
- New decisions D45 to D49: the workflow design wording, source labels with two approvals, the structure layer first with a fixed build order, create-only structure tools, and claims limited to what `testVault` has verified.
- Phase 2: step 2.3 covers lookups to value lists only. Step 2.9 is split into 2.9.1 (reflection and spike), 2.9.2 (object types), 2.9.3 (lookups to object types), and 2.9.4 (classes with the workflow link). New test AT-2.9.
- Phase D: the entry condition now includes step 2.9. The demo profile includes object types and classes once 2.9 passes. D.1 starts with a read-only status server. D.4 follows Master Prompt v3.3. New test AT-D.8.
- Blueprint (section 8): lookup target and multi-select on properties, required flags on class properties, source and evidence labels, `pluralName` on object types, and rules 13 to 15.
- New requirements FR-55 to FR-59. New risks R32 and R33. New questions Q18 to Q21.
- Added at Harry's instruction, 2026-11-12 (later): new fact F64 (the exact vault name is `testVault`; the name lookup is case-sensitive) and new decision D50 (the step 2.9.1 spike may run before the Phase 1 gate, with limits). Step 2.9.1 and the Phase 2 entry line cite D50. The vault name `testvault` is now written `testVault` throughout.
- Fact F14 and safety rule 12 now say "bridge `.ps1` files" and name the two frozen reference tool folders that the ASCII checker skips (Harry, 2026-11-12). The repo-wide check had failed on non-ASCII text in those tools, which are not bridge scripts.
- New decision D51 (Harry, 2026-11-12): a data-type spike and a workflow and link spike are allowed on `testVault` under the limits of D50. The structure spike (D50) has run and passed.
- Not changed: Q8 stays open. The office vault GUID is recorded in `docs/PROGRESS.md`, and also in F64.

Added at Harry's instruction, 2026-11-13.

- Section 3 (Background) rewritten: the pipeline is classified by role (Conformity validation, Approbation business process, Replicator integration), with a variation table, the Xerox standard and customer-specific split, and an ERP list placeholder. "Same in every deployment" and "does not change between deployments" are replaced by "largely a Xerox standard design with minimal customer variation".
- New fact F65 (the Replicator as a separate vault, unverified; the ERPs Vision, Acomba and Maestro). New decision D54 (the classification and the growing ERP list). Section 3.1, layer 7, now names Maestro.
- ERP list: Maestro added at Harry's request, 2026-11-13, as a target alongside Vision and Acomba. Avantage was added the same way. Their routes and scopes are not described yet. Twelve further ERPs from Harry's two Quebec lists are recorded as future placeholders.
- Not changed: scope. Layer 7 stays read-only (G10, D36, D37). Whether the Replicator is a separate vault or a service with a Replication vault stays open (F56, F65, Q14, step 10.2). Maestro and Avantage are targets but are not yet in D37, Phase 10 or Q16, which name only Vision and Acomba (Harry has not scoped them yet).

Added at Harry's instruction, 2026-11-15.

- Safety rule 8 (Logins) now allows the bridge to create a login account or a vault user only under new decision D55: the demo track, the server that hosts `testVault`, by plan and Harry's approval. Reuse of existing logins stays the default. Enabling, changing or deleting an existing login stays forbidden.
- New decision D55: the demo target is approval-driven provisioning. Groups and memberships are vault-level changes on the standard pipeline with a SECURITY CHANGES section. Login and vault user creation is server-level, under eight conditions (existence check and reuse first, console approval, separate security plan, no credential stored, reflection first, rollback of bridge-created items only, server and license check by Harry, design only until approved and proven).
- Not changed: rules 1, 2, 6 and 14; the blueprint shape in section 8 (`usersAndGroups` already exists); the phases (step 2.10 still reads as mapping existing users and groups); authentication, password policy, identity providers and vault creation stay out of scope. Nothing is implemented by this change. `docs/ACME-FEATURES-DESIGN.md` holds the design and the maturity level of each capability.

Added at Harry's instruction, 2026-11-16.

- New decision D56: the Acme requirements are the scenario; the demonstration objective is breadth of MCP Bridge coverage across the M-Files platform through one approval-controlled interface. Every capability carries its maturity level (0 to 4); nothing is shown as supported until proven.
- New decision D57: the demonstration is capability-based, not date-based. User provisioning is a chain (login account, vault user, association, memberships, permissions); login creation stays in scope. Date-based wording in D55 and D56 is superseded.
- New decision D58: provisioning build order; dispositions Create, Update, Remove, Skip; demo login identifier from initials; bridge-generated temporary password, never stored or shown to the AI.
- Not changed: the eight D55 conditions, every rule in section 10 (rule 6 and rule 9 included), the phases, the blueprint. Nothing is implemented by this change. Design detail: `docs/ACME-FEATURES-DESIGN.md`, section "User provisioning chain".
- D58 revised (2026-11-16 09:44): the initial password is supplied by the administrator in his console at execution, used once and not retained; it is no longer generated by the bridge. M-Files owns the credential after creation.
- New decision D59 (2026-11-16 09:52): the demonstration proves capability and is not a production identity solution; demo-specific security accommodations are not production architecture; production-hardening concerns are recorded separately. The execution location and the password entry mechanism for login creation are implementation details; a console-only apply is not a requirement.
- New decision D60 (2026-11-16 10:00): demo-only credential convention. Login identifier and temporary password are both first initial plus last initial; the plan shows them with Allow or Decline; no password prompt. Section 10 rule 6 and D55 condition (d) carry a matching exception limited to these demo passwords. D58 password wording replaced by a pointer to D60.
- D55 condition (g) amended (2026-11-17): server sharing, license seats and capacity are the administrator's concern, not a bridge check or a gate. Harry stated the `testVault` server is his local development and demonstration server, not shared. D60 wording follows. The other D55 conditions are unchanged.

Added at Harry's instruction, 2026-11-21.

- New decision D64: SQL Query Vault Application configuration writes on testVault, under the D63 controls, limited to one disabled `ZZ_SPIKE_SQL` entry with Windows authentication and no credential. It is a narrow exception to section 10 rule 9 for this spike only. Phase 9 part B is otherwise unchanged.
