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
| 2026-11-16 09:37 | Office | `testVault` | Regression after the 2026-11-15 code changes: `bridge_status`, `vault_status`, read-only `bridge_plan` on `blueprints\demo-acme\acme-demo-1.0.json` through the MCP server | Pass on counts and warnings. Plan `b114a2ab-9114-450c-b467-37522ff5dbee`: 46 create, 3 reuse, 6 implicit, 0 conflict, 55 items, no errors, no warnings; same as plan 9578a9da. Baseline 18/7/95/7/0, metadata version 487. | Item-by-item and fingerprint comparison with 9578a9da not done by Claude (plan files are in `local\`); command for Harry in PROGRESS.md. `writesEnabled` true. |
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
| AP workflow: notifications | Yes | Which transitions or states notify, recipients, message content | State send-notification action: Level 4 (step 15a3, 2026-11-19). Delivery not tested. Transition notifications not supported. |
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

Levels: 0 discovered only; 1 blueprint and bridge_check; 2 plan builder (offline fixtures); 3 applied once on testVault in a ZZ_SPIKE_ run; 4 readback and rollback proven, version recorded. Spoken labels (PRD D56): 0 discovered, 1 blueprintable, 2 plannable, 3 applied once, 4 readback and rollback proven; only level 4 is shown as operational. Colour: green = show live; yellow = show design; red = security track.

| Colour | Area | Capability | Level | Evidence or status | Next step | Who |
|---|---|---|---|---|---|---|
| Green | Pipeline | Check, plan, dry run, console approval, apply, readback, rollback through Claude desktop | 4 | Rehearsal 1, plan 9578a9da, 2026-11-15, M-Files 26.10 | Rehearsals 2 and 3 | Harry |
| Green | Metadata | Value lists | 4 | Same run (Region list) | None | |
| Green | Metadata | Object types | 4 | Same run (Customer, Employee, Contact Person) | None | |
| Green | Metadata | Property definitions, incl. lookups | 4 | Same run (12 properties) | None | |
| Green | Metadata | Classes: associations, required flags, forced workflow | 4 | Same run; readback 56 of 56 | Admin visual check of class pages | Harry |
| Green | Workflow | Workflow shells, states, manual transitions | 4 | Same run (2 workflows) | None | |
| Yellow | Metadata | Properties on an object type's implicit class | 4 (confirmed by Harry, 2026-11-19 22:24). Live proof: step 13b3, plan 5f2a8c31, rollback by journal, readback ok | Offline history: WP2 done 2026-11-15 20:26: schema field `objectTypes[].implicitClassProperties[]`, check, plan, apply, journal, readback, rollback in code; offline tests pass; baseline 22 of 22 and 20 of 20 identical | Regression plan on the Acme blueprint, then approved ZZ_SPIKE_ run (`blueprints\spikes\implicit-class-properties.json`) | Harry |
| Green | Workflow | Entry transition from (no state) | 4 (Harry confirmed 2026-11-22; live cycle plan `d625ee81`) | WP3 done 2026-11-15 23:23: optional workflow field `entryTransition { name, to }`; check and plan in code; `from: null` stays `E_SCHEMA` (Harry's decision); apply refuses with `E_ENTRY_TRANSITION_GUARD_CLOSED`; the "no state" value 0 is unproven<br>Step 18a done offline; readiness review complete; level unchanged at 2.<br>2026-11-22 09:44: read probe on Harry's throw-away Admin workflow returned the entry transition in `StateTransitions` with `FromState=0`, `TriggerMode=0` (marker observed, read only).<br>2026-11-22 13:58: Step 18c live cycle passed (plan `d625ee81`): bridge-written entry transition `FromState=0` read back, rollback, readback absent, discovery at baseline. Level 4 confirmed by Harry, 2026-11-22. | Read-only look at an existing workflow to learn the real value, then approved spike; apply write still to be enabled | Harry, then Copilot |
| Yellow | Organization | User provisioning chain, link 3: user groups and memberships (members that already exist) | 4 (confirmed by Harry, 2026-11-17 17:09; validated for the implemented scenarios). Plan 22d33e2c, 2026-11-17, M-Files 26.10: apply 4 objects, readback 5 of 5, second plan Skip and Retain, rollback (membership removed, empty group kept, accounts disabled), readback 3 of 3, final state equals start state except the disabled test objects and the empty kept group | WP4 done 2026-11-15 23:36: `usersAndGroups` in schema, check and plan with SECURITY CHANGES section, `E_MEMBER_NOT_FOUND`, `E_USER_GROUP_AMBIGUOUS`. D58 step 4 adds injected-mock apply/journal; step 5 adds injected-mock readback/rollback, membership before-state IDs, ownership-only reversal, and `E_IN_USE` dependency protection. D58 step 6 adds the Stop B live-pass design. D58 step 7 adds a first-pass harness with no group or membership. This step adds no evidence for link 3. Production guards remain closed. No live behavior is verified. Maturity stays Level 2. | Harry must approve Stop B before implementation. A live group or membership pass remains separate and subject to approval and a disposable spike. | Harry, then Copilot |
| Yellow | Workflow | EUR 50,000 rule: condition plus group permission on manual transitions | Permission half: proven live 2026-11-21 (fixed-group transition permission, plan `382b3f8c`, apply, readback after Step 17e-fix, rollback, readback, discovery at baseline); level for Harry to confirm. Value condition: routing criteria proven live 2026-11-22 (Step 17g, plan `b6c00e1c` with groups plan `92a9c1a0`: apply, readback of `TriggerMode` 4 and both criteria, discovery, rollback, readback, discovery at baseline); level 4 confirmed by Harry, 2026-11-22. Routing on an object not tested | Runtime routing on a test object needs its own D52 decision; then the Acme build of the routing, with labels (Harry, 2026-11-22): automatic transitions "> EUR 50k" and "<= EUR 50k" (short, ASCII; Harry 2026-11-22), states "Awaiting executive signature" and "Awaiting Contract Manager signature" | Design step for the routing; then a live check | Harry |
| Yellow | Workflow | State icons | 0 | Icon is byte data on the value-list item; cleanup unverified | Not in the current build block | Later |
| Yellow | Security | User provisioning chain, link 1: login account (server-wide). PRD D55, D57 | 4 (confirmed by Harry, 2026-11-17 17:09; validated for the implemented scenarios). Plan 9c50fe6f, 2026-11-17, M-Files 26.10: apply, readback 2 of 2, second plan Skip, rollback by disable (PRD D61, superseded by D62 on 2026-11-19), disabled readback, final state equals start state except the disabled test objects | D58 step 3 plans login `Create`/`Skip` and refuses name conflicts. Step 7 adds the guarded first-pass harness. Step 8a adds approved values, a one-person blueprint, offline preflight tests, and an evidence plan. No vault call ran. The production guard stays closed. | Approved live spike; a successful apply and rollback can raise maturity only with evidence | Harry, then Copilot |
| Yellow | Security | User provisioning chain, link 2: vault user on an existing login, and association | 4 (confirmed by Harry, 2026-11-17 17:09; validated for the implemented scenarios). Plan 9c50fe6f, 2026-11-17, M-Files 26.10: apply, readback 2 of 2, second plan Skip, rollback by disable (PRD D61, superseded by D62 on 2026-11-19), disabled readback, final state equals start state except the disabled test objects | D58 step 2 plans vault-user `Create`/`Skip` and group-member resolution. Step 3 plans login `Create`/`Skip` before the vault-user disposition. Step 8a tests approved first-pass values and the one-person blueprint offline. No vault call ran. The production guard stays closed. | Approved live spike; a successful apply, association readback, and rollback can raise maturity only with evidence | Harry, then Copilot |
| Yellow | Security | Bridge-managed deletion of bridge-created accounts | 4 (confirmed by Harry, 2026-11-19 22:24) | Source: Claude's 2026-11-19 18:50 verification of D62 delete-first rollback on testVault, M-Files 26.10, plan c41e7857: two owned accounts deleted, final readback matched 2 of 2, evidence comparison different 0. Scope: only accounts the journal proves the bridge created, processed through the approved rollback workflow; validated for the tested `ZZ_SPIKE_` scenario. An external review comment supports the proposal but is only a suggestion. | Harry confirms maturity; track unverified seat release and vault-user ID reuse separately | Harry |
| Red | Security | User provisioning chain, link 4: permissions and roles for the groups | Transition permission for a fixed group: proven live 2026-11-21 (plan `382b3f8c`). State "Set permissions" action for a fixed group: proven live 2026-11-21 (plan `610bd667`, apply, readback, rollback, readback, discovery at baseline). Levels for Harry to confirm. Enforcement on an object: Not verified | Groups-only plan (two empty spike groups) proven live 2026-11-21 (plan `fb236413`). State `StateACL` is the "move into / move out of" permission (type library help string), not object permission; its written value did not persist. Object permission in a state is the "Set permissions" state action | Step 17f (D52 approved 2026-11-21): "Set permissions" action, fixed groups | Harry starts 17f |
| Yellow | Solution intelligence | 4 for discovery slice 1 (confirmed by Harry, 2026-11-18 14:26): structure inventory, dependency map, workflows with states and transitions, owner relations. Impact analysis slice 1: 3. Other targets: 0 | Slice 1 ran live twice on testVault (M-Files 26.10) with identical results: 11 value lists, 7 object types, 88 property definitions, 7 classes, 0 workflows, 3 groups, 4 named ACLs; 120 nodes, 151 links; graph totals reconcile with the inventory. Redaction and data types fixed and confirmed live. The 95 versus 88 property gap is explained (7 predefined owner properties appear only in the admin view). Not covered: workflow questions (proven offline only, testVault has 0 workflows), owner relationships between object types, add-in and VAF inventory, metadata card analysis, property calculator analysis, impact analysis. Earlier tools stay frozen. Update 2026-11-18: workflow discovery proven live (plan b9385b77: apply, readback 22 of 22, discovery, rollback, discovery identical to the pre-apply run). Owner links resolved live (run complete, 0 unresolved; State and State transition are owned by Workflow). Impact analysis (scripts\bridge-impact.ps1) matches an independent recompute on a real saved run. Still not covered: owner path of an owned object type (none in testVault), permissions, add-ins, VAF, required-flag effects. | Next: fix the property-view diagnostic output path (wrote to scripts\local); add owner links from the admin view; create a test workflow in testVault, then re-run discovery to test the workflow questions live; later slices need PRD approval (add-in and VAF inventory). | Run the property-view diagnostic only after confirming Admin tools are online. Paste the printed counts and relative folder only. Maturity is unchanged; Harry decides maturity. | Harry |
| Yellow | Workflow | State action: send notification to a bridge-created group (one action on one state) | 4 (confirmed by Harry, 2026-11-19, capability table "Notification Configuration: Level 4") | Step 15a3, plan ba95832e, 2026-11-19, testVault, M-Files 26.10: apply 5 of 5, readback 5 of 5 `match` (action enabled; subject, message and group recipient equal the journal), metadata version 545 to 550; rollback removed the workflow before the group, final discovery 4eab9228 equals the start state (18/7/95/7/0). Harry checked in M-Files Admin that the notification shows on the state properties of `ZZ_SPIKE_Ready`. Delivery to recipients not verified. | Other action types (assignment, PDF, set properties) stay level 0. | Harry |
| Yellow | Workflow | Notification delivery: M-Files sends the message when an object enters the state | Not tested | Not part of any bridge cycle. Needs an object of a class bound to the workflow, a recipient with a mailbox, server e-mail (SMTP) configured, and a state change. Creating objects is content, not structure, and is outside the bridge today. | Step 15b scoped spike chosen by Harry (2026-11-19). Design: `docs/d58-step15b-delivery-spike-design.md`. PRD D52 extension for Step 15b approved by Harry and added to the PRD on 2026-11-19. Waiting on the recipient account name. Nothing runs before it. | Harry |
| Yellow | Workflow | Workflow and state aliases (`WF.<Workflow>`, `WFS.<Workflow>.<State>`) | Proven live 2026-11-21 (plan `1338e2fc`: Plan, Apply, Readback, Rollback, delayed Readback). Level: Harry to confirm | Aliases set at creation, read back, resolved by vault alias lookups. Transitions have no alias. | Transition aliases not in scope | Harry |
| Yellow | Configuration | Metadata Card configuration write (PRD D63): group, rule, group Title | Proven live 2026-11-21 by spike scripts (W2, W3, W4 and the D63 card group): apply, readback, rollback byte-equal. Not a bridge tool. Level: Harry to confirm | Desktop card check passed. Group header shows only when `Title` is set. Another agent owns this workstream. | Bridge integration (Phase 3) is not started | Harry |
| Yellow | Configuration | Add-in configuration write: SQL Query Vault Application (PRD D64), entry bound by workflow and state alias | Proven live 2026-11-21 by spike script: Plan, Apply, Readback, Rollback, delayed Readback. Not a bridge tool. Level: Harry to confirm | Add-in status `Error` while an entry exists; cause not verified. | Capture the Admin error text | Harry |
| Yellow | Configuration | Property Calculator v2 configuration (PRD D6a, read-only) | 0 for writes. Read path proven live 2026-11-21 (`probe-propcalc-config-readonly.ps1`): Domains entry, `GetConfiguration` = `{}` (not configured on testVault), schema (43 add-in editors), status; `SaveConfiguration` and `Validate` declared, not called | Candidate route for ACME 1.3.4 (title expression, lookup filter) and 1.3.8 (scheduled state transitions, e-mail); none verified | PRD D65 write spike (PC-W1): class applied, spike Plan and `Validate` passed, spike Apply refused with `E_STALE_PLAN` on 2026-11-22 08:24; see the scoping section at the end | Harry |
| Yellow | Organization | Assignments, parallel review (1.3.5) | 4 (configuration; Harry confirmed 2026-11-22): state "create separate assignment" to a fixed group and automatic transition on assignment completion (mode 6) proven live 2026-11-22 (Step 17i, plan `2d657335` with groups plan `45b2380d`); default assignment class waits for all assignees; deviations: fixed reviewers group, manual return to draft (D3); tasks on objects not tested | Acme build on the Service Agreement and NDA review states; property-based reviewers after the Employee-to-user mapping; object test by its own D52 decision | Harry |
| Yellow | Workflow | Automatic transitions, expiry (1.3.8), other state actions, named ACL use | Expiry trigger: 4 (configuration; Harry confirmed 2026-11-22): automatic transitions on "days to Expiration Date" <= 30 and <= 0 proven live 2026-11-22 (Step 17j, plan `b7108c43`), transition trigger properties only, no VBScript; firing on objects not tested. Named ACL use: 0 | Acme build: expiry transitions on the Service Agreement workflow plus the proven task (17i), edit rights (17f) and notification (15a) with a fixed group or recipient as labelled deviation; object test in the combined decision | Harry |
| Yellow | Workflow | PDF conversion and lock at the two signing milestones (1.3.6 NDA signed internally; 1.3.7 Service Agreement signed by customer) | Required; PDF conversion manual by Harry; excluded from automation scope (Harry, 2026-11-19 23:14) | `ActionConvertToPDF` is not configured by the bridge and stays untested on purpose. Edit lock: confirmed by Harry, 2026-11-21 16:36 as a state permission built by the bridge. Corrected 2026-11-21 by the Step 17e design review: the mechanism is the state "Set permissions" action (`ActionSetPermissions`), not `StateACL` / `CheckInOutPermissions`, which govern "move into / move out of". Step 17f: the action is proven live for a fixed group (plan `610bd667`, readback and rollback); level for Harry to confirm. Enforcement on an object: Not verified. | Runbook gets a manual PDF step at each of the two milestones | Harry |
| Yellow | Workflow | Required fields at the signing milestones: Effective Date (1.3.6, 1.3.7) and Expiration Date (1.3.7) | 4 (configuration; Harry confirmed 2026-11-22): state preconditions "is not missing" proven live 2026-11-22 (Step 17h, plan `f2de0bbe`: apply, readback of two Date conditions, discovery, rollback, readback, discovery at baseline); enforcement on an object not tested | Acme build on the NDA "Signed internally" and Service Agreement "Signed by customer" states; enforcement on a test object by its own D52 decision | Harry |
| Yellow | User experience | Views (1.3.10), metadata card sections, tooltips, Word templates | Views: 4 (configuration; Harry confirmed 2026-11-22): common views with state conditions and a grouping level proven live 2026-11-22 (Step 17k, plan `c3fc8b59`, after Step 17k-fix: bridge-created properties are searchable); "My Service Agreements" not built (deviation D1 c); class condition not in scope. Others: 0 | Acme build: "Active grouped by customer" and "About to expire" with a Service Agreement class condition (small D52 extension); "My" view with Created by = current user | Harry |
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
| 2026-11-16 07:44 | Demo purpose: breadth across M-Files domains through one approval-controlled interface; every capability labelled by maturity level; user provisioning in demo scope under D55, demo time may be extended | PRD D56 (v2.1 copy only; `docs/PRD.md` not yet); Master Prompt v3.5 A3.19 |
| 2026-11-16 08:00 | Scope widened (Harry): the Acme requirements are the scenario; the demo objective is platform-wide bridge coverage. Analysis and discovery capabilities in demo scope where available. User provisioning is a target demo capability (level 0, not implemented), no longer "roadmap only" | PRD D56 rewritten (v2.1 copy); Master Prompt v3.5 A3.19; tracker row "Solution intelligence" |
| 2026-11-16 07:55 | Discovery in the demo: existing vault DNA and `IngestionPropertiesMfiles` output as supporting evidence; no new bridge discovery tool before the freeze | Tracker row "Solution intelligence" |
| 2026-11-16 09:29 | Demo extension: no fixed date; readiness by capability maturity. Login creation stays in scope. User provisioning is a chain of five links, each with its own level. Rollback dependency rules and vault-user acceptance tests defined | PRD D57 (v2.1 copy); `docs/ACME-FEATURES-DESIGN.md` "User provisioning chain" |
| 2026-11-16 09:37 | Harry's decisions: build order in seven steps; dispositions Create, Update, Remove, Skip in scope; demo login identifier from initials, bridge-generated temporary password; D56 to D58 promoted to `docs/PRD.md` | PRD D58 (both PRD files); design doc "User provisioning chain" |
| 2026-11-16 09:52 | Demo boundary: capability proof, not a production identity solution; demo security accommodations are not production architecture; hardening concerns recorded separately. Execution location and password entry mechanism are implementation details; console-only apply is not a requirement | PRD D59 (both PRD files); design doc "Future provisioning-platform considerations" |
| 2026-11-16 09:59 | Demo-only credential convention: login identifier and temporary password are both first initial plus last initial; plan shows them with Allow or Decline; no prompt. Rule 6 and D55 (d) carry a demo exception | PRD D60 and section 10 rule 6 (both PRD files); `CLAUDE.md` rule 6; design doc "Demo credentials" |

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

Handover for the next chat written 2026-11-16 06:55: `docs/HANDOVER-NEXT-CHAT.md`.

## Status update (Claude, 2026-11-16 07:50)

Nothing was run against a vault today. Everything below is from files and Copilot's offline reports.

| Item | State |
|---|---|
| Demo purpose | Recorded as PRD D56 (v2.1 copy): breadth through one approval-controlled interface, each capability labelled by maturity level. Domain map stays in `docs/VISION-FULL-COVERAGE.md`. |
| Scenario and objective (widened 08:00) | The Acme requirements are the scenario (security, metadata, workflows, user experience). The demo objective is wider: breadth of bridge coverage across the platform, including add-in, application, metadata card and property calculator analysis, discovery, dependency and impact, shown where available with their level. |
| Read-only layer | In demo scope as a target (tracker row "Solution intelligence", level 0). The bridge tools `describe`, `export`, `compare`, `trace`, `preflight`, `simulate` are not built (Master Prompt A2). It can be shown live only after a tool exists, has been run and its output checked. |
| Today's steps 1 to 3 | Not started: regression plan, rehearsal 2, spike 1. All wait for Harry's "Admin online". Regression still comes first. |
| Entry transition (step 4a) | `scripts\\spikes\\read-entry-transitions.ps1` is ready to run, not yet run. Checked by Claude 08:10: Get calls only, name and GUID guard, ASCII, no BOM; gate folders `wp3-gate-3` and `wp3-gate-4` byte-identical to `wp0-run-2` (22 of 22, 20 of 20). The DLL has no "no state" constant; `0` is repo-defined and unproven. The script prints raw `FromState` values and labels a source outside the workflow as unclassified. On the baseline (0 workflows) it will print `ENTRY_SOURCE_STATUS=NOT_OBSERVABLE_NO_WORKFLOWS`; the useful run is after an apply that creates a workflow, before rollback. |
| Group members | Looked up in the `testVault` user list only (code read, not run). Last known: one vault user, Harry's Windows account (screenshot 2026-11-12). So the groups plan is expected to fail today. |
| Master Prompt v3.5 | A3.19 added today. Rehearsal 2 now tests the amended file. A3.11 (describe add-ins) and A2 (describe not available) still disagree; fix in v3.6. |

### User provisioning in the demo: gates

| Gate | What | Vault write | Level reached | Needs |
|---|---|---|---|---|
| 1 | Plan lists missing logins and vault users as CREATE under SECURITY CHANGES, with REUSE for existing ones, in place of `E_MEMBER_NOT_FOUND` | No | 2 | Copilot build, offline tests, gate; then one live read-only plan |
| 2 | Spike: one ZZ_SPIKE_ login and vault user created, read back, removed | Yes, server level | 3 | D55 conditions d, e, g: credential method (WP5), reflection, server and license check; Harry's console approval |
| 3 | Create, journal, readback and rollback for logins, vault users, groups and memberships | Yes | 4 | Group apply code (not built), repeated live cycles |

Superseded 09:35: there is no date target (PRD D57). The gates are now the chain links in the coverage tracker. In the demo, the chat "allow or decline" is a pre-check; the approval shown on screen is `bridge-approve.ps1` in the console.

Open for Harry:
1. Demo data: Table 1 people with Contract Managers and Executive Management, not the AP names in the drafted scenario.
2. Credential method for created logins. Not recorded: a password convention (rule 6, D55 condition d). Options given in chat: reuse the ten existing sample logins (no password needed), or one value typed by Harry at apply.
3. Apply D56 to `docs/PRD.md` as well, or keep it in the v2.1 copy only.
4. Git state (`git status`, `git log --oneline -5`): the handover and the 2026-11-15 23:50 block disagree on which commit holds the corrected WP3.
5. Answer Copilot's 06:57 question on the inventory script.

## Status update (Claude, 2026-11-16 09:35)

**Dates.** The Thursday 2026-11-19 demo and the Wednesday freeze no longer apply (PRD D57). Earlier blocks that name them are history. Readiness is by maturity level per capability.

| Item | State |
|---|---|
| User provisioning | Now a chain in the tracker: login account, vault user and association, groups and memberships, permissions. Only link 3 has code (check and plan, level 2). |
| Design added | Stages S1 to S5 of a run, rollback dependency rules, vault-user acceptance tests VU-1 to VU-17. Design only, not approved, none run. |
| WP5 (Copilot, 09:01) | Reviewed: docs only, no credential text, no code change (Confirmed by `git status`). Recommends reuse of existing logins first. |
| Recommended build order | Memberships and groups, then vault user on an existing login, then login account creation. Harry to confirm. |
| Live work | Still none today. Regression plan on the Acme blueprint remains first. |

Open for Harry (replaces the 07:50 list):
1. M-Files Admin online, for the regression plan.
2. Approve or change the chain design and the build order.
3. Credential option for login creation (WP5). No password convention is recorded.
4. `Skip` (login), `Update` (vault user), `Remove` (membership): in scope or not. Each touches something the bridge did not create.
5. "Application and add-in management": discovery and configuration only (rule 9 today), or a rule change.
6. D56 and D57 in `docs/PRD.md`, or the v2.1 copy only.
7. Commit of today's docs.

## Status update (Claude, 2026-11-16 09:45)

| Item | State |
|---|---|
| Regression (today's step 1) | **Passed on counts and warnings**, live, read-only, 09:37. Plan `b114a2ab-9114-450c-b467-37522ff5dbee`: 46 / 3 / 6 / 0, 55 items, no errors or warnings, same as 9578a9da. Every item name in the new plan was read by Claude; the item-by-item and fingerprint comparison against the stored 9578a9da file is Harry's (one command, in PROGRESS.md). |
| Vault | `testVault` 18 / 7 / 95 / 7 / 0, metadata version 487 (unchanged since the 2026-11-15 rollback). `writesEnabled` true. |
| PRD | D56, D57, D58 now in `docs/PRD.md` and the v2.1 copy. |
| Harry's decisions 09:37 | Build order approved (seven steps). Skip, Update, Remove in scope. Demo login identifier from initials. Initial password: revised 09:44, typed by Harry in his console at execution, used once, not retained (PRD D58). |
| Next | Rehearsal 2 (new chat, Master Prompt v3.5), spike 1. Copilot: build step 1, membership management (prompt given in chat). |

Open for Harry (replaces the 09:35 list):
1. Run the plan comparison command (optional but closes the regression fully).
2. Spike 1: `approval.design` for the spike blueprint.
3. (closed by PRD D60: no password entry; formula shown in the plan.)
4. Closed by the 2026-11-17 amendment: D55(g) is not a gate.
5. "Application and add-in management": within rule 9, or a rule change.
6. Commit of today's docs.

## Status update (Copilot, 2026-11-16 11:25)

| Item | State |
|---|---|
| Membership management | D58 step 1 extends offline check and plan to group `Create`/`Skip` and membership `Add`/`Remove`/`Retain`. `membersComplete` absent or false remains additive-only. Capability level remains 2; no live behavior is verified. |
| Gate | `d58-step1` passed: 22/22 checker and 20/20 planner baseline files identical; the seven baseline PowerShell suites, existing user-group tests, new D58 tests, and configured MCP suite passed. |
| Lifecycle | Apply, journaled membership operations, readback, and rollback remain unavailable behind closed guards. No vault connection or write was made. |
| Next | D58 step 2 (vault user on an existing login) is not started. |

## Status update (Claude, 2026-11-16 16:25)

Level counts from the coverage tracker: level 4 = 6 capabilities; level 2 = 5; level 3 = 0; level 0 = 7 (one more row is out of scope).

| Area | State |
|---|---|
| Level 4 (proven on testVault) | Pipeline, value lists, object types, property definitions, classes, workflows. Same run, 2026-11-15. |
| Level 2 (code and offline tests only) | Implicit-class properties, entry transition, memberships and groups, login creation, vault user. |
| Provisioning chain, offline build | D58 steps 1 to 5 are done: membership management, vault user on an existing login, login creation, apply and journal, readback and rollback. All run through mocks. The production guards are closed. |
| Gates | Each step passed. Canonical checker output 22 of 22 and planner output 20 of 20 are identical to `wp0-run-2`. Claude compared the folders for steps 1 to 5. |
| Live verification today | One read-only regression plan at 09:37. No write. No provisioning call. |
| Not done from today's list | Rehearsal 2, spike 1 (implicit-class properties), the two read-only checks (the "no state" value, member resolution). |
| Next | D58 step 6, Stop B: design of the live spike harness (Copilot). Then Harry approves the design. Then the live pass. |

Open for Harry:
1. Closed by the 2026-11-17 amendment: D55(g) is not a gate.
2. Two screenshots: the New Login Account dialog and the New User dialog.
3. Approve the Stop B design when Copilot reports it.
4. Admin-online confirmation before each vault call.
5. Commit of the uncommitted work.

## Status update (Claude, 2026-11-16 23:58)

Scope clarifications from Harry (recorded in `docs/ACME-FEATURES-DESIGN.md`, Stop B, "Dialog observations"):

| Item | Decision |
|---|---|
| Password policy | Not a bridge responsibility. The bridge submits the planned password, captures any error from M-Files and reports it without the password. Removed from the open items. |
| License type | An implementation detail. First pass: No license. A Concurrent user license can be assigned later. |
| VU-17 | Not blocked. Assign a Concurrent user license when a login test needs it. |
| Safety | Unchanged. Spike login: M-Files authentication, no System administrator role, isolated from existing administrator logins. The bridge never changes Harry's Windows login. |
| Vault user creation | Select the existing login, save. No second password. |

Open for Harry (replaces the 16:25 list):
1. D55 condition (g): amended by Harry on 2026-11-17. It is no longer a gate. The server is Harry's local development server, not shared.
2. Approve the proposed values (authentication, license, server role, vault user defaults).
3. Approve the Stop B design with its three changes.
4. Admin-online confirmation before each vault call.
5. Commit of the uncommitted work.
6. Decide whether this scope decision goes into `docs/PRD.md` as D61.

## Status update (Claude, 2026-11-17 01:05)

| Item | State |
|---|---|
| D58 steps 1 to 7 | Done offline, level 2. Step 7 built the real adapter (14 COM calls), the guard switch `-OpenProvisioningGuard`, pre-flight checks, evidence helpers and error redaction. The gate passed (canonical 22 of 22 and 20 of 20 identical to `wp0-run-2`; Claude compared the step 7 folder). |
| Step 8 split | 8a (Copilot, offline): resolve the approved values, write the one-person `ZZ_SPIKE_` blueprint, tests, gate, evidence plan. 8b (Harry, live): plan, approval, login creation, vault user creation, readback, second plan shows Skip, rollback, comparison with the starting state. |
| Blockers for 8b | No live command ran. M-Files API acceptance, Account Name behavior, readback, second-plan Skip, and rollback remain Not verified. |
| Decisions (Harry) | Password policy: not a bridge concern. License type: implementation detail (first pass: No license). VU-17 not blocked. D55(g): amended, not a gate. Default language: non-goal. Account Name: spike-discovery item. ASD-STE100 style: standing requirement (PROGRESS.md O18). |
| Maturity | Unchanged: level 4 = 6, level 2 = 5, level 3 = 0, level 0 = 7. Nothing is level 3 until 8b passes apply. |

Open for Harry:
1. Review the step 8a report and evidence plan.
2. Approve the live run before any vault-connected command.
3. Confirm M-Files Admin is online before the first vault-connected command.
3. Commit of the uncommitted work.
4. Turn off bridge writes if work stops.

## Status update (Claude, 2026-11-17 13:55)

| Item | State |
|---|---|
| Live first pass (8b), plan e6ee3f07 | Plan, approval, apply (login and vault user, written 2), readback (matched 2 of 2) and second plan (Skip, Skip) passed on `testVault`. Admin screenshots confirm both objects. Your own accounts were not changed (evidence file, before and after). |
| Rollback | First live rollback failed safe: `E_IN_USE`, removed 0, because the real adapter cannot prove "no dependency". M-Files does not allow deleting a vault user, it advises disabling. Harry decided: rollback is disable, never delete (PRD D61, approved 2026-11-17). Superseded by PRD D62 (2026-11-19): disable by default; delete when the account is bridge-created and validated. Step 9e built it offline (30 scenarios, 360 checks); live behavior Not verified. |
| Defects found by the live run (all fixed offline, none caused a wrong write) | Plan failed on an empty `usersAndGroups` list (8b); scope check rejected the real person plan (8b2); run record name collided on retry (9a); approve script could not open the guard (9b); argument array binding (9c). Open: planner fails on a vault user with no login (9f, with Copilot). |
| Old test objects | Login deleted and vault user disabled by Harry in M-Files Admin. The vault user remains as a detached disabled user. |
| Next | Step 9f (Copilot) -> Claude read-only plan of `provision-one-person-2.json` (`ZZ_SPIKE_Jordan Ellis`) -> Harry runs apply, readback, second plan, approve and run disable rollback, final readback. |
| Maturity | Level 4 = 6. Level 3 = 2 (login creation, vault user). Level 2 = 3 (implicit-class properties, entry transition, memberships and groups). Level 0 = 7. Person rollback by disable reaches level 4 only after a live pass and a final-state comparison. |

Open for Harry: commit of the uncommitted work; turn bridge writes off when work stops.

## Status update (Claude, 2026-11-17 15:05)

| Item | State |
|---|---|
| Live pass 2, plan 9c50fe6f (`ZZ_SPIKE_Jordan Ellis`) | Plan, approval, apply (login and vault user), readback (matched 2 of 2), second plan (Skip, Skip), disable rollback (disabled 2, removed 0), disabled readback (matched 2 of 2) all passed on `testVault`. Counts and metadata version unchanged (18/7/95/7/0, 487). Claude read the evidence file: the only differences from the start state are the two bridge-created objects, now disabled. Harry's own accounts unchanged. |
| What this proves | The governed chain for one person works end to end on a real server: login, vault user, association, idempotent re-plan, ownership-only rollback by disable, evidence comparison. Rollback was disable, not delete (PRD D61, approved 2026-11-17). PRD D62 (2026-11-19) replaced this: disable by default; delete when the account is bridge-created and validated. |
| Defects the live run found | Eight integration defects across the day, all failing safe, none a wrong write. Fixed with Copilot in steps 8b to 9g. Lesson (skills.md): drive the real scripts end to end; mocks hid every one of them. |
| Maturity (Harry to confirm) | Level 4 = 8 (metadata pipeline 6, login creation, vault user). Level 2 = 3 (implicit-class properties, entry transition, memberships and groups). Level 0 = 7. |
| Not verified | Admin visual check of the disabled objects, second person with group and membership, other license types, Update, Account Name, seat use. |
| Next | Harry confirms level 4. Optional: Admin screenshot of the disabled user and login. Then the next capability: groups and memberships live (link 3), or the demo run. |

Open for Harry: confirm the level 4 change; commit of the uncommitted work (Harry commits); turn bridge writes off when work stops.

## Status update (Claude, 2026-11-17 15:55)

| Item | State |
|---|---|
| Step 9h (Copilot, offline), person in a group | Done. New profile `PersonGroup` (one person, one group, one membership, all `ZZ_SPIKE_`, all Create), chosen by `-ProvisioningProfile PersonGroup`. The default one-person scope is unchanged and its refusals stay. Apply order: login, vault user, group, membership. Rollback order: membership removed, empty group kept (Harry chose Option 1), vault user disabled, login disabled. Step 9h test: 81 checks. Whole gate passes. Canonical 22 of 22 and 20 of 20 identical to `wp0-run-2` (Claude compared `d58-step9h-gate-2`). |
| Also done | Detached vault user names no longer print (warning, diagnostic, evidence): generic label and numeric ID only. Two existing test assertions (9f, 9g) changed on Harry's approval, for that label only. Two lessons added to skills.md. |
| Blueprint | `blueprints/spikes/provision-person-group.json`: person `ZZ_SPIKE_Casey Moore`, group `ZZ_SPIKE_Reviewers`, membership. `bridge_check` ok, no errors, no warnings (Claude, 15:50). |
| Live status | Not run. Next: Claude read-only plan (needs Harry's Admin-online confirmation), then Harry runs batch 1 (approve, apply, readback) and batch 2 (approve rollback, rollback, readback). |
| Maturity | Level 4 = 8 (metadata pipeline 6, login creation, vault user; Harry to confirm). Level 2 = 3 (implicit-class properties, entry transition, groups and memberships). The group rows stay level 2 until the live pass. Level 0 = 7. |
| Not verified | Native group create and member add/remove calls on a real server; whether M-Files shows the empty kept group as expected; Admin visual check of the disabled user and login; Account Name; seat use. |
| Known limit (by design) | Rollback keeps the empty bridge-created group (no M-Files disable for groups; deletion needs a dependency proof the bridge cannot yet give). |

Open for Harry: confirm level 4 for login and vault user; commit of the uncommitted work; turn bridge writes off when work stops.

## Status update (Claude, 2026-11-17 17:05, time approximate: written before the retry)

| Item | State |
|---|---|
| Live pass 3, plan 22d33e2c (person `ZZ_SPIKE_Casey Moore` in group `ZZ_SPIKE_Reviewers`) | Plan, approval, apply (writtenCount 4: login, vault user, group, membership), readback (matched 5 of 5, including the membership set) and second plan (login Skip, vault user Skip, group Skip, membership Retain) passed on `testVault`. First live proof of the group-create and add-member calls. |
| Rollback, first attempt | Stopped at its group check after removing the membership (membership gone, empty group kept, both accounts still enabled). Failed safe: no delete, no wrong write. Claude confirmed the live state with a read-only plan and the evidence file. The approval was used. |
| Probable cause (Copilot, step 9i; not verified live) | An empty native member collection was read as "missing", so the group-state check stopped before the membership checkpoint. Also: one catch-all hid the failing stage. Fixed offline: eight named failure stages, field reader keeps empty collections, failed-midway evidence lists what changed, apply summary has group and membership counts. Step 9i test: 209 checks. Gate passes; canonical 22 of 22 and 20 of 20 identical to `wp0-run-2` (Claude compared `d58-step9i-gate` and `-gate-2`). |
| Next | Harry runs one retry batch (approve rollback, rollback, readback) from the step 9i report. Expected: membership already absent, group kept, vault user then login disabled, readback matched. Claude then reads the evidence and compares with the start state. |
| Maturity | Level 4 = 8 (metadata pipeline 6, login creation, vault user; Harry to confirm). Level 3 = 1 (groups and memberships, applied live; reaches level 4 after the rollback retry passes). Level 2 = 2 (implicit-class properties, entry transition). Level 0 = 7. |
| Known limit (by design) | Rollback keeps the empty bridge-created group. M-Files has no disable for groups, and group deletion needs a dependency proof the bridge cannot give yet (Harry chose Option 1). |
| Remaining for the demo | Permissions and roles (link 4, not designed). Read-only solution discovery (level 0). Optional Admin screenshots of the disabled accounts and the kept group. |

Open for Harry: confirm level 4 for login and vault user; commit of the uncommitted work (Harry commits); turn bridge writes off when work stops.

## Status update (Claude, 2026-11-17 17:07, read from the clock)

| Item | State |
|---|---|
| Rollback retry, plan 22d33e2c | Passed live. Membership removed (absence verified), empty group kept, vault user then login disabled and verified, nothing deleted. Evidence comparison matched 4, different 0. Readback matched 3 of 3. Claude read the evidence file and a read-only plan: counts and metadata version unchanged (18/7/95/7/0, 487), Harry's accounts unchanged, no secret in the file. |
| What this proves | The governed chain works end to end on a real server for a person in a group: login, vault user, group, membership, idempotent re-plan, ownership-only rollback (remove membership, disable accounts, keep empty group), evidence comparison. The first rollback stop was found, named and fixed the same day (step 9i), and the retry from the real half-state completed. |
| Maturity (confirmed by Harry, 17:09) | Level 4 = 9: metadata pipeline 6, login creation, vault user, groups and memberships. Level 2 = 2 (implicit-class properties, entry transition). Level 0 = 7. |
| Objects left in testVault (test data, all `ZZ_SPIKE_`, by design) | Vault users and logins for Jordan Ellis and Casey Moore, disabled. One detached disabled user from the first test. Empty group ZZ_SPIKE_Reviewers. Harry may remove them in M-Files Admin; the bridge never deletes users or logins. |
| Remaining for the demo | Permissions and roles for the groups (link 4, not designed). Read-only solution discovery (level 0). Optional Admin screenshots of the disabled accounts and the empty group. Optional: Copilot review of what the plan fingerprint covers. |

Open for Harry: commit of the uncommitted work (Harry commits); turn bridge writes off when work stops (`docs/LIVE-RUN-INSTRUCTIONS.md`).

## Decision and next capability (Harry, 2026-11-17 17:09, read from the clock)

| Item | State |
|---|---|
| Level 4 confirmed | Login creation, vault user and association, groups and memberships. Scope: validated for the implemented scenarios (one person, one group, one membership; first-pass shape; license No; M-Files authentication), not for every future provisioning variation. Level 4 = 9, level 2 = 2, level 0 = 7. |
| Next capability | Read-only solution discovery (PRD D56 target capability) before permissions and roles (link 4). Reason: no write path, low risk, high demo value, and a stronger governance story: the AI understands the solution before it changes the solution. |
| First slice (Claude proposal, Copilot confirms against the PRD and the phase checklist) | Offline design first. Then a read-only command that builds a structure inventory and a dependency map of `testVault` (value lists, object types, properties, classes, workflows with states and transitions, user groups). Names, types and links only. No configuration values, no add-in or VAF settings, no connection strings. Output stays under `local\` (git-ignored); only a redacted summary goes to `docs\`. Add-in and VAF inventory comes later, after the PRD phase that allows it. |
| Housekeeping before stopping | Harry: commit the work; turn bridge writes off; keep the evidence files (`docs\d58-step7-evidence-*`, `docs\_attempts`). Claude: final status in PROGRESS.md (done). |

## Status update (Claude, 2026-11-17 17:51, read from the clock): step 10a offline result

Result: step 10a (read-only discovery, slice 1) is built and tested offline. It has not run live. Discovery maturity stays level 0 until Harry runs it and Claude checks the output.

| Check (Claude, independent) | Result |
|---|---|
| Gate folders d58-step10a-gate and d58-step10a-gate-2 against wp0-run-2 | Checker 22 of 22 identical, planner 20 of 20 identical. Raw plan files differ only in timestamps and are not compared. |
| New files exist | scripts\bridge-discover.ps1, scripts\lib\discovery.ps1, scripts\spikes\test-d58-step10a.ps1 |
| Copilot report | 72 new checks pass. Predecessor suites 4 to 9i pass. Eight native read methods, all Not verified at runtime. |
| PRD D52 | Narrow extension for Step 10a slice 1 is in the PRD (line 321). Copilot reports that Harry approved it on the authorization form. Claude did not see that form. Harry: confirm it is correct. |
| Step 0 | Copilot first refused (phase-entry condition), then proceeded after the D52 extension. This is the governance working as intended. |

Scope of slice 1: names, types, counts and links for value lists, object types, properties, classes, workflows (states, transitions), groups (member counts only), named ACLs (names only). Not read: object data, users, logins, value items, member identities, ACL contents, configuration, add-ins, VAF.

Known limit: the output cannot answer "which groups may use a state". That needs permission analysis (link 4).

Next (Harry, one action): confirm M-Files Admin is online, then run in pwsh 7 at the repo root:

    pwsh -NoProfile -File .\scripts\bridge-discover.ps1 -VaultName testVault

No approval or guard prompt. Paste back only the printed counts and the folder name. Claude reads the three files under local\discovery\ and tests three questions: classes per workflow; properties per value list and their classes; states and transition endpoints per workflow.

## Status update (Claude, 2026-11-17 18:26, read from the clock): first live discovery failure and step 10b

Result: the first live run of discovery (slice 1) failed with a generic read error. Step 10b adds named stages to the failure line. The cause is not yet verified. Discovery stays at level 0.

| Item | Status |
|---|---|
| First live run (Harry, 17:55) | Failed: E_READ, native message withheld. No stage shown. |
| Step 10b offline | Built and tested: 65 new checks, 72 step 10a checks, all earlier suites pass. |
| Gate folder d58-step10b-gate against wp0-run-2 (Claude, by diff) | Checker 22 of 22, planner 20 of 20, zero differences. |
| One existing test changed | Only one obsolete assertion in test-d58-step10a.ps1, with Harry's authorization (reported by Copilot). |
| Most likely cause (Copilot, Not verified) | The output-folder guard refuses a repository root that carries the ReparsePoint attribute. The repo is inside OneDrive, which commonly sets that attribute. Copilot confirmed the attribute on the root and reproduced the refusal offline with a temporary junction. |
| Other causes not excluded | An earlier failure in the connection helper or adapter. The new stage name will show which. |

Lesson (for docs\skills.md): a catch-all that hides the failing stage cost one live run. Name the stages before the first live run.

Next (Harry, one action): confirm M-Files Admin is online, run the same command once, paste back the printed line:

    pwsh -NoProfile -File .\scripts\bridge-discover.ps1 -VaultName testVault

If the stage is export.folder-create, the fix needs a path policy decision. Claude will give Harry one recommended option with its cost. Options expected: allow a OneDrive placeholder root only when the attribute is the OneDrive cloud tag, or write the output outside OneDrive. No policy change until Harry decides.

## Status update (Claude, 2026-11-17 18:29, read from the clock): second live discovery run

Result: the second live run (Harry, 18:28) failed at the named stage export.folder-create. Cause confirmed: the output-folder guard refuses the repository root because it has the ReparsePoint attribute. Discovery stays at level 0.

| Item | Status |
|---|---|
| Live line (Harry) | E_READ; stage=export.folder-create; type=RuntimeException; hresults=[0x80131501] |
| Stages completed before the failure | connect, vault-check, adapter, all section reads, dependency map. No fatal error. Sections may still be marked unavailable. Not visible until files exist. |
| Written to disk | Nothing. The guard refused the folder first. |
| Cause | The repository is inside OneDrive. OneDrive sets ReparsePoint on synced folders. The guard treats any reparse point as a link. |
| Step 10b value | The named stage found the cause in one run. The Step 10b patch worked as designed. |

Decision (Harry, by sending the step 10c prompt to Copilot, 18:29): change the discovery exporter guard only. Refuse real symlinks and junctions at the root, local\, local\discovery\ and the run folder. Accept a reparse point that is not a link. Output stays under local\discovery\<runId>\. No other path check is weakened.

Next: Copilot step 10c (offline fix and tests). Then Harry confirms M-Files Admin is online and runs once: pwsh -NoProfile -File .\scripts\bridge-discover.ps1 -VaultName testVault. Claude reads the three output files and tests the three questions.

## Status update (Claude, 2026-11-17 18:45, read from the clock): step 10c guard fix, offline

Result: the output-folder guard is fixed offline. Live result not verified. Discovery stays at level 0.

| Item | Status |
|---|---|
| Gate folders d58-step10c-gate and d58-step10c-gate-2 against wp0-run-2 (Claude, by diff) | Checker 22 of 22, planner 20 of 20 for d58-step10c-gate. Zero differences. |
| Copilot report | 69 new checks, 72 (10a) and 65 (10b) pass unchanged, all earlier suites pass. No existing test changed. |
| Guard rule | Refuse real junctions and symlinks at root, local\, local\discovery\ and the run folder. Accept a reparse point with no link target. Fail closed if the check throws or cannot decide. Refuse an existing run folder and any path outside the repository root. |
| Method | DirectoryInfo.ResolveLinkTarget(false), strict. Chosen over the LinkTarget getter because the getter can hide a native read error as null. |
| Real root | Copilot confirmed the real repository root has ReparsePoint and no link target, so the guard accepts it. No export ran there. |
| Limits | Symlink tests skipped (the process cannot create symlinks). Real junctions cover all four levels. Live OneDrive behaviour is Not verified. |

Next (Harry, one action): confirm M-Files Admin is online, run once: pwsh -NoProfile -File .\scripts\bridge-discover.ps1 -VaultName testVault. Paste back the printed lines only. Claude then reads the three files under local\discovery\ and tests the three questions.

## Status update (Claude, 2026-11-17 18:47, read from the clock): first successful live discovery

Result: slice 1 ran live on testVault and wrote its three files. Status "complete", 0 unavailable reads, 0 unresolved links. Claude read the files and tested the three questions. Two of three cannot be tested on live data. Recommended maturity: level 3 (run once live, output checked). Harry decides.

| Section | Count (live) |
|---|---|
| Value lists / object types / property definitions / classes / workflows | 11 / 7 / 88 / 7 / 0 |
| User groups (counts only) / named ACLs | 3 / 4 |
| Dependency nodes / links | 120 / 151 |

| Check (Claude, on the real files) | Result |
|---|---|
| Node total equals the section totals (11+7+88+7+3+4) | Confirmed: 120 |
| Class-to-property links equal the sum of each class's properties | Confirmed: 97 |
| Property-to-value-list (34) plus property-to-object-type (13) equal the lookup properties in the inventory (47) | Confirmed |
| Question 2: properties per value list, and the classes that use them | Works. 18 lookup targets traced to classes. |
| Question 1 (classes per workflow) and question 3 (states and transitions) | Not testable live: testVault has 0 workflows. Proven with fake data only. |
| Files contain no secrets and no real-person names | Confirmed by reading structure and name lists. Not a full scan of every field. |

Defects found (to fix before showing it to others):
1. Over-redaction: 27 names lose short words (25 property definitions, 2 named ACLs). The rule for credential-shaped two-letter labels also hits ordinary words inside longer names. Fidelity loss. Fix: redact only when the whole label equals the pattern.
2. Data types print as numbers, not names (for example 9, 10, 1). Fix: map the MFDataType number to its name.
3. Count mismatch: an earlier vault_status read showed 95 property definitions, discovery shows 88. The value list count matches (11 plus 7 object types = 18). The cause is not verified. Needs a read-only comparison.

Next: Copilot step 10d fixes 1 and 2 and traces count 3 from the code. A live workflow in testVault (from the blueprint pipeline) would let questions 1 and 3 be tested live. Housekeeping unchanged: Harry commits, turns bridge writes off when stopping.

## Status update (Claude, 2026-11-17 19:00, read from the clock): step 10d offline result

Result: the redaction and data-type fixes are built offline. Live check pending. The 95 versus 88 gap has a source-level explanation, not yet proven.

| Item | Status |
|---|---|
| Gate folder d58-step10d-gate against wp0-run-2 (Claude, by diff) | Checker 22 of 22, planner 20 of 20, zero differences |
| Copilot report | 49 new checks. One existing assertion in test-d58-step10a.ps1 changed with Harry's authorization (whole-label initials). 10b and 10c tests unchanged. |
| Redaction | Two-letter rule now applies to the whole label only. Secret-shaped content still redacts the whole label. |
| Data types | Name from the reflected MFDataType enum plus the number (dataTypeNumber). Unknown number prints Unknown(n). Schema stays 1.0. |
| Count gap, source trace | vault_status counts GetPropertyDefsAdmin() (95). Discovery counts GetPropertyDefs() (88). Neither filters. Two different native views. Most likely cause (Not verified): the admin view returns 7 more records. |

Next: (1) Harry runs discovery once and pastes the printed lines; Claude checks names and data types in the files. (2) A read-only diagnostic (step 10e) lists the ID and name of the properties that appear in the admin view and not in the basic view, to prove the cause. Then decide whether discovery should read the admin view.

## Status update (Claude, 2026-11-17 19:01, read from the clock): second live discovery run, fixes confirmed

Result: the step 10d fixes work live. Run 2 (Harry, 19:01): complete, 0 unavailable reads, 0 unresolved links, same counts as run 1. Recommended maturity stays level 3 until the count gap is explained (step 10e), then level 4 for the implemented scenarios. Harry decides.

| Check (Claude, on the real files, run 1 against run 2) | Result |
|---|---|
| Counts and graph | Identical: 11/7/88/7/0/3/4, nodes 120, links 151 |
| Structure (all IDs, class-to-property, property-to-list, property-to-object-type links) | Identical between the two runs (repeatability confirmed) |
| Over-redaction | Fixed. Redacted names fell from 27 to 3. Names such as "Name or title" and "Only for me" now print in full. |
| Remaining 3 redactions | Property names that are exactly two letters long. Redacted by design: they look like the demo credential pattern. Known limit, accepted for the demo. |
| Data types | Names and numbers present on all 88 properties (for example MFDatatypeText 1, MFDatatypeLookup 9). No Unknown values. |
| Secret scan of run 2 files | No match for password, secret, token or connection string (grep) |

Open for level 4: the 95 versus 88 property count (step 10e diagnostic pending). Questions 1 and 3 stay proven offline only (testVault has 0 workflows).

## Status update (Claude, 2026-11-17 19:17, read from the clock): step 10e diagnostic built offline

Result: the read-only property-view diagnostic is built and tested offline. Live run pending. Maturity unchanged.

| Item | Status |
|---|---|
| Gate folder d58-step10e-gate against wp0-run-2 (Claude, by diff) | Checker 22 of 22, planner 20 of 20, zero differences |
| Copilot report | New diagnostic script and 66 new checks. No existing test changed. |
| One shared change | The discovery output-folder guard is now one function (New-DiscoveryOutputFolder), used by discovery and the diagnostic, with two fixed output areas. Earlier suites pass. |
| What it does | Reads GetPropertyDefs and GetPropertyDefsAdmin once. Writes one file under local\discovery-diag\. Lists IDs and names that appear in one view only, plus reflected scalar flags (update type, automatic value type, predefined, and similar). No hidden, deleted or built-in getter exists in the DLL, so none is invented. |

Next (Harry): confirm M-Files Admin is online and run once: pwsh -NoProfile -File .\scripts\spikes\diag-property-views.ps1 -VaultName testVault. Paste back the printed lines (basic, admin, onlyBasic, onlyAdmin, unavailableFlags, folder). Claude reads property-views.json and decides whether the gap is a counting rule difference or a discovery defect.

## Status update (Claude, 2026-11-17 19:20, read from the clock): property count gap explained

Result: the 95 versus 88 gap is a counting-view difference, not a data error. Recommended: level 4 for the implemented scenarios (structure inventory of value lists, object types, properties, classes, groups, named ACLs). Harry decides.

| Check (Claude, on the real file) | Result |
|---|---|
| Diagnostic run (Harry, 19:19) | basic 88, admin 95, onlyBasic 0, onlyAdmin 7, unavailable flags 0. Status complete. |
| The 7 extra properties | All 7 are the predefined owner properties, one per object type ("Owner (<object type>)"). Seven owner properties for seven object types. All have ThisIsOwnerPD true and Predefined true. |
| Cause | GetPropertyDefs() omits the owner properties. GetPropertyDefsAdmin() includes them. vault_status counts the admin view. |
| Effect on discovery | Class-to-property links are not affected (owner properties are not in the class associations, links reconcile). The owner relationships between object types are missing from the dependency map. |

Known limit, recorded: slice 1 does not map owner (parent) relationships between object types. A later slice can read the admin view and add a link "object type owned by object type".

Defect found in step 10e (not blocking): the diagnostic script wrote its file to scripts\local\discovery-diag\ instead of local\discovery-diag\. The repository root is computed one level too high for a script in scripts\spikes\. The folder is git-ignored (the pattern local/ matches it), so there is no leak. The printed relative folder line is wrong for the same reason. The offline tests did not catch it. Fix is a small Copilot step. The stray folder can stay or be removed by Harry later (the files hold structure names only).

Level 4 for slice 1 stands on: two live runs with identical results, graph totals reconcile with the inventory, redaction and data types fixed and confirmed live, count gap explained. Questions 1 and 3 (workflows) remain proven offline only.

## Tracker update (Claude, 2026-11-17 19:35, read from the clock): level 4 for discovery slice 1

| Item | Status |
|---|---|
| Maturity (confirmed by Harry, 19:35) | Level 4 = 10: metadata pipeline 6, login creation, vault user, groups and memberships, solution discovery slice 1 (structure inventory and dependency map). Level 2 = 2 (implicit-class properties, entry transition). Level 0 = 6. |
| Scope of discovery level 4 | Read-only structure of testVault, names, types, counts and links only. Validated for the implemented scenarios and one vault. Not for workflows (none exist in testVault), owner relationships, add-ins, VAF, or other vaults. |
| Evidence files kept | docs\d58-step7-evidence-* (3 files), docs\d58-step7-run-* (3 files), docs\_attempts (2 files). All present (Claude checked). Discovery output stays under local\discovery\ (git-ignored, 2 runs) and scripts\local\discovery-diag\ (1 run, git-ignored). |
| Commit | e2e4c62 "Complete D58 demo provisioning and read-only discovery diagnostics" (Harry, via VS Code AI). 54 changed paths remain in git status. Harry to review. |
| Bridge writes | Harry reports BRIDGE_WRITES_ENABLED set back to 0. Not verified by Claude (a check needs a connection and Admin online). |
| Left in testVault | ZZ_SPIKE_ objects only: two disabled users and logins (Jordan, Casey), one detached disabled user, one empty group. Unchanged tonight. |

## Plan for 2026-11-18 (Claude, 2026-11-18 08:05, read from the clock)

Agreed with Harry (08:05). The workflow test extends the validation of discovery slice 1. It is not a new slice. A new slice needs new reads (add-ins, VAF) and a PRD change first.

| Order | Step | Notes |
|---|---|---|
| 1 | Step 11a (Copilot, offline): fix the diagnostic output root; read the admin property view (95) and add owner links | Harry runs discovery once after the gate check |
| 2 | Step 11b (Copilot, offline): ZZ_SPIKE_ blueprint with two workflows (3 states and 2 transitions; 4 states and 3 transitions with a reject path; one shared state name), three classes (one per workflow, one with none), one extra property used only by the first workflow's class (nice-to-have) | No entry transition (level 2, unproven) |
| 3 | Live cycle (Harry, with writes on): check, plan, approval, apply, readback, discovery, second plan (Skip), rollback, readback. Writes off afterwards | Rollback of workflows is proven (rehearsal 1, plan 9578a9da) |
| 4 | Claude tests on the real output: classes per workflow; states and transitions per workflow (shared name must resolve to two state IDs); transition endpoints; property to class to workflow trace | Risk: first live contact with the workflow COM shape and the "no state" value |
| 5 | Later: impact analysis (value list to property to class to workflow to group), add-in and VAF inventory (PRD change first), AI-assisted vault reuse | Not before the workflow test passes |

Step 11a (2026-11-18): offline gate passed; diagnostic root and admin property view changed; owner endpoints remain unresolved. Live result and count 95 are not verified. Maturity is unchanged.

## Status update (Claude, 2026-11-18 08:39, read from the clock): step 11a offline result

Result: the diagnostic root fix and the admin-view change are built offline. Live check pending.

| Item | Status |
|---|---|
| Gate folder d58-step11a-gate against wp0-run-2 (Claude, by diff) | Checker 22 of 22, planner 20 of 20, zero differences |
| Copilot report | 12 new checks. Suites 10a to 10e pass (72, 65, 69, 49, 66). Earlier suites pass. |
| Diagnostic root | Fixed (two parents from scripts\spikes). Tested with the real expression text and the real script directory. The real entry did not run. |
| Property section | Reads the admin view (expected 95). Adds isOwnerProperty. Existing fields and count keys kept. |
| Owner links | One unresolved relation per owner property (7). Endpoints are not guessed. The run status will show partial because of unresolved links. This is by design, not a failure. |
| Existing tests edited | 10a, 10b, 10d, 10e: fixtures, allowlist, one renamed assertion, and a console harness change in 10e. More than assertions, as Copilot says. Harry allowed it after the blocker. Claude accepts it: the checks for the old rule moved to the admin view, no check was weakened (not line-by-line verified). |
| Idea for the owner endpoints | The owner relationship probably lives on the object type (owner type), not on the property. A later step can read it from the object types. Not verified: reflection of the object type members is needed first. |

Next (Harry): confirm M-Files Admin is online, run once: pwsh -NoProfile -File .\scripts\bridge-discover.ps1 -VaultName testVault. Expected propertyDefs 95; unresolvedLinks 7; status partial. Paste the printed lines only.

## Status update (Claude, 2026-11-18 08:40, read from the clock): step 11a live result

Result: the admin-view change works live. Run 332ae48c (Harry, 08:40): propertyDefs 95 (matches vault_status), 127 nodes, 176 links, status partial, 0 unavailable reads, 18 unresolved links.

| Check (Claude, on the real files) | Result |
|---|---|
| Property count | 95. Matches the admin view and vault_status. |
| Node and link arithmetic | 120 + 7 = 127 nodes. 151 + 7 new property-to-object-type links + 18 unresolved owner relations = 176 links. Both confirmed by script. |
| Owner properties | 18 in total, not 7: 11 for value lists (already in the basic view) and 7 for object types (admin view only). One owner property per value list and per object type. Expected unresolved count was wrong (7). The correct count is 18. |
| Owner endpoints | Still unresolved, by design. The owner relationship probably lives on the object type or value list (owner type), not on the property. A later step reads it. |
| Diagnostic output path | Not live-verified. The first lines Harry pasted repeated the 2026-11-17 run (same folder id), and no local\discovery-diag folder exists. Harry should run the diagnostic once more (read-only). |
| Earlier runs unchanged | Class-to-property (97), property-to-value-list (34), class-to-object-type (7) links all unchanged and resolved. |

Next: step 11b (Copilot, offline): the ZZ_SPIKE_ two-workflow blueprint.

Step 11b (2026-11-18): blueprint and workflow-scoped checker change pass the offline gate; live plan, apply, discovery and rollback are not verified. Maturity is unchanged.

## Status update (Claude, 2026-11-18 09:11, read from the clock): step 11b offline result

Result: the two-workflow test blueprint is built and passes the offline check. Nothing has run against the vault. Plan, approval and apply are next.

| Item | Status |
|---|---|
| Gate folders d58-step11b-gate and d58-step11b-gate-2 against wp0-run-2 (Claude, by diff) | Checker 22 of 22, planner 20 of 20, zero differences, both folders |
| Blueprint | blueprints\spikes\workflow-two.json: one new object type ZZ_SPIKE_Item, two workflows (3 states and 2 transitions; 4 states and 3 transitions with a branch at Submitted), three classes (Review forced to the first workflow, Approval forced to the second, Plain with none), one text property used only by the Review class. State ZZ_SPIKE_Draft and transition ZZ_SPIKE_Submit appear in both workflows. No entry transition, users, groups or permissions. |
| Offline check | 19 items, 0 errors, 0 warnings. New test: 26 checks. |
| PRD | D52 extended (Harry, 2026-11-18, one append) for Step 11b on testVault only |
| Checker change | The name uniqueness rule for states and transitions is now per workflow (needed for the shared names). Duplicates inside one workflow still fail. Entry-transition names keep the old rule. Copilot reports that Harry approved the change. Claude did not see the approval. Canonical checker output is unchanged (22 of 22). |
| Rollback limit (Copilot) | The workflow child guard compares child IDs with the journal without checking the workflow ID. A foreign child with a matching ID in another workflow could be missed. Claude's view: for tonight's cycle this cannot occur, because testVault has 0 workflows, so the only workflows are ours. The plan fingerprint covers inventory, so a new workflow before apply would invalidate the plan. State and transition IDs are probably vault-wide (states are items of one value list), which is Not verified. Harden the guard in a later step. |
| Object type | ZZ_SPIKE_Item is created new. Rollback of created object types is proven (rehearsal 1). |

Next: Harry confirms M-Files Admin is online. Claude runs the read-only bridge_plan on workflow-two.json and checks that the plan shows the expected creations (1 object type, 1 property, 2 workflows, 7 states, 5 transitions, 3 classes) and no write to anything else. Then Harry does the approval and apply with bridge writes on.

## Status update (Claude, 2026-11-18 09:13, read from the clock): read-only plan of the two-workflow blueprint

Result: the plan matches the design. Nothing has been written. Harry confirmed M-Files Admin online at 09:12.

| Item | Status |
|---|---|
| Plan ID | b9385b77-bd0a-4d90-be18-2030afdebffc (blueprint workflow-two.json, testVault) |
| Summary | create 19, reuse 0, implicit 2, conflict 0, errors 0, warnings 0 |
| Created items | 1 object type, 1 property, 2 workflows, 7 states, 5 transitions, 3 classes. Implicit: the property and the class that M-Files creates with the new object type. |
| Shared names | ZZ_SPIKE_Draft and ZZ_SPIKE_Submit appear in both workflows under different keys (workflow/state), as designed |
| Vault before apply (vault_status) | 18 value lists, 7 object types, 95 properties, 7 classes, 0 workflows, metadata version 487 |
| Expected after apply (Not verified) | 19 / 8 / 97 / 11 / 2. The apply readback will show the real values. |

Next (Harry, console): approval, then apply, then discovery. Then Claude reads the output and runs readback.

## Status update (Claude, 2026-11-18 09:16, read from the clock): two-workflow cycle applied, workflow discovery proven live

Result: apply passed, readback 22 of 22 match, and read-only discovery answers the workflow questions correctly on real data. Rollback is next.

| Check | Result |
|---|---|
| Apply (Harry, plan b9385b77, M-Files 26.10) | ok. Counts 18/7/95/7/0 (v487) to 19/8/98/11/2 (v507). 19 created, 2 implicit. Expected properties was 97. The real value is 98: M-Files also made an owner property for the new object type. Claude's estimate was one short. |
| Readback (Claude, bridge_readback, read-only) | 22 of 22 match, journal complete |
| Discovery run e6c94d86 (Harry) | complete inventory, 0 unavailable reads, status partial only because of 19 unresolved owner links (18 old plus 1 new). 149 nodes, 256 links. |
| Question 1: classes per workflow | Review workflow has only the Review class. Approval workflow has only the Approval class. The Plain class is linked to no workflow. Pass. |
| Question 2: states and transitions per workflow | Review: 3 states, 2 transitions. Approval: 4 states, 3 transitions. Pass. The shared ZZ_SPIKE_Draft resolves to two different states (IDs 124 and 127, graph keys workflow:108:state:124 and workflow:109:state:127). Pass. |
| Question 3: transition endpoints | All 5 from and to states match the blueprint (for example Submitted leads to both Approved and Rejected). The same name Submit in the two workflows has different endpoints. Pass. |
| Property trace | The review-only property is used by the Review class only. Property to class to workflow answers "why does this property appear in this workflow". Pass. |
| Graph against inventory | The graph counts equal the inventory (7 states, 5 transitions, 2 class-to-workflow links). Confirmed by script. |
| Observation | State IDs 124 to 130 and transition IDs 24 to 28 run in one sequence across both workflows. This supports vault-wide unique child IDs. Not proven. |
| Second plan (Claude, read-only), id f19a1872 | create 0, no new objects would be created. The 7 object-level items show E_DUPLICATE "item already exists" (refuse). The 12 states and transitions show reuse. A re-plan of a create blueprint is refused, not skipped. Do not apply this plan. The proven Skip behaviour is for provisioning blueprints. |
| Left in vault now | ZZ_SPIKE_Item, ZZ_SPIKE_Prop_ReviewOnly, 2 workflows, 3 classes (plus the implicit items). Remove by rollback. |

Next (Harry): optional look in M-Files Admin (workflows and classes). Then rollback approval, rollback, and a second discovery run to show workflows back at 0.

## Status update (Claude, 2026-11-18 09:19, read from the clock): two-workflow cycle complete, rollback proven

Result: the full loop passed on real data: plan, approval, apply, readback, discovery, rollback, discovery. testVault is back at its pre-cycle state. Recommended: discovery slice 1 level 4 now covers workflows, states and transitions live. Harry decides.

| Check | Result |
|---|---|
| Rollback (Harry, plan b9385b77, M-Files 26.10) | ok. 19 items removed: 3 classes, 2 workflows with their 12 states and transitions, 1 property, 1 object type. The 3 implicit items went with the object type. |
| Counts | 19/8/98/11/2 (v507) back to 18/7/95/7/0 (v517). countsCheck match=True, delta none. The metadata version went up by 10 (workflows and states are not reused IDs). |
| Observations | Workflow children gone after workflow removal (7 and 5, 0 still found). Implicit items removed with the parent object type. Shared state and transition names caused no problem in rollback. |
| Warning W_OBJECTS_NOT_CHECKED (3 classes) | No API member reports objects per class. Removal relies on the server refusing a class in use. No objects existed in these classes. Known limit, not a defect of this cycle. |
| Discovery after rollback, run 1720678c (Harry) | Complete, 0 unavailable reads. Counts 11/7/95/7/0/3/4, 127 nodes, 176 links, 18 unresolved. |
| Pre-apply against post-rollback discovery (Claude, by script) | Inventory, nodes and links identical to run 332ae48c. No ZZ_SPIKE_ workflow, class, object type or property left. |
| Left in vault | ZZ_SPIKE_ users and logins from provisioning (disabled) and the empty group ZZ_SPIKE_Reviewers. Unchanged. |

Not verified: Admin visual check of workflows while they existed; the rollback guard case with foreign children (cannot occur in this vault); whether discovery should read the workflow "no state" start value (no entry transition was used).
Housekeeping: Harry turns bridge writes off. Nothing from this cycle is committed yet.

## Status update (Claude, 2026-11-18 12:46, read from the host clock): Step 12a offline impact package passed; checker 22/22 and planner 20/20 are identical to wp0-run-2; all package tests passed, including 27 Step 12a checks.

## Status update (Claude, 2026-11-18 13:32, read from the clock): step 12a impact analysis built offline

Result: the offline impact command (scripts\bridge-impact.ps1) is built and passes its synthetic tests. It has not run on real discovery files. Maturity of impact analysis: level 2 (offline fixtures). Harry decides.

| Item | Status |
|---|---|
| Gate folders d58-step12a-gate and d58-step12a-gate-2 against wp0-run-2 (Claude, by diff) | Checker 22 of 22, planner 20 of 20, zero differences, both folders |
| Copilot report | 27 synthetic checks, steps 4 to 11b pass. Test renamed to test-d58-step12a.ps1. Static test: no connection or native call in the two impact files (Claude also grepped: 0 references). |
| What it does | Reads one saved discovery run under local\discovery\. Answers structural questions by name: what uses a value list, what is affected if a property is removed, which workflow a class depends on, which workflows depend on an object type. Every answer carries a coverage block (not covered: object data, permissions, add-ins, VAF, required-flag effects, unresolved owner links). Never says "safe to remove". |
| Deviations (Copilot) | Two gate runs kept. Symlink test skipped (junctions tested). Copilot also changed the test file name inside six earlier PROGRESS.md entries to match the rename. Claude accepts this as a path correction. |
| No connection | The command reads files only. No Admin check needed. |

Next (Harry): run four read-only commands on the newest saved run, paste back the printed lines. Claude then compares the answers with the real discovery files under local\discovery\ and local\impact\.

## Status update (Claude, 2026-11-18 14:06, read from the clock): impact analysis checked on real discovery files

Result: the three successful impact queries match an independent recomputation. Impact analysis slice 1 is proven on one real saved run (post-rollback run 1720678c). Recommended maturity: level 3 (run once on real files, output checked). Harry decides.

| Check | Result |
|---|---|
| Who ran the queries | The VS Code AI ran the four commands (Harry allowed it in chat) and reported a comparison. That comparison was not independent. Claude repeated it. |
| Independent recompute (Claude, by script, from dependencies.json, resolved links only) | Value list "Class group" used by: 2 properties and 7 classes (9). Property "Name or title" used by: 7 classes. Class "Document" uses: 1 object type, 13 properties, 2 value lists (16). All three equal the impact.json node sets. |
| Not-found query | Exit code 1, E_NAME_NOT_FOUND, lists 95 property candidates. As designed. The long list is a usability point (narrow by similar name later). |
| Coverage block | Present: 18 unresolved owner links, excluded areas listed, run id and capture time. No "safe to remove" claim. |
| Owner links, new evidence | All 18 owner properties are named "Owner (X)" and their lookup target is exactly X (11 value lists, 7 object types). Confirmed by script on the real inventory. The owner type of each owned type (an object type or value list whose owner is X) is not read yet. |

Next: step 13a resolves the 18 owner links (read the owner type from the object types and value lists). Then 13b: live readiness for the implicit-class-property spike (level 2). Then 13c: permissions and roles, design first.

Step 13a status (2026-11-18 14:13, host clock): offline owner-link gate PASS; checker 22/22 and planner 20/20 identical to wp0-run-2; 24 new checks passed; runtime owner reads not verified; Harry runs discovery next; maturity unchanged.

## Status update (Claude, 2026-11-18 14:17, read from the clock): step 13a owner links built offline

Result: owner links are resolved offline. Live check pending.

| Item | Status |
|---|---|
| Gate folder d58-step13a-gate against wp0-run-2 (Claude, by diff) | Checker 22 of 22, planner 20 of 20, zero differences |
| Copilot report | 24 new checks, steps 4 to 12a pass. Two existing tests edited (10a getter surface and allowlist; 11a one assertion for the old unresolved rule). No deviation reported. |
| What changed | Reads HasOwnerType and OwnerType (reflected getters, Not verified at runtime) on object types and value lists. New links ownerPropertyOf and ownedBy. The old owner link stays for compatibility and resolves to the lookup target. A failed owner read marks only that item unavailable. Impact analysis follows the new links and drops the "owner relationships" exclusion only when no owner link is unresolved. |
| Expected live result | unresolvedLinks 0, status complete, same counts 11/7/95/7/0/3/4. Not verified. |

Next (Harry): confirm M-Files Admin online, run discovery once, paste the printed lines. Claude checks the owner links in the files.

## Status update (Claude, 2026-11-18 14:25, read from the clock): step 13a live result checked

Result: owner links resolved live. Discovery run is now status complete with 0 unresolved links. Two runs agree.

| Check (Claude, by script, on the two newest real runs d9098910 and 25e3cccd) | Result |
|---|---|
| Who ran discovery | The VS Code AI ran it after Harry confirmed Admin online in chat. Claude re-read the files independently. |
| Status and reads | Both runs: complete, 7 sections available, 0 unavailable reads |
| Counts | 11 / 7 / 95 / 7 / 0 / 3 / 4, 127 nodes, 196 links (was 176 plus 20 new owner links) |
| Links | 18 ownerPropertyOf resolved, 18 owner compatibility links resolved, 2 ownedBy resolved, 0 unresolved |
| ownedBy content | State is owned by Workflow. State transition is owned by Workflow. No object type has an owner type. This is the real M-Files model: workflows own their states and transitions. |
| Old relations | classUsesProperty, propertyUsesValueList, propertyUsesObjectType, classUsesObjectType identical to run 1720678c |
| Repeatability | The two newest runs have identical status, counts and relation counts |
| Side finding | States and transitions are items of two value lists owned by the Workflow list. Their IDs are therefore unique within those lists. This supports the view that the workflow child-ID rollback guard concern is theoretical. Not proven. Harden later at low priority. |

Recommended maturity (Harry decides): discovery slice 1 level 4, covering value lists, object types, properties, classes, workflows with states and transitions, groups (counts), named ACLs (names), owner relations. Impact analysis level 3. Open: the live test of the owner relation on a vault that has an owned object type (testVault has none), permissions and roles, add-in and VAF inventory, implicit class property level 2.

## Tracker update (Claude, 2026-11-18 14:27, read from the clock): levels confirmed by Harry

| Item | Status |
|---|---|
| Discovery slice 1 | Level 4 (Harry, 14:26), including workflows, states, transitions and owner relations. Validated for testVault and the implemented scenarios. |
| Impact analysis slice 1 | Level 3 (Harry, 14:26): run once on real saved discovery files, output independently checked. Level 4 needs a second real-vault change case (for example impact before and after a change). |
| Counts | Level 4 = 10 (metadata pipeline 6, login creation, vault user, groups and memberships, discovery slice 1). Level 3 = 1 (impact analysis). Level 2 = 2 (implicit-class properties, entry transition). Level 0 count is unchanged at 6 until the next full tracker review. |
| Next | Step 13b: implicit-class-property live readiness. Step 13c: permissions and roles design. |

Step 13b status (2026-11-18 14:35, host clock): offline readiness PASS; original ZZ_SPIKE_ blueprint unchanged; 10 new checks passed; checker 22/22 and planner 20/20 identical to wp0-run-2; Claude plans after Harry confirms Admin online; live plan not verified; implicit-class properties remain level 2.

## Status update (Claude, 2026-11-18 14:52, read from the clock): step 13b readiness review

Result: the implicit-class-property spike is ready offline. Nothing has run against the vault. One decision from Harry is needed before the live plan: design approval.

| Item | Status |
|---|---|
| Gate folder d58-step13b-gate against wp0-run-2 (Claude, by diff) | Checker 22 of 22, planner 20 of 20, zero differences |
| Copilot report | 10 new checks. Steps 4 to 13a pass. No existing test edited. No production code changed. Original blueprint unchanged. PRD D52 extended once for Step 13b with Harry's text. |
| Spike content | One new object type (ZZ_SPIKE_ImplicitClassType), one new text property, added to the implicit class of that type only (required false). No explicit class, no built-in type, no foreign class. |
| Rollback review (code reading only) | The association is removed first with an exact restore of the before list, then the property, then the object type. A foreign class is refused (E_UNSUPPORTED), never changed. The implicit class, implicit property and owner property go with the object type (live observation 2026-11-18). |
| Expected plan (Not verified) | 3 create (object type, property, association), 2 implicit (automatic lookup property, implicit class), 0 reuse. Plus an owner property made by M-Files. |
| Expected counts (Not verified) | Apply counts 18/7/95/7/0 become 19/8/98/8/0, then back after rollback. Discovery: 11/8/98/8/0 after apply. |
| Blocker for apply | The blueprint has approval design false. Apply refuses an unapproved design. A copy with the design approved by Harry is needed (as for the workflow blueprint). Claude does not set an approval for Harry. |

Next: Harry approves the design (one word). Claude creates implicit-class-properties-live.json with the approval block, then, after Harry confirms M-Files Admin online, runs the read-only plan. Then Harry approves, applies, runs discovery, rolls back and runs discovery again.

### Green-light path for the Acme demo (Claude, 2026-11-18 19:19, read from the clock)

Decision (Harry, 2026-11-18): the demo takes precedence over all other work. The path to follow is the Acme requirements. The demo is green when the bridge meets them. Harry decides after the check, and the VS Code AI and Claude investigate and choose the best option for each open item. They do not assume.

**Test method (Harry).** Harry pastes the Acme requirements text into the Claude chat, with the Master Prompt, and watches the bridge build the solution. The text source is `docs/ACME-REQUIREMENTS.md` (not verified which part Harry pastes). Harry runs the approval and apply commands in his console. Claude reads back and checks.

**Run protocol (Harry, 2026-11-18).** Run 1 is a check run. If no change is needed, Harry rolls back and repeats. Run 3 is the demo. Claude gives the green light before run 1.

**Green-light criteria.**

| # | Criterion | State |
|---|---|---|
| 1 | Every Acme requirement is level 4, or marked "configured by hand" with Harry's agreement | Open (see scope table) |
| 2 | One full cycle on `testVault`: plan, approve, apply, readback, discovery, rollback, discovery. Counts return to the baseline. No `E_` error. | Not done for the full Acme blueprint in this review (not verified) |
| 3 | Two clean repeats in a row from the same clean state, with Claude's readback after each | Not started |
| 4 | `docs/DEMO-PROMPTS.md` tuned to the current Master Prompt (the tracker says it refers to v3.2) | Open |
| 5 | Demo script fits inside the approval window (15 minutes, single use), or a planned re-approval | Open |
| 6 | Bridge writes switched on for the run only. M-Files Admin online before each connected command. | Standing |
| 7 | Recorded fallback run | Not started |
| 8 | Clean baseline: remove or record the `ZZ_SPIKE_` leftovers. Close decision D (rollback or a fresh vault). | Open |

**Scope from the requirements map (items the bridge did not cover when the map was written).** Sources: `docs/ACME-REQUIREMENTS-MAP.md`. Re-size against it.

| Requirement | Section | Decision |
|---|---|---|
| Parallel review tasks (all done = next state, any reject = Draft) | 1.3.5 | Open |
| Notifications to signers and to the owner after expiry | 1.3.6, 1.3.8 | Open |
| 30 days before expiry: mark, assign to owner, add edit rights. After expiry: mark expired, notify owner. | 1.3.8 | Open. Harry gives one concrete case first (see pattern note). |
| Who may set "signed internally" above 50,000 EUR | 1.3.6 | In scope (permission rule). Wider named ACL work: Harry to confirm; default is deferred. |
| PDF and lock on customer signing | 1.3.7 | Harry: shown by hand. The server-side state action (Convert to PDF Format) is a possible bridge item. API exposure not verified. |
| Three Service Agreement views | 1.3.10 | Open |
| Metadata card sections and tool tips | 1.4.2, 1.4.3 | Built-in M-Files feature (Harry). Phase 9 part B, last. |
| Word template | n/a | Harry: shown by hand |

**Trigger pattern note.** Time-based triggers are cut to a fixed catalog of patterns (clock start, condition, action, recipients). The bridge does not read meaning from free text. A trigger outside the catalog is refused and marked "configured by hand". A demo run shows the trigger with a date property set 31 days back. Time condition and API exposure: not verified.

**Estimate (Claude, not measured).** Demo-grade list: about 13 to 17 working days, 40 percent either way. Each live failure costs about one day. The estimate falls if Harry marks more items "by hand".

**Open: login and vault user on repeat runs.** Harry wants the vault user enabled and reused if it exists. Harry allows the login to be deleted and created again, but not yet decided. Option A: disable on rollback, enable on the next apply (needs a new "enable" plan action, a fingerprint that covers account state, and a change to CLAUDE.md rule 7 and PRD D55 and D61). Option B: also delete and re-create the login (needs a reflection check of the delete call first). Harry: the VS Code AI investigates and chooses. The PRD stays unchanged until Harry says so. Not verified: how M-Files reattaches an existing vault user to a re-created login.
Update 2026-11-19 (Claude): Harry chose delete over re-enable. PRD D62 replaces D61: disable by default, delete when bridge-created and validated, order memberships, vault user, login; never re-enable. Step 16a implements it offline. The live D62 spike (step 16b) decides whether M-Files accepts `RemoveUserAccount`; the 2026-11-17 note above that M-Files does not allow deleting a vault user means the spike may end in the disable fallback.

**Deferred until after the demo (Harry).** Add-in and VAF inventory and its PRD change. Read-only scan of the Conformity vault. Replicator, Approbation, Acomba and ERP vaults. AI-assisted vault reuse. Production hardening.

**Current step.** Step 13b3 live rollback is waiting for Harry (diagnostic, approve, rollback, discovery). Claude then checks readback. Offline: gate verified against `wp0-run-2` (22/22 and 20/20, four gate folders).

### Decision: build everything for the demo (Claude, 2026-11-18 19:24, read from the clock)

Harry decided: every Acme requirement is built by the bridge (Tier A, Tier B and Tier C from `docs/ACME-REQUIREMENTS-MAP.md`). Word template and PDF conversion stay "shown by hand" per Harry's earlier word, except that the server-side PDF state action is a possible bridge item.

Claude estimate (not measured): about 18 to 25 working days. The earlier 13 to 17 day figure did not include parallel review (1.3.5), permissions at state (1.3.8), automatic values, defaults and lookup filters (1.3.4), and notification of template updates (1.4.1).

First step: Step 14a, a reflection-only feasibility pass by the VS Code AI. No vault connection and no production code change. It lists the exact Interop members for each unbuilt requirement and sorts each into: API-ready, partial, not in the COM API, or unknown (needs a spike on `testVault`). Claude then fixes the build order and the sizes. No PRD change is made until Harry says so.

### gRPC API test plan (Claude, 2026-11-18 20:20, read from the clock)

Harry (2026-11-18 20:14): the gRPC API is promising and may scope faster. Test it. The PRD stays unchanged until Harry says so (the Step 14b prompt carries a narrow D52 extension for a read-only spike only).

Findings from the M-Files Developer Portal (web, not verified against a live server):

| Finding | Source |
|---|---|
| gRPC is described as the complete interface to M-Files Server, with user and administrative functions. It works for Cloud and on-premises. Quickstarts exist for C#, Python and Go. | developer.m-files.com |
| Admin services listed: `IRPCWorkflowsAdmin` (5 methods; reads full workflow definitions with states and transitions; adds, changes, removes workflows), `IRPCViewsAdmin` (1 method; reads views only), `IRPCNamedACLsAdmin` (5), `IRPCLoginsAdmin` (19), `IRPCVaultLoginsAdmin` (17). | developer.m-files.com/APIs/gRPC-API/admin |
| The Admin page does not mention workflow state actions or state triggers. Transitions appear only inside workflow definitions. | same |
| `IRPCDeclarativeMetadataStructure` services exist, marked preview and off by default. They may let one call declare a whole metadata structure. Not in the tested scope yet. | same |
| The page gives no version numbers and no method names. Proto files: the page does not say how to get them. | same |

Open questions the test must answer:
1. Does the workflow definition message carry state actions (notification, assignment, PDF, set properties, permissions) and transition triggers (DaysTo, all assignments complete)?
2. Can a workflow be written, read back and removed, with the same journal and rollback model?
3. Does `IRPCViewsAdmin` write views, or read only (one method suggests read only)?
4. What does the declarative metadata structure preview cover, and is it enabled on `testVault`? Preview: a risk for the demo.
5. Authentication, version and licence needs on this machine.

Test sequence (all read-only first): Step 14a (COM reflection, with the StateAdmin addendum), Step 14b (gRPC read-only spike design and, after Harry's go, one read of a workflow that has state actions set by hand in Admin). Writes through gRPC only after the read proves coverage. A write needs a new PRD step and Harry's approval.

### Decisions recorded from the 2026-11-18 evening session (Claude, 2026-11-19 07:43, read from the clock)

Harry decided on 2026-11-18 (evening) and 2026-11-19 (early morning). This block records them. The PRD is not changed.

| # | Decision | Notes |
|---|---|---|
| 1 | The demo finishes on the proven COM pipeline. The gRPC and COM hybrid comes after the demo. | Step 14b (gRPC read-only spike) is deferred until after the demo. The gRPC test plan block above stays as the start of the next stage. |
| 2 | Scope is the M-Files Desktop client on the own server only. Web and Cloud are out for now. | Harry. Server assumed on-premises (not verified). |
| 3 | The demo runs in the classic M-Files Desktop. | Harry. For PDF, the server-side workflow action (Convert to PDF format) is the better demo path. The classic client PDF command breaks hyperlinks (documented, M-Files support article). |
| 4 | Do not upgrade the M-Files server before the demo. | COM needs the same API version on client and server (documented). Every level 4 result was proven on 26.10. The 26.11 gRPC client package can be tried against 26.10 (not verified). |
| 5 | Python for the bridge, the MCP server and the gRPC spike. C# only if a VAF application is ever written. | Harry. VAF code uses the COM API inside the server (documented). |
| 6 | Everything built by the bridge for the demo, except the Word template and the PDF menu (by hand). | See the decision block of 2026-11-18 19:24. |

Plan after the demo: `docs/roadmap_setup_afterDemo.md` (12 stages, pending answers, sources). It is a draft and part of no PRD.

Open for Harry: the four answers for the 30-day expiry case; option A or B for login and vault user reuse; the scope of named ACLs beyond the 50,000 EUR rule; the date of the demo to Michel; the 13b3 live rollback (four commands in the Step 13b3 report of 17:20 in `PROGRESS.md`); the Step 14a prompt (COM reflection with the StateAdmin addendum, and the add-in listing question).

Status check at this entry: `PROGRESS.md` has no report newer than the Step 13b3 report of 2026-11-18 17:20. No approval is open.

## Decisions from Harry, 2026-11-19 07:50

| Topic | Decision |
|---|---|
| Login reuse | Option B. Reuse an existing login on an exact approved match. Otherwise create a new login. |
| Named ACL scope | Named ACL assignments inside the bridge-managed scope: read, discover, explain, compare, plan, apply, validate, rollback. |
| Account expiry rules | Expired: report, approval before action. Expiring soon: warning only. Active: no action. New: create per approved plan. |
| Demo date | None yet. Set after the remaining demo capabilities are stable. |
| Obsidian | Vault is `docs\` only. `local\` stays outside. Add `.obsidian\` to `.gitignore`. |

## Status 2026-11-19 08:00

- Step 13b3: live rollback of plan 5f2a8c31 done and verified. Counts 18/7/95/7/0. Implicit-class properties proven live (apply and rollback).
- Next: Step 14a (COM reflection of unbuilt Acme requirements), prompt sent to Harry.

## Decisions from Harry, 2026-11-19 22:24

| Item | Decision |
|---|---|
| Account deletion (D62) | Level 4 confirmed. |
| Implicit-class properties | Level 4 confirmed. |
| Step 15b delivery spike | PRD D52 extension approved as written and added to the PRD. Recipient account name still pending; no script runs before it. |
| Config control Phase 2 | Decision points 1, 3 and 4 approved. Decision point 2 (writes): see `docs/programmatic_Config_controlPhase2Scoping.md` section 10. |
| D62 wording | Updated in `stepsTodemo.md` and `ACME-FEATURES-DESIGN.md`. Historical lines keep their text with a note. |
| Commit | Harry asked for it. Stray file `cycle6.txt` left out. |

## Decision from Harry, 2026-11-19 23:14: PDF conversion and lock

| Item | Decision |
|---|---|
| Scope | Required by Acme at two milestones only: NDA signed internally (1.3.6) and Service Agreement marked signed by customer (1.3.7). Not a general feature. There is no "PDF menu" requirement; that label is withdrawn. |
| PDF conversion | Manual by Harry. Excluded from automation scope. Shown in the runbook as a manual step at each milestone. |
| Edit lock | Decided (Harry, 2026-11-21 16:36): a state permission built by the bridge. Not built. |
| Required fields at milestones | Added as a tracker row (state precondition). |
| Mapping labels | Entry transition, automatic values and lookup filters, and named ACL are bridge mechanisms that support Acme requirements (owner and date defaults, predefined ACLs, process behavior). They are not Acme items of their own. |
| Estimate | The 18 to 25 working day figure included PDF and lock. It is not re-estimated. |

## Status update (Claude, 2026-11-21 10:18, read from the clock): Metadata Card write path proven; add-in read path partly proven

- Metadata Card (testVault): read, write, readback and rollback are proven. W3 (property placement) and W4 (same placement with a group Title) both passed Plan, Apply and delayed Readback.
- Finding: the group header renders on the client card only when the group has a Title in Admin (Behavior > Groups > Title). The W3 change did not set a Title. The header appeared after a manual edit. W4 sets Title in the change file and the header renders with no manual edit.
- W4 card check: on a new `ZZ_SPIKE_Class_MdcTest2` object the card shows header `ZZ_SPIKE_PG` above label `ZZ_SPIKE_Label`.
- Add-in (Other Applications): the Domains entries for Property Calculator v2 and SQL Query Vault Application were read. `GetDomain` returns the declared read operations for both. `GetConfiguration` returns an empty object for both. The location of their saved settings is not yet found. No add-in write has been made.
- Open: rollback of W4 (Harry run), D50 cleanup of test objects and the old and new class and property (bridge plan, approval needed), W2 Dashboard warnings (not reported).

## Status update (Claude, 2026-11-21 12:34, read from the clock): D50 cleanup complete

- W4 Metadata Card rollback done (10:20). Readback equals the before-image.
- Bridge rollbacks done: plan `5dc05d73` (class 53, property 1199) and plan `3754a87a` (class 52, property 1198). Live readback: all four not found.
- Objects 1, 2 and 3 destroyed (11:38). testVault holds 0 live and 0 deleted objects.
- The empty `ZZ_SPIKE_Class_MdcTest` folder under `By Class` is client cache. The server returns 0 folders for that view.
- Runbook and pitfalls: `docs/skills.md` section 14.
- Gap: bridge class rollback does not check for objects in the class. Guard proposed, not built.
- Next proposed: Metadata Card grouping test, and an add-in dry run, write and read. The add-in write is gated by PRD Phase 9 part B (CLAUDE.md hard rule 7).

## Status update (Claude, 2026-11-21 12:56, read from the clock): add-in write path (D64), dry run passed

- PRD D64 added (Harry): SQL Query Vault Application configuration writes on testVault, D63 controls, one disabled `ZZ_SPIKE_SQL` entry, Integrated Security, no credential.
- The add-in has the same route as the Metadata Card: Domains entry, `GetConfiguration`, `SaveConfiguration`. Both sit under Other Applications in Admin.
- Dry-run Plans passed: SQL entry `ZZ_SPIKE_SQL` (0 -> 1) and Metadata Card group `ZZ_SPIKE_SQL_PG` with a header Title (groups 1 -> 2).
- Next: Harry approves and runs Apply, Readback and Rollback for both. Commands in `docs/PROGRESS.md`.
- Gap: the bridge sets no workflow or state alias, so the SQL entry cannot bind to a workflow yet.

## Status update (Claude, 2026-11-21 13:07, read from the clock): add-in configuration write proven (D64)

- SQL Query Vault Application: Plan, Apply, Readback, Rollback and delayed Readback passed on testVault. The rollback restored `{}` byte for byte. The add-in status went from Undefined to Error with the disabled, unbound entry, and back to Undefined after the rollback.
- Metadata Card group `ZZ_SPIKE_SQL_PG` (with header Title): same full cycle passed.
- Harry decides the capability level. Open: workflow binding needs workflow and state aliases in the bridge.

## Status update (Claude, 2026-11-21 14:11, read from the clock): workflow and state aliases proven; SQL entry bound by alias

- Bridge workflow and state aliases: Plan, Apply, Readback, Rollback and delayed Readback passed on testVault (plan `1338e2fc-...`). Aliases `WF.ZZ_SPIKE_WF_SQL`, `WFS.ZZ_SPIKE_WF_SQL.Draft` and `WFS.ZZ_SPIKE_WF_SQL.Done` were set at creation, read back, and resolved through the vault alias lookups. Transition aliases are not in scope.
- SQL Query Vault Application (D64): an entry bound by alias to that workflow and state passed Plan, Apply, Readback, Rollback and delayed Readback (`sqlapp-20261121-140143`). The 13:07 open point (binding needs aliases) is closed.
- Still open: the add-in reports status `Error` while an entry exists, with or without the binding. The cause is not verified; the Admin error text was not captured.
- testVault is back to the start state: workflows 0, SQL add-in configuration `{}`, status `Undefined`.
- Harry decides the capability level (Master Prompt A11 not changed).

## Status update (Claude, 2026-11-21 16:10 -05:00): where we are

| Area | State |
|---|---|
| Level 4 (Harry confirmed) | Pipeline; metadata; workflow shells, states, manual transitions; state notification action (configuration); implicit-class properties; login, vault user, groups, memberships; deletion of bridge-created accounts (D62); discovery slice 1 |
| Proven live 2026-11-21, level for Harry to confirm | Workflow and state aliases; Metadata Card write (D63); SQL add-in write (D64) |
| Cleanup | D50 test classes, properties and objects removed. Bridge class rollback does not check for objects in the class; guard proposed, not built |
| Not done | Notification delivery (Step 15b: recipient account name pending); Steps 17a2 and 17b (state precondition, transition permission, EUR 50,000 rule; two-target-state design is an experiment, Harry has not decided); parallel review; 30-day trigger; entry transition (level 2); views; automatic values and lookup filters; named ACL |
| Manual by Harry | Word template; PDF conversion at the two signing milestones. Card layout belongs to the other agent |
| Open question | Does a manual transition dialog in Admin have a condition tab? Harry has not answered. It decides whether 17a missed an API member |
| Docs updated today | `Master_Prompt_v3.5.md` (A3.10, A3.12, A9.16, A11), `skills.md` (section 13 fix, new section 15), `PRD_MFiles_Workflow_Bridge_v2.2.md` (archive banner only), this file. `docs/PRD.md` and `docs/ARCHITECTURE.md` not edited |

## Decisions from Harry, 2026-11-21 16:36: discard, edit lock, recipients

| # | Question (ACME-REQUIREMENTS 1.3.9, 1.3.8, 1.3.6) | Decision |
|---|---|---|
| 1 | Discard boundary | A Service Agreement can be discarded from any state up to and including "signed internally". It cannot be discarded after the customer has signed. An NDA can be discarded before it is signed. A discarded contract can return to Draft. All are manual (solid) transitions. |
| 2 | Edit lock | The bridge builds the edit lock as a state permission, with the signing rule in Step 17b. At expiry the Contract Owner gets edit rights back through a state permission (1.3.8). PDF conversion stays manual by Harry. |
| 3 | Recipients and permissions from a property | The demo uses fixed groups first (the proven pattern). Taking the person from a property (the NDA employee, the Signer) is checked by reflection in the next permission step. If the API cannot do it, it is recorded as a limit and shown by hand. Every use of a fixed group where the requirement says "the Signer" or "the employee who is the subject" is labelled as a deviation. |
| 4 | "Paragraph 3.3.6" in 1.3.3 | Read as 1.3.6. |

## Design candidates (Claude, 2026-11-21 17:05 -05:00): not decisions

Both candidates come from the Step 17 reflection and from pasted course comments, which are suggestions. Harry has not decided either. Runtime behaviour is Not verified for both.

| # | Candidate | What it needs | Status |
|---|---|---|---|
| 1 | **EUR 50,000 signing rule by routing (1.3.6).** After review, automatic (dashed) transitions with metadata criteria route the Service Agreement by Contract Value: over 50,000 to "awaiting executive signature", up to 50,000 to "awaiting manager signature". Each of those states has one manual (solid) "sign" transition permitted for one fixed group (Executive Management, or Contract Managers). Both lead to the one "signed internally" state. | Automatic transitions with criteria (bridge refuses them today; same `TriggerCriteria` as the date trigger); fixed-group transition permissions (Step 17d); a Number or Floating comparison, because the DLL has no Currency type. | Candidate. It could replace the two-target-state experiment in the Step 17a report. Needs a design step and a live check. The Admin check (does a manual transition dialog have a condition tab?) is still open. |
| 2 | **Entry transition permissions (1.3.3).** The permissions on the entry transition from "(no state)" decide who can start the workflow. A fixed group (Contract Managers) could be set there. | Entry transition live evidence (Step 18a probe, Step 18b); then transition permissions on the entry transition. | Not verified. Add to the Step 18b design as a note, not as scope. |

## Proven scope register: do not repeat (Claude, 2026-11-21 17:30 -05:00)

Harry's rule: do not redo a scope or a test that already passed. Every prompt and every step reads this register first. Plan IDs are from PROGRESS.md reports; a short ID is the first eight characters.

| Proven scope | Evidence | Do not repeat | Allowed |
|---|---|---|---|
| Metadata pipeline (value lists, object types, properties, classes), check, plan, approve, apply, readback, rollback | Acme blueprint cycles 2026-11-12 to 2026-11-16 (plan `9578a9da`) | A full live cycle of the same capability | The offline gates (checker 22 of 22, planner 20 of 20, identical to `wp0-run-2`) |
| Workflows, states, manual transitions; two-workflow spike | Plan `b9385b77`, 2026-11-18 | Live cycle of the same shapes | New transitions only through a new step |
| Properties on an implicit class | Plan `5f2a8c31`, step 13b3, 2026-11-19 | Live cycle; the offline fixture tests | None |
| State action: send notification (configuration and readback) | Plan `ba95832e`, step 15a3, 2026-11-19 | Live cycle; the fixed-recipient code path | Only a new recipient kind (property-based) as a new branch |
| Login, vault user, group, membership; D62 delete-first rollback | Plans `9c50fe6f`, `22d33e2c`, `c41e7857`, 2026-11-17 to 2026-11-19 | Live cycles | None |
| Workflow and state aliases | Plan `1338e2fc`, 2026-11-21 | Live cycle | Transition aliases are not in scope |
| Metadata Card write (D63): W2, W3, W4, card group | 2026-11-19 to 2026-11-21 | The live cycles of those changes | A new card change needs its own decision |
| SQL add-in write (D64), also bound by alias | `sqlapp-20261121-140143` | The live cycle | The open `Error` status cause (read only) |
| D50 cleanup of test classes and objects | 2026-11-21 | The cleanup | None |
| PowerShell traps, 17a2 scan: partial. The three bridge scripts were reviewed and gave two confirmed medium findings. Library and spike scripts were not fully reviewed. Not a clean bill of health | 17a2 and its continuation (both incomplete) | Do not extend the scan to spike scripts that already ran live and passed, and do not repeat the bridge review | The two confirmed fixes in Step 17d. New code paths get their own trap tests (docs\skills.md 15.1) |
| DLL reflection of state, transition, ACL, notification, trigger and identity members | Steps 17a and 17c | The same reflection | Reflect only on a member not yet checked |
| Entry transition readiness review | Step 18a and its close-out | The review | The read probe by Harry, then Step 18b |
| Groups-only security plan: two empty `ZZ_SPIKE_Permission_` groups, `-OpenGroupGuard` (level 4) | Plan `fb236413`, 2026-11-21: apply, readback, discovery, rollback, readback, discovery | Live cycle | None |
| Transition permission, fixed group (`IStateTransition.AccessControlList`) (level 4) | Plan `382b3f8c`, 2026-11-21, with the Step 17e-fix readback | Live cycle of the same shape | Property-based principals only as a new branch |
| State "Set permissions" action, fixed group (`ActionSetPermissions`, `ActionSetPermissionsDetailedDefinition`) (level 4) | Plan `610bd667`, 2026-11-21, with groups plan `86ce08ca`: apply, readback (action read back from the server), discovery, rollback, readback, discovery at baseline | Live cycle of the same shape | Enforcement on an object and property-based principals only by their own decisions |
| Common views with state conditions and one grouping level (views 1.3.10, Step 17k) and searchable properties at create (Step 17k-fix) (level 4) | Plan `c3fc8b59`, 2026-11-22: plan, dry run, apply with `-OpenViewGuard`, readback of both views and the searchable property, discovery, rollback, readback, discovery at baseline. The first attempt (`d20b603f`) failed on a non-searchable property and was rolled back to baseline | Live cycle of the same shape | Class conditions, current-user conditions, column layouts, view permissions only by their own decisions |
| Automatic values: auto-number Integer and placeholder Text property, placeholder property as class name property (1.3.4, Step 17l and 17l-fix) (level 4) | Plan `56a13f0f`, 2026-11-22: plan, dry run, apply with `-OpenAutoValueGuard`, readback 9 match (expression stored as `%PROPERTY_<id>%`, name property read back), rollback, readback absent, counts at baseline. The first plan (`f6a4d504`) was refused at dry run (scope function) and never applied | Live cycle of the same shape | Values on real objects, lookup filters, defaults, other automatic value types only by their own decisions |
| Automatic transitions on a days-to date criterion (expiry 1.3.8, Step 17j) (level 4) | Plan `b7108c43`, 2026-11-22: plan, dry run, apply with `-OpenDateCriteriaGuard`, readback of mode 4 and days-to criteria (<= 30, <= 0), discovery, rollback, readback, discovery at baseline | Live cycle of the same shape | Firing on objects, other date functions, VBScript triggers only by their own decisions |
| State "create separate assignment" to fixed groups and automatic transition on assignment completion (parallel review, Step 17i) (level 4) | Plan `2d657335` with groups plan `45b2380d`, 2026-11-22: plan, dry run, apply with `-OpenAssignmentGuard`, readback of action, assignee group and mode 6, default class observation, discovery, rollback, readback, discovery at baseline | Live cycle of the same shape | Property-based assignees, approval assignments, rejection trigger, tasks on objects only by their own decisions |
| State preconditions "is not missing" (required dates at signing, Step 17h) (level 4) | Plan `f2de0bbe`, 2026-11-22: plan, dry run, apply with `-OpenPreconditionGuard`, readback of two Date conditions, discovery, rollback, readback, discovery at baseline | Live cycle of the same shape | Enforcement on an object, other operators, postconditions only by their own decisions |
| Automatic transitions with one property-value criterion (EUR 50,000 routing configuration, Step 17g) (level 4) | Plan `b6c00e1c` with groups plan `92a9c1a0`, 2026-11-22: plan, dry run, apply with `-OpenTransitionCriteriaGuard`, readback of mode 4 and criteria (> and <= 50000 Floating), discovery, rollback, readback, discovery at baseline | Live cycle of the same shape | Runtime routing on an object, `daysTo` criteria and other operators only by their own decisions |
| Entry transition from (no state), one ZZ_SPIKE_ workflow (Step 18b, 18c) (level 4) | Plan `d625ee81`, 2026-11-22: plan, dry run, apply with `-OpenEntryTransitionGuard`, readback, entry reader (`FromState=0`, name kept), discovery, rollback, readback, discovery at baseline | Live cycle of the same shape | Permissions on the entry transition (design candidate 2) only by its own decision |
| State `StateACL` ("move into / move out of" permission, not object permission) | Plan `382b3f8c`: written value did not persist; server kept group 1. Not proven | Do not present as ACME state permissions | The "Set permissions" state action needs its own step and decision |

Rules for every step:
1. Before you write code or tests, read this register. A passed live cycle is not repeated.
2. Reuse the proven helpers unchanged. If a change touches a proven path, say which path and why. Re-run only that path's offline tests and the gates. A live repeat needs Harry's decision.
3. New branches (for example a new principal kind) get new tests. They do not copy or re-test the old branch.
4. If this register is wrong or out of date, report it. Do not repeat work to check it.

Closure (Step 17e-prep, 2026-11-21 18:01 -05:00): Step 17a2 closed as partial. The planner error-list fix and the class-association comparison fix were carried into Step 17d (done). No separate remediation stream is opened.

Group creation scope (Step 17e-prep reflection, 2026-11-21): the bridge creates a `userGroup` only in two fixed shapes: the Step 15a notification plan (one empty group, one workflow; rollback removes the group after the workflow) and the D58 PersonGroup profile (one person, one group, one membership; rollback retains the group). A standalone groups-only plan is refused (`E_USER_GROUP_APPLY_GUARD_CLOSED`, or `E_PROVISIONING_FIRST_PASS_SCOPE` with the provisioning guard open), and its readback and rollback guards are closed. No path was added.

Manual removal (2026-11-21): Harry deleted `ZZ_SPIKE_Reviewers` (ID 101) by hand in M-Files Admin. The bridge created it in D58 PersonGroup plan `22d33e2c`, whose rollback kept it empty by design. Discovery afterwards: userGroups 2, nodes 127. The `22d33e2c` journal still says `retained`; a readback of that plan will now report the group absent. That difference comes from the manual delete, not from the bridge. The PersonGroup evidence in the register row above is unchanged.

## Status update (Claude, 2026-11-21 21:24 -05:00): how close we are to the demo

Supersedes the 16:10 "where we are" table above. Levels follow PRD D56: only level 4 is shown as operational; "proven live" means the evidence exists and Harry has not yet confirmed the level.

### Acme requirements, one row each

| # | Requirement (ACME-REQUIREMENTS) | State | Evidence or gap |
|---|---|---|---|
| 1 | Object types Customer, Employee, Contact Person (1.3.1) | Level 4 | Acme blueprint rehearsal, plan `9578a9da` |
| 2 | Value lists Region, Role (1.3.4) | Region level 4; Role 0 | Same run for Region. Correction 2026-11-22: neither Acme blueprint declares a Role list or a Contract Manager flag on Employee; the Acme build adds them (Step 17l-0 D6) |
| 3 | Classes Service Agreement and NDA, properties, lookups, required flags (1.3.4) | Level 4 | Same run; implicit-class properties also level 4 (`5f2a8c31`) |
| 4 | Users and logins for the 8 people (1.2) | Level 4 per link | Login, vault user, membership, D62 delete proven on one spike person (`9c50fe6f`, `22d33e2c`, `c41e7857`). The full 8-person run is not done |
| 5 | Groups Contract Managers, Executive Management (1.3.3, 1.3.6) | Level 4 per link | Group create and membership proven (`22d33e2c`, `ba95832e`); groups-only plan proven live today (`fb236413`) |
| 6 | Named ACLs (1.3.3) | 0 | In scope (Harry, 2026-11-19); not designed |
| 7 | Workflows: states and manual transitions for SA and NDA (1.3.2) | Level 4 | `9578a9da`, `b9385b77`; aliases proven live (`1338e2fc`) |
| 8 | Discard paths (1.3.9) | Level 4 mechanism | Manual transitions; boundary decided 2026-11-21 16:36; Acme blueprint update not verified |
| 9 | Parallel review: tasks, all done = next, any reject = Draft (1.3.5) | Configuration level 4 | Step 17i, plan `2d657335`: assignment to a group and automatic move when all complete (default class waits for all). Deviations: fixed reviewers group; manual return to draft (D3) |
| 10 | Over EUR 50,000 only CEO or CFO may sign internally (1.3.6) | Configuration level 4 | Group transition permission (`382b3f8c`) and routing by Contract Value (Step 17g, `b6c00e1c`: > 50000 and <= 50000). Labels "> EUR 50k" and "<= EUR 50k" for the Acme build. Routing on an object not tested |
| 11 | Notify the internal signer(s) (1.3.6) | Configuration level 4 | Notification action proven (`ba95832e`); delivery not tested (Step 15b waits for a recipient name); recipient from the Signer property not built (fixed group is a labelled deviation) |
| 12 | Effective / Expiration Date required at signing (1.3.6, 1.3.7) | Configuration level 4 | Step 17h, `f2de0bbe`: state preconditions "is not missing". Enforcement on an object not tested |
| 13 | Prevent editing once signed (1.3.6, 1.3.7) | Configuration level 4 | Step 17f, `610bd667`: state "Set permissions" action. Enforcement on an object not tested |
| 14 | Convert to PDF at signing (1.3.6, 1.3.7) | Manual by Harry | Decision 2026-11-19 |
| 15 | 30 days before expiry: mark, assign renewal task, add edit rights for the owner (1.3.8) | Configuration level 4 (parts) | Date trigger: Step 17j, `b7108c43` (days to Expiration Date <= 30). Task (17i) and edit rights (17f) proven separately; Contract Owner as a fixed group (deviation, D1 c). Combined in the Acme build |
| 16 | After expiry: mark expired, notify owner, add edit rights (1.3.8) | Configuration level 4 (parts) | Date trigger: Step 17j (<= 0). Notification (15a) and edit rights (17f) proven separately; owner as a fixed recipient (deviation). Combined in the Acme build |
| 17 | Three Service Agreement views (1.3.10) | Configuration level 4 (two of three) | Step 17k, `c3fc8b59` (after 17k-fix: searchable properties): "Active grouped by customer" and "About to expire" shapes. Open: class condition (small D52 extension); "My Service Agreements" as "Created by = current user" (deviation, D1 c) |
| 18 | Word template; only CEO or CFO edit; notify on update (1.4.1) | Template manual by Harry; rest 0 | |
| 19 | Metadata card sections and tool tips (1.4.2, 1.4.3) | Proven live by spike (D63), not a bridge tool | Level for Harry to confirm; another agent owns it |
| 20 | Title format, unique Contract Number, defaults, Contract Owner limited to Contract Managers (1.3.4) | 4 (configuration; Harry confirmed 2026-11-22) | Step 17l live cycle passed 2026-11-22 (plan `56a13f0f`, after Step 17l-fix): auto-number Contract Number (increment 1) and placeholder title "Service Agreement - Subject - Customer" as the class name property; server kept `%PROPERTY_<id>%`; UpdateType 0; rolled back to baseline. Not verified: values on real objects. Defaults: Document Date by a Metadata Card rule (later step); Contract Owner default is a deviation (D1 c). Owner filter after the Contract Manager flag is added |
| 21 | Entry transition (supports 1.3.3) | Level 4 | Step 18c, `d625ee81` (FromState 0) |

Count (updated 2026-11-22 19:54 by Claude): level 4 or level 4 per link: 1, 3, 4, 5, 7, 8, 21 and Region in 2; configuration level 4: 9, 10, 11, 12, 13; configuration level 4 in parts: 15, 16, 17 (two of three views); offline build: 20; manual by Harry: 14 and the template in 18; not built: 6 (named ACLs), Role in 2, the rest of 18, 19 owned by another agent. Behaviour on objects (routing, enforcement, tasks, firing) is untested everywhere and waits for one combined D52 decision. Deviations from the people fields staying Employee lookups (D1 c): fixed groups or recipients for reviewers, signer, owner; "My" view by creator.

### Green-light criteria (from the 2026-11-18 list)

| # | Criterion | State now |
|---|---|---|
| 1 | Every requirement level 4 or "by hand" with Harry's agreement | Open: the 9 not-built rows above |
| 2 | One full cycle of the Acme blueprint on testVault, counts back to baseline | Rehearsal 1 (`9578a9da`, 2026-11-15) covered structure and workflow shells; not repeated with actions, permissions or triggers |
| 3 | Two clean repeats in a row | Not started |
| 4 | Demo prompts tuned to the current Master Prompt | Open |
| 5 | Demo fits the 15-minute single-use approval window, or planned re-approval | Open |
| 6 | Writes on for the run only; Admin online before connected commands | Standing |
| 7 | Recorded fallback run | Not started |
| 8 | Clean baseline | Largely done: latest discovery (2026-11-21 21:19) holds no `ZZ_SPIKE_` item; workflows 0, user groups 2 (built-in only); admin counts value lists 18, object types 7, classes 7 (discovery: value lists 11, object types 7, classes 7). Open: the admin property count is 96 against 95 after Step 15a3, cause not verified; decision D (rollback or a fresh vault) still open |

### Today's proven work (2026-11-21)

Groups-only security plan (`fb236413`) and fixed-group transition permission (`382b3f8c`): apply, readback, rollback, readback, discovery at baseline. Permission readback defect found and fixed (Step 17e-fix, two unrolling statements). Design review: `StateACL` is the "move into / move out of" permission; the edit lock needs the "Set permissions" action. `ZZ_SPIKE_Reviewers` (101) removed by hand by Harry.

### Distance to the demo

The 2026-11-18 estimate of 18 to 25 working days (Claude, not measured) covered every Acme requirement. Since then the structure, security, notification configuration, aliases, card and add-in configuration, and transition permission work landed. The remaining work is the 9 not-built rows plus the half-done rows, then green-light criteria 2 to 5 and 7. No new estimate is made here; it would be a guess.

Suggested order (by Harry's 2026-11-21 priorities): Step 17f "Set permissions" (edit lock); entry transition (Step 18b); EUR 50,000 routing; required fields at signing; parallel review; date trigger and expiry; views; automatic values; named ACLs; then the full Acme cycle and repeats.

## Property Calculator v2 scoping (Claude, 2026-11-22 08:30 -05:00), updated after the Copilot suggestion

Status: suggestion reviewed against the repo. Nothing here is a decision. Harry confirms levels and decisions.

Proven (live, testVault, read-only, 2026-11-21): the Domains entry, the read route (`GetConfiguration`, `GetSchema`, `GetStatus`), and `Validate` on one candidate (response `[]`). `GetConfiguration` is `{}`: the add-in has no configuration on testVault. The namespace `ConsultingPropertyCalculator` holds no values in types 3 to 9.

Step PC-W1 (PRD D65 as amended 2026-11-22, create-only spike): cycle complete, 2026-11-22. The first Apply was refused with `E_STALE_PLAN` because the add-in configuration had changed overnight from `{}` to 909 bytes of defaults (`Settings`, `Logging`); the guard was right. After the D65 amendment, the spike saved one rule (journal `propcalc-20261122-084054`), the add-in kept our class, target property and fixed expression, rewrote the hidden rule and property `Name`, dropped two default members and added `CustomGroup` (readback `different`). Rollback restored the before-image `bytes-equal`. The bridge rollback of class plan `44b4790c` removed the class and property; readback and discovery are at baseline.

| Copilot level | Repo status | Scope now |
|---|---|---|
| 1 Configuration surface | Root members known from the schema: `Classes`, `ValuelistOperations`, `BgOperations`, `Settings`, `Logging`, `Version`. There is no root node called "Advanced". Format: JSON text. | Done. Export of each node is Not verified. |
| 2 Read discovery (explain a rule in plain English) | Cannot be tested: the configuration is empty, so there is no rule to explain. | After PC-W1 creates one rule. Then a bridge read of our own rule only. |
| 3 Write discovery: create | PC-W1 builds one rule, `ZZ_SPIKE_PC`, on the bridge-created class `ZZ_SPIKE_Class_PcRule`. It writes a fixed value. It does not add two text properties. | Proven once (save, readback, rollback). Readback is not equal: the add-in rewrites hidden Names. |
| 3 Write discovery: modify, disable | Class rules have no on/off member. `Activated` exists only on other editors (state transitions, object updates). The script refuses a non-empty before-image. | Not scoped. Needs a D65 extension and a script change. |
| 3 Write discovery: delete | PC-W1 rollback restores `{}`. It does not delete one rule from a larger configuration. | Not scoped as a separate step. |
| 4 Internal storage | Nothing is stored now. By analogy with the SQL add-in (type 8, key `configuration`). The script records Named Value Storage hashes before and after. | Partly answered: the saved configuration is not in Named Value Storage types 3 to 9 of the add-in namespace. Location Not verified. |
| 5 Bridge read, understand, modify, create | Read: proven for the empty state. Others depend on PC-W1 and on a modify extension. The examples "5000 to 7500" and "Invoice Amount > 10000" need an expression test. EUR amounts compare as Integer or Floating, because the API has no Currency type. | After the demo, unless Harry decides otherwise. |

Copilot claims that the repo does not support (Not verified): the Dashboard, Queue, Background Operations and Logging tabs, "service starts cleanly after repair". They may come from Harry's Admin screenshots. They are not in a report.

Critical path: Property Calculator is a candidate route for ACME 1.3.4 (title format, lookup filter) and 1.3.8 (expiry transitions, e-mail). No candidate is verified. Workflows and the Metadata Card cover the demo scenario without it. Recommendation: keep it off the critical path. Harry decides.

Six-step order from the suggestion, with status:
1. Read all configuration: done (empty).
2. Locate the storage: open (not in the add-in namespace, types 3 to 9).
3. Create one test rule: done (PC-W1, then rolled back). Identify our rule by class and `arrayElementGuid`, not by `Name`.
4. Modify one test rule: not scoped.
5. Delete one test rule: not scoped (rollback to `{}` only).
6. Bridge reads and explains rules: open (needs step 3).

Harry decisions needed: (a) Property Calculator on or off the critical path. (b) Whether modify and delete get their own D65 extension. (c) The maturity level, after PC-W1 finishes.
