# Acme bridge feature design

**D58 step 9h update:** the explicit `PersonGroup` profile has offline implementation and tests.
The [step 9h design](#d58-step-9h-one-person-and-one-group) keeps the default one-person limit.
Harry selected retention of the empty group on rollback. Maturity stays Level 2.
Earlier design-only and group-guard statements describe the earlier scope.
This update does not authorize a live command.

Design only. This document does not approve scope, implement a bridge feature, or authorize a vault operation. The Acme requirement source is [ACME-REQUIREMENTS.md](./ACME-REQUIREMENTS.md), not `docs/PRD.md`.

**D58 step 9e update:** Harry selects disable-based person rollback.
The [step 9e design](#d58-step-9e-disable-based-person-rollback) replaces earlier user/login deletion proposals in this document.
Historical reflection tables and status statements remain historical evidence.
Current maturity stays Level 2; Harry decides maturity.
No runtime code, test, approval, or production guard changes in this design step.
The governing server-login rule still blocks implementation until Harry resolves the policy difference stated below.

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

**Position statement:** The end state is not manual administration. The end state is approval-driven administration. The bridge performs the changes, but only after an explicit human approval step. No post-approval M-Files Admin configuration should be required. This position applies only to capabilities at Level 4, tested on the stated M-Files version. The target architecture is blueprint, check, plan, human approval, apply, readback, and separately approved rollback; if the API or target version cannot enforce a requested capability, the plan must say `not verified` or `not supported by the current bridge` and refuse that capability rather than falling back to Admin work. The historical object types, properties, classes, workflow shells, states, and transitions are recorded at Level 4 on M-Files 26.10 / `testVault` based on the historical readback and Harry's rollback-completion report; Harry reports those items were rolled back, but the current vault state was not rechecked here. Implicit-class properties, entry-transition checking/planning, and user-group checking/planning are Level 2 based on offline fixtures and mocks only; live plans and behavior remain unverified, and both entry-transition and user-group apply remain guarded closed. Numeric conditions and transition permissions, state icons, and user/login provisioning remain Level 0 and are not bridge-supported.

## User provisioning, security operations, and approval model

### User and login provisioning status

**Target architecture:** AI proposes business intent in the blueprint; the bridge resolves identities, plans approved changes, applies them, reads them back, and supports rollback. For the demo, server-level login-account and vault-user provisioning is limited to the server hosting `testVault`; groups and memberships are vault-level changes. Harry approves or declines in the console. After approval, the bridge performs the approved changes without requiring manual M-Files Admin configuration.

**Current implementation status:** User and login provisioning is **Level 0; Design only; Not implemented; Design approval pending (Harry)**. It is not a PRD conflict. [PRD.md section 10, "Safety and operating rules", item 8, "Logins"](./PRD.md#L649) allows login-account and vault-user creation only under D55: the demo track, the server hosting `testVault`, by plan and Harry's console approval, never unattended. Existing logins may be reused but never enabled, changed, or deleted by the bridge. No target-architecture statement here means the design is approved, the capability is buildable, or any account operation has been run.

### D55 scope and conditions

**Target architecture:** D55 permits creation of login accounts and vault users only on the server hosting `testVault` for the demo track. User groups and memberships are vault-level changes on the standard blueprint, plan, approval, apply, readback, and rollback pipeline. Authentication configuration, password policy, identity-provider settings, vault creation, and every other server or vault are excluded.

**Current implementation status:** every D55 condition below is a design constraint; it is not evidence that the bridge implements the behavior. Design approval is pending Harry.

| D55 condition | Required design constraint | Current status |
|---|---|---|
| (a) | The plan checks each login and vault user. D58 dispositions are login `Create`/`Skip`, vault user `Create`/`Update`/`Skip`, and membership `Add`/`Remove`/`Retain`; groups are `Create`/`Skip`. | Not implemented; lookup semantics unverified. |
| (b) | Nothing is created without Harry's console approval through `bridge-approve.ps1` with the vault name typed. A plan display or chat reply is never approval. | Not implemented for security changes; generic approval controls were inspected, not run. |
| (c) | Security changes use a separate plan from metadata/workflow changes. Its `SECURITY CHANGES` approval wording names the counts. | Not implemented. |
| (d) | No secret enters a blueprint, journal, log, report, or repository. D60 permits only its calculated demo temporary value in the plan and conversation; no other credential value is permitted. | D60 design reflected below; no credential value generated or used here. |
| (e) | Reflect every API member against `Interop.MFilesAPI.dll` before using it. | Offline reflection evidence is recorded above; no operation was called. |
| (f) | Based on journal evidence, rollback removes bridge-created logins, vault users and memberships, and restores the before-state of pre-existing vault users or memberships changed by approved `Update` or `Remove`. Never enable, change, or delete an existing login. | Rollback not implemented or live-tested. |
| (g) | Before the first live spike, Harry confirms the server is not shared with other work the new logins could affect and that license seats are available. | Both checks remain unanswered; no live spike is authorized here. |
| (h) | Keep the capability design-only until Harry approves its design. Present it as bridge-supported only after apply, readback, and rollback are proven on the tested M-Files version. | Design approval pending Harry; Level 0; not implemented. |

### Acme users and conditional membership behavior

**Target architecture:** The eight people in [ACME-REQUIREMENTS.md section 1.2, Table 1](./ACME-REQUIREMENTS.md#L17) are part of the solution model; the requirements specify their names, roles, and rules but do not say how their logins are provisioned. A plan checks whether each required login and vault user exists and discloses the D58 disposition for every login, vault user, group and membership in `SECURITY CHANGES`. The bridge never assumes an identity exists and never silently falls back to manual creation.

**Current implementation status:** No identity lookup or provisioning path is implemented; design approval is pending Harry. Before approval, do not run a spike or provisioning operation. The proposed lookup and ambiguity rules are in the Stop A design below; unresolved or ambiguous identities fail the whole plan.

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

### WP5: credential method

**Scope and status:** This is a D55(d) design proposal only. It is not approved, implemented, or verified on the target server. Login accounts are server-wide, not vault-specific; creating or removing one can affect other vaults on the same server. Vault users and group memberships are vault-level.

**Non-negotiable boundary:** The AI never sees, writes, generates, recommends, or proposes a password. No secret material or password convention appears in a blueprint, plan, journal, log, report, chat, or this repository. No credential value is part of any plan or journal. This section defines no credential value, format, naming rule, or example.

| Option | Plan: login and vault user | Journal | Rollback | License impact | Unknowns and decision |
|---|---|---|---|---|---|
| 1. Reuse existing server logins; create only the vault user and memberships | Each login is `REUSE`; if a required login is absent or ambiguous, fail the whole plan. Each vault user is independently `REUSE` or `CREATE`. Each membership is independently disclosed as existing or proposed for creation. | Record the non-secret login identity, server-wide scope, `REUSE` status, vault-user disposition, membership changes, and bridge-created user/membership identifiers needed for readback and rollback. Never record credential material. | Remove only memberships and vault users created by the bridge, in reverse dependency order. Never remove or modify a reused login, reused user, or pre-existing membership. No server login is created or removed by this option. | No new server login is planned and no existing license assignment is changed. Whether adding a vault user for an existing login changes seat use is unknown. | Safest default and best fit for zero credential handling, but cannot satisfy an absent-login case. Login lookup keys, user-to-login mapping, and user-removal safety remain unverified. |
| 2. Windows authentication login; no M-Files credential | Existing matching Windows login: `REUSE`. If absent, a server login may be `CREATE` only when the corresponding Windows identity already exists and can be uniquely resolved. The bridge does not create Windows or directory identities. The vault user is independently `REUSE` or `CREATE`. Missing or ambiguous identities fail closed. | Record the non-secret account identity, `AccountType`, server-wide scope, license selection if applicable, each `REUSE` or `CREATE` disposition, returned identity identifiers, and created membership/user/login ownership. Never record credential material or input captured from the host. | Remove bridge-created memberships, then vault user, then server login only if the journal proves ownership and no other-vault use or dependency exists. If that cannot be established, block login deletion. Never change or remove a reused login. | A newly created server login may require a license assignment and may affect server-wide seat availability. D55 requires Harry to confirm available seats before a live spike. Actual seat allocation is unknown. | Preferred candidate for an absent login only if an existing Windows identity is available and the API's string parameter is proven not to require a credential. Account matching, Windows authentication behavior, creation route, and cross-vault effects are unverified. |
| 3. M-Files authentication with one-time secure console entry by Harry | Existing matching M-Files login: `REUSE`. Otherwise the approved plan shows the login as `CREATE`; the vault user is independently `REUSE` or `CREATE`. The console entry occurs only after approval and is never part of the plan. | Record the non-secret account identity, account type, server-wide scope, disposition, resulting identifiers, and created-item ownership. Never record console input, its value, or a derived form of it. | Remove only bridge-created memberships, vault user, and login, from journal evidence and in reverse dependency order. Block server-login removal if use by another vault or an external dependency cannot be ruled out. | A created server login may require a license assignment and affect server-wide seats. Seat consumption and assignment behavior are unknown; Harry must confirm seat availability before a live spike. | Not recommended now. The console path, non-echo behavior, process-memory handling, error/log redaction, and the meaning of the `AddLoginAccount` string parameter are unverified. A prompt alone does not establish a safe credential lifecycle. |

#### Reflected API surface for the options

These are WP1 reflection results, not proof of target-version behavior. Every signature below is **signature confirmed; runtime behaviour not verified**.

| Purpose | Exact reflected API member(s) | Applies to |
|---|---|---|
| Look up/list server-wide logins | `METHOD MFilesAPI.LoginAccount MFilesAPI.IServerLoginAccountOperations.GetLoginAccount(in System.String)`; `METHOD MFilesAPI.LoginAccounts MFilesAPI.IServerLoginAccountOperations.GetLoginAccounts()` | Options 1, 2, and 3. Lookup-key and matching behavior remain unverified. |
| Create/remove a server login | `METHOD System.Void MFilesAPI.IServerLoginAccountOperations.AddLoginAccount(in MFilesAPI.LoginAccount, in System.String)`; `METHOD System.Void MFilesAPI.IServerLoginAccountOperations.RemoveLoginAccount(in System.String)` | Options 2 and 3. The second `String` parameter's meaning and safe removal semantics remain unverified. |
| Select login type and license | `PROPERTY MFilesAPI.MFLoginAccountType MFilesAPI.ILoginAccount.AccountType {get;set}`; `PROPERTY MFilesAPI.MFLicenseType MFilesAPI.ILoginAccount.LicenseType {get;set}`; `PROPERTY System.String MFilesAPI.ILoginAccount.AccountName {get}`; `PROPERTY System.String MFilesAPI.ILoginAccount.DomainName {get;set}`; `PROPERTY System.String MFilesAPI.ILoginAccount.UserName {get;set}` | Option 2 and 3; lookup/display information for option 1. The fields' required values and runtime effects remain unverified. |
| Windows versus M-Files account type | `MFLoginAccountTypeWindows=2`; `MFLoginAccountTypeMFiles=1` | Option 2 and 3. Enum values are reflected; authentication behavior is not verified. |
| License categories | `MFLicenseTypeNone=0`; `MFLicenseTypeNamedUserLicense=1`; `MFLicenseTypeConcurrentUserLicense=2`; `MFLicenseTypeReadOnlyLicense=3` | All options for describing an existing login; options 2 and 3 when considering a created login. Seat consumption and assignment semantics remain unverified. |
| Find/create/map/remove vault users | `METHOD MFilesAPI.UserAccounts MFilesAPI.IVaultUserOperations.GetUserAccounts()`; `METHOD MFilesAPI.KeyNamePairs MFilesAPI.IVaultUserOperations.GetUserList()`; `METHOD MFilesAPI.UserAccounts MFilesAPI.IVaultUserOperationsEx.SearchForUserAccount(in System.String)`; `METHOD MFilesAPI.UserAccount MFilesAPI.IVaultUserOperations.AddUserAccount(in MFilesAPI.UserAccount)`; `METHOD MFilesAPI.LoginAccount MFilesAPI.IVaultUserOperations.GetLoginAccountOfUser(in System.Int32)`; `METHOD System.Void MFilesAPI.IVaultUserOperations.RemoveUserAccount(in System.Int32)`; `PROPERTY System.String MFilesAPI.IUserAccount.LoginName {get;set}` | All options. Matching, mapping, add, and removal behavior remain unverified. |
| Read/change group membership | `PROPERTY MFilesAPI.IDs MFilesAPI.IUserGroup.Members {get;set}`; `METHOD System.Void MFilesAPI.IVaultUserOperationsEx.AddMemberToUserGroup(in System.Int32, in System.Int32)`; `METHOD System.Void MFilesAPI.IVaultUserOperationsEx.RemoveMemberFromUserGroup(in System.Int32, in System.Int32)` | All options. Membership persistence and safe removal behavior remain unverified. |

#### Recommendation and approval boundary

Recommend option 1 as the default: reuse a uniquely matched server-wide login and create only a missing vault user or membership. It avoids any credential input and minimizes server-wide changes. If a required login is absent, do not silently switch methods or partially apply the plan. Option 2 is the only candidate for creating a missing login without an M-Files credential, and only if a pre-existing Windows identity is available and a separately approved spike proves the correct server-level route, parameter semantics, license effect, readback, and rollback. Do not select option 3 unless a separate security design proves the complete input and memory-handling path; no such support is established here.

All three options require a separate `SECURITY CHANGES` plan. For each person, the plan must separately show the login and vault user as `REUSE` or `CREATE`, and list each membership change. Harry's console approval remains required before creation. D55(g) is no longer a gate (amended 2026-11-17): server sharing and license seats are the administrator's concern. D55 design approval remains pending; this proposal authorizes no account operation.

### User provisioning chain (Claude, at Harry's instruction, 2026-11-16 09:35)

**Status:** Harry approved bounded offline implementation. D58 step 1 (membership management) now has offline check and plan coverage at level 2; no live plan, apply, readback or rollback has been verified. Group apply, readback and rollback remain guarded closed. PRD D55-D60 govern. This section replaces the single "login creation" capability with a chain, because a vault user cannot exist without a login account.

**Current implementation status (Copilot, 2026-11-16 11:25 -05:00):** Membership check and planning support group `Create`/`Skip`, membership `Add`/`Remove`/`Retain`, and the optional `membersComplete` marker. Offline fixtures and the D58 step 1 gate passed. The capability remains level 2; live behavior is unverified. D58 steps 2 to 4 have not started. No security write, journaled membership operation, or vault connection was performed.

```
Login account (server-wide) -> Vault user (testVault) -> Group memberships -> Permissions and roles
```

Each link is its own capability with its own maturity level (0 to 4) in the coverage tracker (`docs/stepsTodemo.md`). The chain is proven only when every link it uses is at level 4.

**Stages of one provisioning run.** These are pipeline stages, named S1 to S5 so they are not confused with maturity levels 0 to 4.

| Stage | What happens | Writes |
|---|---|---|
| S1 Plan | Analyze the requested people. Find missing login accounts, missing vault users, required groups and memberships. Build the SECURITY CHANGES plan | No |
| S2 Approve | Plan shown with a disposition per item. Allow continues to D55 console approval (`bridge-approve.ps1`); Decline makes no changes. A chat reply is never the approval | No |
| S3 Execute | In dependency order: create required groups, create missing login accounts, create and associate vault users, apply approved vault-user updates, then reconcile memberships. Retain is a no-op | Yes |
| S4 Verify | Read back: login exists, vault user exists, login-to-user association, group membership, and each approved vault-user field. Audit result written | No |
| S5 Recover | Rollback in reverse order, with the dependency rules below. Recovery report | Yes |

**Dispositions (PRD D58, Harry 2026-11-16).** Reconciliation, not creation only.

| Kind | Dispositions | Note |
|---|---|---|
| Login account | `Create`, `Skip` | An existing login is never enabled, changed or deleted (D55 f) |
| Vault user | `Create`, `Update`, `Skip` | `Update` changes a user the bridge did not create |
| Group | `Create`, `Skip` | Existing group is reused only when uniquely resolved |
| Membership | `Add`, `Remove`, `Retain` | `Remove` takes away a membership the bridge did not add |

`Skip` and `Retain` mean "exists and already correct, no change"; they are what the current plan output calls `REUSE`. They never mean "could not be handled": that still fails the whole plan, which is the meaning of the "no Skipped status" rule in the next section. For `Update` and `Remove` the plan lists each item with before and after, the journal keeps the before state, and rollback restores it. A group can be treated as a complete list only when its optional `membersComplete` marker is true; absent or false means additive reconciliation only and no `Remove`.

**Build order (approved by Harry, 2026-11-16, PRD D58):** (1) membership management; (2) vault user on an existing login; (3) login account creation; (4) vault user on a newly created login; (5) end-to-end provisioning; (6) verification; (7) rollback validation. Each step is usable alone and reuses the earlier ones.

#### Stop A design: D58 credential and reconciliation chain

This is the retained Stop A design record. The bounded offline implementation is approved; it does not authorize a live spike. D60's demo-only calculated temporary value is the narrow exception to the earlier WP5 credential-method discussion; this design and its report contain no derived credential value.

The login identifier uses D60's first-initial plus last-initial formula in lowercase; D60 uses the same formula for the temporary value. No value is calculated or printed here.

**Optional blueprint fields**

| Field | Proposed shape and semantics | Absent-field behavior |
|---|---|---|
| `peopleToProvision` | Optional array of objects containing only `name`. The login identifier is calculated from that name under D60; no login identifier or credential is supplied by the blueprint. Names must be unique after the existing normalization rules. | No person-specific login or vault-user reconciliation is requested; existing blueprints behave as today. |
| `usersAndGroups` | Keep the current optional PRD shape with required `group` and `members`. Member names may refer to a name in `peopleToProvision` or to an existing vault user. Resolution across both sources must yield one person; missing or ambiguous names fail the whole plan with `E_MEMBER_NOT_FOUND` listing every unresolved name. | No group or membership reconciliation is requested; existing blueprints behave as today. |
| `usersAndGroups[].membersComplete` | Optional Boolean. `true` declares that group's `members` array authoritative and permits planning `Remove` for existing members omitted from it. `false` or absent means the list is additive only; plan `Add` or `Retain`, never `Remove`. | No removals are planned. |

A calculated-identifier collision between any two people fails the entire plan before approval or writes. A name that is missing or resolves to multiple candidate people also fails the entire plan; it is not treated as `Skip`.

**Per-person SECURITY CHANGES plan**

| Plan field | Required contents |
|---|---|
| Person | Blueprint person name. |
| Login | D60-calculated login identifier and `Create` or `Skip`. A missing or ambiguous lookup is a plan error. |
| Vault user | Resolved vault-user name and `Create`, `Update` or `Skip`, separate from the login disposition. |
| Association | Planned login-to-vault-user association; for a new vault user, the exact login it will be associated with. |
| Memberships | Each group and `Add`, `Remove` or `Retain`, with before and after for changes. Group disposition is separately `Create` or `Skip`. |
| D60 temporary value | The calculated value is displayed per person in the actual D60 plan. This design report includes no value. The value is not journaled or logged and is recalculated when needed. |
| Decision | `Review the SECURITY CHANGES above. Select Allow to continue to the required console approval, or Decline to make no changes.` Allow is not approval; `bridge-approve.ps1` remains the D55 approval act. |

The separate console approval wording must show counts for login `Create`/`Skip`, vault-user `Create`/`Update`/`Skip`, group `Create`/`Skip`, and membership `Add`/`Remove`/`Retain`. The plan fails as a whole on an initials collision, unresolved or ambiguous person, unsupported update, or stale before-state; it must not produce a partial apply.

**Journal records**

| Kind | Record |
|---|---|
| Login account | Non-secret calculated identifier, server-wide scope, planned account type/license selection, created-by-bridge flag, and that it was absent before a `Create`. Never record the D60 temporary value. |
| Vault user | User ID, associated login identifier, disposition and created-by-bridge flag. For `Update`, record the before and planned after values of every field the approved plan changes. |
| Group | Group name and ID, disposition, and created-by-bridge flag; `Create` records that the group was absent before apply. |
| Membership | Group and member identity, disposition, and before/after membership state. `Add` is false-to-true; `Remove` is true-to-false; `Retain` is true-to-true and has no write. |

**Apply, readback and rollback**

| Order | Apply action | Required readback |
|---|---|---|
| 1 | Recheck all planned before-states; fail stale before writing. Create only missing groups. | Group exists uniquely by name. |
| 2 | Create only missing server-wide login accounts listed by the approved plan. Never modify a reused login. | Login exists uniquely under the planned identifier. |
| 3 | Create missing vault users and associate each to the planned existing or newly created login. | Vault user exists and `GetLoginAccountOfUser` resolves to the planned login. |
| 4 | Apply only itemized vault-user updates. This is blocked pending a reflected persistence member for user updates (see reflection table). | Every changed field equals the approved after-state. |
| 5 | Apply membership `Add` and `Remove`; `Retain` performs no write. | Every planned group contains exactly the expected members for the declared completeness mode. |

Permissions and roles remain outside this Stop A proposal.

Rollback uses journaled before/after state in reverse dependency order: undo applied membership changes first (remove bridge-added memberships and restore memberships removed by apply); restore an updated vault user's before-state only if its current state still matches the journaled after-state; remove a bridge-created group only after its bridge-created memberships are removed and it has no other dependencies; remove a bridge-created vault user only when dependency checks pass; remove a bridge-created server login last, only after its vault user is removed and other-vault use can be ruled out. A reused login is never changed or deleted. If a current value differs from the journaled after-state or a dependency cannot be ruled out, fail closed and retain the item.

**API reflection**

Every present member below is **signature confirmed; runtime behaviour not verified** against `IngestionPropertiesMfiles\Interop.MFilesAPI.dll`, version 7.0.0.0. Parameter names are included where exposed by reflection.

| Purpose | Exact member and reflection result |
|---|---|
| Find/list server-wide logins | `METHOD MFilesAPI.LoginAccount MFilesAPI.IServerLoginAccountOperations.GetLoginAccount(in System.String AccountName)`; `METHOD MFilesAPI.LoginAccounts MFilesAPI.IServerLoginAccountOperations.GetLoginAccounts()` |
| Create/remove server-wide login | `METHOD System.Void MFilesAPI.IServerLoginAccountOperations.AddLoginAccount(in MFilesAPI.LoginAccount LoginAccount, in System.String Password)`; `METHOD System.Void MFilesAPI.IServerLoginAccountOperations.RemoveLoginAccount(in System.String AccountName)`. The second `AddLoginAccount` argument is named `Password` and is a `System.String`; its runtime acceptance and policy effects are not verified. |
| Login fields and enum | `PROPERTY System.String MFilesAPI.ILoginAccount.AccountName {get}`; `PROPERTY System.String MFilesAPI.ILoginAccount.DomainName {get;set}`; `PROPERTY System.String MFilesAPI.ILoginAccount.UserName {get;set}`; `PROPERTY MFilesAPI.MFLoginAccountType MFilesAPI.ILoginAccount.AccountType {get;set}`; `PROPERTY MFilesAPI.MFLicenseType MFilesAPI.ILoginAccount.LicenseType {get;set}`. `MFLoginAccountTypeMFiles=1`; `MFLoginAccountTypeWindows=2`. These signatures do not establish which fields are required or how account names are constructed. |
| Find/read vault users | `METHOD MFilesAPI.UserAccounts MFilesAPI.IVaultUserOperations.GetUserAccounts()`; `METHOD MFilesAPI.KeyNamePairs MFilesAPI.IVaultUserOperations.GetUserList()`; `METHOD MFilesAPI.UserAccount MFilesAPI.IVaultUserOperations.GetUserAccount(in System.Int32 UserID)`; `METHOD MFilesAPI.UserAccounts MFilesAPI.IVaultUserOperationsEx.SearchForUserAccount(in System.String AccountName)` |
| Create/map/remove vault users | `METHOD MFilesAPI.UserAccount MFilesAPI.IVaultUserOperations.AddUserAccount(in MFilesAPI.UserAccount User)`; `METHOD MFilesAPI.LoginAccount MFilesAPI.IVaultUserOperations.GetLoginAccountOfUser(in System.Int32 UserID)`; `METHOD System.Void MFilesAPI.IVaultUserOperations.RemoveUserAccount(in System.Int32 UserID)`; `PROPERTY System.String MFilesAPI.IUserAccount.LoginName {get;set}` |
| User fields | `PROPERTY System.Int32 MFilesAPI.IUserAccount.ID {get;set}`; `PROPERTY MFilesAPI.MFUserAccountVaultRole MFilesAPI.IUserAccount.VaultRoles {get;set}`; `PROPERTY System.Boolean MFilesAPI.IUserAccount.Enabled {get;set}`; `PROPERTY System.Boolean MFilesAPI.IUserAccount.InternalUser {get;set}`; `PROPERTY System.Int16 MFilesAPI.IUserAccount.VaultLanguage {get;set}` |
| Create/read/remove groups | `METHOD MFilesAPI.KeyNamePairs MFilesAPI.IVaultUserGroupOperations.GetUserGroupList()`; `METHOD MFilesAPI.UserGroupAdmin MFilesAPI.IVaultUserGroupOperations.GetUserGroupAdmin(in System.Int32 UserGroupID)`; `METHOD MFilesAPI.UserGroupAdmin MFilesAPI.IVaultUserGroupOperations.AddUserGroupAdmin(in MFilesAPI.UserGroupAdmin UserGroup)`; `METHOD System.Void MFilesAPI.IVaultUserGroupOperations.RemoveUserGroupAdmin(in System.Int32 UserGroupID)` |
| Read/change membership | `PROPERTY MFilesAPI.IDs MFilesAPI.IUserGroup.Members {get;set}`; `METHOD System.Void MFilesAPI.IVaultUserOperationsEx.AddMemberToUserGroup(in System.Int32 UserGroup, in System.Int32 MemberID)`; `METHOD System.Void MFilesAPI.IVaultUserOperationsEx.RemoveMemberFromUserGroup(in System.Int32 UserGroup, in System.Int32 MemberID)` |
| User update persistence | Step 9e reflection finds `METHOD System.Void MFilesAPI.IVaultUserOperations.ModifyUserAccount(in MFilesAPI.UserAccount User)`. The earlier persistence-route conclusion is superseded. Runtime persistence is Not verified. General blueprint `Update` remains deferred. |

**Live-spike-only evidence:** account lookup and matching semantics; login object construction and required fields; server acceptance of the D60 calculated value and applicable policy; license-seat impact; vault-user creation and login association behavior; a supported vault-user update persistence path; group and membership persistence; whether readback detects stale or externally changed values; safe rollback dependency checks, especially other-vault login use and user dependencies; and end-to-end console approval, apply, readback and rollback behavior on the target M-Files version. D55(g) is no longer a gate (amended 2026-11-17).

**Demo credentials (PRD D60). Demo-only convention, not for production.** D60 determines the login identifier and temporary value from the person's initials; any calculated identifier collision fails the plan. The plan displays, per person, the calculated login identifier, vault user, memberships and D60 temporary value, followed by Allow or Decline. No credential prompt or entry is needed. Allow proceeds to the unchanged D55 console approval; Decline makes no changes. The value is not written to the journal or a log and is recalculated when needed. The WP5 section above ("Non-negotiable boundary", options 1 to 3) predates D60; D60's narrow demo exception applies only to its calculated value. M-Files may accept or reject the submitted value. Password policy is not a bridge responsibility. The two-character value's acceptance is Not verified.

#### Rollback dependency handling

Rollback works only from the journal. It removes items the bridge created and restores the before-state of journaled changes to pre-existing vault users or memberships. Order is the reverse of S3. Every rule fails closed: when a dependency cannot be ruled out, the item is kept and reported. All API behaviour below is **not verified**.

| Step | Item | Removed only if | Blocked when | On block |
|---|---|---|---|---|
| 1 | Permission or ACL entry | The journal shows the bridge added it | The entry was changed since apply | Keep, report `E_READBACK` difference |
| 2 | Membership | For apply `Add`, the journal shows the bridge added it; for apply `Remove`, current state still matches the journaled after-state so the prior membership can be restored | Current membership differs from the journaled after-state | `E_READBACK`; keep and report |
| 3 | Group | The bridge created it and it has no members left | It has a member the bridge did not add, or a workflow, ACL or permission still refers to it | `E_IN_USE`, name what uses it |
| 4 | Vault user | If created by the bridge, steps 1 to 3 leave it with no bridge-created dependency; if updated, current fields still match the journaled after-state so the before-state can be restored | It has a membership the bridge did not add; it is referenced by an ACL, assignment or workflow permission; it has created, modified or checked out an object; current fields differ from the journaled after-state; whether the API can report these is unknown | `E_IN_USE` or `E_READBACK`; keep the user; do not go on to its login |
| 5 | Login account | The bridge created it, its vault user was removed in step 4, and no other vault on the server has a user on that login | Any other vault uses it; it has been used to log in and that cannot be ruled out; its vault user was kept | Keep; report; Harry decides (disable or leave) |

Further rules:
- A reused login is never changed or deleted. A pre-existing vault user is changed only for an itemized `Update`; a pre-existing membership is changed only for an itemized `Remove`, and rollback restores its journaled before-state.
- An item already absent is reported `W_ALREADY_ABSENT`, not an error.
- A block on one person does not stop rollback of other people; the journal ends `partiallyRolledBack` with a recovery report that lists, per item: removed, already absent, or kept and why.
- A child is never left without its parent: if a vault user is kept, its login is kept.
- Rollback has its own console approval, as today.

#### Vault-user acceptance tests

Defined, not run. `ZZ_SPIKE_` names, `testVault`, Admin online confirmed first. "Counts" needs user and group counts, which `vault_status` may not report today (not checked).

| # | Test | Pass when |
|---|---|---|
| VU-1 | Plan, vault user already exists | Item is `REUSE`; no create listed |
| VU-2 | Plan, vault user missing, login exists | Vault user `CREATE`, login `REUSE`, shown separately |
| VU-3 | Plan, login missing | Per the approved credential option: login `CREATE`, or the whole plan fails with a named error. Never silent |
| VU-4 | Plan, name matches two users or two logins | Whole plan fails; every ambiguous name listed |
| VU-5 | Dry run | Nothing written; user and group counts unchanged |
| VU-6 | Apply with no console approval, or with only a chat "allow" | Refused, `E_NOT_APPROVED` |
| VU-7 | Approved apply | Vault user created on the planned login; journal holds its ID and login name and no credential |
| VU-8 | Readback, existence and association | User exists; the login read back for that user is the planned one |
| VU-9 | Readback, memberships | User is in every planned group; members that existed before are unchanged |
| VU-10 | Tamper: remove one membership by hand in Admin | Readback reports that membership as a mismatch |
| VU-11 | Plan again after apply | Everything `REUSE`; zero creates |
| VU-12 | Vault changed between plan and apply (user created by hand) | `E_PLAN_STALE`; nothing written |
| VU-13 | Approved rollback, clean case | Bridge-added memberships removed, memberships removed by apply restored, updated users restored, then bridge-created users and logins removed when safe; reused logins untouched |
| VU-14 | Rollback with a dependency (extra membership added by hand, or an object created by that user) | That user is kept with `E_IN_USE` and the reason; nothing else of theirs removed; other people still rolled back |
| VU-15 | Pre-existing vault user in the same plan | Changed only by an itemized `Update`, with before-state journaled and restored by rollback; never removed |
| VU-16 | Secret scan of blueprint, plan, journal, logs, report | No secret value outside the D60-permitted calculated plan display; no secret in journal/log; no key or token |
| VU-17 | Effective access (manual, Harry). Assign a Concurrent user license to the spike login first, if the login needs one | Logged in as the new user, Harry sees what the group permits and nothing more |

Login-account acceptance tests are not defined yet; they follow approval of this Stop A design and D55 condition (g).

#### Future provisioning-platform considerations (not demo requirements, PRD D59)

Recorded so they are not lost and do not block the demo. None of these is a reason to reject a demo design.

| Topic | Demo decision | For a future platform to decide |
|---|---|---|
| Initial password | Calculated from the initials, shown in the plan (D60) | Generation, complexity, forced change at first use, delivery to the end user |
| Login identifier | First and last initial (D58) | Naming standard, collisions at scale, directory or identity-provider accounts |
| Authentication type | M-Files authentication | Windows, federated or identity-provider logins |
| Reconciliation | Create, Update, Remove, Skip on `testVault` | Change control, drift detection, who may remove access |
| Approval | One administrator, console approval file | Separation of duties, multi-person approval, audit retention |
| Scope | One server, one vault | Shared servers, license management, many vaults |

### SECURITY CHANGES plan and approval

**Target architecture:** a security plan is separate from a workflow plan and contains a disclosure-only `SECURITY CHANGES` section with counts for login accounts, vault users, groups, and memberships. It uses D58 dispositions per item; `Skip` and `Retain` mean already correct and are not failed or unresolved items. Example shape, with no identity data:

```text
SECURITY CHANGES
Login accounts: CREATE n, SKIP n
Vault users: CREATE n, UPDATE n, SKIP n
Groups: CREATE n, SKIP n
Memberships: ADD n, REMOVE n, RETAIN n

Per person
[person name]: login [identifier] [CREATE or SKIP]; vault user [CREATE, UPDATE or SKIP]
[group name]: membership [ADD, REMOVE or RETAIN], with before/after for changes
```

The plan is disclosure only: its D60 Allow or Decline review is not an approval. Allow continues to the separate human approval through `bridge-approve.ps1`; Decline makes no changes. The security approval wording names all D58 disposition counts. Approval verifies the plan, displays its scope, requires the vault name to be typed in the interactive console, and writes a single-use approval file. Target wording: `Approve SECURITY CHANGES in testVault: login accounts [Create/Skip counts], vault users [Create/Update/Skip counts], groups [Create/Skip counts], memberships [Add/Remove/Retain counts].`

**Current implementation status:** the generic approval mechanism exists in code but security-specific planning and wording do not. Code inspection confirmed the current approval script checks the plan and target, invokes read-only verification/status, requires the typed vault name, and writes a single-use file valid for 15 minutes. Apply validates the approval path/name and link status, plan ID, action, vault name and GUID, plan fingerprint or journal hash, expiry, approving Windows user, and single-use marker. This step only inspected the scripts; the approval flow was not run. A security plan must use the approval file from `bridge-approve.ps1`, not chat or a plan screen.

Under D55 and D58, a missing login or vault user is planned as `Create`, not silently omitted. The plan distinguishes each disposition and receives separate console approval. Ambiguous or unresolved identity matching fails the whole plan; do not guess a match or apply a partial security plan.

### Apply, readback, and rollback

**Target architecture:** only after the capability is approved, recheck all before-states, create required groups, create missing server logins, create and associate vault users, apply itemized vault-user updates, then reconcile memberships. Permissions and roles are outside this Stop A proposal. Readback verifies login existence, vault-user existence, association, group existence, every membership, and approved user fields.

Rollback uses journal evidence to remove bridge-created items and restore before-state for approved updates to existing vault users and approved membership removals. It never modifies or deletes an existing login. Whether deleting a bridge-created login remains safe after a user has used it is **Unverified**. Proposed rule: fail closed; if use, active sessions, or dependencies cannot be ruled out, do not delete or disable it; report rollback blocked and request Harry's separate decision. The API's ability to establish historical use is unverified.

**Current implementation status:** user/login apply, readback, and rollback are not implemented; the capability is Level 0 and design approval is pending Harry. The proposed order and safety rules are not evidence of working behavior.

### Security classification

**Target architecture:** server-level security track: login-account creation, vault-user creation, authentication, password policy, identity-provider settings, and vault creation. Vault-level track: groups, memberships, workflow permissions, transition permissions, and assignments. Mapping an existing login into a vault as a vault user is **Unverified** as to whether it is vault-level or server-level.

**Current implementation status:** all listed security operations are unimplemented and unverified for this bridge. User/login provisioning is permitted by D55 within its limits, but remains Level 0 and design approval is pending. The classification of login-to-vault mapping remains unresolved.

### Demo position and disclosed fallback

**Target architecture:** for Thursday 2026-11-19, AI proposes, then blueprint, plan, approval, apply, readback, and rollback; the bridge performs approved work. Manual provisioning is neither a prerequisite nor an implicit or silent fallback.

**Current implementation status:** reported Level 4 coverage on M-Files 26.10: object types, property definitions, classes, workflow shells, states, and transitions. Implicit-class properties, entry-transition checking/planning, and user-group checking/planning are Level 2 with offline fixtures and mocks only; live plans are unverified, and both entry-transition and user-group apply remain guarded closed. Numeric conditions, transition permissions, threshold rule, and state icons remain Level 0. User and login provisioning remains Level 0; Design only; Not implemented; design approval pending (Harry).

If provisioning is not proven before the demo freeze, Harry's D55 fallback is to create the users by hand and say so openly. This is a fallback, not a prerequisite or an automated bridge action. The cutoff is the demo freeze; this document does not infer a date beyond the PRD.

#### Stop B design: D58 step 6, live pass

**Status:** Harry approved the Stop B design and the first-pass values. Step 8a runs offline. The live pass remains unapproved. Maturity stays Level 2.

##### Real adapter

The adapter uses only members reflected in D58 steps 4 and 5. Each adapter method makes one COM call. The adapter does not retry, fall back, or guess.

| Adapter method | One reflected COM member | Use |
|---|---|---|
| `ReadServerLogins` | `IServerLoginAccountOperations.GetLoginAccounts()` | Read the server login list. |
| `ReadVaultUsers` | `IVaultUserOperations.GetUserAccounts()` | Read the vault user list. |
| `ReadUserGroups` | `IVaultUserGroupOperations.GetUserGroupList()` | Read group names. |
| `ReadUserGroup` | `IVaultUserGroupOperations.GetUserGroupAdmin(UserGroupID)` | Read one group after name resolution. |
| `ReadGroupMembers` | `IUserGroup.Members` getter | Read membership after group name resolution. |
| `CreateLogin` | `IServerLoginAccountOperations.AddLoginAccount(LoginAccount, String)` | Create one approved login. |
| `CreateVaultUser` | `IVaultUserOperations.AddUserAccount(UserAccount)` | Create one vault user. |
| `ReadUserLogin` | `IVaultUserOperations.GetLoginAccountOfUser(UserID)` | Verify the association. |
| `CreateGroup` | `IVaultUserGroupOperations.AddUserGroupAdmin(UserGroupAdmin)` | Create an approved group. |
| `AddMembership` | `IVaultUserOperationsEx.AddMemberToUserGroup(Int32, Int32)` | Add one approved membership by resolved group ID and member ID. Signature confirmed; runtime behaviour not verified. |
| `RemoveMembership` | `IVaultUserOperationsEx.RemoveMemberFromUserGroup(Int32, Int32)` | Remove one journaled membership by resolved group ID and member ID. Signature confirmed; runtime behaviour not verified. |
| `RemoveVaultUser` | `IVaultUserOperations.RemoveUserAccount(UserID)` | Remove one journal-owned vault user. |
| `RemoveGroup` | `IVaultUserGroupOperations.RemoveUserGroupAdmin(UserGroupID)` | Remove one journal-owned group. |
| `RemoveLogin` | `IServerLoginAccountOperations.RemoveLoginAccount(AccountName)` | Remove one journal-owned login by name. |

The signatures are confirmed in the step 4 and step 5 reports. Runtime behavior is not verified.

Reflection confirms these fields:

| Object | Reflected fields |
|---|---|
| `LoginAccount` | `AccountName` is get-only. `UserName`, `DomainName`, `AccountType`, and `LicenseType` are get/set. |
| `UserAccount` | `AccessControlList`, `Enabled`, `ID`, `InternalUser`, `LoginName`, `VaultLanguage`, and `VaultRoles`. |
| `UserGroupAdmin` | `UserGroup`, `AccessControlList`, `ExternalRepositoryName`, `ExternalRepositorySubjectID`, and `SemanticAliases`. |
| `UserGroup` | `ID`, `Members`, and `Name`. |

The DLL does not establish required fields, account-name construction, password policy, two-character password acceptance, or required vault roles. Harry approved the first-pass values below. API acceptance is Not verified.
Case-insensitive login-name lookup is Not verified.

Reflection confirmed public parameterless constructors for `LoginAccountClass`, `UserAccountClass`, and `UserGroupAdminClass` in D58 step 7. Signature confirmed; runtime behaviour not verified.

Resolve each object by name before the adapter passes its API identifier to a reflected method. Do not look up an object by API identifier.

##### Approved first-pass values

Harry approved these values for the first live pass. Runtime API behavior is Not verified.

| Object | Field | First-pass value |
|---|---|---|
| Login account | Authentication | M-Files authentication. |
| Login account | `UserName` | Calculate the D60 identifier at run time. Do not store it in the run record or evidence file. |
| Login account | `DomainName` | Empty. |
| Login account | `FullName` | The person name. |
| Login account | Email | Empty. |
| Login account | `LicenseType` | `None`. |
| Login account | Server roles | `None`. Never assign System administrator. |
| Login account | Enabled | `true`. |
| Login account | `AccountName` | Do not set. The API property is read-only. |
| Vault user | `LoginName` | The login account created in the same run. |
| Vault user | Vault roles | `None`. |
| Vault user | Internal user | `true`. |
| Vault user | Enabled | `true`. |
| Group | Fields | Not applicable. The first live pass has no group or membership. |

Keep all first-pass field values in one block. The validator accepts `not applicable` only for `AccountName`, `DomainName`, `EmailAddress`, and the unused group block. The validator rejects empty strings, placeholders, and unknown values.

```text
UNVERIFIED:
  LoginAccount:
    AccountName: not applicable
    UserName: runtime
    DomainName: not applicable
    EmailAddress: not applicable
    AccountType: MFLoginAccountTypeMFiles
    LicenseType: MFLicenseTypeNone
    ServerRoles: MFLoginServerRoleNone
    Enabled: true
  UserAccount:
    LoginName: runtime
    VaultRoles: MFUserAccountVaultRoleNone
    InternalUser: true
    Enabled: true
  UserGroupAdmin: not applicable
```

The login builder sets `UserName` from the calculated identifier at call time. The login builder does not set `AccountName`. The vault-user builder does not set `VaultLanguage`.

The bridge maps `not applicable` to an empty API value only for `DomainName` and `EmailAddress`. The bridge does not set `AccountName`. The bridge does not set a language value.

Harry selected the existing plan and journal formats for step 8a. The run record and evidence file do not store the runtime identifier or temporary value.

The first-pass validator returns `E_UNVERIFIED_PROVISIONING_FIELDS` for a placeholder or an unsupported value. The validator also rejects an empty value when the block does not say `not applicable`.

> "Default Language is a non-goal for D58. The bridge does not set a language value and accepts the M-Files default behaviour. No language mapping or numeric language identifier is required for D58."

> "Account Name is a spike-discovery item. The bridge does not infer Account Name behaviour. The first live execution captures evidence of the actual M-Files behaviour. Possible outcomes: M-Files generates Account Name automatically; M-Files requires Account Name to match User Name; M-Files rejects the object and returns a validation error. The bridge stops on the first error, redacts passwords, captures evidence and reports the result."

The D60 temporary value is calculated only for a login with `Create`. The plan displays it only for that login. Apply recalculates it at call time. Apply passes it directly to `AddLoginAccount`. The journal, logs, and reports do not store it.

##### First live pass

Run the first spike from an interactive PowerShell 7 console. Use one new person whose name starts with `ZZ_SPIKE_`. Use no group and no membership. Use one fresh plan.

| Order | Action | Stop condition |
|---|---|---|
| 1 | Check the blueprint offline. | Stop on any checker error. |
| 2 | Record Harry's design approval. | Stop if the approval is missing. |
| 3 | Ask Harry to confirm that M-Files Admin is online. | Record the answer. Stop on `No`. |
| 4 | Run `vault_status` and confirm the `testVault` name and recorded GUID. | Stop on a name or GUID mismatch. |
| 5 | Capture baseline counts, users, logins, groups, memberships, and metadata version. | Stop if the inventory is incomplete. |
| 6 | Plan one login and one vault user. | Stop unless both items are `Create`, no group is present, and no name conflict exists. |
| 7 | Record the vault user name, login full name, and plan ID in `docs/`. | Do not record a login identifier or D60 value. |
| 8 | Approve the plan with `bridge-approve.ps1`. | Stop without a valid single-use approval. |
| 9 | Apply once through the deliberate guard. | Stop on the first error. Do not retry or try another value. |
| 10 | Read back the login, vault user, and association. | Stop on a mismatch. |
| 11 | Plan the same blueprint again. | Require login `Skip` and vault-user `Skip`. |
| 12 | Approve rollback with `bridge-approve.ps1 -Rollback`. | Stop without a valid rollback approval. |
| 13 | Roll back the journal-owned login and vault user. | Stop on an unexpected error. |
| 14 | Capture after-counts and inventories. | Compare them with the baseline. |

If the initial inventory contains the proposed login or vault user, stop before apply. Harry must approve a new name in a separate run.

The plan stops with `E_LOGIN_NAME_CONFLICT` if another account has the same full name.

The adapter makes one attempt per call. The adapter does not retry. The apply path stops forward work on the first error and reports the error text with secrets redacted. A separate rollback approval permits recovery of confirmed bridge-created items. Do not retry or use another value in that run.

Password policy is not a bridge responsibility. The bridge submits the planned password. If M-Files rejects it, the bridge captures the API error text, redacts the password, reports the error, and stops.

##### Guard opening and closure

The production security guard stays closed by default. Configuration and environment variables cannot open it.

The apply, readback, and rollback commands require a deliberate interactive `-OpenProvisioningGuard` act. The command must verify an interactive PowerShell 7 console and require Harry to type `testVault`.

The command opens an in-memory guard for one command. A `finally` block closes the guard after success or error. A later command requires a new deliberate act.

Treat each apply, readback, and rollback command as a separate guarded run.

`bridge-approve.ps1` remains the plan or rollback approval act. Guard opening is not approval. Chat text is not approval.

##### Pre-flight checks

Code checks each machine-checkable condition. Harry records each human answer against the plan before any write.

| Rule | Pre-flight check |
|---|---|
| D55(a) | Resolve each login and vault user by name. Plan only `Create` or `Skip`. Recheck every before-state before apply. |
| D55(b) | Require a valid single-use approval from `bridge-approve.ps1`. Require the typed vault name. |
| D55(c) | Require a separate `SECURITY CHANGES` plan. Reject metadata or workflow items. Include counts in approval wording. |
| D55(d) | Reject secret fields in the blueprint, journal, log, and report. Apply the D60 plan-display exception only to a `Create` login. |
| D55(e) | Require a reflection record for each COM member and each object factory before implementation. |
| D55(f) | Require journal ownership before rollback. Reject login update, enable, or removal unless the bridge created that login. |
| D55(g) | Not a gate (amended 2026-11-17). Do not ask for or record a D55(g) answer. Server sharing and license seats are the administrator's concern. |
| D55(h) | Require Harry's recorded design approval before implementation. Do not claim support above Level 2 before live proof. |
| Rule 1 | Require vault name `testVault` and a GUID match with the recorded `testVault` GUID. |
| Rule 2 | Default to dry run. Permit writes only through approved apply or rollback commands. |
| Rule 3 | Reject changes to an item that the journal does not mark bridge-created. |
| Rule 4 | Reject calls to `build-acme-solution.ps1`, `test-acme-solution.ps1`, and `push-to-vault.ps1`. |
| Rule 5 | Reject writes or deletes under `ProvisioningAI`. Do not use that frozen tool in this pass. |
| Rule 6 | Reject password, key, token, or connection-string fields outside the D60 plan-display exception. |
| Rule 7 | Reject login enable or update actions. Reject add-in changes. |
| Rule 8 | Restrict runtime writes to the approved plan, journal, and approval paths. Do not run Git commands. |
| Rule 9 | Reject writes to `docs/PRD.md` and `docs/ARCHITECTURE.md`. |
| Rule 10 | Require the ASCII check after any PowerShell edit. No PowerShell file changes occur during the live pass. |
| Rule 11 | Resolve every object by name. Use returned IDs only for the reflected API call. |
| Rule 12 | Require exactly one `ZZ_SPIKE_` person. Reject customer names, rules, groups, and memberships. |
| Rule 13 | Ask Harry to confirm M-Files Admin is online before the first vault-connected command. Record the answer. Stop on `No`. |

Code cannot verify D55(h) or Rule 13 without Harry. Harry records each answer, time, and plan ID before the first write.

##### Evidence and rollback

The run records each baseline and final measure. The run stores no password or temporary value.

| Evidence | Before apply | After rollback |
|---|---|---|
| `vault_status` counts | Record all returned counts. | Compare every returned count with the baseline. |
| Vault-user list | Record normalized names and non-secret fields. | Compare the list with the baseline. |
| Server-login list | Record full names and non-secret fields. Do not record account names. | Compare the list with the baseline. |
| Metadata version | Record the returned version. | Record the returned version and its delta. |
| Groups and memberships | Record every group name and its members. | Compare every group and membership with the baseline. |

Matching counts and normalized lists show that the captured provisioning state returned to baseline. They do not prove that every vault datum is unchanged. Metadata-version behavior is Not verified. Report its delta; do not use equality as the only rollback test.

Use the step 5 journal and rollback rules. The journal alone proves ownership. Roll back memberships first, then vault users, groups, and logins.

If `RemoveUserAccount` returns `E_IN_USE`, keep the vault user and its login. Mark the journal `partiallyRolledBack`. Roll back other safe items. Harry inspects the dependency in M-Files Admin and chooses whether to leave it or request a separately approved manual change.

Record the second plan ID and its `Skip` results. Do not apply the second plan.

##### Step 8b evidence file

Append each stage result to one file. Do not store a login identifier or a D60 value.

| Stage | Capture | File |
|---|---|---|
| 1. Plan | Plan ID, blueprint hash, target name and GUID, person name, and Create dispositions. | `docs\d58-step8b-evidence-{{PLAN_ID_APPLY}}.json` |
| 2. Approval | Apply approval status and time. Do not copy approval-file contents. | `docs\d58-step8b-evidence-{{PLAN_ID_APPLY}}.json` |
| 3. Login create | Call result, redacted error, and Account Name outcome category. | `docs\d58-step8b-evidence-{{PLAN_ID_APPLY}}.json` |
| 4. Vault-user create | Call result, vault-user name, and association result. | `docs\d58-step8b-evidence-{{PLAN_ID_APPLY}}.json` |
| 5. Readback | Unique login and vault-user results, plus the association match. | `docs\d58-step8b-evidence-{{PLAN_ID_APPLY}}.json` |
| 6. Second plan | `PLAN_ID_CHECK` and Skip dispositions for the login and vault user. | `docs\d58-step8b-evidence-{{PLAN_ID_APPLY}}.json` |
| 7. Rollback | Journal status and each rollback result, including `E_IN_USE` or `W_ALREADY_ABSENT`. | `docs\d58-step8b-evidence-{{PLAN_ID_APPLY}}.json` |
| 8. Final comparison | Before and after counts, normalized user names, login full names, groups, and metadata version. | `docs\d58-step8b-evidence-{{PLAN_ID_APPLY}}.json` |
| 9. Evidence index | Stage status and the list of captured measures. | `docs\d58-step8b-evidence-{{PLAN_ID_APPLY}}.json` |

Record login full names, not login account names. Record whether the login association matches, not its identifier. Compare the final counts and normalized lists with the baseline.

##### Facts and maturity

| Fact | Maturity if the live pass succeeds |
|---|---|
| Login creation applies once on the tested M-Files version. | Level 3 |
| Vault-user creation and login association apply once. | Level 3 |
| M-Files creates or accepts the Account Name as observed in the first pass. | Level 3 for the observed outcome only. |
| Readback confirms the login, vault user, and association. | Level 4 only after rollback also passes. |
| The second plan returns `Skip` for both items and writes nothing. | Level 4 only after rollback also passes. |
| Rollback matches pre-existing evidence and disables journal-owned person accounts without deleting their identities. | Level 4 |
| The D60 value is accepted by the login call. | Level 3 for call acceptance only. Authentication is Not verified. |
| Group and membership behavior. | Remains Level 2. Step 9h covers the real approval and command flow with mocks. The default refuses groups. Explicit `PersonGroup` and an open guard are required. Live behavior is Not verified. |

The pass does not prove password policy, a successful login, license capacity beyond Harry's answer, or production suitability.

##### Command order for Harry

Run the offline check first. Do not run a vault-connected command until Harry confirms M-Files Admin is online.

```powershell
pwsh -NoProfile -File scripts\bridge-check.ps1 -BlueprintPath "blueprints\spikes\provision-one-person.json"
```

Before the first vault-connected command, record Harry's design approval. Ask Harry: "Are the M-Files Admin tools online?" Wait for `Yes`. Stop on `No`.

After design approval and implementation, run these commands in order:

```powershell
# Ask Harry to confirm that M-Files Admin is online before this first vault-connected command.
pwsh -NoProfile -File scripts\bridge-apply.ps1 -Status -Json
pwsh -NoProfile -File scripts\bridge-plan.ps1 -BlueprintPath "blueprints\spikes\provision-one-person.json" -Json
# Record the first plan ID as PLAN_ID_APPLY.
pwsh -NoProfile -File scripts\bridge-approve.ps1 -PlanId "{{PLAN_ID_APPLY}}"
pwsh -NoProfile -File scripts\bridge-apply.ps1 -PlanId "{{PLAN_ID_APPLY}}" -Apply -ApprovalFile "{{APPLY_APPROVAL_FILE}}" -OpenProvisioningGuard -Json
pwsh -NoProfile -File scripts\bridge-apply.ps1 -Readback "{{PLAN_ID_APPLY}}" -OpenProvisioningGuard -Json
pwsh -NoProfile -File scripts\bridge-plan.ps1 -BlueprintPath "blueprints\spikes\provision-one-person.json" -Json
# Record the second plan ID as PLAN_ID_CHECK. Confirm Skip for both items. Do not apply it.
pwsh -NoProfile -File scripts\bridge-approve.ps1 -PlanId "{{PLAN_ID_APPLY}}" -Rollback
pwsh -NoProfile -File scripts\bridge-apply.ps1 -Rollback "{{PLAN_ID_APPLY}}" -Apply -ApprovalFile "{{ROLLBACK_APPROVAL_FILE}}" -OpenProvisioningGuard -Json
pwsh -NoProfile -File scripts\bridge-apply.ps1 -Status -Json
```

Use `PLAN_ID_APPLY` for the first plan. Use `PLAN_ID_CHECK` for the second plan. Type `testVault` each time a guarded command prompts. Do not run these commands before the spike is ready and Harry approves the live run.

##### Dialog observations for the Stop B values (Harry, M-Files Admin screenshots, 2026-11-16 23:43)

Source: three screenshots from Harry. The bridge made no call. Each row is "Observed in the dialog". Nothing is verified through the API.

| Dialog | Observed | Use |
|---|---|---|
| Login Account Properties (SamuelL, an existing M-Files login) | Username SamuelL. Authentication: M-Files authentication, with Password and Confirm password fields. Full name Samuel Lewis. Email empty. License type: **No license**. "Login account is disabled": not set. Server roles, "System administrator": not set. | The 10 existing M-Files logins show a blank License Type in the list. The dialog shows that blank means "No license". |
| Login Account Properties (XRXNA\\50594893, Harry's own Windows login) | Windows authentication. License type: Concurrent user license. "System administrator": set. | Harry's own login. The bridge must never change it. |
| User Properties, New User (vault user in testVault) | ID is new. A Login account list (the user picks an existing login). Full name follows the login. Vault language: Default language. All check boxes are empty by default: External user, User account is disabled, three "cannot create" limits, and ten Administrative rights (Full control, See and read all vault content, and others). A Permissions tab exists. | A vault user is made from an existing login. The dialog default grants no administrative right. |

Harry approved these proposed values for the first live pass. Runtime behavior remains Not verified.

| Item | Proposed value | Reason |
|---|---|---|
| Login authentication | M-Files authentication | The D60 password applies only to this type. |
| Login license type | No license for the first pass | Matches the 10 existing M-Files logins. Harry: the license type is an implementation detail. The bridge can assign a Concurrent user license later, for example when VU-17 needs a login. Whether a No license account can log in is Not verified. |
| Login server roles | None. Do not set System administrator. | Harry's own login is a system administrator. A spike login must have no server role. |
| Login disabled | No | Dialog default. |
| Login full name and email | Full name: the person name. Email: empty. | The existing logins show the same pattern. |
| Vault user: login | The login created in the same run | The New User dialog selects an existing login. |
| Vault user: language | Do not set. | Default Language is a non-goal for D58. |
| Vault user: check boxes | All empty (no administrative right, not external, not disabled, no limit) | Dialog default. |

Exact New User check box labels (transcribed from Harry's screenshot, 2026-11-17). The mapping to `MFUserAccountVaultRole` is Not verified.

| Group | Label |
|---|---|
| General | External user |
| General | User account is disabled |
| General | User cannot create documents or other objects |
| General | User cannot create or modify traditional folders |
| General | User cannot create or modify private views or notification rules |
| Administrative rights in vault | Full control of vault |
| Administrative rights in vault | See and read all vault content (including deleted objects) |
| Administrative rights in vault | See and undelete deleted objects |
| Administrative rights in vault | Destroy objects |
| Administrative rights in vault | Force undo checkout |
| Administrative rights in vault | Change permissions for all objects |
| Administrative rights in vault | Change metadata structure |
| Administrative rights in vault | Manage workflows |
| Administrative rights in vault | Manage user accounts |
| Administrative rights in vault | Manage common views and notification rules |

For the first live pass every box stays clear (Harry). `MFUserAccountVaultRoleNone` is 0.

Open for reflection: map each check box to a `MFUserAccountVaultRole` value, and say which check boxes have no enum value.

Scope decision (Harry, 2026-11-16 23:55): password policy is not a bridge responsibility. The bridge submits the password from the approved plan. M-Files accepts or rejects it. The bridge captures the error text that the API returns and reports it, without the password. The bridge does not define, check, enforce or audit a password policy. Whether the server accepts a two-character password is Not verified. The first live pass shows it. The password-policy investigation is removed from the open items. Not changed: the D60 demo convention and the rule that the first pass makes one attempt and stops on the first error.

VU-17 is not blocked. Harry can assign a Concurrent user license to the spike login when login validation is needed. A concurrent license is used only while the user is logged in (Harry's description; Not verified here).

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

**Requirement:** the workflow must permit an object with no current state to enter a state. Ordinary transition `from` remains a required non-empty string; `from: null` is rejected with `E_SCHEMA` and retains the WP0 baseline message.

- **API:** `IStateTransition.FromState` is a non-nullable `Int32`; `IStateTransitions.Add(Int32, StateTransition)` accepts the transition object. The discovery record notes M-Files represents the entry marker with state ID `0` ([discovering.md section 9.1](./reference/discovering.md#L551)); this is evidence of a marker, not a live setter test for this bridge.
- **Blueprint field:** optional workflow-level `entryTransition: { "name": "<transition name>", "to": "<state name>" }`. The target must name a state in the same workflow. The entry-transition name shares the whole-blueprint transition-name namespace. The object is manual-only and supports no alias. Ordinary transition `from: null` is not accepted.
- **Check / plan:** malformed entry objects, duplicate transition names, and targets not declared in that workflow produce `E_ENTRY_TRANSITION_INVALID`. The plan shows one transition item as `(no state) -> <state name>`. Check and plan evidence is offline only; the live plan is unverified.
- **Apply order:** the work item resolves the target state by name and keeps the no-state candidate in the single named constant `EntryTransitionNoStateIdUnverified`, marked unverified until a separately approved spike. The apply guard remains closed, so the candidate is not written.
- **Guard:** entry-transition apply remains disabled. No offline result, observed marker, or blueprint lifts the guard. Harry alone may lift it after separately authorizing and passing a disposable live spike on `testVault`, including apply, readback, rollback, and version recording; the guard may be changed only after that evidence and explicit approval are recorded.
- **Journal / readback:** no entry-transition journal or readback behavior is verified or enabled in this task. A later live spike must prove how to distinguish the entry transition from a normal transition and verify the target by name before this path is opened.
- **Rollback:** remove the bridge-created transition or its bridge-created workflow, then verify the entry is gone. Never remove an existing transition.
- **Graceful unsupported behavior:** fail closed before apply. Do not substitute an ordinary transition from a real state.
- **Tests:** offline: the existing Acme blueprint remains unchanged; ordinary transition `from: null` returns the exact WP0 `E_SCHEMA` result; entry target and name validation and plan display are covered by fixtures. The synthetic preparation blueprint is [entry-transition.json](../blueprints/spikes/entry-transition.json). No live spike was run.
- **Files changed in WP3:** schema, `bridge-check.ps1`, `bridge-plan.ps1`, `bridge-apply.ps1`, the entry-transition test and synthetic fixture, and this document plus [BLUEPRINT.md](./BLUEPRINT.md) and [DEMO-RUNBOOK.md](./DEMO-RUNBOOK.md).
- **Effort / risk:** Medium effort; medium risk because entry-state semantics and child rollback must be proven.

## 3. Groups and memberships (vault-level security)

**Target architecture:** groups provide permission targets for the Acme access rules. The recommended group names are `Contract Managers` and `Executive Management`; the blueprint declares each person's group membership. Membership is vault-level security, separate from the Employee `Role` property.

**Current implementation status:** Level 2; code written and tested with offline fixtures/mocks only; live plan and behavior unverified. `usersAndGroups` is checked and planned, while the apply guard remains closed. This work does not create users or logins. A separate live spike is required before claiming vault behavior.

- **API:** Reflection confirms `IUserGroup.AddMember(Int32)` and `IUserGroup.RemoveMember(Int32)`, plus the vault-level `IVaultUserOperationsEx.AddMemberToUserGroup(Int32, Int32)` and `RemoveMemberFromUserGroup(Int32, Int32)`. `IVaultUserOperations.GetUserList():KeyNamePairs`, `IKeyNamePair.Key`, and `IKeyNamePair.Name` are available for enumeration. The interop does not establish that the `Name` field is the canonical display name or provide a direct display-name-to-ID lookup. The live lookup contract remains unverified; do not use login names, aliases, or IDs in the blueprint as a workaround.
- **Blueprint fields:** optional top-level `usersAndGroups[]` in the PRD section 8 shape: `{ "group": "<group name>", "members": ["<person name>"] }`. No login names, email addresses, user IDs, aliases, credentials, or account creation fields. Omission preserves current blueprint behavior.
- **Check / plan:** `bridge-check` validates shape and rejects duplicate group/member declarations. `bridge-plan` resolves exact, normalized member names against `IVaultUserOperations.GetUserList().Name`; no login-name or ID fallback is used. Missing or ambiguous members fail the whole plan with `E_MEMBER_NOT_FOUND` and list every unresolved name. Multiple existing groups matching a group name fail with `E_USER_GROUP_AMBIGUOUS`. The `SECURITY CHANGES` section counts only groups and memberships; login-account and vault-user counts remain zero and no identities are created.
- **Approval wording / risk:** membership is a privilege change. A future live write requires a separate, explicit critical-risk approval listing counts and every group/member change. WP4 does not change `bridge-approve.ps1` or implement security-specific approval wording. Login and vault-user provisioning remains a separate capability with its own security plan and approval wording. The plan and chat are disclosure only.
- **Apply order:** group and membership apply is guarded closed with `E_USER_GROUP_APPLY_GUARD_CLOSED` pending a separately approved live spike. No login or vault-user creation and no workflow permission operation is in this capability.
- **Journal / readback:** no group journal, live readback, or rollback path is enabled or verified in WP4. A future live spike must prove these before the guard can change.
- **Rollback:** remove only bridge-created memberships, groups, vault users, and logins, as proven by journal ownership. Never remove a pre-existing user, login, group, or membership. Remove a created group only if empty and unreferenced. The safety of removing a login after use is unverified; follow the fail-closed proposal in the security operations section.
- **Graceful unsupported behavior:** until name resolution, persistence, permission effects, and rollback are proven, report `Not verified` or `Not supported by the current bridge` and refuse unsafe apply. Do not silently fall back to Admin work.
- **Tests:** offline: PRD shape, duplicate declarations, existing-group/member reuse, new-group plus existing-member planning, complete missing/ambiguous member reporting, group ambiguity, security fingerprint invalidation, and closed apply guard. Synthetic fixture: [user-groups.json](../blueprints/spikes/user-groups.json). No live plan or write was run.
- **Files changed in WP4:** schema, `bridge-check.ps1`, `bridge-plan.ps1`, `bridge-apply.ps1` (closed guard only), the focused test and synthetic fixture, and this document plus [BLUEPRINT.md](./BLUEPRINT.md) and [DEMO-RUNBOOK.md](./DEMO-RUNBOOK.md).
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
| Entry transition | Workflow | 1 | Yes, entry marker recorded in [discovering.md section 9.1](./reference/discovering.md#L551); write semantics unverified | `IStateTransition.FromState:Int32`; `IStateTransitions.Add(Int32, StateTransition)` | Optional workflow `entryTransition: { name, to }`; ordinary transition `from: null` remains `E_SCHEMA` | One item shown as `(no state) -> <state>`; offline only | Existing `transition` kind; journal behavior unverified | Guard closed | Live readback unverified | Live rollback unverified | Offline fixtures only; M-Files 26.10 DLL reflection only | medium | 2 |
| User groups with members | Organization | 1 | Yes, group membership is documented in [M-Files User groups](https://userguide.m-files.com/user-guide/latest/eng/User_groups.html); target behavior unverified | `IVaultUserGroupOperations.AddUserGroupAdmin(UserGroupAdmin)`; `IVaultUserOperationsEx.AddMemberToUserGroup(Int32, Int32)`; `RemoveMemberFromUserGroup(Int32, Int32)`; reflected, not verified at runtime | Optional `usersAndGroups[].group`, `members[]`, and `membersComplete`; one person in the explicit profile | Real planner tested offline; second pass gives account/group Skip and membership Retain | Journal kinds `login`, `vaultUser`, `group`, `membership`; explicit `PersonGroup` marker | Default closed; one new person, group, and member only with explicit profile, open guard, and console approval | Real wrapper tested with mocks; four entries and membership-set check | Remove owned member; retain empty group; disable owned accounts; partial-intent recovery tested offline | Step 9h gate and mock coverage; no live group test | critical | 2 |
| Numeric conditions and transition permissions | Workflow | 1 | Yes, state preconditions, transition permissions, and automatic triggers are documented; their combination on a manual transition is unverified ([State conditions](https://userguide.m-files.com/user-guide/latest/eng/State_conditions.html), [transition permissions](https://userguide.m-files.com/user-guide/latest/eng/State_transition_permissions.html), [trigger](https://userguide.m-files.com/user-guide/latest/eng/workflow_state_transition_trigger.html)) | `IStateAdmin.Preconditions:StateConditions`; `StateConditions.PropertyConditionsDefinition` absent; `IStateTransition.TriggerCriteria:SearchConditions`; `IStateTransition.AccessControlList:AccessControlList`; `IAccessControlEntry.IsGroup`, `UserOrGroupID` | Optional transition `condition`, `permissions.groups` | Exact predicate and groups by name; refuse unproven manual enforcement | Existing `transition` extended; group entries above | Only after a spike proves manual condition plus group permission | Compare predicate, ACL group names, and manual mode | Reverse only bridge-created rules; remove refs before bridge-added membership | No live test; M-Files 26.10 DLL reflection only | critical | 0 |
| State icons | User experience | 1 | Yes, historical readback reports icons on built-in States items ([discovering.md section 39](./reference/discovering.md#L3473)); target write behavior unverified | `IValueListItem.Icon:Byte[]`; `GetIconAsPNG(Int32, Int32)`; no matching member on the other reflected surfaces | Optional semantic `state.icon` | Resolve privately; warn with affected states if unsupported | Existing `state` extended | After state exists; no name/id changes | Compare image hash if readable; otherwise `not readable` | Inspect item/icon residue; do not assume state deletion removes it | No live test; M-Files 26.10 DLL reflection only | medium | 0 |
| Assignments and parallel review | Workflow | 1 | Yes for assignment-trigger transitions; parallel completion semantics unverified ([transition trigger](https://userguide.m-files.com/user-guide/latest/eng/workflow_state_transition_trigger.html)) | `IStateAdmin.ActionAssignToUser`; `ActionCreateSeparateAssignment`; `IStateTransition.TriggerMode` | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | No live test; M-Files 26.10 reflection only | high | 0 |
| Notifications | Workflow | 1 | Unverified; no source for the Acme notification behavior was verified | `IStateAdmin.ActionSendNotification`; `ActionSendNotificationDefinition` | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | No live test; M-Files 26.10 reflection only | medium | 4 (configuration) |
| PDF conversion and locking (required at 1.3.6 and 1.3.7 only; PDF conversion manual by Harry, excluded from automation scope, 2026-11-19; edit lock open) | Workflow | 1 | Unverified; PDF conversion and locking behavior for this use was not verified | `IStateAdmin.ActionConvertToPDF`; `CheckInOutPermissions` | Unverified | Unverified | Unverified | Unverified | Unverified | Unverified | No live test; M-Files 26.10 reflection only | high | 0 |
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

## D58 step 9e: disable-based person rollback

### Scope and governing rules

**Implemented offline. Maturity stays Level 2. Harry decides maturity.**
Harry reports that M-Files Admin disables vault users instead of deleting them.
Harry reports that disabling preserves the user ID and audit history.
These observations are Harry-supplied evidence, not an assistant runtime check.

The target rollback disables bridge-created person accounts.
The bridge must never delete a vault user or login account.
The target contains no user/login remove call, delete fallback, undelete call, or automatic re-enable.
Existing group and membership recovery remains a separate scope.
General vault-user `Update`, roles, and permission changes remain deferred.

The live rollback route uses the new disable engine.
The legacy delete engine remains for offline mock regression tests only.
Real user and login delete methods fail closed.
Do not use earlier step 9d live commands as a disable procedure.
Production guards stay closed by default.

Harry approves narrowly scoped test and governing-rule amendments in chat.
PRD D61 permitted journal-owned disable rollback under the existing execution controls. PRD D62 (approved 2026-11-19) replaced it: disable by default; delete when the account is bridge-created and validated (vault user first, then login). Live proof: step 16b, M-Files 26.10.
Superseded on 2026-11-19 by [PRD D62](./PRD.md#48-d62-person-rollback---disable-by-default-delete-when-bridge-created-and-validated): disable stays the default and the fallback; an approved delete-first rollback (`-DeleteOwnedAccounts`) deletes owned accounts in the order memberships, vault user, login when every D62 condition holds. Step 16a implements it offline; live delete stays behind the D62 spike.
The shared rule now references that exception.
Pre-existing logins remain unchanged.
No execution approval follows from the design or rule amendment.

### Task A: offline reflection

Source: `IngestionPropertiesMfiles\Interop.MFilesAPI.dll`.
Assembly: `Interop.MFilesAPI, Version=7.0.0.0, Culture=neutral, PublicKeyToken=f1b4733f444f7ad0`.
SHA256: `AC60788935B74E538841AE54D1E93CF7AAE9743096999F0896FA0BBA8BB80EC8`.
Reflection loads metadata only.
No COM object is activated.
Every row is **Not verified at runtime**.

| Purpose | Exact reflected signature | Proposed effect and evidence limit | Runtime status |
|---|---|---|---|
| Read vault-user state | `System.Boolean MFilesAPI.IUserAccount.get_Enabled()` | Reads the loaded user's enabled flag. | Not verified at runtime. |
| Set vault-user state | `System.Void MFilesAPI.IUserAccount.set_Enabled(in System.Boolean pvbEnabled)` | Set `false` on the loaded user. A setter alone does not prove persistence. | Not verified at runtime. |
| Save vault-user state | `System.Void MFilesAPI.IVaultUserOperations.ModifyUserAccount(in MFilesAPI.UserAccount User)` | Submit the loaded user with only `Enabled` changed. Save behavior and required rights need proof. | Not verified at runtime. |
| Read vault users | `MFilesAPI.UserAccounts MFilesAPI.IVaultUserOperations.GetUserAccounts()` | Candidate inventory reader. Disabled-user inclusion is unknown. | Not verified at runtime. |
| Read resolved vault user | `MFilesAPI.UserAccount MFilesAPI.IVaultUserOperations.GetUserAccount(in System.Int32 UserID)` | Re-read a uniquely resolved, journal-matched user. Disabled-user lookup behavior is unknown. | Not verified at runtime. |
| Search a vault user | `MFilesAPI.UserAccounts MFilesAPI.IVaultUserOperationsEx.SearchForUserAccount(in System.String AccountName)` | Candidate name-based lookup. Disabled-user inclusion and matching need proof. | Not verified at runtime. |
| Read user association | `MFilesAPI.LoginAccount MFilesAPI.IVaultUserOperations.GetLoginAccountOfUser(in System.Int32 UserID)` | Read the resolved user's login and current Full name. | Not verified at runtime. |
| Read server-login state | `System.Boolean MFilesAPI.ILoginAccount.get_Enabled()` | Reads the loaded login's enabled flag. | Not verified at runtime. |
| Set server-login state | `System.Void MFilesAPI.ILoginAccount.set_Enabled(in System.Boolean pvbEnabled)` | Set `false` on the loaded login. A setter alone does not prove persistence. | Not verified at runtime. |
| Read server login | `MFilesAPI.LoginAccount MFilesAPI.IServerLoginAccountOperations.GetLoginAccount(in System.String AccountName)` | Read the uniquely resolved server login. Disabled-login lookup behavior is unknown. | Not verified at runtime. |
| List server logins | `MFilesAPI.LoginAccounts MFilesAPI.IServerLoginAccountOperations.GetLoginAccounts()` | Candidate complete login list. Disabled-login inclusion is unknown. | Not verified at runtime. |
| Save server-login state | `System.Void MFilesAPI.IServerLoginAccountOperations.ModifyLoginAccount(in MFilesAPI.LoginAccount LoginAccount)` | Submit the loaded server-wide login with only `Enabled` changed. | Not verified at runtime. |
| Vault-scoped alternative | `System.Void MFilesAPI.IVaultLoginAccountOperations.ModifyLoginAccount(in MFilesAPI.LoginAccount LoginAccount)` | Present, but not a proven vault-local substitute for server-login modification. Do not select this route by assumption. | Not verified at runtime. |
| Enumerate server vaults | `MFilesAPI.VaultsOnServer MFilesAPI.IMFilesServerApplication.GetVaults()` | Candidate coverage list. Completeness, visibility, and offline-vault coverage need proof. | Not verified at runtime. |
| Enumerate online vaults | `MFilesAPI.VaultsOnServer MFilesAPI.IMFilesServerApplication.GetOnlineVaults()` | An online list alone cannot prove absence of use in other vaults. | Not verified at runtime. |
| Read another vault | `MFilesAPI.Vault MFilesAPI.IMFilesServerApplication.LogInToVault(in System.String VaultGUID)` | Candidate read-only access for enabled-user checks. Access and coverage need proof. | Not verified at runtime. |
| Protect the caller | `System.Int32 MFilesAPI.IVault.CurrentLoggedInUserID {get}` | Candidate authenticated vault-user identity; map its login with the reflected association method. | Not verified at runtime. |
| Read current human name | `System.String MFilesAPI.ILoginAccount.FullName {get;set}` | Use the getter for the prefix and journal-name checks. Do not change the Full name. | Not verified at runtime. |

Both `IUserAccount.Enabled` and `ILoginAccount.Enabled` have public getters and setters.
Neither interface has a `Disabled` property.
The normalized evidence value is `disabled = -not Enabled`, only when `Enabled` is a known Boolean.
Missing or malformed state is unknown, never an assumed enabled or disabled value.

The DLL contains `ModifyUserAccount`.
The earlier search for methods named `UpdateUserAccount` or `UpdateUser` missed this persistence candidate.
Finding `ModifyUserAccount` does not authorize general blueprint updates.

| Required question | Offline conclusion |
|---|---|
| Must the login stay enabled to disable a vault user? | The flags and operations are separate. No runtime precondition is established by metadata. Not verified at runtime. |
| Can the user be disabled while the login stays enabled? | Required target state when another enabled user uses the login. Persistence and access effects are Not verified at runtime. |
| Does login disable affect other vaults? | The target treats the login as server-wide, as Harry specifies. Session termination and cross-vault enforcement are Not verified at runtime. |
| What does the evidence reader return for disabled objects? | Step 9e adds Boolean `disabled` to returned users and logins. Actual disabled-object enumeration remains Not verified at runtime. |
| Does enumeration return disabled objects? | Not verified at runtime. Absence from a list cannot prove deletion or justify recreation. |

Step 9e preserves disabled state through the real snapshot, snapshot normalization, evidence, and planner inventory.
The real snapshot requires a Boolean `Enabled` value.
Legacy mock snapshots can omit the new field; omission does not prove a historical state.

### Task B: ownership and execution

Every write retains the existing vault, plan, approval, checksum, expiry, single-use, and deliberate guard checks.
Dry run remains the default.
A chat decision does not replace execution approval.
Approval wording must say **disable**, not delete or remove.
The guarded rollback command selects disable, never the legacy delete engine.

1. Validate journal ownership using Boolean `true` for `bridgeCreated`, `priorAbsence`, and `rollbackOwned`.
2. Require an identity creation entry from the journal.
3. Resolve each account uniquely by name and its recorded association.
4. Require the recorded person name and login Full name to start with `ZZ_SPIKE_`.
5. Require the current Full name to start with `ZZ_SPIKE_` and match the journal.
6. Use journaled user IDs only as consistency checks after unique identity resolution.
7. Protect Harry's own login and vault user explicitly.
8. Resolve the authenticated operator and associated login before any modification.
9. Keep an account when ownership, identity, operator protection, or state is unknown.
10. Read the complete current account object.
11. Change only `Enabled` to `false`.
12. Submit the same object through the reflected modify method.
13. Re-read the account and verify `Enabled = false`.
14. Verify that identity, association, and unrelated account fields stay unchanged.

The vault caller property is a candidate, not complete proof of every authenticated server identity.
If server and vault operator identities differ, protection must cover both.
Unknown operator protection blocks modification.
Do not guess Harry's account name or read protected storage to obtain it.

Disable the vault user before the login.
Do not require object, ACL, workflow, or audit-history dependency absence to disable the owned vault user.
Keep those references and the user ID.
If user disable fails or cannot be verified, keep the login enabled and report the failure.
Never enable a login that was already disabled.

### Server-wide login safety

Before changing an enabled login, prove that no **other enabled vault user** uses it.
Exclude only the exact resolved target user in the exact target vault.
Check other users in `testVault` and users in every other relevant vault on the server.
Use each vault user's own `Enabled` flag.
Do not infer that flag from the login's enabled state.

| Check result | Login action | Report |
|---|---|---|
| Target user is verified disabled; no other enabled user uses the owned login | Disable the login and verify the saved state. | `disabled`. |
| Another enabled vault user uses the login | Keep an enabled login enabled. | `E_IN_USE`; reason `otherEnabledVaultUser`. |
| A vault is inaccessible, offline, omitted, or unreadable | Keep an enabled login enabled. | `E_IN_USE`; reason `loginUseUnknown`. |
| User enumeration or enabled state is incomplete | Keep an enabled login enabled. | `E_IN_USE`; reason `loginUseUnknown`. |
| Target user disable is unverified | Do not modify the login. | Failure reason and the observed login state. |
| Owned login is already disabled | Make no change. Do not re-enable it. | `W_ALREADY_DISABLED`; count as done. |

An empty online-vault list is not proof.
Never bring another vault online or change another vault to complete this check.
Other-vault access is read-only and needs a separately approved execution scope.
Report the coverage result and reason without login identifiers or credential values.
No other-user check is required to preserve an already-disabled login without a write.
Disabling a login does not remove other enabled user records.
Future activation of those users can remain blocked by the disabled server login.

### Idempotency and journal

Ownership, prefix, identity, and operator checks precede the already-disabled result.
An already-disabled owned object gives `W_ALREADY_DISABLED`, not an error.
Count verified `disabled` and `alreadyDisabled` outcomes as done.
Missing objects are readback failures, not successful disable operations.
Never recreate, undelete, or re-enable an object during rollback.

For each completed owned identity:

- Record `rollbackStatus = disabled` after a verified modification.
- Record `rollbackStatus = alreadyDisabled` when verification requires no modification.
- Record `disabledAt` as the first verified disabled observation in UTC.
- Preserve an existing `disabledAt` on retry.
- Record outcome `disabled` or `alreadyDisabled` and whether this attempt changed the flag.
- Keep the entry, original ownership, identity, and before/after creation evidence.
- Do not set `removedAt`, `status = removed`, or a deletion marker.

For an already-disabled object, `disabledAt` is not a claim about when an outside actor disabled it.
A blocked or failed entry has no successful disable marker.
Record the journal rollback operation as `disable`, including blocked attempts.
Readback must not treat a blocked disable attempt as successful creation readback.
Persist the user result before attempting the login.
After a crash, re-read state before retrying.
Never invent write success from an attempted modify call.
A journal-write failure stops further changes.

Proposed summaries report `disabled`, `alreadyDisabled`, `kept`, and `failed` counts.
They do not count disabled accounts as removed.
A complete rollback requires both owned identities to exist and be disabled.
A blocked login leaves a partial rollback even when user disable succeeds.
Readback reports the actual enabled login, not a fully disabled person.
Status-label and existing-test changes need separate approval during implementation.

### Readback and evidence comparison

Add a Boolean `disabled` field for users and login accounts through every snapshot layer.
Read vault-user state from `IUserAccount.Enabled`.
Read server-login state from `ILoginAccount.Enabled`.
Do not derive user state from login state.
Preserve disabled objects in inventories and retain their associations and stable IDs.
Unknown enabled state produces an explicit incomplete read, not `disabled = false`.

The inventory route must include disabled accounts.
An absent disabled account must not become a proposed `Create`.
If complete lookup cannot be established, fail the lookup instead of inferring absence.

Readback after complete rollback verifies:

1. The journaled vault user still exists uniquely.
2. The vault user's ID and login association are unchanged.
3. The vault user is disabled.
4. The journaled login still exists uniquely.
5. The login is disabled.
6. Pre-existing objects retain their baseline values.

The comparator must use the exact journal-owned expected set.
It must not ignore every disabled object or every spike-prefixed object.

| Object or field | Final comparison |
|---|---|
| Pre-existing objects, including disabled flags | `matched` only when baseline fields match. |
| Each owned journaled identity with verified disable completion | `disabledByBridge`; include outcome and whether a write occurred. |
| An owned identity already disabled without a new write | `disabledByBridge` is the expected rollback classification; also report `alreadyDisabled` and `changed = false`. |
| A missing, enabled, ambiguous, or renamed target | An explicit difference or unknown result; never `disabledByBridge`. |
| An unrelated addition or state change | An unexplained difference that fails comparison. |

`disabledByBridge` does not claim that the bridge caused an earlier external disable.
The outcome and change flag retain that distinction.
Identity counts remain above the pre-apply baseline because the disabled objects still exist.
Validate those count differences against the exact retained journal-owned identities.
Do not hide unrelated count or metadata changes.

Legacy evidence lacks disabled fields.
Keep the legacy evidence unchanged.
Report missing historical disabled-state coverage as Not verified.
A new before-rollback snapshot cannot prove a missing pre-apply value.
Do not fabricate baseline flags or report a complete historical match from incomplete evidence.

### Planning existing disabled accounts

A uniquely matched disabled login remains `Skip`.
A uniquely matched disabled vault user with the correct association remains `Skip`.
Emit `W_EXISTING_DISABLED` for each affected item.
The warning states that the bridge does not re-enable accounts and access is not ready.
Preserve existing name, collision, association, and ambiguity failures.
An unknown state is a read error, not proof of enabled access.
No blueprint field or plan action silently requests enablement.
No create operation replaces a disabled account.
Disclose the access limitation in both machine-readable and readable output.

### Implementation and verification boundary

The implementation adds [provisioning-disable.ps1](../scripts/lib/provisioning-disable.ps1).
The new [test-d58-step9e.ps1](../scripts/spikes/test-d58-step9e.ps1) exercises the real planner, approval statements, apply engine, and disable route.
M-Files operations use mock adapters.
Separate fake-object checks execute the real modify wrappers and cross-vault reader without COM activation.
The legacy delete engine remains unchanged.
Harry approves fixture-only changes that pin old integration coverage to the legacy wrapper.
Old assertions remain unchanged.
The new test restores the actual live disable wrapper.

The offline implementation verifies these cases:

- Owned user disable precedes owned login disable.
- No path invokes a user/login removal method.
- Missing ownership, non-spike names, renamed accounts, and protected operator accounts produce no modification.
- An already-disabled owned account gives the warning and counts as done.
- Other enabled users or incomplete vault coverage keep an enabled login enabled.
- Other disabled users do not become other enabled users through a default value.
- A failed user change prevents login modification.
- Journal entries retain identities and use disable markers only.
- Readback verifies retained disabled objects.
- Evidence distinguishes expected disabled objects from unrelated differences.
- Legacy evidence cannot invent disabled-state history.
- Existing disabled matches remain `Skip` with `W_EXISTING_DISABLED`.
- No code re-enables either identity.

Actual state persistence, audit retention, ID stability, session effects, and enumeration inclusion remain Not verified at runtime.
Deferred command templates are in the last step 9e report in [PROGRESS.md](./PROGRESS.md).
Do not run those templates until Claude supplies the new plan ID and Harry confirms Admin is online.

## D58 step 9h: one person and one group

### Scope and selection

The default profile is `FirstPass`: exactly one new spike person and no group or membership.
Every existing default refusal remains.
The second profile is `PersonGroup`.
Select it with `-ProvisioningProfile PersonGroup` and `-OpenProvisioningGuard` on the console approval, apply, readback, and rollback commands.
The profile switch does not open the guard or replace console approval.
It is not a planner or MCP parameter.
The native adapter also checks the profile and guard before each group or membership write.
Native group deletion stays closed because this profile retains the group.

The plan must contain exactly one person, one new group, and one added membership.
The login, vault user, and group must each have `create` disposition.
Membership `add` is its creation action; `skip`, `retain`, and `remove` are refused.
All person and group names must start with `ZZ_SPIKE_`.
The member must be that person, resolved by name.
The blueprint must declare `membersComplete: true` and exactly that one member.
No permissions, roles, server role, other member, or metadata write is in scope.
Account fields keep the fixed first-pass role and license settings.

The fixture is [provision-person-group.json](../blueprints/spikes/provision-person-group.json).
It names Casey Moore and the Reviewers group with the spike prefix.
Its design approval is delegated by Harry in chat, dated 2026-11-17.
This approval block is not a console operation approval.

### Apply and checkpoints

The dedicated engine is [provisioning-person-group.ps1](../scripts/lib/provisioning-person-group.ps1).
It does not change the legacy offline engine's group-first order.

| Order | Apply action | Verification before the next write |
|---|---|---|
| 1 | Create the login. | Unique name and Full name match. |
| 2 | Create the vault user. | Returned user identity and login association match; user is not detached. |
| 3 | Create the empty group. | Returned group identity, name, and empty member list match. |
| 4 | Add the person to the group. | The member list contains exactly the new user. |

Save intent before each write.
Save each verified completion before the next write.
A failed checkpoint or unknown state stops further writes.
Keep the partial journal for recovery.
If membership creation fails, keep its uncreated intent.
Rollback can finish only when a fresh read proves that membership absent.
Record `alreadyAbsent` without removing an unowned membership.
If the membership exists but creation ownership is unknown, keep it and stop.
The journal and console approval record `provisioningProfile: PersonGroup`.
The default profile refuses a journal with that marker, including a partial journal.
Readback after apply verifies all four entries.
The apply summary keeps `loginCreatedCount` and `vaultUserCreatedCount`.
For `PersonGroup`, the summary also reports `groupCreatedCount` and `membershipAddedCount`.
Each count requires the matching create or add action and a true `bridgeCreated` flag.
An uncreated membership intent does not increase `membershipAddedCount`.
The default profile does not add the two PersonGroup fields.

### Rollback: Harry's Option 1

Harry selected Option 1 in chat: remove the owned membership and keep the empty group.
This is a documented limit, not a deletion fallback.
No group dependency proof is needed because the group is not deleted.
The bridge never deletes a vault user or login.

| Order | Rollback action | Required evidence |
|---|---|---|
| 1 | Remove only the journal-owned membership. | Ownership flags are true; before-state is absent; group and member identities match the journal and current objects. |
| 2 | Keep the empty bridge-created group. | Group ownership, current exact name, current identity, and empty member list are verified. Record `rollbackStatus: retained`. |
| 3 | Disable the owned vault user. | Existing disable-engine ownership, name, association, and operator checks pass. |
| 4 | Disable the owned login. | Existing disable engine proves no other enabled vault user uses it. Unknown or failed evidence keeps the login enabled. |

Ownership comes only from `bridgeCreated`, `priorAbsence`, and `rollbackOwned` in the journal.
Keep the spike-prefix and current-name checks.
Do not change a pre-existing, renamed, replaced, detached, or operator identity.
Do not remove an unowned member.
If another member remains, remove only the owned member, retain the group, and stop before account changes.
An unknown operator, failed group read, changed identity, or failed checkpoint stops further changes.
Save each rollback completion before the next write.
The completion callback retains the full journal even when the account engine receives an account-only view.
Keep `partiallyRolledBack` for incomplete recovery.

Keep all journal entries.
Membership uses `rollbackStatus: removed`; the group uses `retained`.
Accounts keep `disabled` or `alreadyDisabled` and their disable timestamps.
A repeat rollback makes no membership or account write.
Readback requires the retained empty group, absent owned membership, and both accounts present and disabled.

### Step 9i: rollback failure stages and retry

Rollback records the active stage before each protected operation:
`ownership`, `operator`, `removeMember`, `verifyRemoval`,
`checkpointMembership`, `retainGroup`, `checkpointGroup`, and `accounts`.
An ownership or dependency conflict uses `E_IN_USE`.
A failed completion save uses `E_CHECKPOINT`.
Other operation, read, or verification failures use `E_ROLLBACK_STAGE`.
Each failure stops further writes.
The item names the stage and gives the caught exception type, hexadecimal HRESULT,
and a one-line message preview of at most 120 characters.
Remove encoded blocks before truncation.
Mask unknown words and possible private identifiers; keep only approved technical words and HRESULT tokens.
Keep the original account exception when the account engine returns a failed result.

The group adapter calls `GetUserGroupAdmin(Int32)` again after membership removal.
It does not retain a group object between reads.
An empty native `IDs` collection is not a missing member list.
The recovery field reader preserves enumerable values instead of expanding an empty collection into null.
A null or missing member list still stops rollback.
A stale read that still contains the member also stops rollback; there is no timed retry or assumed success.

If the owned member is already absent, do not remove it again.
Record `removed` for a completed bridge-created membership.
Record `alreadyAbsent` only for an uncreated membership intent.
Save that result, save group retention, then disable the vault user before the login.
The existing completion callback saves the full captured journal, including after an account-only engine call.
Offline tests cover loaded journals and recovery from a failed verification or checkpoint.
Native collection behavior, live checkpoint persistence, and live retry remain **Not verified at runtime**.

### Step 9i: partial rollback evidence

The comparison keeps `E_EVIDENCE_DIFFERENT` when rollback is incomplete.
The comparison also returns `facts` for the membership, group, vault user, and login.
Each fact includes `outcome`, `observed`, `changed`, `checkpoint`, and a short message.
Account and group comparison items carry the same facts.
An empty outcome is not used.

Facts describe current membership, group presence, and account enabled state.
The reference for `changed` is the recorded PersonGroup apply state, not the current retry's write count.
The group can be retained while its membership changes.
An account outcome of `unchanged` means that the account remains enabled.
Other account fields still participate in the full comparison.
A missing checkpoint remains `notRecorded`, even when the snapshot proves a state change.
Facts do not replace ownership checks or authorize a write.

Keep member names when evidence is normalized again.
A known empty member-ID list proves an empty list.
A nonempty ID list without name resolution does not prove membership absence.
Mark missing or unresolved member evidence with `membersKnown: false`.
Unknown member evidence remains a difference, including on a pre-existing group.
Do not report an unresolved group as empty or its membership as removed.
Capture facts before the comparison excludes explained bridge-owned objects.

### Evidence and verification limit

Snapshots retain every group name and member name.
Comparison requires unchanged pre-existing objects, two exact journal-owned `disabledByBridge` accounts, and one exact empty `retainedByBridge` group.
Membership absence is checked against its owned journal identity and removal marker.
Do not hide an unowned membership, extra member, renamed group, unrelated change, count change, or metadata-version change.

Offline reflection finds group creation, membership add/remove, group read, and group deletion members.
Deletion is not called by this profile.
ACL, workflow, assignment, notification, and nested-group surfaces can expose references.
No universal group-reference proof was found.
Signatures do not prove runtime persistence, default group ACLs, effective access, or complete reference coverage.
All new native group operations are **Not verified at runtime**.
Detached display names are not safe output fields.
Warnings and diagnostics use a generic label and numeric user ID.
Evidence uses the same rule, including detached members of existing groups.
Legacy detached evidence without a numeric ID fails closed; do not rewrite historical files.
The full signature tables and mock boundaries are in the step 9h report in [PROGRESS.md](./PROGRESS.md).
Maturity remains **Level 2**; Harry decides maturity.

## D58 step 10a: Read-only solution discovery, slice 1

**Status:** offline implementation only. Discovery maturity stays **Level 0**. Harry decides maturity.
Harry selects slice 1 before add-in inventory, metadata card analysis and property calculator analysis.
The approved D52 extension permits this bounded demo step before the normal phase prerequisites.
It does not authorize another phase or any vault write.
All native members below are **Not verified at runtime**.

### Command and boundary

Use `scripts\bridge-discover.ps1 -VaultName testVault` in PowerShell 7.
The default vault name is `testVault`. Any other spelling or name is refused before connection.
The command uses the planner's existing `Connect-BridgeVault` helper.
That helper resolves the vault by name and checks the recorded GUID before and after login.
No approval file or provisioning guard is required for discovery.
No write guard is opened.

### Inventory schema, version 1.0

`inventory.json` has these top-level fields:
`schemaVersion`, `vault`, `runId`, `capturedAt`, `status`, and `sections`.
The fixed vault is `testVault`. The run ID is a generated GUID.
The timestamp uses UTC ISO 8601.
Run status is `complete` or `partial`; it is not a claim of effective-access coverage.

Each section has `status`, `items`, and `error`.
Section status is `available` or `unavailable`.
An unavailable section has an empty `items` array and a structured, redacted error.
An available empty collection means a successful read returned no records.
Unavailable data must never be treated as evidence of absence.

| Section | Projected item fields |
|---|---|
| `valueLists` | `id`, `name`, `itemCount`, `itemCountStatus`, `itemCountError` |
| `objectTypes` | `id`, `name` |
| `propertyDefs` | `id`, `name`, string `dataType`, integer `dataTypeNumber`, nullable `lookupTargetId`, boolean `isOwnerProperty` |
| `classes` | `id`, `name`, `objectTypeId`, nullable `workflowId`, `properties` |
| Class `properties` | `propertyDefId`, boolean `required` |
| `workflows` | `id`, `name`, independent `states` and `transitions` sections |
| Workflow `states` | `id`, `name` |
| Workflow `transitions` | `id`, `name`, `fromStateId`, `toStateId` |
| `userGroups` | `id`, `name`, `memberCount`; no member identities |
| `namedACLs` | `id`, `name`; no permissions or principals |

IDs identify metadata, not content objects or users.
The command accepts no lookup ID.
Native IDs come from named structure enumeration and connect structural references.
Value lists exclude real object types; object types exclude ordinary value lists.
A property lookup can target either kind.
`dataType` is the reflected `MFDataType` member name, for example `MFDatatypeText`.
`dataTypeNumber` retains the native Int32 value, for example `1`.
Unknown values keep their number and use `Unknown(<n>)` as the dataType label.
Load enum metadata from `IngestionPropertiesMfiles\Interop.MFilesAPI.dll` if the type is not already loaded.
Do not instantiate COM objects for enum mapping.
Keep schema version 1.0: the numeric field is additive and dataType remains a string.
The admin property view includes owner properties. `isOwnerProperty` comes from `ThisIsOwnerPD`.
This field is additive; schema version remains 1.0.
The admin-view count and owner flags are not verified at runtime for this change.
A missing enum definition or malformed native type marks the property section unavailable.
A nonpositive class workflow reference means no assigned workflow.
This sentinel interpretation remains unverified on the target runtime.

Read only `Count` from the opaque value-item collection and group `Members` collection.
Never enumerate either collection or access a value-item name.
Value-item reads use `UpdateFromServer = true` and `MFExternalDBRefreshTypeNone = 0`.
This requests server data without an external database refresh.
Count completeness, access filtering and target-version behavior need a live check.
A failed count keeps the list name, sets `itemCount` to null, and records an unavailable count.

### Dependency schema, version 1.0

`dependencies.json` has `schemaVersion`, `runId`, `status`, `nodes`, and `links`.
Nodes have `key`, `kind`, metadata `id`, and redacted `name`.
Ordinary node keys use `kind:id`.
State and transition keys also include their parent workflow.
These namespaces prevent unrelated native IDs from colliding.

Links have `relation`, `from`, `to`, and `status`.
Class-to-property links also have boolean `required`.
Link status is `resolved` only when both endpoint nodes exist.
Otherwise retain an `unresolved` link. Do not invent a target name.
An entry transition's unknown source marker remains unresolved; it is not a fabricated state.
For an owner property, `propertyOwnerRelationship` has `from` set to the property key,
`to`, `ownedObjectType`, and `ownerObjectType` set to null, and `status` set to `unresolved`.
Reflection does not establish both owner endpoints. The ordinary lookup-target link remains
separate; it does not prove which object type is owned or which object type is the owner.
An unresolved owner link makes the overall run status `partial`.

| Relation | Endpoints |
|---|---|
| `classUsesProperty` | Class to property definition |
| `propertyUsesValueList` | Property definition to ordinary value list |
| `propertyUsesObjectType` | Property definition to object type |
| `propertyUsesLookupTarget` | Property definition to an unresolved lookup target |
| `propertyOwnerRelationship` | Owner property to unresolved owned and owner object types |
| `classUsesWorkflow` | Class to workflow |
| `classUsesObjectType` | Class to object type |
| `workflowContainsState` | Workflow to state |
| `workflowContainsTransition` | Workflow to transition |
| `transitionFromState`, `transitionToState` | Transition to endpoint state |

### Native call allowlist and reflection

Offline reflection uses `IngestionPropertiesMfiles\Interop.MFilesAPI.dll`, assembly version 7.0.0.0.
The table gives exact reflected method signatures, without the `MFilesAPI.` type prefix.
Every row is **Not verified at runtime**.

| Native method | Read purpose |
|---|---|
| `ObjTypes VaultValueListOperations.GetValueLists()` | Named value-list structure |
| `ValueListItems VaultValueListItemOperations.GetValueListItems(Int32, Boolean, MFExternalDBRefreshType)` | Opaque collection `Count` only |
| `ObjTypes VaultObjectTypeOperations.GetObjectTypes()` | Object-type names and IDs |
| `PropertyDefsAdmin VaultPropertyDefOperations.GetPropertyDefsAdmin()` | Types, owner flags and lookup references |
| `ObjectClasses VaultClassOperations.GetAllObjectClasses()` | Properties, required flags, object type and workflow |
| `WorkflowsAdmin VaultWorkflowOperations.GetWorkflowsAdmin()` | Workflow, state and transition structure |
| `UserGroups VaultUserGroupOperations.GetUserGroups()` | Group names and opaque member counts |
| `NamedACLs VaultNamedACLOperations.GetNamedACLs()` | Named ACL names and metadata IDs only |

The reflected getter allowlist is:

- `Vault.Name` and the eight operation getters named in the table.
- `IObjectType.ID`, `NameSingular`, and `RealObjectType`.
- `IPropertyDefAdmin.PropertyDef`.
- `IPropertyDef.ID`, `Name`, `DataType`, `BasedOnValueList`, `ValueList`, and `ThisIsOwnerPD`.
- `IObjectClass.ID`, `Name`, `ObjectType`, `Workflow`, and `AssociatedPropertyDefs`.
- `IAssociatedPropertyDef.PropertyDef` and `Required`.
- `IWorkflowAdmin.Workflow`, `States`, and `StateTransitions`; `IWorkflow.ID` and `Name`.
- `IStateAdmin.ID` and `Name`.
- `IStateTransition.ID`, `Name`, `FromState`, and `ToState`.
- `IUserGroup.ID`, `Name`, and `Members`; `IIDs.Count`.
- `INamedACL.ID` and `Name`; `IValueListItems.Count`.
- `GetEnumerator()` on the structural collections and associated property collection only.

Getter types are `Int32` for IDs, references and counts; `Boolean` for flags; and `String` for names.
`DataType` returns `MFDataType`.
The reflected collection and metadata return types match the fields above.
Do not serialize a native object.

The existing connection helper also calls:
`MFServerConnection MFilesServerApplication.ConnectAdministrative(TimeZoneInformation, MFAuthType, Object, Object, Object, String, String, String, String)`;
`VaultsOnServer MFilesServerApplication.GetVaults()`;
`VaultOnServer VaultsOnServer.GetVaultByName(String)`;
`Vault MFilesServerApplication.LogInToVaultAdministrative(String)`; and `String Vault.GetGUID()`.
It reads `VaultOnServer.Name`, `VaultOnServer.GUID`, and `Vault.Name`.
These members were reflected offline; the connection helper did not run.

### Excluded reads and redaction

Do not read content objects, files, property values, real-person user records, logins or credentials.
Do not read value-item fields, group member identities, ACL contents, state permissions, scripts or action definitions.
Do not read automatic-value definitions, validation rules, descriptions, layout data, configuration storage, add-ins or VAF settings.
Those fields can contain secrets, content or rules outside this slice.
Receiving an opaque COM object is not permission to inspect its other getters.
Native transport internals and access filtering remain unverified; the wrapper permits only the listed getters.

D56 includes wider discovery targets.
PRD D31 places add-in read capture and profiles in Phase 9A, after Phase 1.
Section 10 rule 9 restricts add-in changes; it does not ban every read until Phase 9B.
Keep add-in and VAF inventory out of this slice.

Normalize structural labels and limit them to 256 characters.
Keep the existing whole-label refusal for secret-shaped content.
For demo initials, normalize the label and redact only when the whole label has exactly two letters.
Never replace a two-letter token inside a longer label.
Preserve ordinary words such as or, by, to, of, and in inside longer labels.
Preserve longer synthetic labels, including `ZZ_SPIKE_` labels with a short suffix.
A whole two-letter metadata label is still redacted. Privacy takes priority.
Do not echo native exception messages.
Remove complete or unterminated `<bin>` blocks before inspecting message tokens.
Keep only a fixed error description, exception category and hexadecimal HRESULTs.
No encoded blob, login identifier or calculated demo credential enters an output file or console line.

### Failure and output rules

Classify errors from every exception level by HRESULT and exact parenthesized message tokens.
Inspect at most 600 message characters per level, as in the planner's bounded fallback.
Use `E_NOT_FOUND` for `0x8004000B`, `E_ACCESS_DENIED` for `0x80070005`, and `E_READ` otherwise.
Access denial takes priority when the chain contains both codes.
This generic metadata classifier does not invoke or weaken the association-only classifier.
The message-token fallback is a deliberate compatibility compromise, not runtime proof.

Keep the other sections when a read fails.
Keep transitions when a workflow state read fails, and vice versa.
Keep duplicate or malformed records from becoming a successful section.
A missing optional collection is `unavailable`, never a successful empty collection.
Successful empty collections remain available.
Mark the overall run partial for unavailable reads or unresolved links.
Partial discovery exits zero because usable files exist; printed unavailable-read counts expose the failure.
Connection, vault identity and filesystem failures stop the run and exit nonzero with redacted console output.

**Step 10b diagnostic update:** fatal output includes the error code, fixed stage name, exception type name and HRESULT list.
Native messages remain withheld.
Framework exception type names are retained; custom type names are withheld as `Exception`.
The shared helper's E_CONNECT and E_VAULT_NOT_ALLOWED codes are preserved.
Helper identity failures use stage `vault-check`, even when the helper throws during the connect call.

Stages are `startup`, `connect`, `vault-check`, `adapter`, `section-read:<section>`, `dependency-map`, and `output`.
Export stages are `export.folder-create`, `export.prepare`, and `export.write.inventory`, `export.write.dependencies`, or `export.write.summary`.
Nested wrappers preserve the most specific stage.
Unavailable section errors also carry their fixed section stage.
Reader lookup now stays inside section isolation.
A normal native read failure still cannot stop the remaining sections.
An unexpected failure in the isolation helper itself is fatal and names the active section.

An unknown output folder does not prove that failure preceded section reads.
The folder is printed only after every file write succeeds.
Output path checks happen after section reads.
Harry's 2026-11-17 18:28 run identifies `export.folder-create` as the failure stage.
The old guard refuses the repository root's ReparsePoint attribute.
OneDrive can set that attribute without creating a link.
Step 10c changes only the discovery exporter policy, with Harry's approval.
The fix is **Not verified** by a live discovery run.

Write exactly `inventory.json`, `dependencies.json`, and `summary.md`.
The fixed folder is `local\discovery\<generated-guid>\` under the command's repository root.
The console accepts no output-directory or run-ID parameter.
Refuse symbolic links and junctions at the repository root, `local`, `local\discovery`, and the run folder.
Use the public .NET `DirectoryInfo.ResolveLinkTarget(false)` method, not the ReparsePoint attribute alone.
A non-null target means refusal, including a dangling link.
A ReparsePoint directory with a null target is permitted.
Check the method exists before use.
Refuse a throwing check, missing check data, invalid attributes, or a non-directory path.
Report such failures at `export.folder-create`; keep native messages withheld.
Check each child before creation and after creation.
Require normalized child paths to stay under the repository root.
Refuse an existing run folder; do not overwrite its files.
Keep fixed folder names and the command-generated GUID.
No console override is added.
Write UTF-8 without a BOM; use CRLF in the Markdown summary.
Never copy names or runtime output into repository documentation.
The summary contains section status and counts, not structural names.
The console prints counts and the relative output folder only.
Tests inject an external temporary repository root and remove that exact temporary tree.

### Example questions and test plan

The output must answer:

1. Which classes use workflow X?
2. Which properties refer to value list Y, and which classes use those properties?
3. Which states and transition endpoints belong to workflow X?

Filter typed dependency links and resolve node keys to labels.
Qualify an answer when a needed section is unavailable or a link is unresolved.
The output cannot answer which groups may use a state.
That question needs permission contents and effective-access analysis outside slice 1.

Use only the new `test-d58-step10a.ps1`.
Run the real wrapper, inventory projection, dependency builder, console entry and exporter against fake native objects.
Assert the complete getter and method call log against the allowlist.
Forbidden getters and value/member enumeration throw in the fake.
Test native and nested Not found HRESULTs, the bounded message token, access denial and unknown errors.
Test section isolation, nested read isolation, empty versus missing collections, unresolved links and output schemas.
Test vault refusal before connection and connected-vault name refusal.
Test secret-shaped labels, demo initials, encoded errors and exact temporary output confinement.
The real authentication helper, GUID checks, COM calls and production filesystem behavior remain unverified.
The full offline gate includes the unchanged provisioning suites through step 9i and canonical baseline comparison.
Temporary mock approval files are permitted only outside the repository; real approvals remain untouched.

Step 10c adds `test-d58-step10c.ps1`; existing tests stay unchanged.
Test real junctions at all four output levels.
Test symbolic links at those levels when the process can create them.
Otherwise, print an explicit skip note and use junctions at all four levels.
Assert that refused links receive no output.
Simulate non-link ReparsePoint attributes through the path-state reader.
Use the real exporter to write all three files under an external temporary root.
The simulation does not create or hydrate a OneDrive placeholder.
Test throwing and inconclusive checks, an existing run folder, and normalized path escape.
Reflection and temporary-directory checks confirm `LinkTarget` and the strict resolver on the tested PowerShell 7 runtime.
The .NET Windows implementation lets `LinkTarget` return null after a native read error.
Immediate `ResolveLinkTarget(false)` propagates that error instead.
Use the strict resolver so an unreadable link cannot become an accepted non-link.
The .NET resolver already inspects native reparse tags without following the target.
A separate reparse-tag query would add Windows interop without improving this narrow policy.
See the [public API contract](https://learn.microsoft.com/en-us/dotnet/api/system.io.filesysteminfo.resolvelinktarget)
and [.NET Windows implementation](https://github.com/dotnet/runtime/blob/main/src/libraries/System.Private.CoreLib/src/System/IO/FileSystem.Windows.cs).
Do not claim production cloud-files behavior until Harry runs discovery.

Step 10d adds `test-d58-step10d.ps1` for whole-label redaction and reflected data-type output.
Test ordinary short words in longer labels, whole-label initials, and existing secret-shaped refusal.
Run the real adapter projection, dependency builder, and exporter with fake native operations.
Test every reflected data-type value, typed enums, named fixture values, and unknown numbers.
Assert that JSON keeps the numeric field and dependency labels retain ordinary words.
Keep counting unchanged.
The Step 10a output assertion now checks whole-label initials, not tokens within longer labels.
No other existing test assertion changes.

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

## Structural impact analysis

### Purpose and limits

`scripts\bridge-impact.ps1` answers structural questions from saved discovery files. It does not connect to M-Files. It does not read object data, permissions, add-in settings, VAF data, or the effect of a required flag on existing objects. It follows the owner links recorded by discovery. A missing link is not proof that no dependency exists.

The command accepts `-Kind` values `valueList`, `objectType`, `property`, `class`, and `workflow`. It accepts `-Direction` values `uses`, `usedBy`, and `both`. Names must match exactly, including case. The option values are case-insensitive. `-Depth` defaults to unlimited (`-1`); `0` returns no dependency nodes.

### Input schema

The command reads discovery output written under `local\discovery\<run-id>\`. It expects `inventory.json` and `dependencies.json` from the same run.

| File | Required fields | Meaning |
|---|---|---|
| `inventory.json` | `schemaVersion`, `runId`, `status`, `capturedAt`, `sections` | Version must be `1.0`. Status must be `complete` or `partial`. `sections` must include `valueLists`, `objectTypes`, `propertyDefs`, `classes`, `workflows`, `userGroups`, and `namedACLs`. Each section says `available` or `unavailable`. |
| `dependencies.json` | `schemaVersion`, `runId`, `status`, `nodes`, `links` | Version, run ID, and status must agree with the inventory and folder. `nodes` is an array of unique `{ key, kind, name }` records. `links` is an array of `{ relation, from, to, status }` records. A resolved link must point to two existing node keys. An unresolved link may have no target. |

With no `-RunFolder`, the command checks run folders by folder-creation time, newest first. It selects the first inventory with status `complete` or `partial`. It can read more than one candidate inventory to select that run. A malformed candidate fails with `E_INPUT`; the command does not silently skip it. The command reads the dependency map only for the selected run. With `-RunFolder`, the path must identify one GUID-named folder directly under `local\discovery\`. Parent paths and reparse-point directories are refused.

The command checks file types, required fields, matching run identifiers, duplicate node keys, and resolved link targets. It ignores unresolved links during traversal and reports them in the coverage block.

### Questions and traversal

The graph uses only these resolved relation types:

| Relation | From | To |
|---|---|---|
| `classUsesProperty` | Class | Property |
| `propertyUsesValueList` | Property | Value list |
| `propertyUsesObjectType` | Property | Object type |
| `classUsesObjectType` | Class | Object type |
| `classUsesWorkflow` | Class | Workflow |
| `workflowContainsState` | Workflow | State |
| `workflowContainsTransition` | Workflow | Transition |
| `transitionFromState` | Transition | State |
| `transitionToState` | Transition | State |
| `ownerPropertyOf` | Owner property | Its lookup target: object type or value list |
| `ownedBy` | Owned object type or value list | Owner object type or value list |

`uses` follows each relation from `from` to `to`. `usedBy` follows it in reverse. `both` runs both traversals. The command uses a breadth-first search, stops revisiting a node in the same direction, and does not return the source as a result. `-Depth` limits the number of edges from the source.

| Question | Query | Expected traversal |
|---|---|---|
| What uses value list Y? | `-Kind valueList -Name '<VALUE_LIST_NAME>' -Direction usedBy` | Follow the value-list link back to properties, then to classes. For each reached class, report its associated workflow separately and include that workflow in the results. |
| What is affected if property X is removed? | `-Kind property -Name '<PROPERTY_NAME>' -Direction usedBy` | Follow incoming links to classes. Report workflows associated with those classes separately and in the results. This does not inspect existing objects or permissions. |
| Which workflow does this class depend on? | `-Kind class -Name '<CLASS_NAME>' -Direction uses` | Follow outgoing links. A linked workflow can lead to its states, transitions, and transition endpoints. A class without a workflow has no workflow result. |
| What happens when the name is not in this run? | Use a valid `-Kind` and a name that is absent from that kind. | Return `E_NAME_NOT_FOUND` and candidate labels for that kind. If more than one node has the exact name in that kind, return `E_NAME_AMBIGUOUS` and the matching candidates. |

Names resolve within the requested kind. Property definitions appear as kind `property` in answers. The graph key remains in each node label to distinguish same-named nodes; the command input is a name, not a key.

### Output schema

On a successful query, the command creates `impact.json` and `impact.md`. The JSON fields are:

| Field | Shape and meaning |
|---|---|
| `schemaVersion` | String `1.0`. |
| `source` | `{ kind, name, key }` for the matched starting node. |
| `direction` | `uses`, `usedBy`, or `both`. |
| `depth` | Integer limit or `null` for unlimited. |
| `summary` | `structural links found in this run` or `no structural dependency found in this run`. |
| `counts` | Count for each result kind: value list, object type, property, class, workflow, state, and transition. |
| `results` | Unique reached nodes, with `node`, `distance`, `direction`, `relation`, `from`, and `to`. |
| `associatedWorkflows` | Class-to-workflow links added for classes reached by a `usedBy` or `both` query. |
| `coverage` | Capture identity, completeness, exclusions, unavailable sections, unresolved-link counts, and a caution note. |

Each node label has `kind`, `name`, and `key`. The Markdown file presents the same query, results, associated workflows, and coverage. The console prints the query, summary, counts, capture status, coverage limits, and output folder.

The coverage object contains `runId`, `capturedAt`, `status`, `excluded`, `unavailableSections`, `unresolvedLinks`, `unresolvedOwnerLinks`, and `note`. It lists object data, permissions, add-ins, VAF data, and required-flag effects on existing objects as excluded. It also lists unavailable discovery sections and counts unresolved links and unresolved owner links. Owner links include `propertyOwnerRelationship`, `ownerPropertyOf`, and `ownedBy`. If any of these links is unresolved, the exclusions also include `owner relationships`. Otherwise, that exclusion is absent. The count is a count of links, not distinct properties. The note says that missing data is not evidence of absence.

### Errors

| Code | Meaning |
|---|---|
| `E_RUNTIME` | PowerShell 7 or later is required. |
| `E_RUN_FOLDER` | The run path is invalid, outside the discovery area, or a link or non-directory path. |
| `E_NO_RUN` | No eligible complete or partial discovery run was found. |
| `E_INPUT` | An input file is missing, invalid, inconsistent, or cannot be read safely. |
| `E_NAME_NOT_FOUND` | No exact name match exists for the requested kind. Candidate labels are printed. |
| `E_NAME_AMBIGUOUS` | More than one exact name match exists for the requested kind. Matching candidates are printed. |
| `E_IMPACT` | An unexpected command or output error occurred. |

PowerShell parameter validation rejects an unsupported kind, direction, or depth before the command returns a bridge error code.

### Output folder rule

The command creates a new GUID folder under `local\impact\<run-id>\` by using the discovery output-folder guard. The folder and its parent directories must not be links. The command writes only `impact.json` and `impact.md`, and it uses create-new file mode so it does not overwrite an existing file. There is no output-path parameter. The console prints the relative folder.

### Test plan

The offline test uses a synthetic discovery run in a temporary directory. It checks all four questions, both traversal directions, depth limits, associated workflows, partial-run coverage, missing and ambiguous names, cycles, shared class associations, and mismatched input files. It checks that unsafe input and output junctions are refused without writing through them. A static check verifies that `bridge-impact.ps1` and `lib\impact.ps1` contain no vault connector, M-Files COM construction, M-Files API name, or recognized native vault method call.

The `d58-step12a` gate runs the offline regression tests from Steps 4 through 11b and the Step 12a test. It also compares canonical checker and planner output with `wp0-run-2`. It does not connect to a vault or read repository discovery output.

### Step 13a: owner links in read-only discovery

The local interop assembly exposes these getters. Reflection confirms their signatures only. Every row is **Not verified at runtime**.

| Interface or class | Getter | Type | Runtime status |
|---|---|---|---|
| `IObjectType` and `ObjTypeClass` | `HasOwnerType` | `System.Boolean` | Not verified at runtime |
| `IObjectType` and `ObjTypeClass` | `OwnerType` | `System.Int32` | Not verified at runtime |
| `IObjectTypeAdmin` and `ObjTypeAdminClass` | `ObjectType` | `MFilesAPI.ObjType` | Not verified at runtime; not used by this change |

`IObjType` and `IObjTypeAdmin` are absent from this assembly. `ObjType` implements `IObjectType`. `ObjTypeAdmin` implements `IObjectTypeAdmin`. The existing value-list and object-type enumeration returns the object types needed for the scalar getters. No admin enumeration, configuration read, add-in read, or write is added.

Each object-type and value-list record gains `hasOwnerType`, `ownerTypeId`, `ownerReadStatus`, and `ownerReadError`. Read `HasOwnerType` first. Read `OwnerType` only if `HasOwnerType` is true. If false, set `ownerTypeId` to null and emit no `ownedBy` link. This avoids treating an unused owner ID as a dependency.

If either getter fails, set the item's `ownerReadStatus` to `unavailable`. Keep the item and all other reads. Keep both owner values null, and use the existing redacted error format. Count each failed owner read in `unavailableReads`. A run is partial when a read is unavailable or a link is unresolved. The section can remain available while one item's owner read is unavailable.

For each owner property, resolve `lookupTargetId` against the captured value-list and object-type nodes. Emit `ownerPropertyOf` from the property to that target. Keep the existing `propertyOwnerRelationship` link as a compatibility link with the same resolved endpoints. Keep its existing `ownedObjectType` and `ownerObjectType` fields null: these fields do not identify a specific owned type. Keep the separate property-lookup link.

For each owned type with a successful owner read, resolve `ownerTypeId` against the same captured nodes and emit `ownedBy`. If a target is missing, keep the link unresolved and add the fixed reason `A dependency endpoint is missing from this run.` Never use a name pattern to infer an endpoint.

Schema version stays `1.0`. Existing record fields, link types, and count keys remain. `ownerPropertyOf` and `ownedBy` are additive. A missing target can produce more than one unresolved link because the compatibility and lookup links remain.

Impact traversal follows `ownerPropertyOf` and `ownedBy` in the selected direction and respects the existing depth limit. The compatibility link is not a second traversal rule. Saved older runs still retain their owner exclusion when their legacy owner links are unresolved.

The new test is `scripts\spikes\test-d58-step13a.ps1`. It uses only synthetic metadata and temporary output outside the repository. It checks reflection signatures, both owner-target families, no-owner types, missing targets, getter failure isolation, redacted errors, complete and partial status, impact traversal, and conditional coverage text. The existing Step 10a fixture and allowlist add the two scalar getters. The Step 11a old-rule assertion now expects the owner property's known lookup target to resolve. No other existing test changes.

The `d58-step13a` gate runs the existing offline chain through Step 12a, then the new test. Canonical checker and offline planner results must match `wp0-run-2`. The existing offline-only exceptions remain. Harry must run discovery and return the printed lines before any runtime claim is made. Maturity does not change.
