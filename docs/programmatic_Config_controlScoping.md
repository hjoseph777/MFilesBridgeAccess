# Programmatic Configuration Control: Phase 1 Scoping (Read-Only)

Version: 0.1 (Draft for review)
Status: Scoping, no execution approved
Owner: Harry Joseph
Source: programmatic_Config_control.md (Discovery, v1.0)

---

## 1. Purpose

This note defines the first phase of the Metadata Card Configuration investigation. Phase 1 proves or disproves read access to Metadata Card Configuration (Property Groups and Rules) through the MCP Bridge. It does not write to the vault.

Phase 1 corresponds to Level 1 and Level 2 in the discovery framework:

- Level 1: configuration location identified.
- Level 2: read access proven.

---

## 2. Current State

- Status update (2026-11-20 00:25): the bridge scripts and MCP server still expose no Metadata Card tool. The configuration is reached through a spike script that calls the server's built-in configuration domain. Details and dates are in section 9.
- Bridge tools available today (`bridge_status`, `vault_status`, `bridge_plan`) do not expose configuration.
- Read-only tools need no approval. Writes need a plan and a console approval (`scripts/bridge-approve.ps1`).
- The Interop MFiles API DLL (`Interop.MFilesAPI.dll`) is already present in the repo, in `IngestionPropertiesMfiles/`.
- The Metadata Card Advanced tab shows configuration as JSON. Verified by Harry in the M-Files Admin UI, 2026-11-19. Whether the displayed JSON equals the stored payload is still open (see §7, item 7).

---

## 2A. Phase 1 Findings (Desk Review, 2026-11-19)

This review used repo files only. No vault call was made. The Linux session cannot run the Windows COM tooling, so no live probe has run.

### F1. A read-only configuration path is proven for other vault applications

Source: `docs/reference/discovering.md` §3.4 and `docs/reference/ProvisioningAI-CLAUDE.md` §4.4.2 and §4.5.

- Call: `NamedValueStorageOperations.GetNamedValues` (exposed as `IVaultHandle.GetNamedValuesAsync`).
- Named value type: `8` (`MFSystemAdminConfiguration`).
- Namespace: `{AppRootNamespace}.VaultApplication`.
- Key: `configuration` (indented JSON).
- Confirmed live on Conformity_CP1 for four vault applications. A fifth (`Docned.HTTPCaller.VaultApplication`) is registered but not confirmed.
- Returned JSON is byte-faithful. It is not re-serialized.

This is the closest proven read pattern. It covers vault application configuration. It does not yet show that Metadata Card Configuration (Property Groups, Rules) uses the same path.

### F2. The Interop DLL exposes the matching API surface

`Interop.MFilesAPI.dll` contains the NVS interfaces needed for F1: `IVaultNamedValueStorageOperations`, `INamedValues`, `INamedValueNamespace`, `GetNamedValues`, `SetNamedValues`, `SetNamedValuesIfUnmodified`, and `RemoveNamedValues`. It also contains `MFSystemAdminConfiguration`, `MFConfigurationValue`, and `GetMetadataCardTitle` / `SetMetadataCardTitle`.

`GetMetadataCardTitle` covers the card title only. It does not cover Property Groups or Rules. The DLL does not show a dedicated Property Group or Rule type. That does not rule out an NVS namespace for them.

### F3. The existing `MetadataCardExporter` is not a configuration reader

`docs/reference/discovering.md` (around line 2946) describes `MetadataCardExporter` as a live-read exporter. It reads metadata structure (classes and property definitions). It does not read Metadata Card Configuration JSON.

### F4. Write-path facts from prior work (relevant to Phase 2, not Phase 1)

- NVS writes leave no vault event-log entry. The prior project confirmed this twice.
- `SetNamedValuesIfUnmodified` is the preferred write for optimistic concurrency.
- Self-maintained audit logging is required for any NVS write.

### F6. Live probe result (testVault, 2026-11-19 23:21, read-only)

Source: `local\discovery\config-nvs-20261119-232120\config-nvs-readonly.json`.

- The MFNamedValueType enum in the DLL has values 3 to 9, not 1 to 7. Type 8 is `MFSystemAdminConfiguration`, which resolves the discrepancy in F5c. The older `nvs.ps1` mapping is wrong.
- The NVS operations object exposes four methods only: `GetNamedValues`, `SetNamedValues`, `SetNamedValuesIfUnmodified`, and `RemoveNamedValues`. There is no listing method. Namespaces must be named explicitly.
- 28 pairs were tried (4 namespaces × 7 types). No errors occurred.
- One pair returned keys: type 3 (`MFConfigurationValue`) in namespace `M-Files.Configuration.Domains`. It has two keys, both GUID-like (`83a85258…`, `cfe27549…`), with value lengths of 227 and 226 characters.
- The values were not read, so their content is unknown. Whether they hold Metadata Card Configuration is unknown.

Status against levels: Level 1 candidate found (named value storage, type 3, one namespace). Level 2 not achieved until the value content is read and matched to the Metadata Card JSON.

### F7. Value read result: F6 candidate rejected (2026-11-19 23:23)

Source: `local\discovery\config-values-20261119-232251\config-values-summary.json`. Raw values stay local.

- Both values parse as JSON. Each is about 226 to 227 bytes.
- Structure: `{ sourceType, source: { read: { method, params, map } } }`. `sourceType` is `VaultExtensionMethod` for both.
- The `read.method` values name other applications' vault extension methods: `ConsultingPropertyCalculator` and `Docned.SQL.VaultApplication`.
- Neither value contains Property Group or Rule nodes.

Conclusion: these are domain registrations that point to other applications' extension methods. They are not Metadata Card Configuration. The F6 candidate is withdrawn. Level 1 for Metadata Card Configuration is not achieved.

What is still established: the named value domain registry (`M-Files.Configuration.Domains`, type 3) is readable through the bridge. It may be useful for mapping which applications expose configuration. It does not hold the Metadata Card payload.

Probe limitation: the NVS API has no listing method (F6). Only explicitly named namespaces can be read. The search space of names is open.

### F8. Correction to F7 and to the level status (2026-11-19 23:25)

F7 and the statement "Level 1 not achieved" are wrong. My search missed the earlier Phase 1 results in `docs/PROGRESS.md`. My grep used terms such as "metadata card" and did not search for the namespace strings.

The repo record shows:

- P1-1 (report 2026-11-19 21:45): the Metadata Card configuration is stored in named value storage, type 3 (`MFConfigurationValue`), in namespaces under `M-Files.Core.MetadataCard.Configuration`. Those namespaces are `M-Files.Core.MetadataCard.Configuration`, `.RuleSets`, and `.RuleSets.Primary.Resolved.Legacy`. Level 1 is achieved.
- The key `default` in `M-Files.Core.MetadataCard.Configuration` holds a `PropertyGroups` array. The same bytes come back from the supported server call `GetConfiguration` through `MFiles.VaultSettings.BuiltInVaultExtensionMethod` (`MetadataCard`, `GetConfiguration`). The Advanced tab shows the same array. Level 2 is achieved through the supported read path.
- The write path is `SaveConfiguration` (text in parameter index 2). The server also exposes `Validate` with the same input, which can serve as a dry run. Neither has been called.
- Phase 2 scoping is in `docs/programmatic_Config_controlPhase2Scoping.md`. Harry's decisions dated 2026-11-19 22:24 are recorded there. No write has run.

F6 and F7 remain accurate for what they tested. The `M-Files.Configuration.Domains` namespace holds extension registrations, not the Metadata Card payload. The `probe-config-nvs-readonly.ps1` and `probe-config-values-readonly.ps1` scripts were survey tools and are superseded for this question by `scripts/spikes/probe-config-mdcard-read-readonly.ps1`.

Status: Phase 1 (Levels 1 and 2) is achieved per the repo record. Phase 2 (Levels 3 and 4) is scoped, and the writes are not yet approved per run.

### F5a. VaultDNA export does not read configuration

`IngestionPropertyDeploy/Export-VaultDna.ps1` is read-only and supports `-DryRun`. It does not call `GetNamedValues` or read Metadata Card Configuration. Its only configuration input is add-in JSON supplied from a folder. It is not a route to the Metadata Card JSON.

### F5b. Earlier attempts already tested generic NVS and found nothing

- `docs/PROGRESS.md` (about lines 16290–16426): reflection found no dedicated Metadata Card Configuration member. Generic NVS (`GetNamedValues`) was listed as "unclear". The open question recorded there is "whether generic named-value storage can list or modify metadata-card configurations". Still open.
- `IngestionPropertiesMfiles/docs/VaultDNA-probe-findings.md` (line 32): 98 guessed namespaces across 7 types gave 0 hits for application configuration on the Conformity vault. Guessing names is not a reliable method. A listing method is needed.
- `docs/skills.md` (line 66): types 1 and 2 returned "Access denied" for the login used then.

### F5c. Type number discrepancy to resolve before any run

- `docs/reference/discovering.md` and `ProvisioningAI-CLAUDE.md` use type `8` for `MFSystemAdminConfiguration`.
- The earlier probe `IngestionPropertiesMfiles/docs/tools/probes/nvs.ps1` maps only types 1 to 7, and labels 6 as `SystemAdmin`.

The new probe reads the enum from the interop DLL and does not rely on either list.

### F5d. Listing method

The DLL shows namespace collections (`INamedValueNamespaces`) on object types and properties. No listing method for vault NVS namespaces was found in the repo. The probe lists the member names of the NVS operations object, without calling any method, to check for one.

### F5. Revised Step 1 candidate order

1. NVS, type `8` (`MFSystemAdminConfiguration`), with candidate namespaces for Metadata Card Configuration. Namespace names are unknown and must be found by probe.
2. Interop objects that wrap Metadata Card Configuration, if any appear in the DLL type library.
3. COM or REST endpoints (no evidence found in repo).
4. gRPC (no evidence found in repo).

---

## 3. Scope

### In scope

| ID | Item | Description |
|----|------|-------------|
| P1-1 | Storage probe | Identify where Metadata Card Configuration is stored and which API exposes it. |
| P1-2 | Raw read | Retrieve raw Property Group and Rule JSON through the identified API. |
| P1-3 | Admin comparison | Compare the retrieved JSON with the Admin UI Advanced tab. |
| P1-4 | Read-only snapshot | Save a snapshot to `local/discovery/` with a timestamp and vault GUID. |
| P1-5 | Parse check | Confirm the JSON parses and that expected nodes exist. No modification. |

### Out of scope (Phase 1)

- Any write, including no-op saves (Probe D).
- Test property group creation (Probe E), visibility checks (Probe F), and rollback (Probe G).
- Modification of any kind.
- Consumer applications beyond Metadata Card Configuration.

Phase 2 (write and rollback) needs its own scoping and a separate approval.

---

## 4. Method

### Step 1: Identify the API surface (P1-1)

Check, in order:

1. Interop MFiles API objects that expose configuration or Property Group data, using the existing DLL.
2. Named Value Storage, if reachable read-only.
3. COM or REST endpoints that return Metadata Card Configuration.
4. gRPC configuration endpoints, if any are documented.

Record the result for each candidate: reachable (yes or no), read-only (yes or no), returns configuration data (yes or no).

### Step 2: Read the configuration (P1-2 and P1-3)

- Retrieve the Property Group JSON and the Rules JSON.
- Export the Admin UI Advanced tab view for the same items.
- Compare the two. Record any difference in key order, names, or structure.

### Step 3: Snapshot and verify (P1-4 and P1-5)

- Write the snapshot to `local/discovery/<timestamp>/`.
- Record file hash, byte count, and vault GUID.
- Confirm the JSON parses and that the expected nodes exist.

---

## 5. Implementation Constraints

- The Phase 1 tool is read-only by design. It must not call any save or write method.
- The tool must refuse to run unless the target vault is `testVault` with GUID `{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}`.
- The tool writes only under `local/discovery/`.
- Each run records its own output. Nothing is overwritten.

---

## 6. Exit Criteria

Phase 1 succeeds when all of the following are true:

1. At least one API path is identified and marked read-only.
2. Property Group JSON is retrieved and parses.
3. The retrieved JSON matches the Admin UI Advanced tab, or differences are documented.
4. A snapshot exists with hash and vault GUID.

Phase 1 ends with one of three outcomes, as defined in the discovery document:

- Read access proven: Level 2 achieved. Proceed to Phase 2 scoping.
- Read access not proven: Outcome C. Manual administrator step documented as the boundary.
- Partial: Read-only access proven for part of the configuration only. Limit documented.

---

## 7. Open Questions

1. Which API exposes Metadata Card Configuration on the target M-Files version? (Partly answered by F1 and F2: NVS is the leading candidate. Not yet confirmed for Metadata Card.)
2. Does the Interop DLL expose a dedicated configuration object for Property Groups or Rules? (F2: no dedicated type found. Not conclusive.)
3. Does Named Value Storage hold Metadata Card Configuration? Which namespace? (Unknown. Requires a live probe on the Windows console.)
4. Is any configuration path available without administrator credentials?
5. Does reading configuration change any vault state (for example, a lock or a cache)? (Reads on NVS are expected to be side-effect free. Not verified.)
6. Does Metadata Card Configuration use the same byte-faithful format as the vault application JSON (F1)?
7. Is the JSON shown in the Advanced tab identical to the stored payload, or is it generated from internal objects at display time? (Display is verified by Harry. Stored form is not.)

---

## 7A. Next Step Requiring Harry

A live read probe needs a Windows pwsh 7 console on the machine that holds the vault. The probe lists NVS namespaces under type `8` and reads each `configuration` key. It writes nothing. The probe is described in §4. No script exists yet.

---

## 8. Decision Points for Harry

- Approve Phase 1 scope as written, or amend it.
- Confirm that Phase 1 needs no console approval, since it is read-only.
- Confirm whether the Phase 1 tool belongs in the bridge repo or in a separate discovery folder.

---

## 9. Status and Record (2026-11-20 00:25 local)

Phase 1 (Levels 1 and 2) is achieved. Read path and dates, from `docs/PROGRESS.md`:

| Date and time (local) | Result | Report |
|---|---|---|
| 2026-11-19 21:45 | Storage located: NVS type 3 (`MFConfigurationValue`) in `M-Files.Core.MetadataCard.Configuration` | P1-1 |
| 2026-11-19 21:51 | Raw read, parses, saved locally | P1-2, P1-4, P1-5 |
| 2026-11-19 22:03 | Admin comparison; Phase 1 closed | P1-3 |
| 2026-11-19 22:17 | Access path found by reading the Admin domain code (`MetadataCardDomainOnServer.js`). Server method `MFiles.VaultSettings.BuiltInVaultExtensionMethod` | Phase 2 offline search |
| 2026-11-19 22:24 | Live read through the domain call (`GetDomain`, `GetConfiguration`) matches the Admin Advanced tab. Write operation named: `SaveConfiguration` | Phase 2 live read |
| 2026-11-19 22:42 to 22:44 | Schema read. `Validate` returns an empty list for any input, so it is not a safety gate | Level 2.5 |

Phase 2 writes (testVault only):

| Date and time (local) | Step | Result |
|---|---|---|
| 2026-11-19 23:05 | Phase 2B write plan | Drafted |
| 2026-11-19 23:40 | D63 added to the PRD (Harry approved) and W0 offline build | Done |
| 2026-11-19 23:35:57 | W1 identity save | No content change. Save markers moved. Readback matches |
| 2026-11-19 23:47 to 23:50 | Bridge plan and apply: `ZZ_SPIKE_Class_MdcTest` and `ZZ_SPIKE_Prop_MdcTest` created on `Document` (D50) | Readback match. Metadata version 552 to 554 |
| 2026-11-19 23:53:24 | W2 apply: additive group `ZZ_SPIKE_PG` and rule `ZZ_SPIKE_Rule` | Readback matches candidate. Admin shows 2 groups and 1 rule |
| 2026-11-20 00:00 | W2 delayed readback (seven minutes after apply) | Unchanged |
| 2026-11-20 00:07:31 | W2 rollback | Readback matches original 63-byte before-image. Admin JSON matches |

Open items:

- W2 Dashboard warnings check: not reported.
- W3 (property placement on the card): approved 2026-11-20 00:11. Not started.
- D50 cleanup: bridge rollback of the test class and property, after W3 or on decision.
- Other Applications configuration (Property Calculator v2 and SQL Query Vault Application, as shown in Admin): readable through the same kind of path. The Domains store (`M-Files.Configuration.Domains`, type 3) lists both, each with a vault extension method (`GetDomain`). Read-only check not yet run. A write needs the app's own save definition, a read-back, and a scope and PRD decision.

Scope constraint (Harry, 2026-11-20 00:29, supersedes the 00:27 note): everything under Other Applications is a customized add-in. This includes Property Calculator v2 and SQL Query Vault Application, which Harry installed himself. They are not M-Files defaults. Treat every entry under Other Applications as a customized add-in. The whole group sits under Configurations.

Rule: an entry is in scope for a read only when its owner is known and has approved. Harry is the owner of Property Calculator v2 and SQL Query Vault Application. Any other entry is out of scope until its owner is identified and approves.

Correction to F7: the Domains entries are the entry points for the Other Applications configuration. They are not Metadata Card configuration, but they are the route to the add-in configuration. The earlier note that add-in customization was not investigated was wrong. The source is `docs/PROGRESS.md` (about line 18639).
