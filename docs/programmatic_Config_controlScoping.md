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

- The bridge has no Metadata Card Configuration support. A search of `scripts/` and `mcp/` found no references to Metadata Card, Property Group, or MDCC.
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
