# Programmatic Configuration Control: Phase 2B Write Plan (Metadata Card)

Status: plan, 2026-11-19 23:05. Nothing in this file is approved to run. It replaces P2-2 to P2-4 of `programmatic_Config_controlPhase2Scoping.md`, which wrote named value storage directly. That path is retired: the NVS keys are server output, not the source (PROGRESS, 22:17 report).

## 1. Goal

Prove that a script can write Metadata Card Configuration on `testVault`, see the change in Admin and on the metadata card, and roll it back. Done means Level 3 (round trip) and Level 4 (visible change plus rollback) are met.

## 2. What we already know (all Confirmed in PROGRESS, 2026-11-19)

| Fact | Evidence |
|---|---|
| Admin reads and writes through one server call: `ExecuteVaultExtensionMethod("MFiles.VaultSettings.BuiltInVaultExtensionMethod", <JSON params>)` | Vendor code `MetadataCardDomainOnServer.js`; 22:24 run |
| `GetDomain` names the operations: read `["MetadataCard","GetConfiguration"]`, write `["MetadataCard","SaveConfiguration", <text>]` (text at index 2) | 22:24 run, `getdomain.json` |
| Read works and matches Admin (Level 2) | 22:24 and 22:26 runs |
| `GetSchema` returns the full rule format (`MdcConfiguration`, `MdcRule`, `MdcFilter`, `MdcBehavior`) | 22:42 run, `schema.json` |
| Server `Validate` returns `[]` for any input. It is not a safety gate | 22:44 run |
| Admin checks the configuration in the client against the schema and refuses to save if it is invalid. It then saves `JSON.stringify(conf, null, 4)` with CRLF line endings | Vendor code `JsonConfiguration.js` (read 2026-11-19 23:00) |
| Admin passes the text to Validate exactly as our probe did (`{text}` into `map.text`). So Validate likely checks vault references, not structure | Vendor code `JsonConfigurationDomain.js`, `VaultExtensionMethodCaller.js`. Inference |
| Each server save stamps `__converterAction` in NVS ("Set through MDCC server domain") and refreshes the converted NVS copies | P1-2 run. The marker is our proof that a save reached the server |

Open from earlier: Harry's two Admin saves of `ZZ_SPIKE_Rule` never reached `GetConfiguration`. W1 settles whether the probe and Admin look at the same store (section 5, R1).

No new COM member is needed. `ExecuteVaultExtensionMethod(String, String) : String` is Confirmed by reflection (22:17 report).

## 3. Entry gate (G0): needs Harry

1. **PRD extension.** No PRD decision covers configuration writes, and the current configuration was not created by the bridge (Hard rule 3). Harry asks Claude to add this text to the PRD as a new D number:

   > Narrow extension: demo track Config control Phase 2B may run offline implementation and human-run testVault cycles of a spike script in `scripts\spikes\` that writes Metadata Card Configuration through the server's built-in configuration domain (`MFiles.VaultSettings.BuiltInVaultExtensionMethod`, domain `MetadataCard`, operations named by `GetDomain`). testVault only (name, then GUID check). Dry run by default. Each write needs a typed `testVault` in an interactive console and Harry's per-run approval. Before each write, a before-image is saved under `local\` and the live configuration hash must still match it. Rollback saves the before-image. Scope: additive changes only, with `ZZ_SPIKE_` names (`ZZ_SPIKE_PG`, `ZZ_SPIKE_Rule`), referring only to bridge-created items by alias. No direct NVS write, no other domain, no other vault, no bridge MCP tool. Configuration text is never printed or copied into a report. This extension changes no other phase gate.

2. **Per-run approval** of W1, W2 and W3 (section 4), each run separately.

## 4. Steps

Who runs what: Claude runs offline work, reads and dry runs in the terminal (with Hard rule 13 asked each time). Harry runs each write, because a write needs the typed `testVault` in an interactive console. Harry also does the Admin and M-Files Desktop visual checks.

### W0: Offline build (no vault)

- New script `scripts\spikes\spike-config-mdcard-save.ps1`, modes:
  - `Snapshot`: `GetDomain` and `GetConfiguration`. Saves the before-image, its SHA-256, the vault GUID and the two `__converterAction` markers to `local\config-journal\<run>\`.
  - `Plan` (default, dry run): builds the candidate from the before-image plus a change file. Runs the client check (below). Writes a structural diff (keys added, removed, changed) without values. No save.
  - `Apply`: interactive console only, typed `testVault`. Re-reads the live configuration and stops if its hash differs from the before-image (stale plan). Calls the write definition that `GetDomain` returns, and only if it is `["MetadataCard","SaveConfiguration"]` with `map.text`. Saves the server response. Then reads back.
  - `Readback`: `GetConfiguration`, compares to the candidate (hash, then parsed-JSON equality). Reads the markers.
  - `Rollback`: same guards as `Apply`. Saves the journal's before-image. Readback must equal the before-image.
- Serializer matches Admin: 4-space indent, CRLF. W1 tells us whether the server keeps bytes or normalizes them.
- Client check, built from `schema.json` (replaces the server Validate): root is an object; `Version`, `PropertyGroups` (unique strings), `Rules` (array); each rule has `Name` and a GUID-format `Guid`; `ClassOperator` in its enum; every `GroupName` and `Group` is in `PropertyGroups`; class and property references are aliases only (Hard rule 11); new names start with `ZZ_SPIKE_`; the change is additive (every before-image item is still there, unchanged).
- Offline tests `scripts\spikes\test-spike-config-mdcard-save.ps1`: guards, stale-plan refusal, client check (good and bad candidates), serializer, journal holds no secrets. `scripts\check-ascii.ps1` and a parse check.
- W0 also picks the test class and property for W2 and W3: a class and a property the bridge created on testVault, found by alias from the latest bridge readback. Harry confirms the pick.

### W1: Level 3, identity round trip (lowest-risk write)

1. Claude: `Snapshot`.
2. Harry: `Apply` with no change file. The script saves the before-image text exactly as read.
3. Claude: `Readback`.

Pass: the server response is not an error; readback equals the before-image; the `__converterAction` timestamps moved (proof the save reached the server); the NVS copies still equal `GetConfiguration`. Harry: Admin still shows the same Property Groups.

What W1 also answers: the format of the save response, whether the server keeps bytes or normalizes them, and whether Admin and the script use the same store (R1).

Rollback: not needed (no content change). If readback differs, Harry runs `Rollback`.

### W2: Level 4a, additive change seen in Admin

Change file: add `ZZ_SPIKE_PG` to `PropertyGroups`, and add rule `ZZ_SPIKE_Rule` (new GUID). Filter: the W0 class by alias, `ClassOperator` `IsAnyOf`. Behavior: one group, `ZZ_SPIKE_PG`, `HasHeader` true, `IsCollapsible` true.

1. Claude: `Snapshot`, then `Plan` (dry run, diff and client check).
2. Harry: `Apply`.
3. Claude: `Readback`.
4. Harry: reopen Admin > Configurations > Metadata Card. Check that `ZZ_SPIKE_PG` is listed and that Rules shows `ZZ_SPIKE_Rule`, and look at the Dashboard for warnings.
5. Harry: `Rollback`. Claude: `Readback` equals the before-image. Harry: Admin no longer shows the two items.

### W3: Level 4b, visible on the metadata card

Same as W2, plus one `Behavior.Properties` entry: the W0 property by alias, in group `ZZ_SPIKE_PG`, with `Label` `ZZ_SPIKE_Label`.

Harry's check: in M-Files Desktop, open (or start creating) an object of the W0 class. The card shows the `ZZ_SPIKE_PG` group header with the property under the new label. Then `Rollback`, refresh the client (log out and in if the card is cached), and check that the card is back to normal.

Pass for W3 is the Level 4 claim: a layout rule pushed with no Admin step, seen on the card, and rolled back.

### W4: Close-out (offline)

Report the maturity table. Decide whether the spike becomes a bridge feature (Phase 3: a blueprint section `metadataCard`, planner diff and journal). That decision belongs to Harry.

## 5. Risks and controls

| # | Risk | Control |
|---|---|---|
| R1 | Admin and the script use different stores (Harry's Admin saves never reached `GetConfiguration`) | W1 marker check. W2 step 4 shows whether Admin sees what the script wrote. If not, stop. |
| R2 | An open Admin Configurations editor saves stale text over our write | Admin's Configurations node stays closed during `Apply` and `Rollback`. Reopen after. |
| R3 | The server accepts bad input (Validate does not check it) | Client check, additive-only rule, stale-plan hash check. Never send malformed text to a save. |
| R4 | A save breaks the card for all users | testVault only. Before-image in the journal. `Rollback` is one command. Fallback: Harry pastes the before-image into the Admin Advanced tab and saves. |
| R5 | The server rewrites the text (format, order, added defaults) | Readback compares parsed JSON when the hash differs. A difference is recorded, not treated as a failure, if the content is equal. |
| R6 | The client caches the card configuration | W3 refresh and log out and in before judging. |
| R7 | The save changes other server state (converted NVS copies, `Version`) | Snapshot before and after, including NVS. Compare all values. |

## 6. Stop rules

Stop and report on: any server error; readback different in content; the markers not moving after a save; Admin showing something other than the readback; a Dashboard warning; a rollback that does not restore the before-image hash.

## 7. Decisions for Harry

1. Approve the G0 PRD extension text and ask Claude to add it to the PRD.
2. Confirm the W0 class and property once Claude has named them.
3. Approve W1, then W2, then W3, each separately.

---

## 8. Status (2026-11-20 00:25 local, Claude)

- G0: PRD extension D63 added (approved). W0: offline build done (23:40).
- W1: done. Save at 23:35:57, readbacks at 23:36, 23:37, 00:00 match. Admin check matches.
- Bridge step (D50): plan `3754a87a-7339-4385-9e8e-850ba3007d8e`, applied at 23:50. Test class and property created. Readback match.
- W2: done. Apply at 23:53:24, delayed readback at 00:00 matches, Admin shows 2 groups and 1 rule. Rollback at 00:07:31 restores the before-image.
- W2 Dashboard warnings: not reported.
- W3: approved 2026-11-20 00:11. Change file `local\config-w3-change.json`. Not started.
- D50 cleanup: bridge rollback of the test class and property, after W3 or on decision.
