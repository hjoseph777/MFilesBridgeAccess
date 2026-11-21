# Vision: full coverage of an M-Files vault

| | |
|---|---|
| Status | Vision and roadmap. Not a requirement, not a commitment, not approved scope. |
| Source | Harry, 2026-11-15, with input from an AI assistant (Copilot 365). Reworded by Claude. |
| Authority | `docs/PRD.md` governs. Where this document goes beyond the PRD, the PRD wins until Harry changes it. |
| Current state | `docs/stepsTodemo.md`, section "Bridge coverage tracker". |

## 1. Goal

The long-term goal is that an AI can **read, explain, compare, plan, create, change and verify every configurable part of an M-Files vault**, through the bridge, under the same model as today:

```
AI proposes (blueprint)  ->  bridge checks and plans  ->  human approves in the console
->  bridge applies  ->  readback verifies  ->  rollback is available
```

Two rules do not change as coverage grows:

1. **Read before write.** For every domain the bridge first learns to discover and describe it (read-only). Writing comes later, one capability at a time.
2. **A capability counts only when proven.** Platform feature, API exposure and bridge support are three different facts. A capability is "bridge-supported" at maturity level 4 only (applied, read back and rolled back on a named M-Files version).

The differentiator is not the number of API calls exposed. It is the knowledge layer on top: dependency maps, impact analysis, comparison and explanation in plain language (section 4).

## 2. Coverage map

The domains below follow the seven layers in PRD section 3.1. "Read" means discover, export and explain. "Write" means plan and apply under approval. Levels are the maturity levels 0 to 4 used in the tracker.

| # | PRD layer | Domain | Read (discover, explain) | Write (plan, apply) | Today | PRD position | Risk |
|---|---|---|---|---|---|---|---|
| 1 | Structure | Object types, classes, property definitions, value lists | Yes | Create: level 4. Modify, delete, hierarchies, external mappings: not built | Level 4 for create | In scope (Phase 2) | Medium |
| 2 | Structure | Automatic values, calculated properties, validation (VBScript or other) | Target | Target | 0 | Code layer; scripts read in Phases 1, 2 | High |
| 3 | Workflows | Workflows, states, manual transitions | Yes | Create: level 4 | Level 4 for create | In scope | Medium |
| 4 | Workflows | Entry transition, conditions, transition permissions, automatic and timed transitions, state actions, notifications, assignments, state icons | Target | Designed for five items; others not scheduled | 0 | Partly in scope; "requires scoping" list in the Master Prompt | High |
| 5 | Access | User groups, group membership | Target | Offline build in progress | 0 | In scope (step 2.10, D55) | High to critical |
| 6 | Access | Named ACLs, permissions on objects, classes and states | Target | Target | 0 | In scope (step 2.10) | Critical |
| 7 | Access | Vault users, login accounts, license assignment | Target | Design only | 0 | D55: demo track, `testVault` server only | Critical |
| 8 | Presentation | Views (traditional and dynamic), view dependencies | Target | Target | 0 | Layer 4 | Low |
| 9 | Presentation | Metadata card configuration: sections, visibility rules, required fields, conditional logic | Target | Target | 0 | Phase 9A read, 9B write | Medium |
| 10 | Configuration | Vault application configuration (settings of installed applications) | Target | Target, `testVault` only | 0 | Phase 9A read, 9B write; rule 9 | High |
| 11 | Code | Event handlers and scripts (before and after create, check-in, state transition) | Target: read and explain | Not planned | 0 | Layer 6: read where used, not application code | High |
| 12 | Code | Installed vault applications: inventory, what each one affects | Target: inventory and dependency map | Not planned (rule 9: Harry installs) | 0 | Rule 9 forbids install, remove, enable, disable | Critical |
| 13 | Outside | SQL, Replicator, ERP, OCR, intake | Target: read-only map | Not planned (rule 17, FR-54) | 0 | Phase 10, read-only | Critical |
| 14 | Data | Objects: create, search, update metadata, change state, check in and out | Target: search and report | Target: test data only | 0 | Not in the PRD today; rule 10 (no customer data) applies | High |
| 15 | Data | Reporting: state counts, time in state, queues, bottlenecks | Target: read-only | Not applicable | 0 | Not in the PRD today | Medium |
| 16 | Server | Vault lifecycle: list, statistics, create, attach, detach, back up, restore, clone | Target: list and statistics | Not planned | 0 | Excluded by D55 and rule 1 | Critical |
| 17 | Server | Authentication, password policy, identity providers | Not planned | Not planned | Out of scope | Excluded by D55 | Critical |

Notes on the table:
- "Target" means a direction, not a plan with a date.
- Destructive or irreversible operations (delete, destroy, detach, restore) are the last to be considered, and each needs its own rollback or recovery answer before it is designed.
- Rule 1 (writes only to `testVault`) applies to every "Write" cell until Harry names another vault.

## 3. Terminology: applications, add-ins and other customizations

The words are used loosely, and they are different things with different dependencies. The bridge treats them separately. Terms marked (to confirm) should be checked against M-Files documentation before they are used in a requirement.

| Kind | Common name | Runs | What it holds | Bridge intent |
|---|---|---|---|---|
| Vault Application Framework (VAF) application | Vault application; often called "add-in" informally | M-Files Server | Server-side logic: event handlers, background tasks, configuration, commands | Read: inventory, configuration, what it affects. No install or enable (rule 9) |
| User Interface Extensibility (UIX) application | UI extension; also called "add-in" informally | Desktop or web client | Menus, buttons, panes, dashboards | Read: inventory and what it adds |
| Metadata card configuration | Metadata card rules | Client, driven by vault configuration | Sections, visibility, required fields, tooltips | Read in 9A, write in 9B |
| Event handler script | Event handler (VBScript) | Vault | Logic run on vault events | Read and explain |
| Automatic value or validation script | Property calculation, validation | Vault | Calculated values, validation of input | Read and explain; write later |
| Workflow state or transition script | State action, pre- and postcondition script | Vault | Logic tied to a workflow | Read and explain |
| External integration | Connector, service | Outside M-Files | SQL, ERP, replication | Read-only map (rule 17) |

Both VAF and UIX applications are installed as vault applications (to confirm). The PRD says "add-ins" for installed applications and their configuration; this document keeps the PRD's meaning and adds the distinction above.

Why the separation matters: the dependency chains differ.

```
Workflow -> State -> Script -> Property -> Object type
Metadata card -> Visibility rule -> Property
Vault application -> Event handler -> Workflow -> State -> Property
```

An AI that reads only the schema knows the structure. The business behaviour often sits in these customizations.

## 4. The knowledge layer (VaultDNA)

This layer is read-only and builds on the exports. It is where the project adds value beyond M-Files Admin.

| Capability | Question it answers | Depends on |
|---|---|---|
| Dependency graph | What uses this property, list, state or script? | Export of layers 1 to 6 |
| Impact analysis | If this property or alias changes, what breaks? | Dependency graph |
| Pattern detection | Which workflows are approval workflows? | Workflow export |
| Comparison | How do two vaults differ? | Two exports |
| Explanation | How does this vault process an invoice? Why is this object stuck? | Exports, plus object state (read) |
| Design by prompt | Build a blueprint from requirements | Blueprint, check, plan (exists today for the structure and workflow skeleton) |

## 5. Order of exposure (proposal)

Each stage is entered only when Harry approves it. Within a stage, read comes before write.

| Stage | Content | State |
|---|---|---|
| A (now) | Structure and workflow skeleton: create, read back, roll back | Level 4 |
| B (in progress) | Implicit-class properties, entry transition, groups with existing members | Updated 2026-11-21: implicit-class properties and groups with members reached level 4 (live 2026-11-17 to 2026-11-19, Harry confirmed). Entry transition is still level 2 (offline only). |
| C | Transition conditions and permissions, state icons, named ACLs, user and login provisioning (D55) | Designed or design only |
| D | Automatic values, assignments, notifications, automatic transitions, views | Not scheduled |
| E | Metadata card and application configuration (PRD Phase 9) | Per the PRD |
| F | Knowledge layer: dependency graph, impact analysis, comparison, explanation | Partly present in earlier work (exports); not productized |
| G | Object operations for test data, reporting | Not in the PRD |
| Not planned | Vault lifecycle, authentication, application install | Excluded by the PRD |

## 6. What this document does not do

- It does not change the PRD, the phases or any rule.
- It does not authorize any build, spike or vault write.
- It does not claim that any "Target" cell is possible. Each needs discovery, reflection and a live proof.
