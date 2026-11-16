# Acme bridge feature design

Design only. This document does not approve scope, implement a bridge feature, or authorize a vault operation. The Acme requirement source is [ACME-REQUIREMENTS.md](./ACME-REQUIREMENTS.md), not `docs/PRD.md`.

## Status and evidence rules

For every extension capability below:

- **Planned** means a proposal in this document only.
- **Applied** means written to a vault.
- **Verified in the live vault** means checked in `testVault`; the applied result and rollback evidence are stated separately.
- An API member found by offline reflection proves only that the member exists in the loaded interop library. It does not prove that the target M-Files build accepts the operation, that the bridge implements it, or that rollback is safe.
- The implicit-class-properties capability has Level 2 offline planning evidence only; it has not been applied or verified in a live vault. The other extension capabilities remain at Level 0 unless stated otherwise below.
- Security design sections distinguish **Target architecture** from **Current implementation status**. A target statement is not evidence that a capability is approved, buildable, or implemented.

### Extension maturity levels

These levels describe evidence for bridge-extension capabilities. They are separate from the AI capability levels in [PRD.md section 2.4](./PRD.md#L67).

| Level | Evidence required |
|---|---|
| 0 | Discovered only (documentation or reflection). |
| 1 | The blueprint can express it and `bridge_check` validates it, with offline tests passing. |
| 2 | The plan builder validates and reports it, with offline tests passing. Every Level 2 status includes the note `offline fixtures only; live plan unverified`. |
| 3 | Applied once on `testVault` in a disposable `ZZ_SPIKE_` run approved by Harry. |
| 4 | Readback and rollback proven on `testVault`, with the M-Files version recorded. |

Harry supplied additional historical evidence for the existing structure/workflow shell: on M-Files 26.10 in `testVault`, plan `9578a9da-e934-4575-b2eb-4ce40dbe1122` had a 56/56 readback before rollback; a later rollback approval was created and rollback completed. Harry reports counts returned to the pre-apply baseline. The earlier rollback-attempt report remains unchanged; it records an initial refusal and no writes. The reason given in that earlier entry differs from Harry's current description of the first attempt as an expired approval. This documentation-only revision did not independently verify either attempt, the later completion, or the vault's current status. Level 4 is recorded for the historical apply/readback/rollback cycle of object types, properties, classes, workflow shells, states, and transitions based on the supplied history, not on a command run now. Harry reports count tuples as 18/7/95/7/0 before, 22/10/114/12/2 during, and 18/7/95/7/0 after; metadata versions were 411, 457, and 487. Metadata version only rises and is not compared. The tuple labels in the supplied description and earlier report are not consistent, so this document preserves the tuple without assigning a new count order.

The approved Acme blueprint is unchanged and remains a compatibility constraint: all new blueprint fields must be optional, and the existing [acme-demo-1.0.json](../blueprints/demo-acme/acme-demo-1.0.json) must check and plan exactly as before. No schema, code, PRD, or checklist change was made here. No bridge command, vault connection, apply, or rollback was run in this revision.

The AI may author blueprint sections only. Privileged API writes remain inside the guarded bridge apply path after human approval; the AI does not call operations such as `CreateUser` directly. Group and permission changes require their own higher-risk approval wording, separate from ordinary metadata changes.

The local interop reflection was performed offline against `IngestionPropertiesMfiles\Interop.MFilesAPI.dll`. The assembly identity returned by reflection was `Interop.MFilesAPI, Version=7.0.0.0`. The repository records M-Files 26.10.16562.7 in [PRD.md, fact F22](./PRD.md#L200); this task did not connect to a vault or independently check the live server version.

## Offline reflection results

The probe script is [reflect-acme-capabilities.ps1](../scripts/spikes/reflect-acme-capabilities.ps1). It loaded `IngestionPropertiesMfiles\Interop.MFilesAPI.dll` only; it instantiated no COM object and made no server or vault connection. Assembly identity: `Interop.MFilesAPI, Version=7.0.0.0, Culture=neutral, PublicKeyToken=f1b4733f444f7ad0`. Every result below is reflection evidence only; **signature confirmed; runtime behaviour not verified**.

| Area | Exact reflection result | Evidence boundary |
|---|---|---|
| Object-class associations | `PROPERTY MFilesAPI.AssociatedPropertyDefs MFilesAPI.IObjectClassAdmin.AssociatedPropertyDefs {get;set}`; `METHOD MFilesAPI.ObjectClassesAdmin MFilesAPI.IVaultClassOperations.GetObjectClassesAdmin(in System.Int32)`; `METHOD MFilesAPI.ObjectClass MFilesAPI.IVaultClassOperations.GetObjectClass(in System.Int32)`; `METHOD System.Void MFilesAPI.IVaultClassOperations.UpdateObjectClassAdmin(in MFilesAPI.ObjectClassAdmin)`; `METHOD System.Int32 MFilesAPI.IVaultClassOperations.GetObjectClassIDByAlias(in System.String)`; `METHOD System.Void MFilesAPI.IAssociatedPropertyDefs.Add(in System.Int32, in MFilesAPI.AssociatedPropertyDef)`; `PROPERTY System.Int32 MFilesAPI.IAssociatedPropertyDef.PropertyDef {get;set}`; `PROPERTY System.Boolean MFilesAPI.IAssociatedPropertyDef.Required {get;set}`. | Signature confirmed; runtime behaviour not verified. In particular, updating a generated implicit class and preserving its associations remain unverified. |
| Entry transitions | `PROPERTY System.Int32 MFilesAPI.IStateTransition.FromState {get;set}`; `PROPERTY System.Int32 MFilesAPI.IStateTransition.ToState {get;set}`; `PROPERTY System.String MFilesAPI.IStateTransition.Name {get;set}`; `PROPERTY MFilesAPI.MFAutoStateTransitionMode MFilesAPI.IStateTransition.TriggerMode {get;set}`; `METHOD System.Void MFilesAPI.IStateTransitions.Add(in System.Int32, in MFilesAPI.StateTransition)`; `METHOD System.Void MFilesAPI.IStateTransitions.Remove(in System.Int32)`; `PROPERTY MFilesAPI.StateTransitions MFilesAPI.IWorkflowAdmin.StateTransitions {get;set}`; `METHOD MFilesAPI.WorkflowAdmin MFilesAPI.IVaultWorkflowOperations.GetWorkflowAdmin(in System.Int32)`; `METHOD MFilesAPI.WorkflowAdmin MFilesAPI.IVaultWorkflowOperations.UpdateWorkflowAdmin(in MFilesAPI.WorkflowAdmin)`. | Signature confirmed; runtime behaviour not verified. `discovering.md` records an entry marker with state ID 0; that historical value is not a live setter test. The entry-transition apply guard stays closed pending Harry's separately approved live spike. |
| Groups and membership | `PROPERTY System.String MFilesAPI.IUserGroup.Name {get;set}`; `PROPERTY MFilesAPI.IDs MFilesAPI.IUserGroup.Members {get;set}`; `METHOD System.Void MFilesAPI.IUserGroup.AddMember(in System.Int32)`; `METHOD System.Void MFilesAPI.IUserGroup.RemoveMember(in System.Int32)`; `PROPERTY MFilesAPI.UserGroup MFilesAPI.IUserGroupAdmin.UserGroup {get;set}`; `METHOD MFilesAPI.KeyNamePairs MFilesAPI.IVaultUserGroupOperations.GetUserGroupList()`; `METHOD MFilesAPI.UserGroupAdmin MFilesAPI.IVaultUserGroupOperations.GetUserGroupAdmin(in System.Int32)`; `METHOD MFilesAPI.UserGroupAdmin MFilesAPI.IVaultUserGroupOperations.AddUserGroupAdmin(in MFilesAPI.UserGroupAdmin)`; `METHOD System.Void MFilesAPI.IVaultUserGroupOperations.UpdateUserGroupAdmin(in MFilesAPI.UserGroupAdmin)`; `METHOD System.Void MFilesAPI.IVaultUserGroupOperations.RemoveUserGroupAdmin(in System.Int32)`; `METHOD System.Void MFilesAPI.IVaultUserOperationsEx.AddMemberToUserGroup(in System.Int32, in System.Int32)`; `METHOD System.Void MFilesAPI.IVaultUserOperationsEx.RemoveMemberFromUserGroup(in System.Int32, in System.Int32)`. | Signature confirmed; runtime behaviour not verified. Persistence, parameter meaning/order, and safe removal behavior were not tested. |
| Resolve a member name | `METHOD MFilesAPI.KeyNamePairs MFilesAPI.IVaultUserOperations.GetUserList()`; `PROPERTY System.Int32 MFilesAPI.IKeyNamePairs.Count {get}`; `PROPERTY MFilesAPI.KeyNamePair MFilesAPI.IKeyNamePairs.Item[System.Int32] {get}`; `METHOD MFilesAPI.KeyNamePair MFilesAPI.IKeyNamePairs.get_Item(in System.Int32)`; `PROPERTY System.Int32 MFilesAPI.IKeyNamePair.Key {get}`; `PROPERTY System.String MFilesAPI.IKeyNamePair.Name {get}`; `METHOD MFilesAPI.UserAccounts MFilesAPI.IVaultUserOperationsEx.SearchForUserAccount(in System.String)`. `IVaultUserOperations.GetUserIDByName` and `IVaultUserOperationsEx.GetUserIDByName` are absent. | Signature confirmed; runtime behaviour not verified. Canonical display-name semantics, exact matching, ambiguity handling, and disabled/deleted-user inclusion remain unverified. |
| Conditions and permissions | `PROPERTY MFilesAPI.StateConditions MFilesAPI.IStateAdmin.Preconditions {get;set}`; `StateConditions.PropertyConditionsDefinition` is absent; `PROPERTY MFilesAPI.SearchConditions MFilesAPI.IStateTransition.TriggerCriteria {get;set}`; `PROPERTY MFilesAPI.AccessControlList MFilesAPI.IStateTransition.AccessControlList {get;set}`; `PROPERTY System.Boolean MFilesAPI.IAccessControlEntry.IsGroup {get;set}`; `PROPERTY System.Int32 MFilesAPI.IAccessControlEntry.UserOrGroupID {get;set}`; `PROPERTY MFilesAPI.MFPermission MFilesAPI.IAccessControlEntry.ReadPermission {get;set}`; `PROPERTY MFilesAPI.MFPermission MFilesAPI.IAccessControlEntry.EditPermission {get;set}`; `PROPERTY MFilesAPI.MFPermission MFilesAPI.IAccessControlEntry.ChangePermissionsPermission {get;set}`. | Present signatures confirmed; runtime behaviour not verified. The absent candidate is a reflection finding outside the three capabilities in this build block; no alternate API surface was inferred. The behavior of conditions and permissions on a manual transition remains unverified. |
| Other workflow actions and triggers | `PROPERTY System.Boolean MFilesAPI.IStateAdmin.ActionAssignToUser {get;set}`; `PROPERTY System.Boolean MFilesAPI.IStateAdmin.ActionCreateSeparateAssignment {get;set}`; `PROPERTY System.Boolean MFilesAPI.IStateAdmin.ActionSendNotification {get;set}`; `PROPERTY MFilesAPI.ActionSendNotification MFilesAPI.IStateAdmin.ActionSendNotificationDefinition {get;set}`; `PROPERTY System.Boolean MFilesAPI.IStateAdmin.ActionConvertToPDF {get;set}`; `PROPERTY System.Boolean MFilesAPI.IStateAdmin.CheckInOutPermissions {get;set}`; `PROPERTY System.Int32 MFilesAPI.IStateTransition.TriggerInDays {get;set}`; `PROPERTY MFilesAPI.ActionDefinitions MFilesAPI.IStateAdmin.ActionDefinitions {get;set}`; `PROPERTY MFilesAPI.ActionSetProperties MFilesAPI.IStateAdmin.ActionSetPropertiesDefinition {get;set}`; `PROPERTY System.Boolean MFilesAPI.IStateAdmin.ActionDelete {get;set}`. | Signature confirmed; runtime behaviour not verified. |
| Icon read | `METHOD System.Byte[] MFilesAPI.IValueListItem.GetIconAsPNG(in System.Int32, in System.Int32)`; `METHOD System.Byte[] MFilesAPI.IValueListItem.get_Icon()`; `PROPERTY System.Byte[] MFilesAPI.IValueListItem.Icon {get;set}`. `METHOD System.Byte[] MFilesAPI.IVaultValueListItemOperations.GetIconAsPNG(in System.Int32, in System.Int32)` is absent. | Signature confirmed; runtime behaviour not verified. **State icons are outside this build block.** |
| Icon assignment | `METHOD System.Void MFilesAPI.IValueListItem.set_Icon(in System.Byte[])`; no setter was found on the other probed interfaces. | Signature confirmed; runtime behaviour not verified. Icon assignment, persistence, and rollback require a separately approved spike. |
| Workflow-state/value-list-item relationship | None found. `PROPERTY System.Int32 MFilesAPI.IStateAdmin.ID {get;set}` and `PROPERTY System.String MFilesAPI.IStateAdmin.Name {get;set}`; `PROPERTY System.Int32 MFilesAPI.IState.ID {get}`; `PROPERTY System.String MFilesAPI.IState.Name {get;set}`; `METHOD MFilesAPI.Lookup MFilesAPI.IState.GetAsLookup()`; `METHOD MFilesAPI.TypedValue MFilesAPI.IState.GetAsTypedValue()`; `PROPERTY System.Int32 MFilesAPI.IValueListItem.ValueListID {get;set}`; `PROPERTY System.String MFilesAPI.IValueListItem.Name {get;set}`; `PROPERTY System.Int32 MFilesAPI.IValueListItem.ParentID {get;set}`; `PROPERTY System.Int32 MFilesAPI.IValueListItem.OwnerID {get;set}`. `METHOD MFilesAPI.ValueListItems MFilesAPI.IVaultWorkflowOperations.GetWorkflowsAsValueListItems(in System.Boolean)` and `METHOD MFilesAPI.States MFilesAPI.IVaultWorkflowOperations.GetWorkflowStates(in System.Int32, in MFilesAPI.TypedValue)` are present, but neither signature relates a workflow state to a value-list item. | Signature confirmed; runtime behaviour not verified. The exact state-to-item lookup used by the historical observation remains unverified. |
| D55 extension authentication | `METHOD MFilesAPI.ExtensionAuthenticationTargets MFilesAPI.IVaultExtensionAuthenticationOperations.GetExtensionAuthenticationTargets()`; `METHOD System.Void MFilesAPI.IVaultExtensionAuthenticationOperations.LogInWithExtensionAuthentication(in System.String, in MFilesAPI.ExtensionAuthenticationResponse)`; `METHOD System.Void MFilesAPI.IVaultExtensionAuthenticationOperations.LogOutWithExtensionAuthentication(in System.String)`; `METHOD System.Void MFilesAPI.IVaultExtensionAuthenticationOperations.LogInAsDifferentUserForExtensionAuthentication(in System.String)`; `METHOD MFilesAPI.ExtensionAuthenticationStatuses MFilesAPI.IVaultExtensionAuthenticationOperations.GetExtensionAuthenticationStatus()`; `METHOD System.Void MFilesAPI.IVaultExtensionAuthenticationOperations.StoreExtensionAuthenticationSpecialCredentials(in MFilesAPI.MFExtensionAuthenticationSpecialUserType, in System.String, in MFilesAPI.ExtensionAuthenticationResponse)`; `METHOD System.Void MFilesAPI.IVaultExtensionAuthenticationOperations.RemoveExtensionAuthenticationSpecialCredentials(in MFilesAPI.MFExtensionAuthenticationSpecialUserType, in System.String)`. | Signature confirmed; runtime behaviour not verified. |

### Server-level login account operations (record only)

| Member | Exact reflected signature | Evidence |
|---|---|---|
| Add login | `METHOD System.Void MFilesAPI.IServerLoginAccountOperations.AddLoginAccount(in MFilesAPI.LoginAccount, in System.String)` | Signature confirmed; runtime behaviour not verified. |
| Get login | `METHOD MFilesAPI.LoginAccount MFilesAPI.IServerLoginAccountOperations.GetLoginAccount(in System.String)` | Signature confirmed; runtime behaviour not verified. |
| List logins | `METHOD MFilesAPI.LoginAccounts MFilesAPI.IServerLoginAccountOperations.GetLoginAccounts()` | Signature confirmed; runtime behaviour not verified. |
| Remove login | `METHOD System.Void MFilesAPI.IServerLoginAccountOperations.RemoveLoginAccount(in System.String)` | Signature confirmed; runtime behaviour not verified. |
| Modify login | `METHOD System.Void MFilesAPI.IServerLoginAccountOperations.ModifyLoginAccount(in MFilesAPI.LoginAccount)` | Signature confirmed; runtime behaviour not verified. |
| Update password | `METHOD System.Void MFilesAPI.IServerLoginAccountOperations.UpdateLoginPassword(in System.String, in System.String)` | Signature confirmed; runtime behaviour not verified. |
| Get password hash | `METHOD System.String MFilesAPI.IServerLoginAccountOperations.GetPasswordHash(in System.String)` | Signature confirmed; runtime behaviour not verified. |
| Set password hash | `METHOD System.Void MFilesAPI.IServerLoginAccountOperations.SetPasswordHash(in System.String, in System.String)` | Signature confirmed; runtime behaviour not verified. |

`IVaultLoginAccountOperations` was also probed and exposes the same eight signatures with its own interface name. No account or credential operation was called. These signatures do not establish which route the target server requires or what the parameters do; a separately approved spike would need to prove the route, lookup/create behavior, persistence, readback, and safe rollback.

### Vault-level user account operations (record only)

| Member | Exact reflected signature | Evidence |
|---|---|---|
| Add user | `METHOD MFilesAPI.UserAccount MFilesAPI.IVaultUserOperations.AddUserAccount(in MFilesAPI.UserAccount)` | Signature confirmed; runtime behaviour not verified. |
| Add or undelete user | `METHOD MFilesAPI.UserAccount MFilesAPI.IVaultUserOperations.AddOrUndeleteUserAccount(in MFilesAPI.UserAccount)` | Signature confirmed; runtime behaviour not verified. |
| List users | `METHOD MFilesAPI.UserAccounts MFilesAPI.IVaultUserOperations.GetUserAccounts()` | Signature confirmed; runtime behaviour not verified. |
| Get user | `METHOD MFilesAPI.UserAccount MFilesAPI.IVaultUserOperations.GetUserAccount(in System.Int32)` | Signature confirmed; runtime behaviour not verified. |
| Get a user's login account | `METHOD MFilesAPI.LoginAccount MFilesAPI.IVaultUserOperations.GetLoginAccountOfUser(in System.Int32)` | Signature confirmed; runtime behaviour not verified. |
| Remove user | `METHOD System.Void MFilesAPI.IVaultUserOperations.RemoveUserAccount(in System.Int32)` | Signature confirmed; runtime behaviour not verified. |
| Enumerate name/key pairs | `METHOD MFilesAPI.KeyNamePairs MFilesAPI.IVaultUserOperations.GetUserList()`; `PROPERTY System.Int32 MFilesAPI.IKeyNamePairs.Count {get}`; `PROPERTY MFilesAPI.KeyNamePair MFilesAPI.IKeyNamePairs.Item[System.Int32] {get}`; `METHOD MFilesAPI.KeyNamePair MFilesAPI.IKeyNamePairs.get_Item(in System.Int32)`; `PROPERTY System.Int32 MFilesAPI.IKeyNamePair.Key {get}`; `PROPERTY System.String MFilesAPI.IKeyNamePair.Name {get}` | Signature confirmed; runtime behaviour not verified. |
| Search user account | `METHOD MFilesAPI.UserAccounts MFilesAPI.IVaultUserOperationsEx.SearchForUserAccount(in System.String)` | Signature confirmed; runtime behaviour not verified. |
| Account fields | `PROPERTY System.String MFilesAPI.IUserAccount.LoginName {get;set}`; `PROPERTY MFilesAPI.MFLoginAccountType MFilesAPI.ILoginAccount.AccountType {get;set}` | Signature confirmed; runtime behaviour not verified. |
| Direct name-to-ID lookup candidates | `IVaultUserOperations.GetUserIDByName` and `IVaultUserOperationsEx.GetUserIDByName` are absent. | Absence confirmed by reflection; no alternate behavior inferred. |

The presence of vault-level user operations does not establish that they avoid server-level identity setup. Whether `AddUserAccount` requires or maps a server login, along with name-resolution semantics, persistence, readback, and rollback, requires a separately approved spike.

| Enum | Reflected member names and numeric values | Evidence |
|---|---|---|
| `MFAuthType` | `MFAuthTypeUnknown=0`; `MFAuthTypeLoggedOnWindowsUser=1`; `MFAuthTypeSpecificWindowsUser=2`; `MFAuthTypeSpecificMFilesUser=3` | Signature confirmed; runtime behaviour not verified. |
| `MFLoginAccountType` | `MFLoginAccountTypeMFiles=1`; `MFLoginAccountTypeWindows=2` | Signature confirmed; runtime behaviour not verified. |
| `MFAutoStateTransitionMode` | `MFASTModeNone=0`; `MFASTModeRelativeTime=1`; `MFASTModeAssignmentCompleteOne=2`; `MFASTModeAssignmentCompleteAll=3`; `MFASTModeCriteriaFulfilled=4`; `MFASTModeAllowedByScript=5`; `MFASTMModeAssignmentComplete=6`; `MFASTModeAssignmentComplete=6`; `MFASTModeAssignmentRejected=7` | Signature confirmed; runtime behaviour not verified. |
| `MFConditionType` | `MFConditionTypeEqual=1`; `MFConditionTypeNotEqual=2`; `MFConditionTypeGreaterThan=3`; `MFConditionTypeLessThan=4`; `MFConditionTypeGreaterThanOrEqual=5`; `MFConditionTypeLessThanOrEqual=6`; `MFConditionTypeContains=7`; `MFConditionTypeDoesNotContain=8`; `MFConditionTypeStartsWith=9`; `MFConditionTypeDoesNotStartWith=10`; `MFConditionTypeMatchesWildcardPattern=11`; `MFConditionTypeDoesNotMatchWildcardPattern=12`; `MFConditionTypeIsMissing=13`; `MFConditionTypeIsNotMissing=14`; `MFConditionTypeStartsWithAtWordBoundary=15`; `MFConditionTypeContainsAnyBitwise=16`; `MFConditionTypeDoesNotContainAnyBitwise=17` | Signature confirmed; runtime behaviour not verified. |
| `MFDataType` | `MFDatatypeUninitialized=0`; `MFDatatypeText=1`; `MFDatatypeInteger=2`; `MFDatatypeFloating=3`; `MFDatatypeDate=5`; `MFDatatypeTime=6`; `MFDatatypeTimestamp=7`; `MFDatatypeBoolean=8`; `MFDatatypeLookup=9`; `MFDatatypeMultiSelectLookup=10`; `MFDatatypeInteger64=11`; `MFDatatypeFILETIME=12`; `MFDatatypeMultiLineText=13`; `MFDatatypeACL=14` | Signature confirmed; runtime behaviour not verified. |
| `MFObjectAccess` | `MFObjectAccessNone=0`; `MFObjectAccessRead=1`; `MFObjectAccessEdit=2`; `MFObjectAccessChangePermissions=4`; `MFObjectAccessDelete=8`; `MFObjectAccessAttachObjects=16` | Signature confirmed; runtime behaviour not verified. |
| `MFUserOrUserGroupType` | `MFUserOrUserGroupTypeUnknown=0`; `MFUserOrUserGroupTypeUserAccount=1`; `MFUserOrUserGroupTypeUserGroup=2`; `MFUserOrUserGroupTypePseudoUser=3`; `MFUserOrUserGroupTypePropertyBasedPseudoUser=4` | Signature confirmed; runtime behaviour not verified. |
| `MFPermission` | `MFPermissionDeny=0`; `MFPermissionAllow=1`; `MFPermissionNotSet=2` | Signature confirmed; runtime behaviour not verified. |
| `MFLicenseType` | `MFLicenseTypeNone=0`; `MFLicenseTypeNamedUserLicense=1`; `MFLicenseTypeConcurrentUserLicense=2`; `MFLicenseTypeReadOnlyLicense=3` | Signature confirmed; runtime behaviour not verified. |
| `MFLoginServerRole` | `MFLoginServerRoleNone=0`; `MFLoginServerRoleSystemAdministrator=1`; `MFLoginServerRoleVaultCreator=2`; `MFLoginServerRoleBackupOperator=4`; `MFLoginServerRoleLogIn=8` | Signature confirmed; runtime behaviour not verified. |
| `MFUserAccountVaultRole` | `MFUserAccountVaultRoleNone=0`; `MFUserAccountVaultRoleFullControl=1`; `MFUserAccountVaultRoleLogIn=2`; `MFUserAccountVaultRoleCreateObjects=4`; `MFUserAccountVaultRoleSeeAllObjects=8`; `MFUserAccountVaultRoleUndeleteObjects=16`; `MFUserAccountVaultRoleDestroyObjects=32`; `MFUserAccountVaultRoleForceUndoCheckout=64`; `MFUserAccountVaultRoleChangeObjectSecurity=128`; `MFUserAccountVaultRoleChangeMetadataStructure=256`; `MFUserAccountVaultRoleManageUserAccounts=512`; `MFUserAccountVaultRoleInternalUser=1024`; `MFUserAccountVaultRoleManageTraditionalFolders=2048`; `MFUserAccountVaultRoleDefineTemplates=4096`; `MFUserAccountVaultRoleManageCommonViews=8192`; `MFUserAccountVaultRoleManageWorkflows=16384`; `MFUserAccountVaultRoleCannotManagePrivateViews=32768`; `MFUserAccountVaultRoleDefaultRoles=3078` | Signature confirmed; runtime behaviour not verified. |
| `MFExtensionAuthenticationSpecialUserType` | `MFExtensionAuthenticationSpecialUserTypeNone=0`; `MFExtensionAuthenticationSpecialUserTypeCommon=1`; `MFExtensionAuthenticationSpecialUserTypeIndexer=2`; `MFExtensionAuthenticationSpecialUserTypePermissions=3` | Signature confirmed; runtime behaviour not verified. |

This reconciles earlier discovery notes: [discovering.md section 9.2](./reference/discovering.md#L585) and [section 10](./reference/discovering.md#L709) are correct that state/workflow state interfaces have no icon field. Later [section 39](./reference/discovering.md#L3473) records that workflow states are also represented by items in the built-in States value list and that those items carry readable icon bytes. The local reflection confirms the `IValueListItem.Icon` byte-array getter/setter exists; the historical reference-vault observation does not verify applying or rolling back an icon in `testVault`.

## Existing bridge boundaries

- The current schema requires transition `from` to be a non-empty string and returns `E_SCHEMA` for `null`; see [BLUEPRINT.md](./BLUEPRINT.md#L29) and the [schema transition definition](../schema/blueprint-1.0.schema.json#L134).
- A newly created object type gets an implicit class and property. The bridge records a created implicit class as journal kind `implicitClass` with `rollback: false`; it is removed with its parent object type, not independently. Existing [BLUEPRINT.md](./BLUEPRINT.md#L127) describes this lifecycle.
- Existing workflow apply creates named states and manual transitions. It maps both transition endpoints to state IDs, creates the transition, then records journal kind `transition` with `fromRef`, `toRef`, and resolved IDs. A state is journaled as `state`. See [bridge-apply.ps1](../scripts/bridge-apply.ps1#L606) and [its journal writer](../scripts/bridge-apply.ps1#L1108).
- The current rollback removes a bridge-created workflow and verifies its children are gone, with per-child removal as a fallback. It does not provide generic mutation rollback for an existing object's ACL or associations.
- Master Prompt A11 calls the five extension capabilities below unsupported by the demo bridge today: [Master_Prompt_v3.4.md](./Master_Prompt_v3.4.md#L203). WP2 adds Level 2 offline planning evidence for implicit-class properties only; this does not make it live-supported.
- M-Files documentation is explicit that transition Trigger settings start **automatic** transitions and that user permissions are ignored for those server-driven transitions. Manual transition permissions are a separate feature. Sources are listed under [M-Files documentation checked](#m-files-documentation-checked).
- [PRD fact F5](./PRD.md#L168) records solid lines as manual transitions and dashed lines as automatic, as observed in Admin. Line style follows trigger mode; the bridge does not set it as a separate property. Automatic triggers ignore user permissions and are not an authorization control.

## End-state and current state

**Position statement:** The end state is not manual administration. The end state is approval-driven administration. The bridge performs the changes, but only after an explicit human approval step. No post-approval M-Files Admin configuration should be required. This position applies only to capabilities at Level 4, tested on the stated M-Files version. The target architecture is blueprint, check, plan, human approval, apply, readback, and separately approved rollback; if the API or target version cannot enforce a requested capability, the plan must say `not verified` or `not supported by the current bridge` and refuse that capability rather than falling back to Admin work. The historical object types, properties, classes, workflow shells, states, and transitions are recorded at Level 4 on M-Files 26.10 / `testVault` based on the historical readback and Harry's rollback-completion report; Harry reports those items were rolled back, but the current vault state was not rechecked here. Implicit-class properties are Level 2 based on offline fixtures and mocks only; their live plan and behavior remain unverified. Entry transition, groups and memberships, numeric conditions and transition permissions, and state icons remain Level 0 and are not bridge-supported.

## User provisioning, security operations, and approval model

### User and login provisioning status

**Target architecture:** AI proposes business intent in the blueprint; the bridge resolves identities, plans approved changes, applies them, reads them back, and supports rollback. For the demo, server-level login-account and vault-user provisioning is limited to the server hosting `testVault`; groups and memberships are vault-level changes. Harry approves or declines in the console. After approval, the bridge performs the approved changes without requiring manual M-Files Admin configuration.

**Current implementation status:** User and login provisioning is **Level 0; Design only; Not implemented; Design approval pending (Harry)**. It is not a PRD conflict. [PRD.md section 10, "Safety and operating rules", item 8, "Logins"](./PRD.md#L649) allows login-account and vault-user creation only under D55: the demo track, the server hosting `testVault`, by plan and Harry's console approval, never unattended. Existing logins may be reused but never enabled, changed, or deleted by the bridge. No target-architecture statement here means the design is approved, the capability is buildable, or any account operation has been run.

### D55 scope and conditions

**Target architecture:** D55 permits creation of login accounts and vault users only on the server hosting `testVault` for the demo track. User groups and memberships are vault-level changes on the standard blueprint, plan, approval, apply, readback, and rollback pipeline. Authentication configuration, password policy, identity-provider settings, vault creation, and every other server or vault are excluded.

**Current implementation status:** every D55 condition below is a design constraint; it is not evidence that the bridge implements the behavior. Design approval is pending Harry.

| D55 condition | Required design constraint | Current status |
|---|---|---|
| (a) | The plan first checks whether each login and vault user exists, reuses existing records, and marks every item `REUSE` or `CREATE`. | Not implemented; lookup semantics unverified. |
| (b) | Nothing is created without Harry's console approval through `bridge-approve.ps1` with the vault name typed. A plan display or chat reply is never approval. | Not implemented for security changes; generic approval controls were inspected, not run. |
| (c) | Security changes use a separate plan from metadata/workflow changes. Its `SECURITY CHANGES` approval wording names the counts. | Not implemented. |
| (d) | No password, key, or token enters a blueprint, plan, journal, log, report, or repository. Design and approve the credential method before any live spike. | Credential method unverified; no credential used or stored. |
| (e) | Reflect every API member against `Interop.MFilesAPI.dll` before using it. | Offline reflection evidence is recorded above; no operation was called. |
| (f) | Roll back only logins, vault users, and memberships created by the bridge, based on journal evidence. Never enable, change, or delete an existing login. | Rollback not implemented or live-tested. |
| (g) | Before the first live spike, Harry confirms the server is not shared with other work the new logins could affect and that license seats are available. | Both checks remain unanswered; no live spike is authorized here. |
| (h) | Keep the capability design-only until Harry approves its design. Present it as bridge-supported only after apply, readback, and rollback are proven on the tested M-Files version. | Design approval pending Harry; Level 0; not implemented. |

### Acme users and conditional membership behavior

**Target architecture:** The eight people in [ACME-REQUIREMENTS.md section 1.2, Table 1](./ACME-REQUIREMENTS.md#L17) are part of the solution model; the requirements specify their names, roles, and rules but do not say how their logins are provisioned. A plan checks whether each required login and vault user exists, reuses existing identities, marks each item `REUSE` or `CREATE`, and discloses every proposed creation in `SECURITY CHANGES`. The bridge never assumes an identity exists and never silently falls back to manual creation.

**Current implementation status:** No identity lookup or provisioning path is implemented; design approval is pending Harry. Before approval, do not run a spike or provisioning operation. After approval, the plan must check each login and vault user and distinguish reuse from creation. Exact and ambiguous-name resolution behavior remains a design item; unresolved or ambiguous identities must not be silently skipped or partially applied.

**Target behavior under D55:** a missing login or vault user becomes a `CREATE` item in the separate `SECURITY CHANGES` plan, subject to Harry's design approval and the plan's separate console approval before apply. D55 does not authorize identity operations outside the demo track or on another server/vault.

### Offline API reflection for identity operations

Reflection loaded `IngestionPropertiesMfiles\Interop.MFilesAPI.dll` with `Assembly.LoadFrom`; no COM object was instantiated and no vault or server connection was made. Assembly identity: `Interop.MFilesAPI, Version=7.0.0.0`.

**Target architecture:** use only reflected and subsequently verified API operations; keep all lookup by business name in the blueprint. Never put API identifiers in the blueprint.

**Current implementation status:** the following are reflection findings, not proof of target-version behavior, write semantics, or bridge support. User and login provisioning remains Level 0, design only, not implemented, and design approval is pending Harry.

| Operation | Reflected API members | What remains unverified |
|---|---|---|
| Create a server login | `IServerLoginAccountOperations.AddLoginAccount(LoginAccount, String)`; `IVaultLoginAccountOperations.AddLoginAccount(LoginAccount, String)` | Which interface is the correct server-level route, the meaning of the `String` parameter, required fields, target behavior, and whether the operation creates the intended login. D55 permits use only after design approval and under its limits. |
| Find an existing login | `IServerLoginAccountOperations.GetLoginAccount(String)` and `GetLoginAccounts()`; `IVaultLoginAccountOperations` exposes the same members. | Lookup key semantics, exact matching, ambiguity handling, and which route sees the relevant server accounts. |
| Remove a login | `IServerLoginAccountOperations.RemoveLoginAccount(String)`; `IVaultLoginAccountOperations.RemoveLoginAccount(String)`. | Ownership checks, references from vaults, and whether deletion is safe. D55 permits rollback only of a bridge-created login from journal evidence; a pre-existing login must never be deleted. |
| Create a vault user | `IVaultUserOperations.AddUserAccount(UserAccount)`; `AddOrUndeleteUserAccount(UserAccount)`; `UserAccount.LoginName`. | Whether these methods map an existing server login into the vault, required fields, duplicate behavior, and target-version behavior. |
| Find a vault user | `IVaultUserOperations.GetUserList()` returns `KeyNamePairs`; `GetUserAccounts()`; `GetUserAccount(Int32)`; `IVaultUserOperationsEx.SearchForUserAccount(String)`. | `KeyNamePair.Name` as a canonical person-name match, `SearchForUserAccount` matching semantics, duplicate handling, and enabled/deleted-user behavior. No direct `GetUserIDByName` member was found on the inspected user operations interfaces. |
| Map a login into a vault user | `IVaultUserOperations.AddUserAccount(UserAccount)`; `IUserAccount.LoginName`; `IVaultUserOperations.GetLoginAccountOfUser(Int32)`. | Whether `AddUserAccount` performs this mapping, whether a pre-existing server login is required, and how the association reads back. Classification as vault-level or server-level is also unverified. |
| Remove a vault user | `IVaultUserOperations.RemoveUserAccount(Int32)`. | Whether removal is safe when the user has objects, activity, permissions, or group membership; no safe rollback behavior is verified. |
| Authentication types and extension authentication | `MFAuthType`: `MFAuthTypeLoggedOnWindowsUser`, `MFAuthTypeSpecificWindowsUser`, `MFAuthTypeSpecificMFilesUser` (also `Unknown`); `MFLoginAccountType`: `MFLoginAccountTypeMFiles`, `MFLoginAccountTypeWindows`; `IVaultExtensionAuthenticationOperations.GetExtensionAuthenticationTargets()`, `LogInWithExtensionAuthentication(String, ExtensionAuthenticationResponse)`, `LogOutWithExtensionAuthentication(String)`, `LogInAsDifferentUserForExtensionAuthentication(String)`, `GetExtensionAuthenticationStatus()`, `StoreExtensionAuthenticationSpecialCredentials(...)`, and `RemoveExtensionAuthenticationSpecialCredentials(...)`. | Which methods/providers can provision or authenticate a user on M-Files 26.10, target configuration, passwordless behavior, and any directory/Windows integration. `ILoginAccount` exposes `AccountType` but no `AuthenticationType` property. No authentication method is declared supported by this design. |

The reflected server operations also expose password-related methods, including `UpdateLoginPassword`, `GetPasswordHash`, and `SetPasswordHash`; none was called. The existence of these methods does not establish a safe credential workflow.

### Blueprint semantics and the Employee Role distinction

**Target architecture:** The blueprint expresses business intent only: each person's name and group membership. Group membership is declared by the group `members` list. The Employee `Role` property is separate business data populated from its predefined list; it does not grant group membership or permissions. Do not infer membership from the Employee Role value.

**Current implementation status:** No person-provisioning field or schema is implemented. The existing blueprint remains unchanged. Never place passwords, secrets, tokens, credentials, login names, GUIDs, or IDs in the blueprint. Login identity resolution and account-name generation rules remain unverified and require an explicit design decision before provisioning can be approved.

### Credential handling

**Target architecture:** credentials must not enter blueprints, plans, journals, logs, audit files, prompts, or source control. No secret value is returned to the AI. Evaluate a credential method only through an approved security design.

**Current implementation status:** all credential methods below are unverified; none is implemented or approved. Under D55, a credential method must be designed and approved before any live spike:

| Method considered | Status | Design constraint |
|---|---|---|
| Human enters a credential at the console during apply | Unverified | The current console prompt is for the typed vault name, not a credential. Secure, non-echoing entry and prevention of process/log capture have not been verified. |
| External secret source | Unverified | No secret-source integration or authorization was checked. Do not invent a source or put secret values or references in the blueprint without a separate design. |
| Authentication needing no stored password | Unverified | The interop exposes Windows-related auth enum values and extension-authentication operations, but does not prove passwordless provisioning or target support. The underlying directory or Windows account cannot be created by the bridge and remains an external prerequisite. |

### SECURITY CHANGES plan and approval

**Target architecture:** a security plan is separate from a workflow plan and contains a disclosure-only `SECURITY CHANGES` section with counts for login accounts, vault users, groups, and memberships. Every individual item is marked `REUSE` or `CREATE`; there is no `Skipped` status. Example shape, with no identity data:

```text
SECURITY CHANGES
Login accounts: REUSE n, CREATE n
Vault users: REUSE n, CREATE n
Groups: REUSE n, CREATE n
Memberships: REUSE n, CREATE n

Vault users
[person name] REUSE
[person name] CREATE
```

The plan is disclosure only: it is not an approval and has no on-screen Approve or Decline. The security approval wording names all four counts. Approval remains a human act through `bridge-approve.ps1`: it verifies the plan, displays its scope, requires the vault name to be typed in the interactive console, and writes a single-use approval file. For security changes, the target wording is: `Approve SECURITY CHANGES in testVault: login accounts [counts], vault users [counts], groups [counts], memberships [counts].`

**Current implementation status:** the generic approval mechanism exists in code but security-specific planning and wording do not. Code inspection confirmed the current approval script checks the plan and target, invokes read-only verification/status, requires the typed vault name, and writes a single-use file valid for 15 minutes. Apply validates the approval path/name and link status, plan ID, action, vault name and GUID, plan fingerprint or journal hash, expiry, approving Windows user, and single-use marker. This step only inspected the scripts; the approval flow was not run. A security plan must use the approval file from `bridge-approve.ps1`, not chat or a plan screen.

Under D55, a missing login or vault user is planned as `CREATE`, not silently omitted. The plan must still distinguish each `REUSE` and `CREATE` and receive separate console approval. Ambiguous or unresolved identity matching remains an unverified design case; do not guess a match or apply a partial security plan.

### Apply, readback, and rollback

**Target architecture:** only after the capability is approved, apply in this order: create or reuse server logins; create or reuse vault users; create groups; add memberships; configure workflow and transition permissions. Readback verifies login existence, vault-user existence, group existence, every membership, and permission assignments. The final report separates `Reused`, `Created`, and `Failed`; it never says `Skipped`. Any item that cannot be applied fails the plan or apply rather than being silently omitted.

Rollback removes only items created by the bridge, based on journal evidence. It never removes a pre-existing login or user or removes a pre-existing membership. Whether deleting a bridge-created login remains safe after a user has used it is **Unverified**. Proposed rule: fail closed; if use, active sessions, or dependencies cannot be ruled out, do not delete or disable it; report rollback blocked and request Harry's separate decision. The API's ability to establish historical use is unverified.

**Current implementation status:** user/login apply, readback, and rollback are not implemented; the capability is Level 0 and design approval is pending Harry. The proposed order and safety rules are not evidence of working behavior.

### Security classification

**Target architecture:** server-level security track: login-account creation, vault-user creation, authentication, password policy, identity-provider settings, and vault creation. Vault-level track: groups, memberships, workflow permissions, transition permissions, and assignments. Mapping an existing login into a vault as a vault user is **Unverified** as to whether it is vault-level or server-level.

**Current implementation status:** all listed security operations are unimplemented and unverified for this bridge. User/login provisioning is permitted by D55 within its limits, but remains Level 0 and design approval is pending. The classification of login-to-vault mapping remains unresolved.

### Demo position and disclosed fallback

**Target architecture:** for Thursday 2026-11-19, AI proposes, then blueprint, plan, approval, apply, readback, and rollback; the bridge performs approved work. Manual provisioning is neither a prerequisite nor an implicit or silent fallback.

**Current implementation status:** reported Level 4 coverage on M-Files 26.10: object types, property definitions, classes, workflow shells, states, and transitions. Implicit-class properties are Level 2 with offline fixtures and mocks only; the live plan is unverified. Entry transition, groups, memberships, threshold rule, and state icons remain Level 0. User and login provisioning remains Level 0; Design only; Not implemented; Design approval pending (Harry).

If provisioning is not proven before the demo freeze, Harry's D55 fallback is to create the users by hand and say so openly. This is a fallback, not a prerequisite or an automated bridge action. The cutoff is the demo freeze; this document does not infer a date beyond the PRD.

## 1. Properties on an object type's implicit class

**Requirement:** Acme asks for Region and Phone on Customer, Employee, and Contact Person, and Employee Role and Contract Manager data ([ACME-REQUIREMENTS.md, section 1.3.1](./ACME-REQUIREMENTS.md#L56); [section 1.3.4](./ACME-REQUIREMENTS.md#L93)).

- **API:** Reflection confirms the generic class property-association setter and class-admin update operation listed above. It does not confirm that a generated implicit class is updateable on the target server.
- **Blueprint fields:** optional `objectTypes[].implicitClassProperties[]`, with each entry naming a declared property and optional `required` boolean. Names only; no class or property IDs. Omission preserves prior behavior.
- **Check / plan:** the checker validates the optional field and property references. The planner produces one association item per property only for a newly created object type and refuses associations on a reused type. Tests cover absent, malformed, duplicate, and unresolved fields. Plan-builder evidence uses offline fixtures and mocks; no live plan was run. Maturity: **Level 2 — offline fixtures only; live plan unverified**.
- **Apply order:** create the object type and property definitions first; then resolve the type's journaled implicit class and update its associations. The apply path is covered only by offline mocks; no live class was changed.
- **Journal / readback:** each `implicitClassAssociation` entry keeps `associationsAdded` (only the association added by the bridge) separate from `associationsBefore` (the complete prior association snapshot). Readback compares the complete expected list, including requiredness. Both behaviors are covered by offline mocks only.
- **Rollback:** restore the prior list only on the implicit class of an object type the bridge created. Association-only rollback restores the complete prior snapshot. If removal of the parent object type has already removed its implicit class, rollback reports the association as already absent rather than writing to the missing class. Both paths are modeled by offline mocks; live behavior is unverified.
- **Graceful unsupported behavior:** fail planning before writes with a named error; never silently omit requested business fields.
- **Tests:** offline: the existing Acme blueprint remains byte-identical in checker and offline planner validation outputs; an object type without the optional field checks as before; offline mocks cover association-only rollback and parent-object-type removal. The synthetic preparation blueprint is [implicit-class-properties.json](../blueprints/spikes/implicit-class-properties.json). A separately approved live spike must apply, read back, and roll back its `ZZ_SPIKE_` type/property/association and record the M-Files version and before/after counts.
- **Files changed in WP2:** schema, `bridge-check.ps1`, `bridge-plan.ps1`, `bridge-apply.ps1`, `_mfiles-common.ps1`, focused offline tests, the synthetic spike blueprint, and this document plus [BLUEPRINT.md](./BLUEPRINT.md) and [DEMO-RUNBOOK.md](./DEMO-RUNBOOK.md).
- **Effort / risk:** Medium effort; medium risk because this mutates a generated class and rollback must preserve its prior associations.

## 2. Entry transition from "(no state)"

**Requirement:** the workflow must permit an object with no current state to enter its first state. Existing schema rejects a `null` `from` with `E_SCHEMA`.

- **API:** `IStateTransition.FromState` is a non-nullable `Int32`; `IStateTransitions.Add(Int32, StateTransition)` accepts the transition object. The discovery record notes M-Files represents the entry marker with state ID `0` ([discovering.md section 9.1](./reference/discovering.md#L551)); this is evidence of a marker, not a live setter test for this bridge.
- **Blueprint fields (proposal):** preserve all existing fields and accept `from: null` only as the semantic no-state marker. `from` stays required in the JSON object. The bridge must not accept arbitrary numeric IDs. It must map the semantic marker to the API's verified entry representation.
- **Check / plan:** validate that the target is a declared first state and report one entry-transition plan item. Proposed `E_ENTRY_TRANSITION_UNSUPPORTED` if the target API cannot represent it; do not create a partial workflow.
- **Apply order:** create the workflow and all states, then create the entry transition using the exact sentinel confirmed for the target version. The observed `0` value is a test hypothesis, not a blanket implementation assumption.
- **Guard:** entry-transition apply remains disabled. No offline result, observed marker, or blueprint lifts the guard. Harry alone may lift it after separately authorizing and passing a disposable live spike on `testVault`, including apply, readback, rollback, and version recording; the guard may be changed only after that evidence and explicit approval are recorded.
- **Journal / readback:** extend the existing `transition` entry with `fromRef: null` and an explicit private resolved entry marker. Readback must distinguish the entry transition from a normal state-to-state transition and verify the target state by name.
- **Rollback:** remove the bridge-created transition or its bridge-created workflow, then verify the entry is gone. Never remove an existing transition.
- **Graceful unsupported behavior:** fail closed before apply. Do not substitute an ordinary transition from a real state.
- **Tests:** offline: existing Acme blueprint still checks unchanged; null is accepted only as an entry marker after implementation; ordinary unknown states still fail. Proposed live spike: a `ZZ_SPIKE_` workflow with one `ZZ_SPIKE_` first state and one entry transition, read back and rolled back.
- **Files that would change after approval:** schema, `bridge-check.ps1`, `bridge-plan.ps1`, `bridge-apply.ps1`, focused tests, and `docs/BLUEPRINT.md`.
- **Effort / risk:** Medium effort; medium risk because entry-state semantics and child rollback must be proven.

## 3. Groups and memberships (vault-level security)

**Target architecture:** groups provide permission targets for the Acme access rules. The recommended group names are `Contract Managers` and `Executive Management`; the blueprint declares each person's group membership. Membership is vault-level security, separate from the Employee `Role` property.

**Current implementation status:** Level 0; Design only; Not implemented; design approval pending Harry. D55 permits the demo scope but does not implement group or membership operations. Planning and member resolution are tested only with offline fixtures or mocks of the vault user list. Real member resolution, a live plan, apply, readback, and rollback are not verified; they require a separately approved vault test. They must not be presented as working against a vault or as supported until their own check, plan, approval, apply, readback, rollback, and tests are proven.

- **API:** Reflection confirms `IUserGroup.AddMember(Int32)` and `IUserGroup.RemoveMember(Int32)`, plus the vault-level `IVaultUserOperationsEx.AddMemberToUserGroup(Int32, Int32)` and `RemoveMemberFromUserGroup(Int32, Int32)`. `IVaultUserOperations.GetUserList():KeyNamePairs`, `IKeyNamePair.Key`, and `IKeyNamePair.Name` are available for enumeration. The interop does not establish that the `Name` field is the canonical display name or provide a direct display-name-to-ID lookup. The live lookup contract remains unverified; do not use login names, aliases, or IDs in the blueprint as a workaround.
- **Blueprint fields (proposal):** optional top-level `userGroups[]`, with `name` and `members[]` of person names. No login names, email addresses, user IDs, aliases, credentials, or login-account fields. Omitted `userGroups` preserves current blueprint behavior.
- **Check / plan:** `bridge_check` validates shape, non-empty names, and duplicate names. Under D55, `bridge_plan` checks whether each login and vault user exists; it marks each as `REUSE` or `CREATE`. Ambiguous identity matching must fail closed; exact matching and the resulting error contract remain to be designed and tested. Never silently omit an identity or partially apply memberships. A group name matching multiple vault groups fails with `E_USER_GROUP_AMBIGUOUS`.
- **Approval wording / risk:** membership is a privilege change. Require a separate, explicit critical-risk approval listing counts and every group/member change. Login and vault-user provisioning also has its own security plan and approval wording with counts for login accounts, vault users, groups, and memberships. Approval is through `bridge-approve.ps1` and its single-use approval file, with the vault name typed in the console; the plan and chat are disclosure only.
- **Apply order:** only after Harry approves the design and a separate plan, resolve or create logins, resolve or create vault users, create or reuse groups, add missing memberships, then configure workflow and transition permissions. No Admin configuration is an implicit fallback.
- **Journal / readback:** proposed kinds include `userGroup` and `userGroupMember`; exact identity journal kinds require separate design. Record whether each item was created or reused and journal private references needed for audit and rollback. Read back login/user existence, every group and membership, and permission assignments; report `Reused`, `Created`, or `Failed`, never `Skipped`.
- **Rollback:** remove only bridge-created memberships, groups, vault users, and logins, as proven by journal ownership. Never remove a pre-existing user, login, group, or membership. Remove a created group only if empty and unreferenced. The safety of removing a login after use is unverified; follow the fail-closed proposal in the security operations section.
- **Graceful unsupported behavior:** until name resolution, persistence, permission effects, and rollback are proven, report `Not verified` or `Not supported by the current bridge` and refuse unsafe apply. Do not silently fall back to Admin work.
- **Tests:** offline: existing login/user => `REUSE`; missing login/user => `CREATE`; ambiguous identity fails closed with no partial plan/apply; group/member duplicates; already-member reuse; add-only journal; rollback removes only bridge-added memberships and identities; created-group deletion only when empty and unreferenced; pre-existing groups/members survive. Proposed live spike: only after design approval, credential-method approval, reflection, and Harry's server-sharing/license confirmations; use an existing non-admin identity unless a separately approved `CREATE` case is explicitly in the spike plan.
- **Files that would change after approval:** schema, `scripts/bridge-check.ps1`, `scripts/bridge-plan.ps1`, `scripts/bridge-apply.ps1` (including readback and rollback), `mcp/server.py` if result redaction is needed, focused tests, and `docs/BLUEPRINT.md`.
- **Effort / risk:** High effort; critical risk because membership grants access and rollback must preserve every pre-existing member and group.

## 4. Numeric conditions and transition permissions

**Requirement:** preserve the exact rule in [ACME-REQUIREMENTS.md section 1.3.6](./ACME-REQUIREMENTS.md#L167): a Service Agreement **over EUR 50,000** can be signed internally only by the CEO or CFO; **EUR 50,000 or less** can be signed internally by any Contract Manager. Do not use another currency, threshold, or approver.

- **API:** `IStateAdmin.Preconditions` is `MFilesAPI.StateConditions`; the probed `StateConditions.PropertyConditionsDefinition` member is absent. `IStateTransition.TriggerCriteria` is `MFilesAPI.SearchConditions`; `IStateTransition.AccessControlList` is get/set. `IAccessControlEntry` exposes group/user classification and permission properties. This reflection did not establish whether another API surface exposes state preconditions.
- **Important limitation:** the M-Files user guide describes state preconditions as requirements for entering a *state*. It describes transition Trigger criteria as automatic-transition triggers; the server executes those transitions and ignores user permissions. Therefore the reflected members do not yet prove that a **manual** transition can combine a numeric threshold condition with a group permission. Do not treat automatic Trigger criteria as an authorization control.
- **Blueprint fields (proposal):** optional transition `condition` for the numeric predicate and optional `permissions.groups` containing semantic group names. Names only; no group IDs or ACL byte blobs. A candidate pair of distinct transition names is `Sign internally - Executive Management` and `Sign internally - Contract Managers`. They are distinct from each other; check them against all other transition names before use.
- **Check / plan:** reject unsupported or ambiguous conditions and permissions with proposed `E_TRANSITION_RULE_UNSUPPORTED` or `E_PERMISSION_TARGET_UNRESOLVED`. Warn with `W_AUTO_TRANSITION_PERMISSIONS_IGNORED` if a design attempts to use an automatic trigger as a manual authorization gate. Plan must state each predicate and allowed group by name, never silently weaken the rule. Replace the existing Service Agreement transition named `Sign internally`; do not leave it as an unguarded route. The two candidate replacement names are `Sign internally - Executive Management` and `Sign internally - Contract Managers`; check both for blueprint-wide uniqueness.
- **Apply order:** groups and their approved memberships first; create workflow states and transitions; attach condition and ACL only through a verified manual enforcement mechanism. If the mechanism is not proven, refuse to apply the threshold rule. Never create two unguarded transitions.
- **Journal / readback:** extend the bridge-created `transition` journal record with the exact predicate, ACL group names, and a private snapshot of the configured ACL/conditions. Read back both the numeric predicate and ACL; compare group names and verify that the transition remains manual.
- **Rollback:** remove only bridge-created transitions/workflows or restore an explicitly approved prior snapshot. Roll back workflow references before removing any bridge-added group membership. No in-place edits to a pre-existing workflow without Harry's approval.
- **Graceful unsupported behavior:** keep the EUR 50,000 rule in the blueprint. Allowed statuses are `Verified`, `Not verified`, and `Not supported by the current bridge`; use `Not technically possible` only for a documented and proven platform limit. If a **manual** transition cannot be proven to enforce both the numeric condition and group permission, report `Not verified` or `Not supported by the current bridge`, state the rule is **not enforced**, and refuse an unsafe implementation. Never create an unguarded path or use an Admin configuration fallback.
- **Tests:** offline: assert `Contract Value > 50000` versus `<= 50000`, including just below, exactly EUR 50,000, and just above; verify CEO/CFO-only permission on the over-threshold route and Contract Managers on the other. The live proof requires non-admin test users inside the relevant groups: non-Manager denied create/edit/move; Contract Manager allowed at or below EUR 50,000 and denied above it unless also CEO/CFO; CEO/CFO allowed above EUR 50,000; exactly EUR 50,000 follows the Manager rule. If suitable non-admin identities do not already exist, stop until design approval and a separately approved D55-conforming plan are in place.
- **Files that would change after approval:** schema, `bridge-check.ps1`, `bridge-plan.ps1`, `scripts/bridge-apply.ps1` (including readback/rollback), `mcp/server.py` only if response redaction is needed, focused offline tests, and `docs/BLUEPRINT.md`.
- **Effort / risk:** High effort; critical risk because this is authorization policy. A disposable live spike must prove the manual transition behavior before any Acme application.

## 5. State icons

This section moves the earlier proposal from [DEMO-RUNBOOK.md](./DEMO-RUNBOOK.md) into the design record. It remains a recommendation, not an implemented bridge capability.

- **API:** `IValueListItem.Icon` is a byte-array setter/getter, not an icon identifier. `GetIconAsPNG(Int32, Int32)` returns bytes. The offline name sweep found `get_Icon`, `set_Icon(Byte[])`, and `GetIconAsPNG` only on `IValueListItem`; it found no matching member on `IValueListItems`, `IVaultValueListItemOperations`, `IStateAdmin`, or `IWorkflowAdmin`, and no exported `IValueListAdmin` or `IStateTransitionAdmin` type. `discovering.md` sections 9.2 and 10 report no icon on state/transition interfaces and a naming-convention hypothesis; section 39 reports readable icon bytes on built-in States value-list items. The state-to-item relationship and write behavior remain unverified on `testVault`.
- **Blueprint fields (proposal):** optional `state.icon` with a semantic name only, from a fixed bridge-maintained list (for example `Approved`). The blueprint and AI must never contain or receive an identifier, GUID, source path, or image bytes. Adding a name is a bridge change, not a blueprint asset change.
- **Icon source (recommendation, not a decision):** because reflection shows image bytes rather than an identifier, use a bridge-private mapping from semantic names to repo-shipped image assets. Record the source name and SHA-256 privately. The asset format, dimensions, and setter acceptance are unverified; do not select a path or add assets until the API spike confirms them.
- **Acme icon mapping (recommendation):** Draft = Draft icon; In review = Waiting for Approval; Signed internally and Signed by customer = Approved; Discarded = Rejected. Expired is out of the demo build today.
- **Check / plan:** `bridge_check` returns proposed `E_ICON_UNKNOWN` for an unknown name and `E_ICON_AMBIGUOUS` for an ambiguous name. `bridge_plan` returns `W_ICON_UNSUPPORTED` when a valid name has no source or the target cannot assign it, naming every affected workflow/state. Because the icon field is optional, the state may still be planned without an icon, but the icon requirement is reported as not supported and is never represented as enforced. If the caller requires the icon, refuse the plan rather than silently degrading it. No raw image data or source path appears in an MCP result.
- **Apply order:** create the state first; then resolve its corresponding item by workflow and state name and assign the bytes. Do not change the state's name or id. The exact relationship used to select the item must be verified before implementation.
- **Journal / readback:** keep the reference in that state's journal entry (kind `state`), with the semantic name and private source name/source SHA-256. Do not expose raw refs in the MCP result. Read the stored image bytes and compare a SHA-256 only after a spike proves the API's set/get representation is stable; otherwise report `not readable`, not a guessed mismatch.
- **Rollback:** first verify whether removing a state also removes its value-list item and icon. If an item or image remains, determine whether it is bridge-created and non-shared before cleanup. Do not assume state deletion removes the image; if ownership or reference is ambiguous, stop and report the residue rather than deleting it.
- **Graceful unsupported behavior:** for a valid name with no source or no target support, emit `W_ICON_UNSUPPORTED`, create the state without an icon, and identify affected states. Unknown or ambiguous names are check errors.
- **Tests:** offline: fixed semantic-name mapping; unknown/ambiguous names fail; missing source emits a state-specific warning; MCP output contains no identifier/path/bytes; plan/journal retain private source name and hash; normal apply preserves state name/id; readback distinguishes match, mismatch, and not-readable. Proposed live spike: create a `ZZ_SPIKE_` workflow/state, resolve the built-in States item without exposing its identifier, assign one approved image, read it back, remove the state, and inspect for residual icon data.
- **Files that would change after approval:** schema, `bridge-check.ps1`, `bridge-plan.ps1`, `scripts/bridge-apply.ps1` (including readback/rollback), `mcp/server.py` if result redaction is needed, focused tests, and `docs/BLUEPRINT.md`. A future asset location is intentionally not named.
- **Effort / risk:** Medium effort; medium risk until the value-list item association and cleanup behavior are established.

## Bridge coverage expansion

These are existing M-Files capabilities identified for representation in the Discover, Blueprint, Plan, Apply pipeline. Platform capability and API exposure are verified per feature and per target version (this machine: M-Files 26.10). They are not new platform features, and no capability is complete until application, readback, rollback behavior and tests are documented.

**Target architecture:** Track 1 exposes existing M-Files capabilities through the bridge; Track 2 contains security and administration capabilities with their own authorization and rollback model.

**Current implementation status:** the matrix is a design inventory, not a support statement. Implicit-class properties are Level 2 with offline fixtures and mocks only; all other listed extension capabilities are Level 0. None is marked bridge-supported. User/login provisioning is additionally design-only, not implemented, and design approval is pending Harry.

Track 1 is bridge exposure of existing M-Files features. Track 2 is security and administration, with a separate authorization and rollback model. Area describes the feature domain and is independent of Track. `Yes` means the cited source documents the platform capability, not that this target version or the bridge implements it. `Unverified` means the source, API, or target behavior has not been confirmed. API members are reflection evidence only. Level is evidence maturity, not a bridge-support claim. Implicit-class properties are Level 2 with the note `offline fixtures only; live plan unverified`; all other extension rows below are Level 0. None is marked bridge-supported.

| Capability | Area | Track | Platform capability (documented yes/no/unverified, with source) | API exposure (member name, or unverified) | Blueprint field | Plan | Journal kind | Apply | Readback | Rollback | Tested version | Risk class | Level (0-4) |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Properties on implicit object-type class | Metadata | 1 | Unverified for generated implicit classes; [BLUEPRINT.md](./BLUEPRINT.md#L127) documents their creation | `IObjectClassAdmin.AssociatedPropertyDefs`; `IVaultClassOperations.UpdateObjectClassAdmin` | Optional `objectTypes[].implicitClassProperties[]` | One association item per property; refused for reused types; offline fixtures and mocks only | `implicitClassAssociation` with separate `associationsAdded` and `associationsBefore` | Offline mocks cover ordering and add; no live apply | Offline mock compares the complete expected list | Offline mocks cover association-only restore and parent-removal cascade | Offline fixtures only; live plan unverified | medium | 2 |
| Entry transition | Workflow | 1 | Yes, entry marker recorded in [discovering.md section 9.1](./reference/discovering.md#L551); write semantics unverified | `IStateTransition.FromState:Int32`; `IStateTransitions.Add(Int32, StateTransition)` | Optional semantic `from: null` for entry | Entry item with target state by name | Existing `transition` extended | Guard closed; no entry-transition apply | Compare entry marker and target name | Remove only bridge-created transition/workflow and verify | No live test; M-Files 26.10 DLL reflection only | medium | 0 |
| User groups with members | Organization | 1 | Yes, group membership is documented in [M-Files User groups](https://userguide.m-files.com/user-guide/latest/eng/User_groups.html); target behavior unverified | `IUserGroup.AddMember(Int32)`; `RemoveMember(Int32)`; `IVaultUserOperations.GetUserList():KeyNamePairs`; name semantics unverified | Optional `userGroups[].name` and `members[]` person names | Offline fixtures or mocks of the vault user list only; real member resolution and live plan unverified | Proposed `userGroup`, `userGroupMember`; identity kinds unverified | Target: add memberships after identity and group resolution; current: not implemented, Level 0, design approval pending | Read back all groups and memberships; report `Reused`, `Created`, `Failed` | Roll back only bridge-created memberships/groups; preserve pre-existing ones | No live test; M-Files 26.10 DLL reflection only | critical | 0 |
| Numeric conditions and transition permissions | Workflow | 1 | Yes, state preconditions, transition permissions, and automatic triggers are documented; their combination on a manual transition is unverified ([State conditions](https://userguide.m-files.com/user-guide/latest/eng/State_conditions.html), [transition permissions](https://userguide.m-files.com/user-guide/latest/eng/State_transition_permissions.html), [trigger](https://userguide.m-files.com/user-guide/latest/eng/workflow_state_transition_trigger.html)) | `IStateAdmin.Preconditions:StateConditions`; `StateConditions.PropertyConditionsDefinition` absent; `IStateTransition.TriggerCriteria:SearchConditions`; `IStateTransition.AccessControlList:AccessControlList`; `IAccessControlEntry.IsGroup`, `UserOrGroupID` | Optional transition `condition`, `permissions.groups` | Exact predicate and groups by name; refuse unproven manual enforcement | Existing `transition` extended; group entries above | Only after a spike proves manual condition plus group permission | Compare predicate, ACL group names, and manual mode | Reverse only bridge-created rules; remove refs before bridge-added membership | No live test; M-Files 26.10 DLL reflection only | critical | 0 |
| State icons | User experience | 1 | Yes, historical readback reports icons on built-in States items ([discovering.md section 39](./reference/discovering.md#L3473)); target write behavior unverified | `IValueListItem.Icon:Byte[]`; `GetIconAsPNG(Int32, Int32)`; no matching member on the other reflected surfaces | Optional semantic `state.icon` | Resolve privately; warn with affected states if unsupported | Existing `state` extended | After state exists; no name/id changes | Compare image hash if readable; otherwise `not readable` | Inspect item/icon residue; do not assume state deletion removes it | No live test; M-Files 26.10 DLL reflection only | medium | 0 |
| Assignments and parallel review | Workflow | 1 | Yes for assignment-trigger transitions; parallel completion semantics unverified ([transition trigger](https://userguide.m-files.com/user-guide/latest/eng/workflow_state_transition_trigger.html)) | `IStateAdmin.ActionAssignToUser`; `ActionCreateSeparateAssignment`; `IStateTransition.TriggerMode` | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | No live test; M-Files 26.10 reflection only | high | 0 |
| Notifications | Workflow | 1 | Unverified; no source for the Acme notification behavior was verified | `IStateAdmin.ActionSendNotification`; `ActionSendNotificationDefinition` | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | No live test; M-Files 26.10 reflection only | medium | 0 |
| PDF conversion and locking | Workflow | 1 | Unverified; PDF conversion and locking behavior for this use was not verified | `IStateAdmin.ActionConvertToPDF`; `CheckInOutPermissions` | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | No live test; M-Files 26.10 reflection only | high | 0 |
| Expiry actions | Workflow | 1 | Yes for relative-time transition triggers; exact Acme 30-day and expiry behavior unverified ([transition trigger](https://userguide.m-files.com/user-guide/latest/eng/workflow_state_transition_trigger.html)) | `IStateTransition.TriggerMode`; `TriggerInDays` | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | No live test; M-Files 26.10 reflection only | high | 0 |
| Automatic state actions | Workflow | 1 | Unverified as an end-to-end capability; API fields alone do not prove behavior | `IStateAdmin.ActionDefinitions`; `ActionSetPropertiesDefinition`; `ActionDelete` | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | No live test; M-Files 26.10 reflection only | high | 0 |
| Named ACL use | Security and administration | 1 | Yes, M-Files permissions documentation includes named ACLs ([Permissions](https://userguide.m-files.com/user-guide/latest/eng/Permissions_4.html)); target use unverified | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | high | 0 |
| Views | User experience | 1 | Unverified; no platform or API source checked | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | low | 0 |
| Metadata card sections | User experience | 1 | Unverified; no platform or API source checked | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | medium | 0 |
| Tooltips | User experience | 1 | Unverified; no platform or API source checked | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | low | 0 |
| Word templates | User experience | 1 | Unverified; no platform or API source checked | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | high | 0 |
| Users and login accounts | Security and administration | 2 | Target architecture under D55; see [PRD section 10, item 8](./PRD.md#L649) and [D55](./PRD.md#L324) | `IServerLoginAccountOperations.AddLoginAccount(LoginAccount, String)`; `IVaultUserOperations.AddUserAccount(UserAccount)`; lookup/mapping members listed above; semantics unverified | Person name and group membership only; no login fields, credentials, IDs, or GUIDs | Separate `SECURITY CHANGES` counts; per-item `REUSE` or `CREATE`; ambiguity behavior remains to be designed | Proposed identity journal kinds; exact names unverified | Only after design approval and separate console-approved plan; current Level 0, Design only, Not implemented | Verify logins, users, groups, memberships, permissions; `Reused`/`Created`/`Failed` | Only journal-proven bridge-created items; existing login never enabled, changed, or deleted | Interop 7.0.0.0 reflection only; M-Files 26.10 write behavior unverified | critical | 0 |
| Authentication | Security and administration | 2 | Unverified; API exposes auth enums and extension-authentication operations, but not verified target methods/providers | `MFAuthType`; `MFLoginAccountType`; `IVaultExtensionAuthenticationOperations` methods listed above | No credential or auth-secret fields | Declare a method only after target/API verification; no method currently supported | Unverified | Not implemented | Unverified | Unverified | Interop 7.0.0.0 reflection only; target behavior unverified | critical | 0 |
| Password policy | Security and administration | 2 | Unverified; no policy source or API exposure checked | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | critical | 0 |
| Server-level configuration | Security and administration | 2 | Unverified; no server-level capability or API exposure checked | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | critical | 0 |
| Vault creation | Security and administration | 2 | Unverified; outside this feature design and no API exposure checked | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | critical | 0 |
| Drift reconciliation (later, separate) | Security and administration | 1 | Unverified; later bridge lifecycle capability, not an M-Files platform capability and not an Acme requirement | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | high | 0 |

Priorities are based on value, effort, and demo visibility, not on whether a task is performed manually:

| Priority | Capabilities |
|---|---|
| High | Implicit-class properties; entry transition; user groups with members; threshold rule; state icons |
| Medium | Assignments and parallel review; notifications; PDF conversion and locking; expiry actions; automatic state actions; named ACL use |
| Lower | Views; metadata card sections; tooltips; Word templates |
| Server-level security track | User/login provisioning; authentication; password policy; identity-provider settings; vault creation |
| Vault-level security track | Groups; memberships; workflow and transition permissions; assignments |
| Later, separate bridge capability | Drift reconciliation; it is not part of group membership or an Acme requirement |

For coverage rows without a proposed feature-specific code, keep unsupported behavior fail-closed under the existing `E_UNSUPPORTED` contract until an approved check/plan contract exists. Do not silently omit a requested capability. A valid optional icon may produce `W_ICON_UNSUPPORTED` and leave that optional icon unenforced; any explicitly required but unsupported icon blocks the plan.

## Test plans

### Offline tests (planned, not run)

1. Run existing offline tests and the existing Acme blueprint check before and after each future change; the current blueprint's result and saved-plan fingerprint must remain unchanged.
2. Verify omitted optional fields preserve existing JSON validation, check output, plan shape, and apply behavior.
3. Test missing and ambiguous implicit class resolution, association preservation, and rollback limited to bridge-added associations.
4. Test entry `from: null` as a semantic marker, and reject malformed entry transitions or unresolved states.
5. Test group shape and uniqueness; login/user existence checks; `REUSE` and `CREATE` classification; fail-closed ambiguous member resolution; member reuse; add-only journal entries; and rollback that preserves pre-existing groups and members.
6. Test the exact Service Agreement boundary: `Contract Value > 50000` permits only CEO/CFO; `Contract Value <= 50000` permits any Contract Manager. Include just below, exactly EUR 50,000, and just above.
7. Test that an unproven manual condition/permission pair is refused and cannot silently become an automatic or unguarded transition.
8. Test icon-name unknown/ambiguous errors, source-unavailable warning, affected-state listing, private plan/journal data, MCP redaction, stable readback hash behavior, and cleanup reporting.
9. Test omission of every optional field against the approved Acme blueprint; `bridge_check` and `bridge_plan` output and saved-plan fingerprint must remain unchanged.
10. Before any D55-conforming plan, verify each required login and vault user is checked and marked `REUSE` or `CREATE`; ambiguous matches fail closed, and no partial security plan is applied.
11. After Harry approves the design, verify missing identities become `CREATE` entries in the separate `SECURITY CHANGES` plan, with independent counts and approval; chat and plan display must not approve it.
12. Verify that no password, secret, token, or credential appears in blueprint, plan, journal, log, audit file, prompt, or source control. Test each proposed credential route only after it has a separate approved security design.

These tests have not been added or run. Do not describe the existing offline suite as passing for these unimplemented features.

### Proposed disposable live spikes (written here, not run)

Every spike is a separate capability test and approval boundary. Use `ZZ_SPIKE_` names only, `testVault` only, a dry run first, a before/after count record, and a cleanup/readback plan. The recorded D50/D51/D53 decisions do not automatically approve these new capability spikes. Before any vault-connected command or readback, Harry must confirm M-Files Admin is online; before a write, obtain the applicable explicit approval and record the vault GUID in Progress. No spike blueprint or script was created in this task.

1. **Implicit class:** create `ZZ_SPIKE_Employee`, a declared `ZZ_SPIKE_` property, and associate it with the generated implicit class; verify the exact class/property relationship and reverse only the association and objects created by the spike.
2. **Entry transition:** create `ZZ_SPIKE_EntryWorkflow` and `ZZ_SPIKE_Draft`; only test a no-state transition after the target API representation is confirmed. Record whether the reflected integer marker is accepted; remove and read back.
3. **Groups with members:** after design approval and the D55 pre-spike checks, create or resolve one `ZZ_SPIKE_` group and add one non-admin vault user. First prove API name semantics; read back membership and roll back only the added membership. Any identity creation must be a separate `CREATE` item in the approved `SECURITY CHANGES` plan. Disclose the manual-user fallback if used.
4. **Conditions and permissions:** use `ZZ_SPIKE_` property, workflow, states, groups, and globally distinct transition names. The spike must prove both the value predicate and actor restriction using non-admin users in the required groups. Use existing non-admin identities only; if none are available, stop and refer to the open identity-provisioning decision. If proven, document the plan/readback/rollback path. If not proven, refuse apply and report the rule as not enforced. Never create unguarded transitions.
5. **Icon:** create a `ZZ_SPIKE_` workflow/state and use only a semantic name from an approved fixed list. Resolve the built-in States item, assign image bytes only after that relation is verified, read back a hash if possible, remove the state, and inspect whether any item/icon remains. No asset path is selected here.

No vault command or live test is part of this design deliverable.

## M-Files documentation checked

- [User groups](https://userguide.m-files.com/user-guide/latest/eng/User_groups.html): groups can be created, edited, removed, and used to simplify access-right management.
- [Workflow state transition permissions](https://userguide.m-files.com/user-guide/latest/eng/State_transition_permissions.html): transition permissions can select users or groups.
- [Workflow state transitions overview](https://userguide.m-files.com/user-guide/latest/eng/workflow_state_transitions.html): permissions and automatic triggers are separate transition settings.
- [State transition trigger](https://userguide.m-files.com/user-guide/latest/eng/workflow_state_transition_trigger.html): criteria, assignments, and relative-time triggers are automatic; the server executes them and ignores user permissions.
- [Workflow state conditions](https://userguide.m-files.com/user-guide/latest/eng/State_conditions.html): state preconditions apply before entering a state; postconditions apply before leaving.
- [User group permissions](https://userguide.m-files.com/user-guide/latest/eng/Permissions_4.html): M-Files permissions can target users or groups and lists workflows and named ACLs among supported permission contexts.

These pages document platform concepts, not this bridge's implementation or behavior on `testVault`.

## Proposed implementation order and approval boundaries

**Target architecture:** the numbered order is a recommendation; each capability has its own approval, apply, readback, rollback approval, and rollback boundary.

**Current implementation status:** no capability is implemented by this design. User/login provisioning is Level 0, design only, and design approval is pending Harry. No D55 operation is authorized until that design approval and a separate console approval for its plan.

1. **Implicit-class properties** - separate plan and approval; apply only if association behavior is proven; read back; obtain a separate rollback approval; remove only the bridge-added association. Stop if the target class is not uniquely resolvable.
2. **Entry transition** - separate plan and approval; apply only after the entry marker is proven; read back; obtain a separate rollback approval; remove and verify.
3. **Groups and memberships (vault-level security)** - standalone `SECURITY CHANGES` plan; check login/user existence, classify each as `REUSE` or `CREATE`, fail closed on ambiguous matches; obtain critical-risk console approval listing each change; apply, read back, obtain separate rollback approval, and roll back.
4. **Threshold conditions and transition permissions** - critical-risk approval; first prove manual enforcement with non-admin actors; then plan, apply, readback, separate rollback approval, and rollback. If the proof fails, report not enforced and do not apply.
5. **State icons** - separate plan and approval; apply after state creation only if target support and item resolution are proven; read back; separate rollback approval; inspect and clean only owned residual data.
6. **Assignments and parallel review** - separate scope, plan, approval, apply, readback, rollback approval, and rollback.
7. **Notifications** - separate scope, plan, approval, apply, readback, rollback approval, and rollback.
8. **PDF conversion and locking** - separate scope, plan, approval, apply, readback, rollback approval, and rollback.
9. **Expiry actions** - separate scope, plan, approval, apply, readback, rollback approval, and rollback.
10. **Automatic state actions** - separate scope, plan, approval, apply, readback, rollback approval, and rollback.
11. **Named ACL use** - separate high-risk authorization, plan, approval, apply, readback, rollback approval, and rollback.
12. **Views** - separate plan, approval, apply, readback, rollback approval, and rollback.
13. **Metadata card sections** - separate plan, approval, apply, readback, rollback approval, and rollback.
14. **Tooltips** - separate plan, approval, apply, readback, rollback approval, and rollback.
15. **Word templates** - separate high-risk plan and approval for template permissions, apply, readback, rollback approval, and rollback.
16. **Drift reconciliation** - later, separate plan, approval, apply, readback, rollback approval, and rollback; it is not part of group membership or an Acme requirement.
17. **User and login provisioning** - server-level security; permitted by D55 only on the server hosting `testVault`, but Level 0, design-only, and pending Harry's design approval. After approval, use a standalone `SECURITY CHANGES` plan with counts and the existing console approval controls; apply, read back, obtain separate rollback approval, and roll back only journal-proven creations. Before any live spike, Harry confirms the server is not shared and seats are available.
18. **Authentication** - server-level security; separate design, approval, apply, readback, rollback approval, and rollback. Authentication method remains unverified.
19. **Password policy** - server-level security; separate design, approval, apply, readback, rollback approval, and rollback.
20. **Identity-provider settings** - server-level security; separate design, approval, apply, readback, rollback approval, and rollback. Provider availability remains unverified.
21. **Vault creation** - server-level security; separate design, approval, apply, readback, rollback approval, and rollback.

The order is a recommendation for Harry to confirm or change. No capability above is authorized by this design; no implementation or live spike should start until its scope and approval boundary are confirmed.

## Guiding principle

"AI proposes. Harry approves or declines. Deterministic bridge code executes. Readback verifies. Rollback is available. No security-sensitive change occurs without explicit approval. No manual M-Files Admin work should be required after approval in the target architecture."

This is the target; current implementation status is reported separately, and only capabilities at Level 4 may be presented as bridge-supported.

## Updated decision list for Harry

**Target architecture:** the Acme demo uses approval-driven bridge provisioning with no post-approval manual M-Files Admin configuration for capabilities that reach Level 4.

**Current implementation status:** user/login provisioning is Level 0, design only, not implemented, and design approval is pending Harry. D55 permits the demo scope under its conditions; the capability is not bridge-supported. The decisions below do not authorize operations.

These are recommendations and open decisions, not implementation authorization, except for Harry's recorded scope decision below.

1. **Design approval pending (Harry): user and login provisioning.** Harry's 2026-11-15 D55 updates the earlier 15:12 scope decision: the demo target is approval-driven bridge provisioning, not manual preparation as a prerequisite. D55 and section 10 rule 8 allow the specified demo operations; there is no longer a PRD conflict. The design is Level 0, not implemented, and not bridge-supported. Harry's design approval is still required before any spike or implementation.
2. Confirm or change the proposed implementation order. Each capability needs its own plan, human approval, apply, readback, separate rollback approval, and rollback boundary.
3. Decide whether adding associations to an implicit class of a reused object type is in scope. Recommendation: do not change a pre-existing implicit class without explicit approval.
4. Confirm the semantic entry-transition representation after a target-version spike. `from: null` to API marker `0` remains a proposal, not a confirmed write path.
5. Confirm group names and intended membership. Recommendation: `Contract Managers` includes exactly the five `Yes` rows in requirements Table 1; `Executive Management` includes the CEO and CFO. Verify the source rows when translating the requirements; do not infer additional members. This is a blueprint-driven proposal, not a membership change.
6. Confirm the transition rule design and non-admin test actors. The exact rule is over EUR 50,000: CEO or CFO; EUR 50,000 or less: any Contract Manager. If the API cannot prove both the numeric condition and group permission are enforced, report it as not enforced, fail closed, and do not create an unguarded path.
7. Confirm distinct names for the two Service Agreement transitions, recommended as `Sign internally - Executive Management` and `Sign internally - Contract Managers`; verify names against the entire blueprint and replace, rather than retain, the existing unguarded `Sign internally` route.
8. Confirm the fixed semantic icon-name list. `IValueListItem.Icon` was reflected as image data; format, source, dimensions, lookup, target support, and rollback remain unverified.
9. Authentication configuration, password policy, identity-provider settings, and vault creation are outside D55. The reflected enums and extension-authentication operations do not confirm target-version support or credentials behavior.
10. Decide how a future security plan resolves a person's name to a unique existing login and vault user, including duplicate/ambiguous-name handling and whether mapping an existing login into a vault is vault-level; these semantics are unverified.
11. Decide credential handling only after confirming the supported authentication model. Console entry during apply, an external secret source, and authentication requiring no stored password are all unverified; no credential may enter a blueprint, plan, journal, log, audit file, prompt, or repository.
12. Before the first live spike, answer D55's checks: Is the server hosting `testVault` shared with other work the new logins could affect? Are license seats available? Also determine which required logins and vault users exist through the separately approved plan/check. Before any vault-connected check, Harry must confirm M-Files Admin tools are online; none of these checks was performed here.
13. **Recorded fallback for the demo:** if user/login provisioning is not proven before the demo freeze, Harry creates the users by hand and says so openly. Any fallback used must be named in the plan and final report; it must not be presented as automated. This is not a prerequisite and does not change D55's limits on bridge operations.
