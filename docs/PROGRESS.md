# Progress: M-Files Workflow Bridge

| | |
|---|---|
| PRD | `docs/PRD.md` (version 1.7) |
| Master prompt | `docs/Master_Prompt_v3.2.md` (review not blocking) |
| Last updated | 2026-11-11 |
| Current phase | **Phase 0: exit gate passed.** Phase 1 waits for Harry's go-ahead |
| Next action | Harry starts Phase 1. Harry's own open steps: 0.3 (passwords) and 0.6 (first commit) |

This file tracks progress, open items, and investigation history (PRD line 15). The PRD holds requirements and decisions. When an open item is resolved, it is removed from section 4 and recorded in section 2.2 or section 3. Open-item numbers are not reused.

---

## 1. Where we are

| Phase | Status | Notes |
|---|---|---|
| 0. Clear the ground | **Exit gate passed** (2026-11-11) | 0.1, 0.2, 0.4, 0.5 done. 0.3 and 0.6 are Harry's and do not block Phase 1 |
| 1. Export and blueprint | Not started; waiting for Harry's go-ahead | Entry condition met: `local/` exists and is ignored |
| 2. Logic layers | Not started | Needs the Phase 1 gate |
| 9A. Card and add-in read | Not started | Needs the Phase 1 gate |
| D. Paste-to-canvas demo | Not started | Needs steps 2.1 to 2.3, and Q9 |
| 3 to 9B | Not started | |

### Phase 0 steps

| Step | Action | Status | Evidence |
|---|---|---|---|
| 0.1 | Leftover check on `test` for objects from `build-acme-solution.ps1` | **Done** (2026-11-10) | Section 3.6 |
| 0.2 | Harry decides what to do with the leftovers | **Decided** (2026-11-11): keep everything, delete nothing | They are recorded as pre-existing in section 3.7 |
| 0.3 | Harry rotates the two test-user passwords in the archive | Waiting for Harry | `ProvisioningAI/CLAUDE.md:341`, `ProvisioningAI/docs/encoding-check-report.md:328`. The copies in `docs/reference/` are already redacted |
| 0.4 | Save the PRD as `docs/PRD.md`; create `docs/PROGRESS.md` | **Done** (2026-11-11) | PRD v1.7 moved to `docs/PRD.md` (the only copy; 92,942 bytes). Empty root `Progress.md` deleted. `Master_Prompt_v3.2.md` moved to `docs/` |
| 0.5 | Create `schema/`, `blueprints/`, `scripts/lib/`, `local/`; add `local/` to `.gitignore` | **Done** (2026-11-11) | `.gitignore` written before `local/` was created. `git check-ignore -v local/.probe` gives `.gitignore:2:local/`. The other three folders hold a `.gitkeep` so git can track them |
| 0.6 | Harry decides on the first commit | Waiting for Harry | Nothing is committed (F16). Suggested: after a look through `docs/reference/` for anything sensitive |

**Phase 0 exit gate:** 0.1 reported (yes), 0.2 decided (yes), 0.5 done (yes). **Passed.**

---

## 2. PRD corrections pending, and resolved discrepancies

The PRD has not been edited (section 10, rule 16). Harry will make the corrections in v1.8.

### 2.1 PRD corrections pending (for v1.8)

| # | PRD v1.7 says | Correction agreed by Harry | Evidence |
|---|---|---|---|
| X1 | F20: "No workflow on `test` is attached to a class." | "No **bridge-built** workflow is attached to a class." Class 34 "Service Agreement" is linked (forced) to workflow 108, and class 35 "Non-Disclosure Agreement" to workflow 107. Both are Acme objects, pre-existing (section 3.7). | Live read of `test`, `GetAllObjectClasses`, 2026-11-10 |
| X2 | Appendix A: "Automatic with no criteria (mode 4, 365 days)". | 365 is the stored default on all 70 Conformity transitions, manual ones included, so it says nothing about the 19. What sets them apart is automatic mode with empty criteria. **Step 1.4** should report the actual trigger mode of each of the 19, and look for what else moves those objects, for example the Conformity vault application finding states by alias. That makes a mode 1 (relative time) explanation less likely. | Live read of CONFORMITY_3.05, 2026-11-10 |

### 2.2 Resolved (2026-11-11)

| # | Discrepancy | Resolution |
|---|---|---|
| X3 | A task prompt asked to port preconditions into `create-workflow-from-spec.ps1`, ahead of the PRD order | Keep the PRD order: preconditions are step 2.4. That task is **cancelled**. `create-workflow-from-spec.ps1` was not changed for it |
| X4 | Empty `Progress.md` at the repo root versus `docs/PROGRESS.md` | Root file deleted. `docs/PROGRESS.md` is the only progress file |

---

## 3. Done so far (investigation history)

### 3.1 Bridge extracted and verified (2026-11-10)
- Standalone copy of the bridge in `MFilesBridgeAccess`. The scripts started byte-identical to the archive (`docs/EXTRACTION-REPORT.md`).
- **Workflow 110 "Demotest"** created on `test` from `uix/workflow-canvas/specs/demotest.json`: 7 states, 9 transitions (2 automatic on Contract Amount, 1027, below 5,000 and at or above 5,000). Audit: `rollback/2026-11-10_113355_create-workflow/`.
- **Readback** of 110 matched the spec: names, from and to, trigger modes, criteria, descriptions present, 7 layout positions.
- Encoding check passes.

### 3.2 Script changes in `scripts/create-workflow-from-spec.ps1` (2026-11-10)
This file now differs from the archive copy, which still has the old behaviour.
1. The duplicate-name guard is wrapped in `@( )`. It now reports "A workflow named 'Demotest' already exists (ID 110) - nothing written" instead of a COM error.
2. Both rollback modes write an audit folder, `rollback/<ts>_rollback-workflow/` or `_rollback-property/`, holding `audit.json` and `spec.json`. Status is `started` before the delete, then `deleted` or `failed: ...`.
3. The rollback hint after a create prints full paths, so it works from any folder.
4. The header examples include `-Apply` and a property rollback.

Each was verified with: an encoding check; parsing under PowerShell 7 and 5.1; dry runs (rollback for 110, a refused property delete, the Demotest duplicate, bridge-test); and a full round trip (below).

### 3.3 Round trips on `test` (2026-11-10)
| Run | Created | Rolled back | Audit folders | Baseline |
|---|---|---|---|---|
| 1 | Workflow 111 and property 1057 (bridge-test spec) | Both, with name checks | `2026-11-10_122404_create-workflow` (rollbacks wrote no audit then) | Fingerprints for 101 to 110 identical before and after |
| 2 | Workflow 112 and property 1058 | Workflow rolled back from `%TEMP%` using the printed hint; then the property | `2026-11-10_125953_create-workflow`, `_125955_rollback-workflow`, `_125956_rollback-property` | Fingerprints for 101 to 112 identical before and after |

- The secret scan found 0 matches in every audit folder.
- Workflow 110's fingerprint changed between the two runs (`0631C0664B5A1E72` to `C57F896E0655E0FC`). The only change was `xposition` 0 to 15, the canvas pan (now F4). Not caused by the bridge.

### 3.4 Documentation (2026-11-10)
- `docs/reference/` holds read-only copies of the cited archive documents, plus a README listing their sources. Test-user passwords are redacted at `ProvisioningAI-CLAUDE.md:341` and `encoding-check-report.md:328`. The archive `CLAUDE.md` was renamed so it does not load as instructions.
- `docs/ARCHITECTURE.md` names `test` as the permitted target (Harry's decision), records the rollback audit folders, and has script line references updated for the 3-line header shift.
- `README.md` has rollback examples and a note on audit folders.
- `uix/workflow-canvas/specs/demotest.json` added.

### 3.5 Scoping (2026-11-10, read-only)
- **Bridge coverage map** against the State and Transition dialogs. Now PRD F9 and F10.
- **Conformity live scope** (CONFORMITY_3.05, workflow 101). Now PRD F23 to F27 and Appendix A. Cross-checked against the VaultDNA repull (`ProvisioningAI/CONFORMITY_DNA_REPULL_2026-09-25.md`): 45 states and 70 raw transitions agree.
- **Add-in inventory.** `test` has 0 vault applications and 0 event handlers. On Conformity, `GetCustomApplications` returns 1 (M-Files Aino UI), while event handlers are registered for 8 namespaces (ConformityVaultApplication, Docned.VaultToolbox, Docned.SQL, Docned.HTTPCaller, DataReplicator, Docned.AP, MFiles.Aino, and PropertyCalculator, which is inactive). The add-ins used by the workflow all have active handlers.
- **Property Calculator** is not referenced anywhere in the Conformity workflow. Its stored configuration is empty or denied, and its old bound state `SET_CREDIT_NEGATIF` does not exist in 3.05. Now PRD F29 and D6.
- **Locate report** of existing COM write calls (now PRD F32 to F34 and Appendix B). Members checked by reflection against `Interop.MFilesAPI` 7.0.0.0.

### 3.6 Step 0.1 leftover check (2026-11-10, read-only)
Every Acme object that `build-acme-solution.ps1` creates is on `test`. Each has a `CREATE` line in one of the 24 apply audit logs (`ProvisioningAI/rollback/2026-11-09_*_build-acme/`).

| Category | Found |
|---|---|
| Value lists | 101 Region, 102 Employee Role |
| Object types | 103 Customer, 104 Employee, 105 Contact Person |
| Classes | 2 Customer, 3 Employee, 4 Contact Person, 34 Service Agreement (workflow 108, forced), 35 Non-Disclosure Agreement (workflow 107, forced) |
| Named ACL | 9 Acme Contracts |
| Workflows | 107 Acme - NDA, 108 Acme - Service Agreement (both carry the build-acme description marker) |
| User groups | 101 Acme Solution Users, 102 Contract Managers, 103 Executive Management Team |
| Views | 122, 123, 124 (Service Agreement views) |

- **Creation dates are Unknown:** admin objects expose no created-date member.
- **"Contract Review" assignment class:** logged as `CREATE` in 4 runs but does not exist, which matches Appendix C rule 17. An audit `CREATE` line records an attempt, not a success.
- **Possible dry-run modifications:** a dry run could have modified existing objects without a trace (dry runs write no log), and that can't be ruled out.

### 3.7 Pre-existing objects on `test` (not built by this bridge)

Decision 0.2 (Harry, 2026-11-11): **keep them all and delete nothing.** None of these, nor anything they contain, may be credited to this bridge in any later readback, compare, coverage count or test. They are the source for the Acme export in step 4.7.

| Category | ID: name | Built by |
|---|---|---|
| Workflows | 101 Canvas Sample - Invoice Approval; 102 Claude Demo - Supplier Contract Review; 103 Claude Demo 2 - Contract Revisions; 104 Claude Demo 3 - Contract Routing | Archive `create-workflow-from-spec.ps1`, 2026-11-09 |
| Workflows | 107 Acme - NDA; 108 Acme - Service Agreement | Archive `create-workflow-from-spec.ps1`; states, actions, preconditions and permissions added by `build-acme-solution.ps1` |
| Value lists | 101 Region (3 items); 102 Employee Role (8 items) | `build-acme-solution.ps1` |
| Object types | 103 Customer; 104 Employee; 105 Contact Person | `build-acme-solution.ps1` |
| Classes | 2 Customer; 3 Employee; 4 Contact Person; 34 Service Agreement (forced to workflow 108); 35 Non-Disclosure Agreement (forced to workflow 107) | `build-acme-solution.ps1` |
| Named ACL | 9 Acme Contracts | `build-acme-solution.ps1` |
| User groups | 101 Acme Solution Users; 102 Contract Managers; 103 Executive Management Team | `build-acme-solution.ps1` |
| Views | 122, 123, 124 (Service Agreement views) | `build-acme-solution.ps1` |
| Properties | 1027 Contract Amount; 1028 Expiration Date; the Acme properties listed in the build-acme audit logs | Archive bridge (1027, 1028) and `build-acme-solution.ps1` |
| Vault users and Employee objects | 8 users and 8 Employee objects (not read in step 0.1) | `build-acme-solution.ps1` |

**Built by this bridge:** only workflow **110 Demotest** (2026-11-10), the reference workflow. Workflows 111 and 112 and properties 1057 and 1058 were created and rolled back.

---

## 4. Open items

| # | Item | Owner | PRD link |
|---|---|---|---|
| O2 | Rotate the two archive test-user passwords | Harry | 0.3 |
| O5 | First commit (suggested: after a look through `docs/reference/` for anything sensitive) | Harry | 0.6, D17 |
| O7 | PRD v1.8: correct F20 | Harry | X1 |
| O8 | PRD v1.8: correct Appendix A "365 days", and the step 1.4 wording | Harry | X2 |
| O9 | Conformity application list shows 1 app, but handlers show 8 namespaces; the archive recorded 14 apps. Check in Admin's Applications list | Harry; step 1.2 | FR-5 |
| O10 | Contents of the 5 Conformity mode-5 scripts (235 characters each) not read | Step 1.2 | 2.7, R12 |
| O11 | ACL entry contents on Conformity states and transitions not read | Step 1.2 | R3 |
| O12 | Two Property Calculator configuration types returned "Access denied" | Step 9.2 | R4, F52 |
| O13 | HTTP Caller has active handlers but is not wired into the workflow; purpose unresolved | Harry | FR-5 |
| O14 | Workflow Canvas UIX (`uix/workflow-canvas/`) is not installed on `test` | Harry | F37 |
| O15 | `Invoice_PO_Matching-2.0.0` and `app_Refonte_V_2.0.8` packages are in `Xerox/Vault/Packages/` but not installed on either vault; no reference found | Harry | none |
| O16 | `docs/Master_Prompt_v3.2.md` has not been reviewed against the PRD. Not blocking | Not yet scheduled | D.2, 5.1 |
| O17 | The PRD's open questions Q1, Q4 to Q12 | Harry | Section 16 |

---

## 5. Vault state on `test` (2026-11-10)

| Workflow | Name | Origin |
|---|---|---|
| 101 | Canvas Sample - Invoice Approval | Archive bridge, 2026-11-09 |
| 102 | Claude Demo - Supplier Contract Review | Archive bridge, 2026-11-09 |
| 103 | Claude Demo 2 - Contract Revisions | Archive bridge, 2026-11-09 |
| 104 | Claude Demo 3 - Contract Routing | Archive bridge, 2026-11-09 |
| 107 | Acme - NDA | Archive bridge; behaviour added by `build-acme-solution.ps1` |
| 108 | Acme - Service Agreement | Same as 107 |
| 110 | Demotest | This bridge, 2026-11-10. Reference; do not change |

- **Properties in use:** 1027 Contract Amount and 1028 Expiration Date, plus the Acme properties.
- **Round-trip leftovers:** workflows 109, 111 and 112, and properties 1056 to 1058, were created and rolled back.
- **Add-ins:** none installed.
