# Acme Demo: Maturity Labels

**Owner:** Harry Joseph
**Status:** Draft for review. Not a PRD. No PRD or repo file is changed by this draft.
**Source of levels:** `docs/stepsTodemo.md` (coverage tracker). Levels in this file use the repo scale.
**Evidence date:** Repo read on 2026-11-21. Updated 2026-11-21 16:15 with the results of 2026-11-19 to 2026-11-21 (PROGRESS.md reports to 14:25). Levels marked "Harry-confirmed" come from Harry's decisions. Other levels are proposals for Harry to decide. No level was changed by Claude.

---

## 1. Level scale (repo)

| Level | Meaning in the repo | Use in the demo |
|---|---|---|
| 0 | Planned or not built. Some items are out of scope. | Do not show as working. |
| 1 | Location or design identified. No code. | Do not show as working. |
| 2 | Code written and tested offline only. Live behaviour not verified. | Do not show as working. Say "offline tested". |
| 3 | Run once live on `testVault`. Output checked. | Say "run once live". |
| 4 | Validated live on `testVault` for the implemented scenario, including rollback. Harry confirms. | May be shown as proven, with the scope stated. |

**Demo rule:** Show a capability as working only at Level 4. State the scope with it. Show Level 2 and 3 items as tested, not as proven.

**Operational:** The repo does not use this word. For the demo, "Operational" means Level 4 plus a passed rehearsal run (run 1 check, rollback, run 2 repeat, run 3 demo). Current rehearsal log: no rows filled in. No item is Operational yet.

---

## 2. Demo capabilities and labels

### A. Structure layer

| ID | Capability | Level | Basis | Scope note |
|---|---|---|---|---|
| A1 | Value lists and their values | 4 | Harry-confirmed, metadata pipeline (tracker line 600) | Proven on `testVault`, one full run. |
| A2 | Object types | 4 | Harry-confirmed, metadata pipeline | Custom object types proven. Automatic class and owner property appear with each type. |
| A3 | Property definitions (data types, aliases) | 4 | Harry-confirmed, metadata pipeline | Data types and aliases proven. |
| A4 | Classes with property associations and required flags | 4 | Harry-confirmed, metadata pipeline | Proven on custom object types. |
| A5 | Class-to-workflow link | 4 | Harry-confirmed, metadata pipeline | Set at class creation. Object entering the workflow is not tested. |
| A6 | Implicit-class properties | 4 | Harry-confirmed, 2026-11-19 22:24. Step 13b3 live: plan 5f2a8c31, readback ok, rollback by journal | One new object type with one property on its implicit class. Offline-only label (2) is withdrawn. |
| A7 | Entry transition | 2 | Harry-confirmed (tracker line 600) | Offline. Not run live. |
| A8 | Workflow and state aliases (`WF.<Workflow>`, `WFS.<Workflow>.<State>`) | Proven live (level: Harry to decide) | Plan 1338e2fc, 2026-11-21: Plan, Apply, Readback, Rollback, delayed Readback | Set at creation and resolved by vault alias lookups. Transitions and values have no alias. |

### B. Workflow layer

| ID | Capability | Level | Basis | Scope note |
|---|---|---|---|---|
| B1 | Workflows, states and manual transitions | 4 | Harry-confirmed, metadata pipeline | Created and rolled back by whole workflow. |
| B2 | Automatic transitions and triggers | 0 | Tracker: "not tested" | Needed for the 30-day expiry trigger. |
| B3 | 30-day expiry trigger | 0 | Tracker: needs Harry's answers on trigger, start date, recipients, action | Not built. |
| B4 | State action: send notification | 4 | Harry-confirmed (step 15a3, 2026-11-19) | One action, one state, one group recipient. |
| B5 | Notification delivery (mail received) | 0 | Tracker: "Not tested". Step 15b design approved in PRD D52 (2026-11-19); recipient account name pending | A dry run cannot prove it. Needs a test object, a mailbox and server e-mail. Do not claim delivery. |
| B6 | Assignments and parallel review | 0 | Tracker row, not built | Confirm scope before demo. |
| B7 | Named ACLs | Out of demo | Deferred to a later phase | Discovery reads ACL names only (Level 4). Do not present ACL creation. |
| B8 | Transition permission and state precondition (EUR 50,000 signing rule; required fields at the signing milestones) | 0 | Step 17a reflection done offline (2026-11-19 23:24). Design not decided; no code | The API can express a state precondition and transition ACLs. Manual enforcement is Not verified. A two-target-state design is an experiment only. Do not show as working. |

### C. User provisioning (chain)

Scope in tracker: one person, one group, one membership, M-Files authentication, licence "No". Level 4 applies to that scope only.

| ID | Capability | Level | Basis | Scope note |
|---|---|---|---|---|
| C1 | Login account creation | 4 | Harry-confirmed (tracker line 610) | One test person, M-Files authentication. Demo credential convention (D60) applies. |
| C2 | Vault user and association to login | 4 | Harry-confirmed (tracker line 610) | Same scope as C1. |
| C3 | Group and membership | 4 | Harry-confirmed (tracker line 610) | One group, one membership. |
| C4 | Create, Update, Remove and Skip for memberships | 0 | Scope in PRD; not shown as tested | Show Create only, unless Update, Remove and Skip are tested first. |
| C5 | Plan with Allow / Decline | 4 | Approval path proven through Claude desktop, 2026-11-15 (one apply) | The approval gate. Show Level 4 only for the path actually run. |
| C6 | Demo credential display (D60) | Demo-only | Convention, not production | Label on screen: "Demo-only credential convention. Not intended for production use." |
| C7 | Permissions and roles | 0 | Design step 13c, not built | Do not show. |
| C8 | Deletion of accounts the bridge created (D62) | 4 | Harry-confirmed, 2026-11-19 22:24. Step 16b, plan c41e7857: vault user deleted first, then login; readback 2 of 2; evidence differences 0 | Only accounts the journal proves the bridge created (`ZZ_SPIKE_` names). Never an operator account. Rollback disables by default (D62). Seat release and vault-user ID reuse are Not verified. |

### D. Metadata card

| ID | Capability | Level | Basis | Scope note |
|---|---|---|---|---|
| D1 | Metadata card configuration: read | 3 (proposed) | Live read through the Admin domain on `testVault`, repeated 2026-11-19 to 2026-11-21; matches the Admin view | Spike scripts, not an MCP tool. Harry has not set a level. |
| D2 | Metadata card configuration: write and rollback (property group, rule, group Title) | Proven live (level: Harry to decide) | W2, W3, W4 and the D63 card group (2026-11-19 to 2026-11-21): apply, readback, rollback; before-image byte-equal. Desktop card check passed | Human-run spike scripts under PRD D63. Not a bridge tool. Group header shows only when `Title` is set. The server records no event for these writes; the journal is the only audit record. |
| D3 | Metadata card sections for Acme (1.4.2) | 0 | W3 and W4 proved the placement mechanism on `ZZ_SPIKE_` names. The Acme sections are not built | Do not show Acme sections as working. Another agent owns this workstream. |

### E. Verification and governance

| ID | Capability | Level | Basis | Scope note |
|---|---|---|---|---|
| E1 | Readback after each apply | 4 | Harry-confirmed (apply cycles 8bH, 8c, 8d, 8e) | Live on `testVault`. |
| E2 | Rollback from the journal | 4 for CLI runs | Harry-confirmed for CLI cycles, and by Harry for 8e | Rollback through the Claude path is not verified in the notes I read. |
| E3 | Stale-plan guard | 4 | Refused a stale plan on 2026-11-13 (`E_PLAN_STALE`) | Live. |
| E4 | Discovery (read of the vault) | 4 | Harry-confirmed, slice 1 (tracker line 966) | Read through scripts. Not exposed as an MCP tool. |
| E5 | Impact analysis | 3 | Harry-confirmed, one real run (tracker line 967) | Level 4 needs a second real-vault change case. |
| E6 | Audit record of plan, approval and execution | 2 (proposed) | Journal exists; format for the demo not confirmed | Confirm before the demo. |
| E7 | Class rollback with objects in the class | Known gap | 2026-11-21 cleanup: the server deletes the class and leaves the objects | Destroy objects before a class rollback (skills.md section 14). A bridge guard is proposed, not built. |

### F. Shown by hand (not built by the bridge)

| ID | Capability | Level | Note |
|---|---|---|---|
| F1 | Word template | Manual | Shown by hand. Required by Acme; the template itself is not automated. |
| F2 | PDF conversion and edit lock at the two signing milestones (1.3.6 NDA signed internally; 1.3.7 Service Agreement signed by customer) | Manual (Harry, 2026-11-19) | Required by Acme; PDF conversion is a manual step by Harry and excluded from automation scope. The edit lock is a state permission that the bridge builds (Harry, 2026-11-21); not built. | There is no "PDF menu" requirement. Do not show as bridge-built. |
| F3 | Views | 0 | Essential for Acme. Bridge support: none. Decide: build or hand-configure. |

### G. Earlier work outside the bridge

| ID | Item | Note |
|---|---|---|
| G1 | VaultDNA and IngestionPropertiesMfiles output | Supporting evidence only. Label as earlier work. |
| G2 | COM class-creation script | Use only if the structure build needs it. |

### H. Out of scope for this demo

| ID | Item | Reason |
|---|---|---|
| H1 | Cloud and Web clients | Demo uses classic Desktop only. |
| H2 | gRPC API | After the demo. |
| H3 | Production credential handling | The bridge does not store passwords. |
| H4 | Password policy and licence governance | Administrator concern. |
| H5 | Default Language | Non-goal. |
| H6 | Account Name | Discovery item for the first live pass. |
| H7 | Add-in configuration changes | Narrow exception | PRD D64 (2026-11-21) allows human-run spike cycles for the SQL Query Vault Application only. Proven: Plan, Apply, Readback, Rollback. Add-in status shows `Error` while an entry exists; cause not verified | Not a bridge tool. No other add-in. No install, remove, enable or disable. Everything else stays out of scope before Phase 9 part B. |

---

## 3. Gaps before the demo can claim the Acme scope

1. **Triggers and notification delivery (B2, B3, B5):** Level 0. Needs Harry's answers and a delivery test, or the demo must not claim them.
2. **Signing rule and required fields (B8), parallel review (B6):** Level 0. The largest block left. Step 17a is done; Step 17b is not started and waits for Harry's decision.
3. **Views (F3):** Level 0. Decide build or hand-configure.
4. **Membership Update, Remove and Skip (C4):** Level 0. The PRD scope includes them.
5. **Metadata card sections for Acme (D3):** Level 0. The write mechanism is proven; the Acme sections are not built.
6. **Rehearsals:** None recorded (`docs/REHEARSAL-LOG.md` rows are blank, checked 2026-11-21). Operational is not reached for any item.
7. **Levels for Harry to decide:** A8 (aliases), D2 (card write), the D64 add-in write (H7), D1 (card read).

---

## 4. Wording rules

- Use the repo level names for the item, and state the scope. Example: "Level 4 for one group and one membership on testVault."
- Say "tested offline" for Level 2. Say "run once live" for Level 3.
- Do not say "the bridge builds" for a Level 0 or 1 item.
- Say "shown by hand" for F1 and F2. Say "earlier work outside the bridge" for G1 and G2.
- Do not present H items as current capability.

---

## 5. Sources

- `docs/stepsTodemo.md`: tracker lines 488 to 489, 548 to 610, 778, 966 and 967; demo scope table (line 116).
- `docs/PROGRESS.md`: step 15a3 close-out (2026-11-19 21:45); step 17a (23:24); config control reports P1 to W4 (2026-11-19 to 2026-11-21 10:18); D50 cleanup (11:34 to 12:34); D64 and D63 card group cycle (12:56 to 14:09); workflow and state aliases (13:33 to 14:11).
- `docs/PRD.md`: D62, D63, D64 and the D52 extensions for Step 15b.
- `docs/REHEARSAL-LOG.md`: blank rows (read 2026-11-21).
- `docs/stepsTodemo.md` "Green-light criteria" section: run protocol (run 1 check, run 3 demo).
