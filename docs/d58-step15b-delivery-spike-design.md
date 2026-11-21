# D58 Step 15b: notification delivery spike (design; PRD extension approved 2026-11-19; recipient: Harry's own account, exact name pending)

Status: design only. No code has been written and nothing has been run. This step needs a new PRD D52 extension, drafted below. Harry must approve that text and ask for it to be added to `docs/PRD.md` before any implementation starts.

## Goal

Prove Level 4 for **notification delivery**. When a test object enters `ZZ_SPIKE_Ready`, M-Files sends the configured notification to a member of the recipient group. Step 15a3 already proved notification configuration (plan `ba95832e`).

## Why the Step 15a extension does not cover this

The 15a extension allows one **empty** `ZZ_SPIKE_` group and no content. Delivery needs three more things:

1. A group **member**: an existing vault user whose login has an e-mail address.
2. A `ZZ_SPIKE_` **class** that uses the workflow.
3. One test **object**. The spike creates it, moves it from Draft to Ready, then destroys it. Creating and destroying objects is content, not structure. No PRD step covers it today.

## Reflection results (Interop.MFilesAPI.dll, checked 2026-11-19)

| Member | Use | Result |
|---|---|---|
| `IVaultObjectOperations.CreateNewObjectEx(ObjectType, PropertyValues, SourceObjectFiles, SFD, CheckIn, AccessControlList)` | Create the test object in Draft | Confirmed |
| `IVaultObjectPropertyOperations.SetWorkflowStateTransition(ObjVer, Workflow, StateTransition, VersionComment)` | Run `ZZ_SPIKE_Submit` (Draft to Ready). This is the event that sends the notification. | Confirmed |
| `IVaultObjectOperations.DestroyObject(ObjID, DestroyAllVersions, ObjectVersion)` | Rollback: destroy the test object and all its versions | Confirmed |
| `ILoginAccount.EmailAddress` | Read-only check that the recipient has an address. The value is never printed: the output says only present or absent. | Confirmed |
| Server e-mail (SMTP) settings | Whether the server can send at all | **No COM member found.** Harry checks this by hand in M-Files Admin. The bridge never reads or changes server settings. |
| `IVaultNotificationOperations.SendCustomNotification` | Not used. It would bypass the state action under test. | Confirmed present, excluded |

## Proposed cycle

1. **Pre-checks by Harry:** Admin is online; server notification and e-mail settings are enabled (checked in Admin, not changed); and the chosen recipient account exists and has a mailbox Harry can read.
2. **Structure (existing Level 4 paths):** the blueprint creates the workflow from 15a3, the group `ZZ_SPIKE_Notification_Recipients` with **one existing member** (link 3, Level 4), and the class `ZZ_SPIKE_Notify_Doc` (Document object type, forced workflow `ZZ_SPIKE_WF_Notification`). Run check, plan, approval, apply and readback.
3. **Content (new spike script `scripts/spikes/spike-d58-step15b-delivery.ps1`):** dry run by default. With its own typed `testVault` approval, the script:
   - creates one object, `ZZ_SPIKE_Delivery_<timestamp>`, of that class with zero files, in Draft;
   - runs `ZZ_SPIKE_Submit`;
   - records the object ID, its versions and the state reached in a journal under `local\`.
4. **Observation by Harry:** the message "Review is ready" arrives in the recipient's mailbox within a set wait (for example 10 minutes). Harry reports only yes or no and the time received; no message content or address goes into a report. This is the only possible check for delivery: the API has no member that confirms it.
5. **Rollback, in this order:**
   1. destroy the test object, all versions, journal-owned only;
   2. bridge rollback of the plan: class, then workflow, then group. The group rollback removes the membership; the user account itself is never touched.
   3. final discovery equals the baseline.

## Decisions for Harry

| # | Decision | Options |
|---|---|---|
| 1 | Recipient account | Changed by Harry 2026-11-19: (b), Harry's own account. Exact vault user name pending from Harry. Because it is a real person's account, the repository blueprint keeps the placeholder `{{EXISTING_VAULT_USER_1}}`; the live copy with the real name goes under `local\` (git-ignored). Earlier choice (a) withdrawn. (a) An existing test account with a mailbox Harry can read (recommended). (b) Harry's own account. Creating a new login (D55) adds a separate approval and a password step. |
| 2 | Who checks delivery | Harry, in the mailbox (the only option, see step 4). |
| 3 | Approve the PRD extension below | Approved as written by Harry, 2026-11-19 22:24. Added to PRD D52 the same day. |

## PRD D52 extension (approved by Harry and added to the PRD, 2026-11-19)

> Narrow extension approved by Harry, <date>: demo Step 15b may run offline implementation and a later human-run testVault cycle that proves notification delivery. Scope: the Step 15a workflow and notification; the ZZ_SPIKE_ recipient group with exactly one existing vault user as member, named in the blueprint (no login or user is created, changed or deleted); one ZZ_SPIKE_ class on the Document object type bound to that workflow; and one ZZ_SPIKE_ test object without files, created by a spike script with its own typed testVault approval, moved by the manual transition, and destroyed with all versions in rollback before the structure rollback. The spike script writes a journal and destroys only the object it created. Server notification and e-mail settings are checked by Harry in M-Files Admin and are never read or changed by the bridge. Delivery is confirmed by Harry from the recipient mailbox. No message content or e-mail address appears in a report. This extension changes no other phase gate.

## Stage A option: delivery test outside a workflow (Harry's question, 2026-11-19 23:10; approved by Harry and added to PRD D52, 2026-11-19 23:20)

Purpose: prove that the server can deliver an M-Files notification to Harry's account, with no workflow, group, class or object. It does not prove the workflow state action; the cycle above (Stage B) stays the proof for that.

Reflection (Interop.MFilesAPI.dll, 2026-11-19, Confirmed): `IVaultNotificationOperations.SendCustomNotification(UserOrUserGroupIDs UserOrUserGroupIDs, Boolean IncludeSubstituteUsers, Strings ExternalRecipients, Boolean SendWithServerEmailIdentity, String Subject, String Body)`.

Proposed call: one recipient, Harry's vault user (type user account, resolved by name); `IncludeSubstituteUsers` false; `ExternalRecipients` empty (no address passed or printed); subject "ZZ_SPIKE delivery test"; fixed one-line body. Dry run by default; send only after a typed `testVault` confirmation. No vault write, so no journal entry and no rollback. Harry reports only yes or no and the time received.

PRD D52 extension (approved as written by Harry, "Approve Stage A", 2026-11-19; added to the PRD):

> Narrow extension approved by Harry, 2026-11-19: demo Step 15b Stage A may run offline implementation and a later human-run call on testVault of IVaultNotificationOperations.SendCustomNotification to one existing vault user named at run time (not in the repository), with no substitute users, no external recipients and fixed ZZ_SPIKE_ subject and body. Dry run is the default; the send needs a typed testVault confirmation. No vault structure, content, user, login or server setting is created, changed or deleted. Delivery is confirmed by Harry from the mailbox; no message content or e-mail address appears in a report. This extension changes no other phase gate.

Note on a direct user recipient in Stage B (Harry, 2026-11-19 23:08): the workflow does not exist now because Step 15a3 was rolled back; the Stage B plan creates it again. The notification writer already supports a user recipient (`MFUserOrUserGroupTypeUserAccount`), but the Step 15 apply guard (`scripts\bridge-apply.ps1` line 131) accepts only the single ZZ_SPIKE_ group, and the approved extension names the group. A direct user recipient would need a code change and a changed extension.
