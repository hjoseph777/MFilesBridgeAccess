# Steps to the demo

Goal: paste the Acme requirements into Claude desktop, approve the design, approve the plan, and watch the bridge build it on the `testVault` vault and verify it.
Updated: 2026-11-12 (17:00). Tick a box only after the "done when" is true.

## Already done

- [x] MCP server `mfiles-bridge` 0.1.0 runs on the office computer (Python, mcp 2.3.0).
- [x] Claude desktop loads it. `bridge_status` returned `ok: true` on 2026-11-12.
- [x] Master Prompt v3.3 written (modeling rules, two approvals, workflow per class).

## Steps

| # | Step | Who | Writes to a vault? | Done when |
|---|---|---|---|---|
| 1 | Record the `testVault` GUID in `docs/PROGRESS.md`. Note which object types it already has (Customer, Contact person). | Harry | No | GUID recorded |
| 2 | Run the connection test against `testVault`. | Copilot | No | Connects with your office rights |
| 3 | Save the documents in the repo: PRD v2.0, CLAUDE.md, copilot-instructions, Master Prompt v3.3, DEMO-PROMPTS, ACME-REQUIREMENTS-MAP, this file. Add `Logs/` and `vault-history.json` to `.gitignore`. | Harry | No | Files in place |
| 4 | Reflection on the Interop DLL: value list, object type, and class-workflow members. | Copilot | No | Exact calls and arguments listed |
| 5 | Add a `plan` tool to the MCP server. It runs the legacy script without `-Apply`, on `testVault` only. | Copilot | Read only | Claude shows a workflow plan from a chat |
| 6a | Office proof of what the bridge already claims: run the legacy script on `testVault` with a small spec (2 properties, 3 states, 2 transitions). Read back. Roll back. | Copilot | Yes, `testVault` | Properties, states and transitions created and read back at the office |
| 6 | Spike on `testVault`: one throwaway value list, object type, value-list property, lookup property, and class with its workflow link. Read back. Delete. | Copilot | Yes, `testVault` | Each call proven; traps written down |
| 7 | Add the two blueprint fields: lookup target, required flag. | Copilot | No | Acme blueprint passes check |
| 8 | Build the proven calls into the bridge, in order: value lists, object types, properties, workflow, classes with properties and link. Plan, apply, readback, compare. | Copilot | Yes, `testVault` | A second run changes nothing; a planted mismatch is caught |
| 9 | Add `check`, `apply`, and `rollback` tools to the MCP server. Apply accepts only an approved plan, on `testVault` only. | Copilot | Yes, `testVault` | Apply refuses a stale plan and any other vault |
| 10 | Run the full Acme flow from Claude desktop with Master Prompt v3.3. Tune `docs/DEMO-PROMPTS.md`. | Harry + Claude | Yes, `testVault` | Structure and both workflows match the approved design at readback |
| 11 | Rehearse three times from a clean vault state. Save the expected outputs. Record a fallback video. | Harry | Yes, `testVault` | Three clean runs in a row |
| 12 | Demo to Michel. | Harry | Yes, `testVault` | Done |

Steps 4 and 5 can run while step 3 is in progress. Steps 6 to 9 are the real work.

## Status, 2026-11-12

**Next session (morning), in order:** (1) Harry runs the three live cycles, six commands each, each ending at 18/7/95/7/0: 8b-H plan 2f7bf060-e055-40dd-9ca3-c7f01d7ef065, 8c plan a21895c2-c1e2-4e19-94fb-8241209695a9, 8d plan a8070f77-048c-462a-ad1e-6881618d04df (commands are in the Copilot reports in `PROGRESS.md`). (2) Claude reviews the output and ticks the evidence. (3) Step 9 prompt (MCP tools; needs a non-interactive confirmation design). (4) Security track and scope tracks wait for Harry's answers (see the scope and logins sections).

| Step | State |
|---|---|
| 1, 2, 4, 6, 6a | Done (proven at API level on `testVault`; final zero-workflow check pending) |
| 7 | Done 2026-11-12: D52 and D53 in the PRD; schema, `bridge-check.ps1` (pwsh 7 only), 16 fixtures as expected. |
| 8a | Done 2026-11-12: guard (`bridge-guard.ps1`), `bridge-plan.ps1` read only, fingerprint, `-Verify`, reuse proof on existing items. Live reuse for value lists and workflows is proven by the 8b and 8c second runs. |
| 8b | DONE and proven live 2026-11-12 (`bridge-apply.ps1`): apply of 38 creates (2 value lists, 11 values, 5 object types, 20 property definitions), readback 56/56, rollback by journal back to 18/7/95/7/0 (metadata 212), automatic Owner and implicit items gone with their parent. A live run exposed a rollback defect (automatic `Owner (<type>)` property flagged as in use); fixed by Copilot with ID-based exemption and tests. Awaiting Harry's tick. Open: decision H (recommend keep declared Region and Role lookups), then re-run the full lifecycle on the corrected fixture. |
| 8b-H | Built and tested offline 2026-11-12 (decision H: reserved generated names, option B). Live lifecycle run pending: plan 2f7bf060-e055-40dd-9ca3-c7f01d7ef065 (six commands, see the 8b-H report in `PROGRESS.md`). |
| 8c | Built and tested offline 2026-11-12 (68 apply tests pass): workflows, states, transitions apply, readback, rollback. Live lifecycle run pending: plan a21895c2-c1e2-4e19-94fb-8241209695a9 (six commands, see the 8c report). Counts expected 18/7/95/7/0 to 18/7/95/7/2 and back. |
| 8d | Built and tested offline 2026-11-12 (94 apply test lines pass): classes with associations, required flags and workflow links. Full Acme plan a8070f77-048c-462a-ad1e-6881618d04df, expected 18/7/95/7/0 to 25/12/127/15/2 and back. Live cycle pending, after 8b-H and 8c. 8c-fix done 2026-11-12 22:45: rollback now removes a journal-created workflow whole with `RemoveWorkflowAdmin` (proven call); 100 apply test lines pass. |
| 8e | Full readback and rollback with a planted mismatch. After 8d is proven live. |
| 5, 9 | Built and tested offline 2026-11-13 (`mcp/server.py` with 7 tools, `bridge-approve.ps1`, 125 apply test lines, 15 Python tests). Live proof pending: Claude desktop config edit, then one approved apply through Claude. |
| cycle6 | `cycle6.ps1` (repo root) runs one live cycle in one call; reviewed, fixed and tested offline 2026-11-13 (25 mocked tests); `-DryRunOnly` passed live, read-only, for 8bH, 8c and 8d. Run order per cycle: `pwsh -NoProfile -File .\cycle6.ps1 -Cycle 8bH -DryRunOnly`, then `pwsh -NoProfile -File .\cycle6.ps1 -Cycle 8bH` (type `testVault` twice when bridge-apply asks); then 8c, then 8d. Details: `docs/LIVE-RUN-INSTRUCTIONS.md`. Done only after Harry's full 8bH cycle passes. |
| Master Prompt | v3.4 written 2026-11-13 (`docs/Master_Prompt_v3.4.md`); untested with Claude desktop. Live run steps: `docs/LIVE-RUN-INSTRUCTIONS.md`. `DEMO-PROMPTS.md` still refers to v3.2 (tune at step 10). |
| 8 | 8a, 8b done live; 8b-H, 8c, 8d built, live cycles pending (Harry); 8e not started. |
| 10, 11, 12 | Not started |

Rough remaining effort (estimate, not a commitment; revised after the step 7 finding): step 7 two to three Copilot sessions (schema and check from scratch); step 8 about four to six; step 9 one to two; step 10 one to two rounds; step 11 Harry's time. Step 8 is the largest piece and may grow if rollback with objects present or workflow entry (AT-2.7) proves harder.

Interim option (not chosen): workflow-only demo using step 5 `plan` tool and the legacy script with a guard, structure created by hand in Admin.

## Capability tracker: from "not resolved" to "resolved"

A row turns to Resolved only when its proof exists. Harry ticks it.

| Capability | Status | Fixed by | Proof required |
|---|---|---|---|
| Claude reaches the machine through the MCP server | Resolved 2026-11-12 | Done | `bridge_status` returned ok |
| Property definitions, states, transitions, simple triggers (office) | Property definitions proven on `testVault`, 2026-11-12: Text, Integer, Floating, Date, Timestamp, Boolean, MultiLineText, Lookup, MultiSelectLookup, with aliases. A workflow with 2 states and one manual transition was created and rolled back with the legacy script at the office (step 6a); automatic transitions, criteria and other triggers were not tested. Awaiting Harry's tick. | Step 6a | Created and read back on `testVault`, then rolled back |
| Value lists | Proven by the spike on `testVault`, 2026-11-12. Not yet in the bridge (step 8). Awaiting Harry's tick. | Steps 4, 6, 8 | Created with the Region values, read back, a property uses it |
| Create an object type | Proven by the spike on `testVault`, 2026-11-12. Not yet in the bridge (step 8). Awaiting Harry's tick. | Steps 4, 6, 8 | Employee created and read back; Customer and Contact person reused if present, never duplicated |
| Create a class and associate properties | Proven by the spike on `testVault`, 2026-11-12. Not yet in the bridge (step 8). Awaiting Harry's tick. | Steps 6, 8 | Class created with all its properties in one call; a class that cannot take all its properties is skipped, never half-created |
| Class-to-workflow link | Proven by the spike on `testVault`, 2026-11-12: `Workflow` and `ForceWorkflow` set when the class is created, read back as workflow 101 with force false (default) and force true (forced). Not yet in the bridge (step 8). An object entering the workflow (AT-2.7) is not tested. Awaiting Harry's tick. | Steps 4, 6, 8 | Link set during apply; readback shows the workflow on the class; missing link is reported as failed |
| Class on a custom object type | Proven on `testVault`, 2026-11-12: classes created on two custom object types and on Document with associated properties and required flags, read back through `GetObjectClass`. M-Files also adds an automatic class and an automatic MultiSelectLookup property with each object type (removed with the type). Modifying an existing class (needed to add properties to an automatic class) is not proven. The clean re-run with the corrected readback passed (2026-11-12: Vendor 18, Company 19, Invoice 20 all OK; counts back to 18/7/95/7/0). Awaiting Harry's tick. | Steps 6, 8d | Class created on a custom object type with its properties, read back, removed |
| Readback and compare against the blueprint | Not resolved | Step 8 | A planted mismatch is caught |
| Rollback of classes and object types | Proven for empty `ZZ_SPIKE_` items on `testVault`, 2026-11-12. Not yet tested with objects present. | Steps 6, 9 (decision C) | Delete tested on `testVault`. If it fails, the demo claims workflow rollback only. |

## Tool contract (step 8)

Every new bridge tool must have this written down before it is built. Create-only first. An update tool is added only after the spike shows a safe way, because updating a class replaces its whole property list.

| Tool | Inputs | Permission needed | Success returns | Error returns |
|---|---|---|---|---|
| create value list | name, alias, values | Vault administrator | ID, name, values as read back | exists with different values (reported, not changed); target vault not permitted |
| create object type | name, plural name, alias | Vault administrator | ID, alias as read back | exists (reused); external-source type (refused, create in Admin); target vault not permitted |
| create property definition | name, alias, data type, value list or object type target | Vault administrator | ID, type, target as read back | exists with a different type (reported, not changed); target is missing |
| create class | name, alias, object type, property list with required flags, workflow, workflow mode | Vault administrator | ID, all properties, workflow as read back | any property cannot be added (class skipped, nothing created); workflow missing |
| link class to workflow | class, workflow, mode | Vault administrator | class shows the workflow at readback | link missing at readback (class reported as failed) |

All tools: refuse when the target is not the permitted vault; never print a secret; return `ok`, `items`, `errors`, `warnings`; log the machine and vault.

## Test log

One row per proof or spike run. "Proven" always names the machine and the vault.

| Date | Machine | Vault | What was tested | Result | Notes |
|---|---|---|---|---|---|
| 2026-11-12 | Office | none (no M-Files call) | MCP `bridge_status` from Claude desktop | Pass | Server 0.1.0, mcp 2.3.0 |
| earlier | Home | `test` (home) | Properties, states, transitions, simple triggers | Pass (per Harry) | Not yet repeated at the office; see step 6a |
| 2026-11-12 | Office | `testVault` | Structure spike: value list with items, object type, two lookup properties, class with associations and required flags; readback; cleanup | Pass. Counts returned to start. | No workflow on the vault, so the class link was not tested. Metadata version 2 to 17. |
| 2026-11-12 | Office | `testVault` | Data-type spike: 8 property data types with alias readback, value list with alias, duplicate-name test; cleanup | Pass. Counts returned to start. | Duplicate names are accepted by M-Files. Metadata version 17 to 38. |
| 2026-11-12 | Office | `testVault` | Workflow and link spike: legacy script created `ZZ_SPIKE_Workflow` (2 states, 1 transition); structure spike with default and forced class links; cleanup | Pass for B, C and D (workflow 101 deleted by ID). Zero workflows confirmed by the START lines of later runs. | First run of the legacy script at the office. Legacy script has no vault-name guard. Metadata version 42 to 59. |
| 2026-11-12 | Office | `testVault` | Custom-object-type class spike (D53), two runs: object types Vendor and Company, classes, lookups, Invoice class on Document | Run 1 and run 2 stopped on a readback error in the spike itself (`GetObjectClassAdmin` does not list associations). Run 2 output shows every association and required flag correct through `GetObjectClass`. Counts returned to 18 / 7 / 95 / 7 / 0 both times. | M-Files adds an automatic class and property with each custom object type; the class cannot be deleted alone, only with its type. Metadata version 60 to 78 to 108. |
| | | | | | |

## Decisions needed from Harry

| # | Decision | Needed before |
|---|---|---|
| A | Demo scope: structure plus workflow states, transitions, and criteria (Tier A), or more | Step 7 |
| B | One writer: port the proven Vault Manager functions into the bridge | Step 8 |
| E | AP part of the demo: Vendor and Company are custom object types (Designed), with a Vendor class and a Company class; the Invoice class on Document has lookups to both (confirmed by Harry 2026-11-12). Invoice workflow still open. D53 spike approved. | Step 8d |
| D | How the vault is returned to a clean state between rehearsals: rollback, or a fresh vault from a backup | Step 11 |

## Demo scope clarifications (Harry, 2026-11-12 21:49)

Replaces the former "Not in the demo" list. Items below are in scope for the Acme demo unless marked deferred. Nothing here is built or tested yet; the blueprint 1.0 schema and the bridge cover only value lists, object types, property definitions, workflows (8c), and classes (8d). Each row needs a spike on `testVault` before it can be claimed.

| Area | In the demo | What is still to define or prove | Bridge support today |
|---|---|---|---|
| AP workflow: notifications | Yes | Which transitions or states notify, recipients, message content | None. Not in blueprint 1.0. |
| AP workflow: 30-day expiry trigger | Yes | Trigger event; when the 30 days start (which date property); recipients; expected action (state change, notification, both). If done through properties: which properties, and whether the trigger reads or updates them. Harry to answer these; Claude does not assume them. | None. The legacy spike proved only a manual transition; automatic transitions and triggers are not tested. |
| PDF conversion | Essential | What the clients provide automatically versus what must be configured; test the intended Word to PDF flow in the demo vault | None |
| Views | Essential | Which views, filters, grouping; test in the demo vault | None |
| Word template | Essential | Which class uses it, where it is stored, which properties it fills | None |
| Metadata card sections | Essential | Which properties go in which sections, per class | None. Class associations exist (8d) but not card layout. |
| Users and logins | Yes: create a sample account and its users and logins in the demo setup | Who creates the accounts (Harry as vault or server admin, or an IT/admin process); how access is verified (log in as each sample user and check what they see) | None. Out of scope of the bridge unless a spike shows it can be configured safely. |
| Named ACLs | Deferred to a later phase | Permissions still need an agreed approach before any production rollout (documented here as a standing condition) | None |

Open questions that decide the plan (Harry):

1. Does "essential" for PDF, views, Word template and metadata card mean the bridge builds them, or that they are configured by hand in the demo vault and shown as part of the demo flow? The bridge can only claim what it has built and read back.
2. The four AP trigger definitions listed above.
3. Order: the structure and workflow demo (steps 8c to 10) stays first; these items are added as separate tracks so they cannot block the proven path.
   - Harry accepted this order on 2026-11-12 22:25 and will allow the extra time. Still open: for each item, built by the bridge or configured by hand (question 1). Decide per item after step 10 passes.

Impact: the demo grows from structure plus workflow to a fuller solution. Previous estimate (about 6 of 10 to a structure-and-workflow demo) no longer covers the whole scope. A revised estimate follows once Harry answers question 1.

### Findings from the Acme requirements review (Claude, 2026-11-12 22:40)

Source: `docs/ACME-REQUIREMENTS-MAP.md` (the original "Certification Test - Part II" document is not in the repo).

| Topic | What the map says | Consequence for the demo |
|---|---|---|
| Metadata card sections and tool tips | Doc 1.4.2 and 1.4.3; PRD Phase 9 part B (last); F51 route to read and write the card is a hypothesis, not tested | Needs a read-route probe (PRD 9.2) before anything can be written. Hand configuration in the vault is the safe fallback. |
| Users | Doc 1.2 and Table 1: 8 users, 5 of them Contract Managers | User names are in Table 1 of the source document; they are not in the repo. Save the document or the table in `docs/` (without the test-user password rule). |
| Roles | Value list Role: CEO, CFO, Sales Director, Engineering Manager, Key Account Manager, Sales Engineer, Solution Architect, Service Manager. Each Employee has a Role and a Contract Manager yes/no flag. | Harry confirmed (22:35) that "vice president" was only an example of roles, not an exact title. The approval rule stays as stated in Doc 1.3.6 (over 50,000 EUR only CEO or CFO may set "signed internally"; otherwise any Contract Manager). |
| Groups | Contract Managers (5) and Executive Management (CEO, CFO), Derived | Groups and the permissions that use them are security configuration, not structure. |
| Two different things | (a) Employee records with a Role value: data in the vault. (b) Vault user accounts and logins with group membership: security. | The bridge writes structure only; neither (a) nor (b) is supported yet. |
| Logins: evidence and PRD safeguard 8 | Safeguard 8: "Reuse existing server logins. Never create, enable, or change one." Legacy script header: the Acme logins already existed on the server and were only mapped into the vault. | **Checked by Harry's screenshots, 2026-11-12 22:36 (Confirmed):** the server has 10 M-Files login accounts: AlexK, AndyN, BillR, JohnS, JonathanL, KimberleyM, MikeT, SamuelL, TinaS, TommyH (none disabled), plus the Windows account XRXNA\50594893 (named user). `testVault` Users holds only XRXNA\50594893 (ID 1). So the logins exist; none is mapped into `testVault` yet. No need to create any login. Open: the document's Table 1 lists 8 users, the server has 10 sample logins; which 8 are the Acme users is not recorded. Mapping existing logins into `testVault` (and groups) is a vault-level change; whether safeguard 8 allows it is Harry's decision. PRD not edited. |

### Requirement: the bridge adds login accounts and vault users (Harry, 2026-11-12 22:38)

Harry wants the bridge to be able to add server login accounts and vault users, regardless of the existing ten sample logins. This reverses PRD safeguard 8 and Master Prompt rule 10 ("do not create, enable, disable, or change user accounts or logins"). Recorded as a requirement only; PRD and Master Prompt are not edited until Harry instructs it. Track: security, after step 10, own spike first.

Design points to settle before building (recommendations):

| Topic | Recommendation |
|---|---|
| Two different scopes | A login account is server-wide (affects every vault on the server, and licences). A vault user is inside one vault. Treat them as two kinds with two guards. Vault users and groups: `testVault` only, name then GUID, as today. Login accounts: a separate server guard (server name check, typed confirmation naming the server), because the blast radius is larger than `testVault`. |
| Passwords | M-Files authentication logins need a password. The AI never sees or writes one; it is never in a blueprint, plan, journal, log or report (safeguard 6). Harry types it at apply through a secure prompt, or the login uses Windows authentication. |
| Licence type | A login consumes a licence (the screenshot shows "Named user" for the Windows account). Blueprint must state the licence type per login; the plan shows the count; Harry approves it. |
| Allowed names | Only logins declared in the approved plan, with a naming convention for sample users (to be agreed) so rollback and cleanup are exact. |
| Rollback | Only entries in the bridge journal. Prefer disable over delete for logins; a deleted login cannot be restored with its history. Never touch the Windows administrator account or any login not in the journal. |
| Readback | Read the login and the vault user back by login name and ID; compare full name, authentication type, disabled flag, licence type, group membership. |
| Groups | Contract Managers and Executive Management (Derived); members by login name; a group is a vault-level item. |
| Not in scope | Passwords, named ACLs (deferred), anything outside `testVault` and the declared logins. |

Needed from Harry: the naming convention; which of the 10 existing logins (if any) are reused; licence type for new ones; whether Windows or M-Files authentication; the PRD instruction to replace safeguard 8 with a guarded rule.

## Status update (Claude, 2026-11-13 10:30), superseded by the 14:30 update below

| Item | State |
|---|---|
| `cycle6.ps1` | Fixed and hardened by Copilot (25 offline tests). `-DryRunOnly` passed for 8bH, 8c and 8d; all three plans still valid (Confirmed by Copilot, PROGRESS.md "Report: cycle6"). |
| Live cycles 8bH, 8c, 8d | Not run yet. `vault_status` at 10:27 shows `testVault` at baseline: 18 / 7 / 95 / 7 / 0, metadata version 212 (Confirmed). |
| MCP server | 0.3.0 running; `bridge_status` ok, `writesEnabled` false (Confirmed 10:27). Logging and `E_API` containment added; the 14:21 UTC exit was not explained by the logs. Harry reports the failure was an M-Files Admin tool not started; not proven. |
| Vault-online rule | `CLAUDE.md` rule 13: confirm M-Files Admin tools are online before any vault-connecting call. A script-level online check is not built (undecided). |
| Encoding check and 8e prep | Report in PROGRESS.md (2026-11-13 10:59). Offline: NFC normalisation in checker, planner, apply and readback; UTF-8 with or without BOM; malformed child bytes do not crash capture; 11 encoding tests, apply tests and 18 MCP tests pass (Confirmed offline). Live COM Unicode behaviour not verified. 8e blueprint ready (`local/apply-8e-blueprint.json`, 6 creates, one accented value; two read-only plans gave the same fingerprint, Confirmed 11:18). Expected after apply 20 / 8 / 99 / 9 / 0; rollback returns to 18 / 7 / 95 / 7 / 0. Design approval is false, so apply is refused until Harry approves; any edit changes the checksum and needs a new plan. Decision G stays: an added association is a warning, not a readback mismatch. |
| Language | English names for the first run; French pass afterward. Accents untested through the bridge. |
| Estimate | About 8 of 10 for the original demo (structure, workflows, classes); about 5 of 10 with the added scope. |

Next, in order: (1) decide the script-level online check; (2) `cycle6.ps1 -DryRunOnly`, then the full cycle for 8bH, 8c, 8d; (3) small 8e blueprint with one accented name, then the 8e tamper run; (4) one approved apply through Claude; (5) Acme run, rehearsals, demo.

## Status update (Claude, 2026-11-13 14:30)

| Item | State |
|---|---|
| **Cycle 8bH (live)** | **PASSED 12:21 to 12:23 local** (`cycle6.ps1 -Cycle 8bH -PlanId 7af21a36-...`, log `cycle-8bH-full-20261113-122136.log`). All 7 rows PASS (Confirmed from console output). Apply 18/7/95/7/0 to 25/12/127/12/0, journal complete; readback all `match` (value lists, 13 values, 5 object types with their automatic class, default property and Owner property, 20 properties); rollback to 18/7/95/7/0, journal rolledBack, counts check match; final rollback dry run clean. Metadata version 212 to 244 (apply) to 288 (rollback), not restored (expected). Step 4 shows `W_COUNTS_DIFFER` because the dry run compares the post-apply vault with the pre-apply counts: by design, cosmetic. |
| **Cycle 8c (live)** | **PASSED 12:27 to 12:29 local** (`cycle6.ps1 -Cycle 8c -PlanId d6ce2ae1-...`, log `cycle-8c-full-20261113-122741.log`). All 7 rows PASS (Confirmed from console output). First live workflow create and remove: 2 workflows, 6 states, 4 manual transitions; apply 18/7/95/7/0 to 18/7/95/7/2, journal complete; readback all `match`; M-Files added **no** automatic states or transitions to the new workflow shells (`statesAfterShell` 0, `transitionsAfterShell` 0, both workflows); rollback removed each workflow as a whole with its children (`stillFound` 0), counts 18/7/95/7/0, journal rolledBack, final dry run clean. Metadata version 288 to 300 to 302. Same cosmetic `W_COUNTS_DIFFER` at step 4. |
| **Cycle 8d (live)** | **PASSED 12:32 to 12:34 local** (`cycle6.ps1 -Cycle 8d -PlanId 9a977439-...`, log `cycle-8d-full-20261113-123241.log`). All 7 rows PASS (Confirmed from console output). First live class create with associations and workflow link: 3 classes (Service Agreement, NDA, Invoice) together with the 8b-H structure and the 2 workflows; apply 18/7/95/7/0 to 25/12/127/15/2, journal complete; readback all `match` (including the 3 classes and both workflows); no automatic states or transitions in the workflow shells; rollback in journal order (classes, workflows, property definitions, object types, values, lists), counts 18/7/95/7/0, journal rolledBack, final dry run clean. Metadata version 302 to 349 to 398. Warnings: `W_OBJECTS_NOT_CHECKED` on the 3 classes at rollback (no API member reports objects of a class; removal relies on the server refusing a class in use; no objects exist in `testVault`; a limit to remember before any use on a vault with data) and the cosmetic `W_COUNTS_DIFFER` at step 4. |
| Baseline | `testVault` 18 / 7 / 95 / 7 / 0, metadata version 398 after the 8d cycle (counts are the check, not the version). |
| Demo readiness prep (Copilot, 12:49) | `docs/DEMO-RUNBOOK.md` (preflight to rollback, owners, expected counts, timings from cycle logs, recovery table, demo limits, accepted approval-file limitation), `docs/REHEARSAL-LOG.md` (three blank rows), `docs/DEMO-PROMPTS.md` updated to Master Prompt v3.4 and the real tool names. Offline only (Confirmed). Two corrections found in review and **applied by Copilot (14:26, Confirmed by reading the runbook)**: writes are enabled in preflight before the demo chat opens (a restart mid-demo drops the conversation); Claude writes the blueprint only to `blueprints\demo-acme\<name>.json`, with no write access to `local\`, and preflight checks the connected folders. 8e live run not started: waiting for Harry's "Design approved" for `local/apply-8e-blueprint.json`. |
| 11:36 dry run | 8bH stopped with `E_PLAN_STALE` ("Vault fingerprint changed"). Nothing was written; the guard worked as designed. |
| Re-plan and dry run | New plans, each pair with identical fingerprints and the same create counts as before: 8bH `7af21a36-ae52-42d8-9a6a-31835877b655` (38), 8c `d6ce2ae1-7c7c-40ac-96f1-616683b4b73d` (12), 8d `9a977439-6977-471b-95b4-21c9cdd98e9e` (53). **8bH dry run on the new plan PASSED at 12:08** (exit 0, 38 creates, baseline unchanged; Confirmed). 8c and 8d dry runs on the new plans not yet run. `cycle6.ps1` plan-id table not changed; commands use `-PlanId`. |
| Cause of the stale fingerprints | **Not verified; treat as an accepted unknown.** Saved 8bH `bf9ce866...` and 8d `0a6a80f9...` were not reproduced by the current code, nor by any single-edit variant (12:15 report: name normalisation, aliases, record construction, definition names all tested). No pre-change planner exists (git, VS Code history empty; OneDrive history pending, Harry). Harry confirms nobody changed the Document records; counts and metadata version are unchanged. |
| Correction (Claude) | The 8c fingerprint `4f53cda1...` is the SHA-256 of the empty list `[]` (checked), because 8c has no matched items and no create-inventory. Its being unchanged says nothing about the serialisation, so it does not narrow the cause. The earlier 12:00 reasoning that used it is withdrawn. |
| Why it is acceptable | A fingerprint is a staleness guard. The new plans were built and verified by the same current code against the live vault, and apply re-checks them again. Counts and metadata version match. The residual risk is an unseen difference in the vault inventory before 21:44 last night; nothing points to one. |
| Rule recorded | `LIVE-RUN-INSTRUCTIONS.md`: any planner or fingerprint-input change invalidates saved plans; re-plan before a live cycle. |
| 8e | Blueprint ready (6 creates, one accented value); needs "Design approved" from Harry and a new plan. Run after the three cycles. |
| Estimate | About 8.5 of 10 for the original demo, now about 9 (structure, workflows and classes proven live through the CLI; what remains is the Claude-driven path and the Acme run). About 1.5 hours went to the stale-plan detour. |

All three live cycles (8bH, 8c, 8d) have now passed. The CLI proof of the apply features is complete. Next, in order: (1) 8e tamper run with the live accent check (needs "Design approved" from Harry); (2) one approved apply through Claude desktop (`bridge-approve.ps1`, writes enabled temporarily); (3) Acme run in Mode 2; (4) three rehearsals; (5) demo. Parked until after the demo: script-level online check, error classification, logins track, extra tracks.

## What to say, and what not to say

- Say: "The AI extracts what the document states, derives what it implies, and designs what it leaves open. Nothing is written until I approve it."
- Do not claim rollback, class linking, or object type creation until step 6 has proven them on `testVault`.

## Status update (Claude, 2026-11-13 22:25)

| Item | Result |
|---|---|
| 8e live run | Done (PROGRESS.md reports 15:21 to 16:13). Apply 18/7/95/7/0 to 20/8/99/9/0; all ten readback entries matched; accented name `Café 26064e60` read back as a match. |
| 8e tamper | `E_READBACK` raised and named `Bridge 8e Note 26064e60` as not associated. Detection works. |
| 8e isolation | Not clean: the Admin change also removed the property definition (99 to 98), so the association-only case is not proven by itself. Optional repeat needs a fresh plan. Decision: Harry. |
| 8e rollback | Done by Harry (typed testVault). Counts 18/7/95/7/0, metadata 411, journal `rolledBack`. The missing property was skipped (`W_ALREADY_ABSENT`). The vault is back at baseline. |

CLI proof of apply, readback, tamper detection and rollback: complete (8bH, 8c, 8d, 8e).

Next, in order: (1) one approved apply through Claude desktop (`bridge-approve.ps1`, writes enabled in preflight); (2) Acme run in Mode 2; (3) three rehearsals; (4) demo. Parked: repeat of the isolated 8e association test, script-level online check, error classification.

Estimate: about 9 of 10.

## Status update (Claude, 2026-11-15 08:40)

| Item | State |
|---|---|
| Acme requirements | Saved as `docs/ACME-REQUIREMENTS.md` (test-user password paragraph removed). `docs/DEMO-PROMPTS.md` step 1 points to it. |
| Claude desktop writes | `writesEnabled: true` (confirmed 2026-11-13 23:42, config left enabled). |
| Next | Preflight (Admin online, clean restart, `vault_status` 18/7/95/7/0), then Mode 2 steps 1 to 5 in Claude desktop (read-only: design, check, plan), then "Design approved", dry run, approval, apply, readback, rollback. |


## Status update (Claude, 2026-11-15 11:30)

| Item | Result |
|---|---|
| Acme Mode 2 run in Claude desktop | Done. Step 1 (requirements), design tables, corrections (Email dropped, object-type properties dropped, NDA state and transition names prefixed "NDA" after `E_DUPLICATE`), `Design approved`, blueprint `blueprints\demo-acme\acme-demo-1.0.json`, `bridge_check` passed. |
| Plan | `9578a9da-e934-4575-b2eb-4ce40dbe1122`: 46 create, 3 reuse, 6 implicit, 0 conflict. Dry run clean, 46 would-create. |
| First approved apply through Claude desktop | Passed at 15:32 UTC. Journal `complete`, 56 entries. Counts 18/7/95/7/0 to 22/10/114/12/2, metadata 411 to 457. (Value lists count includes object-type backing lists, so 22, not 19.) |
| Readback | Two live readbacks: 56 of 56 match, no errors, no warnings. Class associations and required flags are as designed in the journal; forced links and required flags still need the Admin visual check. |
| Property 1170 | `Owner (Region)`, the automatic owner property of the Region value list. Expected, not a duplicate. Removed with its parent. |
| Finding: approval file refused as a link | First apply returned `E_NOT_APPROVED`, "must not be a link". The file had `ReparsePoint` without a link type (OneDrive marking). Workaround: pause OneDrive sync, re-run `bridge-approve.ps1`, check `Archive` only. Permanent fix: `bridge-apply.ps1` line 151 should reject only symlinks and junctions. Copilot prompt below. |
| Finding: names unique across the whole blueprint | Two workflows cannot share state or transition names. |
| Master Prompt v3.5 | Drafted (`docs/Master_Prompt_v3.5.md`): A0 session start, allow or decline, vault pre-check, rollback question. Untested; v3.4 remains the fallback. |
| Pending | Admin visual check, rollback (Harry), then three rehearsals, fallback video, demo. Parked: scope of Maestro and Avantage in Q16, repeat of the isolated 8e test, deleting the stale v2.1 PRD copy. |

Estimate: about 9.5 of 10. What remains is rollback proof of the Claude path, three clean rehearsals and the demo.

## Status update (Claude, 2026-11-15 12:20)

| Item | Result |
|---|---|
| OneDrive link-check fix (Copilot, 11:56) | Reviewed. `Test-ApprovalFileLink` in `bridge-apply.ps1` (apply and rollback) and `_is_approval_file_link` in `mcp/server.py` now refuse only symlinks and junctions. Other approval checks and planner and fingerprint code unchanged. 20 server tests pass, 1 skipped; focused PowerShell tests pass; ASCII check OK. |
| Not verified | A real OneDrive placeholder, a real symlink (needs Administrator), a live approval consumed. The rollback approval is the live test. |
| Needed for the fix to be fully live | `bridge-apply.ps1` is read on every call, so it is live. `server.py` needs a full quit of Claude desktop and a Task Manager check. |
| Docs updated | `DEMO-RUNBOOK.md` (recovery row), `skills.md` (section 10). |

## Status update (Claude, 2026-11-15 12:35)

| Item | Result |
|---|---|
| Rehearsal 1 (first full Claude-desktop run) | Complete: design, check, plan, dry run, approved apply, readback, Admin check, approved rollback. |
| Rollback | Done through Claude desktop with Harry's approval (first attempt at 12:23 refused: approval expired after 15 minutes; nothing removed). Removed the 46 plan items plus the automatic owner and implicit items (including property 1170 with the Region list). `testVault`: 18/7/95/7/0; metadata version 487 (rises on every change, not restored). Warnings: `W_OBJECTS_NOT_CHECKED` for both classes (expected). |
| Approval fix | The OneDrive link-check fix is live for the PowerShell side; the live OneDrive placeholder case is unconfirmed (see Harry's report). |
| Remaining | Rehearsals 2 and 3 (test Master Prompt v3.5 A0 in rehearsal 2), fallback video, demo. Turn writes off when the day's runs end. |

Estimate: about 9.5 of 10. Log the rehearsal in `docs/REHEARSAL-LOG.md` (date, plan ID, time taken, anything unexpected, counts after rollback).

Local commit `054f859` (2026-11-15 12:37, not pushed): 67 files, the bridge scripts, MCP server, schema, Acme blueprints and fixtures, runbook, prompts, Master Prompt v3.3 to v3.5, PRD Section 3 update. Left untracked on purpose: `IngestionPropertiesMfiles\`, `IngestionPropertyDeploy\`, the stale v2.1 PRD copy, the root `acme-demo-1.0.json`, `cycle6.txt`, `docs\d53-run2.txt`, `mcp\__pycache__\`.

## Status update (Claude, 2026-11-15 14:45)

| Item | Result |
|---|---|
| Copilot design pass (13:57) | `docs/ACME-FEATURES-DESIGN.md` written (203 lines) with a coverage table of 22 capabilities; no row marked bridge-supported; no vault touched; ASCII check OK. |
| Open blocker | The EUR 50,000 rule: automatic triggers ignore user permissions, so it needs manual transitions with a group permission each; condition plus permission on one manual transition is unverified. Fails closed until a spike proves it. |
| Direction (Harry, with Sana) | No manual Admin step after approval. Groups carry members by name; a missing user fails the whole plan. Users and logins stay in the security track. Maturity levels 0 to 4 and an Area column are being added to the design. |
| Prompt to Copilot | Consolidated addendum (items 1 to 10) prepared; item 11 optional (line style note). Not yet confirmed sent. |
| Level 4 evidence | Copilot asked for rollback proof; Harry to answer that rollback completed (plan 9578a9da, counts back to 18/7/95/7/0). The stale refusal line in PROGRESS.md needs a superseding entry. |
| Target dates | Demo Thursday 2026-11-19 (Friday as buffer), subject to Michel's return. Freeze Wednesday. |
| Plan | Mon: implicit-class properties and entry transition offline, rehearsal 2 (v3.5 A0). Tue: spikes on ZZ_ names, groups if users exist. Wed: freeze, rehearsal 3, fallback video. Likely by Wednesday: implicit-class properties, entry transition. Possible: groups with members. Unlikely: threshold. Uncertain: icons. |
| Open questions | Do the Acme users exist in testVault (read-only check, Admin online first)? Build order confirmation. Who creates non-admin test identities. |

### Decision (Harry, 2026-11-15 14:59): users for the demo
- For the demo, the eight Acme people (Table 1, section 1.2 of the requirements) and their logins are created first, by hand, in Admin. They are a prerequisite, like users that already exist in a customer vault.
- The bridge (Phase 1) then creates the groups and adds those existing users to them, resolving every name at plan time and failing the whole plan if any is missing.
- Bridge-created logins and users (Phase 2, server level) stay blocked by the PRD rule "Logins. Reuse existing server logins. Never create, enable, or change one." The PRD is not changed. Later focus: vault re-use and AI-assisted provisioning, where this will be revisited.
- Users created by hand are not in the bridge journal; bridge rollback removes only the memberships and groups it created, not the users.
- Open: license count and server ownership check before creating eight logins; credentials unique and never written in chat, prompts, logs or the repo.

### Decision (Harry, 2026-11-15 15:12): supersedes the 14:59 entry above
- Demo target is option B: the bridge provisions the required Acme users after approval. The plan first checks whether each user and login exists. Existing ones are reused. Missing ones are listed in a SECURITY CHANGES section, and nothing is created without approval.
- This conflicts with the PRD rule "Logins. Reuse existing server logins. Never create, enable, or change one." (docs/PRD.md, item 8 near line 648). The PRD is NOT changed. Harry has not yet instructed a PRD edit. Until he does, user and login creation stays at design level (level 0) and is not implemented.
- Server level: logins affect every vault on the server. Open before any spike: server ownership, license seats, API members for creating logins and vault users (unverified), rollback that removes only what the bridge created, credential handling (no secrets in blueprint, plan, journal, logs or repo).
- Fallback for Thursday if option B is not proven at level 3 by the Wednesday freeze: Harry creates the eight users by hand, stated openly as not yet automated. Not a silent fallback.

### PRD and rule update (Claude, at Harry's instruction, 2026-11-15 18:20)
- `docs/PRD.md` and the v2.1 copy: section 10 rule 8 (Logins) and new decision D55 allow bridge-created logins and vault users for the demo track on the `testVault` server only, under eight conditions; changelog block added. Not committed.
- `CLAUDE.md` rule 7 aligned to D55.
- Status of user and login provisioning: level 0, design only, not implemented, design approval pending (Harry). Demo deck colours: green = level 4 shown live; yellow = designed; red = security track, decision pending.
- Master Prompt v3.5 not changed: A3.10 and A11 still describe what the bridge does today. Revise (v3.6) when groups and memberships pass their spike.
- Open: credential method for created logins (D55 condition d), server ownership and license seats (condition g), design approval, a stale PRD copy in Downloads.

## Bridge coverage tracker (single place to see where we are)

Started 2026-11-15 18:35. This table supersedes the status column of the older "Capability tracker" above, which is kept as history. Update a row only when its evidence exists. Detail and API members are in `docs/ACME-FEATURES-DESIGN.md`; reports are in `docs/PROGRESS.md`.

Levels: 0 discovered only; 1 blueprint and bridge_check; 2 plan builder (offline fixtures); 3 applied once on testVault in a ZZ_SPIKE_ run; 4 readback and rollback proven, version recorded. Colour: green = show live; yellow = show design; red = security track.

| Colour | Area | Capability | Level | Evidence or status | Next step | Who |
|---|---|---|---|---|---|---|
| Green | Pipeline | Check, plan, dry run, console approval, apply, readback, rollback through Claude desktop | 4 | Rehearsal 1, plan 9578a9da, 2026-11-15, M-Files 26.10 | Rehearsals 2 and 3 | Harry |
| Green | Metadata | Value lists | 4 | Same run (Region list) | None | |
| Green | Metadata | Object types | 4 | Same run (Customer, Employee, Contact Person) | None | |
| Green | Metadata | Property definitions, incl. lookups | 4 | Same run (12 properties) | None | |
| Green | Metadata | Classes: associations, required flags, forced workflow | 4 | Same run; readback 56 of 56 | Admin visual check of class pages | Harry |
| Green | Workflow | Workflow shells, states, manual transitions | 4 | Same run (2 workflows) | None | |
| Yellow | Metadata | Properties on an object type's implicit class | 2 (offline fixtures only; live plan unverified) | WP2 done 2026-11-15 20:26: schema field `objectTypes[].implicitClassProperties[]`, check, plan, apply, journal, readback, rollback in code; offline tests pass; baseline 22 of 22 and 20 of 20 identical | Regression plan on the Acme blueprint, then approved ZZ_SPIKE_ run (`blueprints\spikes\implicit-class-properties.json`) | Harry |
| Yellow | Workflow | Entry transition from (no state) | 2 (offline fixtures only; live plan unverified) | WP3 done 2026-11-15 23:23: optional workflow field `entryTransition { name, to }`; check and plan in code; `from: null` stays `E_SCHEMA` (Harry's decision); apply refuses with `E_ENTRY_TRANSITION_GUARD_CLOSED`; the "no state" value 0 is unproven | Read-only look at an existing workflow to learn the real value, then approved spike; apply write still to be enabled | Harry, then Copilot |
| Yellow | Organization | User groups with members that already exist | 2 (offline fixtures only; live plan unverified) | WP4 done 2026-11-15 23:36: `usersAndGroups` in schema, check and plan with SECURITY CHANGES section, `E_MEMBER_NOT_FOUND`, `E_USER_GROUP_AMBIGUOUS`; apply, journal, readback and rollback are NOT implemented (`E_USER_GROUP_APPLY_GUARD_CLOSED`) | Live read-only plan to test member resolution; then build apply, readback, rollback and the security approval wording | Harry, then Copilot |
| Yellow | Workflow | EUR 50,000 rule: condition plus group permission on manual transitions | 0 | Platform question open; fails closed | Not in the current build block; spike design | Later |
| Yellow | Workflow | State icons | 0 | Icon is byte data on the value-list item; cleanup unverified | Not in the current build block | Later |
| Red | Security | Login and vault user creation (PRD D55, demo track only) | 0 | Design only; design approval pending | Credential method (WP5); server and license check | Copilot design; Harry decides |
| Yellow | Organization | Assignments, parallel review, notifications | 0 | Not scheduled (medium priority) | After the demo | |
| Yellow | Workflow | Automatic transitions, expiry, state actions, PDF and locking, named ACL use | 0 | Not scheduled | After the demo | |
| Yellow | User experience | Views, metadata card sections, tooltips, Word templates | 0 | Not scheduled (lower priority) | After the demo | |
| Red | Security | Authentication, password policy, identity providers, vault creation | Out of scope | PRD D55 excludes them | None | |
| Note | Data | Employee, Customer and Contact Person records (content, not structure) | Not a bridge capability | The bridge creates the types, not the records | Decide if demo data is needed | Harry |

### Requirement and scope changes (log)

| Date | Change | Recorded in |
|---|---|---|
| 2026-11-12 | Demo scope: structure layer first (object types, properties, classes, workflows) | PRD D45 to D53 |
| 2026-11-15 13:00 | Gap analysis against the Acme requirements | `docs/ACME-GAP-ANALYSIS.md` |
| 2026-11-15 13:57 | Five new capabilities designed; coverage table; Track 1 and Track 2 | `docs/ACME-FEATURES-DESIGN.md` |
| 2026-11-15 14:07 | Principle: no manual Admin step after approval; groups carry members | Design file; `docs/skills.md` section 11 |
| 2026-11-15 14:11 | Maturity levels 0 to 4 and Area column | Design file |
| 2026-11-15 15:12 | Demo target: bridge provisions missing users after approval | PRD D55, rule 8; `CLAUDE.md` rule 7 |
| 2026-11-15 18:21 | Build block approved: implicit-class properties, entry transition, groups with existing members, offline only | Prompt to Copilot (WP0 to WP5) |

Commit `09d30c0` (2026-11-15) holds the PRD D55 change and the design documents.

Long-term vision (full coverage of a vault, by layer, with the PRD position of each domain): `docs/VISION-FULL-COVERAGE.md` (added 2026-11-15 18:50; vision only, not approved scope).

## Status update (Claude, 2026-11-15 19:15)

| Item | Result |
|---|---|
| Core demo (green) | Unchanged and still level 4. Rehearsal 1 done; 56 of 56 read back; rollback to baseline. |
| Regression protection (new) | Copilot WP0: checker baseline captured for the Acme blueprint and 21 fixtures (22 files), two runs byte-identical with only `startedAt` excluded (`scripts\spikes\baselines\wp0-run-2` and `wp0-run-3`). All 7 PowerShell suites pass. MCP suite: 21 tests, OK, 1 skipped (venv interpreter). |
| WP0 stops | Four, all in Copilot's own test-support scripts (variable followed by a colon; cache file in the precondition; ISO date converted by ConvertFrom-Json; line counter). None in bridge code. WP0 not yet reported complete. |
| New capabilities | None built yet. WP1 (reflection) and WP2 to WP4 (implicit-class properties, entry transition, groups with existing members) not started. This block can reach level 2 at most; levels 3 and 4 need Harry's live spikes. |
| Expected by the Wednesday freeze | Likely: implicit-class properties, entry transition. Possible: groups. Unlikely: EUR 50,000 rule, user and login creation (D55). Uncertain: icons. |
| Thursday plan | Live: green path. Live if proven: the yellow items that reach level 4. Slide: coverage tracker, `docs/VISION-FULL-COVERAGE.md`, D55 as designed and not built. |
| Open for Harry | Do the eight Acme users exist in `testVault`; rehearsal 2 with Master Prompt v3.5; turn writes off at end of day; OneDrive sync paused until about 02:20. |

## Status update (Claude, 2026-11-15 20:35)

| Item | Result |
|---|---|
| WP0 (baseline) | Complete 19:09. 22 checker and 20 offline planner outputs, deterministic; 7 PowerShell suites pass; MCP suite 21 tests, OK, 1 skipped. Limit: a full plan of a valid blueprint cannot be produced offline, so the live plan and fingerprint are not covered. |
| WP1 (reflection) | Complete 19:25, extended in WP2. Signatures recorded for implicit-class association, icon read and icon set (`IValueListItem.Icon`), server-level and vault-level login operations, vault user operations. No member relating a workflow state to a value-list item was found. All marked "signature confirmed; runtime behaviour not verified". |
| WP2 (implicit-class properties) | Offline complete 20:26. Real change: about 500 lines added across 7 files (231 in `bridge-apply.ps1`). One real defect found and fixed during the build: a loop over the absent optional field (`@($null)`) that would have failed `bridge_check` on the Acme blueprint. Regression test added. |
| Independent check (Claude) | Byte comparison of `wp2-final-docs` and `wp2-final-reflection` against `wp0-run-2`: 22 of 22 and 20 of 20 identical. |
| Stop at 20:26 | `git diff --check` reported "trailing whitespace" in `test-apply.ps1`. False positive: the files use Windows line endings (CRLF on every line) and contain no trailing spaces or tabs. |
| Not verified | Anything live. Level 2 is the ceiling for this build block. |
| Next | WP3 (entry transition), WP4 (groups with existing members), then tomorrow: WP5, Harry's regression plan on the Acme blueprint, approved spikes, rehearsal 2. |

## Status update and handover (Claude, 2026-11-15 23:50)

| Item | Result |
|---|---|
| WP2 implicit-class properties | Level 2. Check, plan, apply, journal, readback and rollback in code, tested with mocks. Spike blueprint `blueprints\spikes\implicit-class-properties.json`. |
| WP3 entry transition | Level 2. Check and plan only; apply guard closed. Field is `entryTransition { name, to }` on the workflow. A null `from` is still `E_SCHEMA`. Spike blueprint `blueprints\spikes\entry-transition.json`. |
| WP4 user groups with existing members | Level 2. Check and plan only, with the SECURITY CHANGES section; apply guard closed; no group write, journal, readback or rollback yet. Spike blueprint `blueprints\spikes\user-groups.json`. |
| Gates | All three passed. Independent byte comparison by Claude of `wp4-gate` against `wp0-run-2`: 22 of 22 and 20 of 20 identical. 7 PowerShell suites pass; MCP 21 tests, OK, 1 skipped. |
| Commit state | `d21e289` was made while WP3 was already drafted, so it contains the rejected `from: null` code. The working tree holds the corrected WP3 and WP4, uncommitted. Commit before any further work. |
| Not verified | Anything live. The live plan of the Acme blueprint has not been run since the code changed (about 900 lines added to the bridge scripts today). |

Order for the morning:
1. Commit (if not done tonight).
2. Regression: read-only `bridge_plan` on `blueprints\demo-acme\acme-demo-1.0.json`, Admin online first. Must match the earlier plan in items and counts. Do this before any rehearsal.
3. Rehearsal 2 of the green path (Master Prompt v3.5, new chat).
4. Spike 1 (needs Harry's approval; D50 to D53 do not cover it): implicit-class properties on ZZ_SPIKE_ names, full cycle. This is the only new capability that can reach level 4 without more code.
5. Read-only checks: the real "no state" value on an existing workflow; a live plan of the groups spike blueprint to test member resolution (needs existing users).
6. Copilot: WP5 (credential method, design only); then, if Harry wants groups in the demo, the group apply, readback and rollback.
7. Writes off at end of day; resume OneDrive sync.
