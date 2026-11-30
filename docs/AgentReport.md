# AgentReport: MFilesBridgeAccess

**Owner:** Harry Joseph
**Written by:** Claude, 2026-11-24 16:10 (America/New_York)
**Status:** Report. Not a PRD. No decision is recorded here.
**Basis:** Repo read on 2026-11-24 (local HEAD `539359a`, 2026-11-22 20:24). No vault call was made for this report. The last repo activity is 2026-11-22 20:36. Facts are labelled **Confirmed** (read in the repo or ran) or **Not verified**.

---

## 1. Summary

| Question | Short answer |
|---|---|
| What are we building? | A governed bridge. An AI writes a JSON blueprint. Scripts check, plan, apply, read back and roll back the change in M-Files. A person approves each write. |
| Where does it run? | On Harry's office computer, against one vault: `testVault`. |
| What is the near goal? | The Acme demo (M-Files certification, Part II). Show that an AI can build the Acme contract solution from the requirements, with approval and rollback. |
| What is the long goal? | AI-assisted vault provisioning: reuse a proven vault, customize it for a new customer, with AI support (`docs/ai-assisted-vault-provisioning.md`). |
| Where are we now? | Most Acme configuration capabilities are proven live at configuration level, each with apply, readback and rollback. Behaviour on real objects is not tested. The full Acme build and the three rehearsal runs are not done. |
| What is the main risk? | Everything proven is configuration. Routing, edit lock, tasks, date triggers and view contents were never tested on an object. |

---

## 2. What we are doing

### 2.1 The pipeline

```
Acme requirements (text)
        |
   AI writes a blueprint (JSON)
        |
   bridge-check     offline, no vault
        |
   bridge-plan      read-only on the vault
        |
   dry run          shows what would change
        |
   Harry approves   bridge-approve.ps1, types "testVault"
        |             (single use, valid 15 minutes)
   bridge-apply     the only write step
        |
   readback         reads the vault, compares with the plan
        |
   rollback         from the journal, back to baseline
```

Confirmed from `mcp/README.md`, `CLAUDE.md` and `docs/HANDOVER-NEXT-CHAT.md`.

### 2.2 Who does what

| Party | Role |
|---|---|
| Harry Joseph | Owner. Approves plans. Applies and rolls back in his console. Confirms maturity levels. Decides every PRD change. |
| Claude (chat) | Builds code, tests, fixtures and reports. Plans and dry-runs. Runs read-only readback and discovery after Harry confirms M-Files Admin is online. |
| VS Code AI (Copilot) | Offline builder in earlier phases. Optional now. Has no vault access. |
| Other agent | Owns the Metadata Card and add-in configuration workstream (Config control). |

### 2.3 Safety rules (summary of `CLAUDE.md` and `docs/PRD.md` section 10)

1. Write only to `testVault`. Reference vaults are read-only.
2. Dry run is the default. A write needs an approval file made by Harry in a console.
3. The AI never approves. The MCP tools never create an approval file.
4. Before any command that connects to a vault, Harry confirms M-Files Admin is online.
5. Changing or deleting anything the bridge did not create needs Harry's approval.
6. No password, key, token or connection string in any file or report. `local/` is git-ignored.
7. No commit or `git add` unless Harry asks. GitHub is disabled; commits stay local.
8. No PRD edit unless Harry approves the text. Each new capability gets a narrow D52 extension first.
9. Reflection first: check every COM member in `Interop.MFilesAPI.dll` before use.
10. `.ps1` files are pure ASCII. `scripts/check-ascii.ps1` runs after every edit.
11. Every configuration follows `docs/ACME-REQUIREMENTS.md`. Each deviation is named with its reason.

### 2.4 Maturity levels (repo scale)

| Level | Meaning |
|---|---|
| 0 | Not built. |
| 1 | Design or location known. No code. |
| 2 | Code written, tested offline only. |
| 3 | Run once live on `testVault`, output checked. |
| 4 | Validated live, with rollback. **Harry confirms.** |

Demo rule: show a capability as working only at level 4, and state its scope. In this report, "configuration level 4" means: apply, readback and rollback passed on `testVault`. It does not mean the behaviour works on an object.

---

## 3. How we are connected to M-Files

```
Harry's office PC (Windows)
+-----------------------------------------------------------+
| Claude desktop app                                        |
|   |  local MCP server "mfiles-bridge" (Python, stdio)     |
|   |  tools: bridge_status, vault_status, bridge_check,    |
|   |         bridge_plan, bridge_apply, bridge_readback,   |
|   |         bridge_rollback                               |
|   v                                                       |
| pwsh 7 child process, fixed script, argument list         |
|   scripts/bridge-check | plan | apply | approve | discover |
|   v                                                       |
| M-Files COM API (Interop.MFilesAPI)                       |
|   v                                                       |
| M-Files server 26.10 (Windows SSO)  ->  testVault         |
+-----------------------------------------------------------+
```

- **Chat to vault:** Claude calls an MCP tool. The server runs one fixed script in a child `pwsh` process. The script uses the COM API. Confirmed (`mcp/server.py`, `mcp/README.md`).
- **Writes from chat:** An MCP write needs both an approval file and `BRIDGE_WRITES_ENABLED=1` in the server environment. In practice Harry runs the approve and apply commands himself in a console and says "done". Confirmed (`docs/HANDOVER-NEXT-CHAT.md`).
- **Claude's own workspace:** Claude reads and edits the repo folder through the desktop app's device connection. Claude cannot run PowerShell in its own workspace. Offline tests run in Harry's console. Confirmed (`docs/left_to_do.txt`).
- **Authentication:** Windows single sign-on with Harry's office rights. The default server address in the architecture notes is `localhost:2266`. Confirmed in `docs/ARCHITECTURE.md`; the live setting is Not verified here.
- **MCP tools stop at the write pipeline.** No tool returns discovery output, Metadata Card configuration or add-in configuration to the AI. Those reads and writes run as human-run scripts. Confirmed (`docs/ai-assisted-vault-provisioning.md` section 4.1; `mcp/server.py` last changed 2026-11-15).
- **Write target:** `testVault`, GUID `{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}`. The reference vault `CONFORMITY_3.05` is read-only.
- **Audit trail:** plan file, approval file, journal (`local\applied\`), evidence files, and a full report in `docs/PROGRESS.md` (434 reports). The server logs no event for Metadata Card or add-in configuration saves, so the journal and before-image under `local\` are the record.

---

## 4. Current position (2026-11-24)

- **Vault state:** at baseline. Last discovery (`local\discovery\7ed8a4e5-...`): value lists 11, object types 7, property definitions 96, classes 7, workflows 0, user groups 2, named ACLs 4, unresolved links 0. Every live cycle since 2026-11-19 ended at this baseline.
- **Last live work:** Step 17l (automatic values), rolled back 2026-11-22 20:21. Last commit `692e9a2`, then a docs commit `539359a`. No live activity since.
- **Phase gates:** The PRD phases (1 to 9) are not started in the formal sense. All work so far runs on the demo track under PRD D52 and its narrow extensions. `docs/PHASES-CHECKLIST.md` has no ticked box. Harry ticks it, not the AI.
- **Rehearsal log:** `docs/REHEARSAL-LOG.md` has no rows. No item is "Operational" (level 4 plus a passed rehearsal).
- **Stale files:** `docs/HANDOVER-NEXT-CHAT.md` sections 4 and 5 and `docs/left_to_do.txt` still list Step 17l as the next step. They are older than the 17l completion in `docs/PROGRESS.md`. The newest reports and the register in `docs/stepsTodemo.md` are current.

---

## 5. What we accomplished, step by step

All steps ran on `testVault` unless marked offline. IDs are plan IDs (first eight characters). Dates are 2026.

### 5.1 Foundation (11-10 to 11-13)

| Step | What | Result |
|---|---|---|
| Extraction | Legacy workflow bridge copied from ProvisioningAI into this repo (11-10). | Initial commit 11-11. ProvisioningAI stays frozen. |
| Steps 1 to 7 | `testVault` GUID recorded, connection test, DLL reflection, read-only `plan` tool, spike on throw-away objects, schema fields for lookup target and required flag. PRD D52 and D53. | Done 11-12. |
| 8a | Guard (`bridge-guard.ps1`), read-only planner, plan fingerprint, reuse proof. | Done. |
| 8b | Value lists, values, object types, property definitions: apply, readback, rollback. | Live 11-12: 38 creates, readback 56 of 56, rollback to baseline. A live run exposed a rollback defect on the automatic Owner property; fixed. |
| 8c | Workflows, states, transitions. | Live 11-13 (`cycle6.ps1`): 2 workflows, 6 states, 4 manual transitions, then removed. The 8bH and 8d cycles also passed live 11-13. |
| 8d | Classes with property associations, required flags, workflow links. | Full Acme structure plan `a8070f77`. |
| 8e | Readback with a planted mismatch. Encoding diagnosis. | Live 11-13. |
| Step 5 and 9 | MCP server 0.3.0 with 7 tools; `bridge-approve.ps1`. | Built 11-13. |
| First approved Acme apply | An approved apply through Claude desktop. | 11-15, plan `9578a9da`. Rollback by journal proven. |

### 5.2 Offline work packages and demo design (11-15 to 11-16)

| Step | What |
|---|---|
| WP0 to WP4 | Offline baseline, interop reflection, implicit-class properties, entry-transition field, user-group check and plan. Level 2. |
| Design docs | Acme requirements map, gap analysis, feature design, runbook, demo prompts, Master Prompt v3.2 to v3.5. |
| PRD D55, D56, D57, D58, D60 | User provisioning on the demo track; wider demo objective; credential convention; build order. |

### 5.3 User provisioning (D58, 11-16 to 11-19)

| Step | What | Result |
|---|---|---|
| D58 steps 1 to 6 | Membership management, vault users, login accounts, end-to-end chain. | Offline built; live cycles passed. |
| D58 steps 8 to 10 | Live person provisioning; discovery fixes. | Fixed a bridge bug found in the first live plan (8b). |
| Step 16a, 16b (D62) | Delete-first rollback of bridge-created accounts. | Plans `9c50fe6f`, `22d33e2c`, `c41e7857` (11-17 to 11-19). Level 4 confirmed by Harry for implicit-class properties and for deletion of bridge-created accounts (11-19 22:24). |
| Scope note | Proven on one spike person. The full 8-person run is not done. | |

### 5.4 Discovery and impact analysis (11-17 to 11-18)

| Step | What | Result |
|---|---|---|
| Discovery slice 1 | `bridge-discover.ps1`: value lists, object types, properties, classes, workflows, states, transitions, group counts, named ACL names, owner links. | Level 4 confirmed 11-17 19:35. |
| 11a, 11b | Discovery fixes; two-workflow spike. | Plan `b9385b77`; rollback proven 11-18. |
| 12a | Offline impact analysis (`bridge-impact.ps1`). | Checked on real discovery files; level 3. |
| 13a | Resolve owner links. | Live 11-18. |

### 5.5 Properties and notifications (11-18 to 11-19)

| Step | What | Result |
|---|---|---|
| 13b, 13b2, 13b3 | Properties on an implicit class; admin-list association fix. | Plan `5f2a8c31`. Level 4. |
| 14a to 14c | COM reflection of the unbuilt Acme requirements (14a); readback after rollback (14c). | Done 11-19. |
| 15a, 15a2, 15a3 | State action "send notification" (configuration and readback); 15a2 is the composite-plan scope check. | Plan `ba95832e`. Configuration level 4. A live apply failure was fixed. |
| 15b | Notification delivery test. | **Not run.** Waits for a recipient account name. |

### 5.6 Config control: Metadata Card and add-ins (11-19 to 11-22)

Owned by another agent. Run as human-run spike scripts, not MCP tools.

| Step | What | Result |
|---|---|---|
| Phase 1 probes | Read paths through Named Value Storage and the Admin domain (`M-Files.Configuration.Domains`). | Read route found. |
| W2, W3, W4, card group (D63) | Metadata Card rule, property placement, group Title, card group. | Apply, readback, rollback, byte-equal before-image. Desktop card check passed. |
| D64 | SQL Query Vault Application configuration, entry bound by workflow and state alias. | Plan, apply, readback, rollback, delayed readback passed. |
| D50 cleanup | Removed test classes and objects. | Done 11-21. |
| Aliases | Workflow and state aliases `WF.<Workflow>`, `WFS.<Workflow>.<State>`. | Plan `1338e2fc`. Proven live. |
| Property Calculator v2 (D6a, D65) | Read-only discovery; create-only write spike PC-W1. | Configuration is `{}` on `testVault`. The stale-plan guard refused one apply (correct: the add-in had saved defaults). A new plan applied, read back and rolled back byte-exact. Off the Acme path. |

### 5.7 Workflow behaviour (Steps 17 and 18, 11-21 to 11-22)

Each step followed the same order: reflection, D52 draft, Harry approves, offline build behind a closed guard switch, fixture design approval, live cycle (plan, dry run, apply, readback, discovery, rollback, readback, discovery at baseline).

| Step | Capability | ACME | Plan | Result |
|---|---|---|---|---|
| 17a, 17c | DLL reflection of state, transition, ACL, notification, trigger and identity members. | | | Done. Runtime Not verified at that time. |
| 17d, 17d2 | Fixed-group permissions offline; two collection fixes; lifecycle tests. | 1.3.6 | | 35 checks pass; gates identical to `wp0-run-2`. |
| 17e | Groups-only plan; transition permission, fixed group. | 1.3.6 | `fb236413`, `382b3f8c` | Configuration level 4. A readback defect was found and fixed (17e-fix). The written `StateACL` value did not persist (not proven). |
| 17f | State "Set permissions" action (edit lock). | 1.3.6, 1.3.7 | `610bd667` | Configuration level 4. |
| 18a to 18c | Entry transition from "(no state)". | supports 1.3.3 | `d625ee81` | Configuration level 4. |
| 17g | Automatic transitions with a property criterion (EUR 50,000 routing). | 1.3.6 | `b6c00e1c` | Configuration level 4. Criteria `> 50000` and `<= 50000`. |
| 17h | State preconditions "is not missing" (dates at signing). | 1.3.6, 1.3.7 | `f2de0bbe` | Configuration level 4. |
| 17i | "Create separate assignment" to a group; automatic move on completion (parallel review). | 1.3.5 | `2d657335` | Configuration level 4. |
| 17j | Automatic transitions on days to a date (expiry). | 1.3.8 | `b7108c43` | Configuration level 4. |
| 17k, 17k-fix | Common views with state conditions and grouping; every bridge-created property searchable. | 1.3.10 | `c3fc8b59` | Configuration level 4. First attempt `d20b603f` failed on a non-searchable property; rolled back. |
| 17l, 17l-fix | Automatic values: auto-number, placeholder title, class name property. | 1.3.4 | `56a13f0f` | Level 4 confirmed by Harry 2026-11-22 (configuration). First plan `f6a4d504` refused at dry run; fixed. |

### 5.8 Scorecard against the Acme requirements

| # | Requirement | State |
|---|---|---|
| 1 | Object types (1.3.1) | Level 4 |
| 2 | Value lists Region, Role (1.3.4) | Region level 4. Role not built. |
| 3 | Classes and properties (1.3.4) | Level 4 |
| 4 | Users and logins (1.2) | Level 4 per link; full 8-person run not done |
| 5 | Groups (1.3.3, 1.3.6) | Level 4 per link |
| 7, 8 | Workflows, manual transitions, discard (1.3.2, 1.3.9) | Level 4 |
| 9 | Parallel review (1.3.5) | Configuration level 4 |
| 10 | EUR 50,000 signing rule (1.3.6) | Configuration level 4 |
| 11 | Notify signers (1.3.6) | Configuration level 4; delivery not tested |
| 12, 13 | Required dates; edit lock at signing | Configuration level 4 |
| 15, 16 | Expiry marking and notification (1.3.8) | Configuration level 4 in parts |
| 17 | Three views (1.3.10) | Two of three, configuration level 4 |
| 20 | Title, Contract Number, defaults, owner filter (1.3.4) | Title and number level 4; defaults and filter not built |
| 21 | Entry transition | Level 4 |
| 14 | PDF conversion | Manual by Harry (decision 2026-11-19) |
| 18 | Word template; only CEO or CFO edit; notify on update (1.4.1) | Template manual by Harry; rest not built |
| 19 | Card sections and tool tips (1.4.2, 1.4.3) | Proven by spike (D63); other agent owns it; Harry sets the level |
| 6 | Named ACLs (1.3.3) | Not designed |

Deviations in force (each is named in the design reports): fixed reviewers group (1.3.5); fixed signer recipient (1.3.6); fixed owner group or recipient (1.3.8); "My Service Agreements" by creator (1.3.10); no Contract Owner default (1.3.4); rejection in parallel review is a manual "Return to draft". Exactly EUR 50,000 goes to Contract Managers.

---

## 6. What is left for `stepsTodemo.md` (the Acme demo)

### 6.1 Build items not done

| # | Item | Notes |
|---|---|---|
| 1 | Class condition in views, then the third view "My Service Agreements" (row 17) | Needs a small D52 extension. |
| 2 | Defaults: Document Date by a Metadata Card default rule (row 20) | Design step first. The other agent owns the card. |
| 3 | Employee data model: Contract Manager flag and Role list (rows 2, 20) | Neither Acme blueprint declares them. |
| 4 | Contract Owner lookup filter (`IPropertyDef.StaticFilter`) (row 20) | After item 3. |
| 5 | Named ACLs (row 6) | Not designed. |
| 6 | Only CEO or CFO edit the template; notify on update (row 18) | Not built. |
| 7 | Notification delivery test (Step 15b, row 11) | Waits for Harry's recipient account name. |
| 8 | Full 8-person user run (row 4) | One spike person is proven. |
| 9 | Merge the proven pieces into the Acme blueprint | Use ACME labels and states. Name every deviation. |
| 10 | One combined D52 decision for tests on objects | Routing, edit lock, preconditions, tasks, date firing, view contents. Needs object creation (content). |

### 6.2 Green-light criteria (before the demo)

| # | Criterion | State |
|---|---|---|
| 1 | Every requirement at level 4 or "by hand" with Harry's agreement | Open: items above |
| 2 | One full cycle of the Acme blueprint, counts back to baseline | Open. The 11-15 rehearsal covered structure and workflow shells only. |
| 3 | Two clean repeats in a row (run 1 check, rollback, repeat, run 3 is the demo) | Not started |
| 4 | Demo prompts tuned to the current Master Prompt (v3.5) | Open. `DEMO-PROMPTS.md` still refers to v3.2. |
| 5 | Demo fits the 15-minute approval window, or a planned re-approval | Open |
| 6 | Writes on for the run only; Admin online first | Standing rule |
| 7 | Recorded fallback run | Not started |
| 8 | Clean baseline | Admin property count is 96 against 95 after Step 15a3; cause Not verified. Decision on rollback or fresh vault still open. |

### 6.3 Decisions that wait for Harry

- Maturity levels for aliases, D63, D64 and the Metadata Card read (proven; level not set).
- Property Calculator: on or off the critical path; a D65 extension for modify and delete. Recommendation in `stepsTodemo.md`: off the path.
- Step 15b recipient account name.
- Combined D52 text for tests on objects.
- Whether `CLAUDE.md` gets a pointer to the proven scope register.

### 6.4 Open items

- `wp3` gate harness is stale and fails in `test-apply.ps1`. It fails the same at HEAD, so no recent step caused it. The standard gate (`run-gate.ps1 -Package d58-step15a`, checker 22 of 22, planner 20 of 20, identical to `wp0-run-2`) passes.
- SQL add-in status `Error`: cause Not verified.
- Untracked: `docs/left_to_do.txt`; gate folders `d58-step15a-gate-10`, `wp3-gate-5`, `wp3-gate-6` (left out of commits by Harry's decision).

---

## 7. What is left for the end goal (`ai-assisted-vault-provisioning.md`)

### 7.1 Definition of done (7 tests, from the doc)

| # | Test | State |
|---|---|---|
| 1 | Full vault DNA export of a source vault | Not built. `bridge-export.ps1` does not exist. Discovery covers structure only. |
| 2 | Import into an empty vault; diff shows no difference | Not built. No compare or diff script. |
| 3 | Requirement plus source DNA produce a change plan; the plan writes nothing | Partly. The planner works for a blueprint. No requirement-to-plan engine. |
| 4 | A person allows or declines each plan item | Partly. Approval is per plan, not per item. |
| 5 | Execute and verify with readback | Proven for the capabilities in section 5. |
| 6 | Rollback to the snapshot taken before | Proven per plan from the journal. No whole-vault snapshot. |
| 7 | One clone-and-customize cycle on a Conformity-based vault, no manual Admin work after approval | Not started. |

### 7.2 Gates

| Gate | Work | State |
|---|---|---|
| G0 | Finish the Acme demo (COM). | In progress: section 6. |
| G1 | Export full vault DNA; empty round-trip diff on `testVault`. | Not started. |
| G2 | gRPC 26.11 discovery: read the declarative structure schema; confirm admin writes. | Not started. The doc names the declarative whole-structure service as the key candidate for diff and clone. |
| G3 | Diff and plan against a requirement, no writes. | Not started. |
| G4 | Governed write: approval, execute, readback, rollback. | Proven for the demo capabilities. Rehearsal runs 1 to 3 not done. |
| G5 | Metadata Card and add-in read, then write, in the governed path. | Spike scripts passed (D63, D64). Not yet in plan, approval or MCP. |
| G6 | One clone-and-customize cycle on a Conformity-based vault. | Not started. |
| G7 | ERP, SQL and OCR as boundary configuration. | Not started. |
| G8 | Security, views, scripts, vault applications: read and write labels. | Views and permissions have configuration proofs. Scripts and vault applications are not covered. |

Rule from the doc: no write feature starts before its read feature passes its round-trip test.

### 7.3 Layer gaps that remain

- **AI context:** the AI cannot read the vault it changes. MCP has no discovery, Metadata Card or add-in read tool. Large DNA needs a retrieval strategy (chunking by class or workflow).
- **Behaviour on objects:** never tested for any workflow capability.
- **Per-item approval and a persistent approval record** with an approver role.
- **Whole-vault snapshot.** Class rollback does not check for objects in the class (known gap, warning `W_OBJECTS_NOT_CHECKED`).
- **Audit store:** one record per run (plan, approval, execution, readback).
- **Credentials:** login creation and password handling need a production design. The demo convention is not production architecture.
- **Named ACLs, views at scale, VBScript and triggered actions:** not covered.

### 7.4 Decisions the doc asks Harry to make (after the demo)

1. Primary API: gRPC for new work, COM for code inside M-Files, or a hybrid.
2. Client library: official API only, or the unofficial Python client pinned at 26.11.0.
3. Declarative structure service: read its schema before choosing the diff and clone design.
4. Approver model: who approves, and where (chat, console or both).
5. Audit store location.
6. AI platform: build on M-Files Custom Agents (beta, June 2026) or keep the bridge independent.
7. Scope of the first clone cycle: which Conformity-based vault is the reference.

### 7.5 Risks

Unofficial gRPC client can break on a server update. Customer networks need RDP access. Context size of a full DNA. A wrong AI plan (the approval gate and readback are the controls). Configuration saves leave no server event log. The add-in can show status `Error` after a partial save. PowerShell traps (`@($null).Count` is 1; an empty COM collection becomes `$null`; reflection of a derived interface misses inherited members; see `docs/skills.md` section 15).

### 7.6 Time saved

The estimate of 3 to 4 weeks saved per customer deployment is a hypothesis. Measure it on the first real cycle before it goes into a business case. This report makes no new schedule estimate.

---

## 8. Next steps in order

1. Harry decides the open items in section 6.3 that block the next build (class condition in views; recipient name; maturity levels).
2. Class-condition D52 extension, then the third Service Agreement view.
3. Employee data model, then the Contract Owner filter.
4. Defaults design (Document Date) with the Config control agent.
5. Named ACLs design.
6. Combined D52 decision for tests on objects; run those tests.
7. Merge into the Acme blueprint; one full cycle; two clean repeats; fallback recording; demo prompts on Master Prompt v3.5.
8. After the demo: G1 and G2 for the end goal.

## 9. Sources (all in the repo)

`CLAUDE.md`; `docs/PRD.md` (D52, D55, D56, D58, D62 to D65); `docs/stepsTodemo.md` (proven scope register, Acme status table); `docs/PROGRESS.md` (434 reports; last report 2026-11-22 20:24); `docs/HANDOVER-NEXT-CHAT.md`; `docs/left_to_do.txt`; `docs/ai-assisted-vault-provisioning.md`; `docs/maturity-label-demo.md`; `docs/ACME-REQUIREMENTS.md`; `docs/ARCHITECTURE.md`; `docs/PHASES-CHECKLIST.md`; `docs/REHEARSAL-LOG.md`; `mcp/README.md`; `mcp/server.py`; `git log` (local HEAD `539359a`).
