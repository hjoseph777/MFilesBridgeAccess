# Programmatic Configuration Control: Phase 2 Scoping (Round-Trip and Modification)

Version: 0.1 (Draft for review)
Status: Scoping, no execution approved
Owner: Harry Joseph
Source: programmatic_Config_control.md (Discovery), programmatic_Config_controlScoping.md (Phase 1)

---

## 1. Purpose

Phase 2 tests whether the bridge can write Metadata Card Configuration (Property Groups and Rules) on `testVault` with no manual Admin step, and whether M-Files Admin and the metadata card accept the change.

Phase 2 covers Level 3 and Level 4 of the discovery framework:

- Level 3: round-trip proven (read, save unchanged, read back).
- Level 4: modification proven (read, modify, save, read back, effect visible, rollback).

---

## 2. Starting Point (Phase 1 Results, 2026-11-19)

Details are in `docs/PROGRESS.md`, reports P1-1, P1-2 and P1-3.

- Storage: Named Value Storage, type 3 (`MFConfigurationValue`), namespaces under `M-Files.Core.MetadataCard.Configuration`. Confirmed.
- Read: `GetNamedValues` returns indented JSON that parses. Confirmed.
- Admin match: the Advanced tab for Property Groups shows the stored `PropertyGroups` array exactly. Confirmed.
- A property group is a name only. Layout (which properties sit in which group, and when) is set in Rules: Filter, Behavior (Groups, Properties, Metadata Card, Value lists, Custom Placeholders) and SubRules (Admin Dashboard tab).
- testVault has no rule. The rule set holds only a version marker. The rule storage format is unknown.
- The group JSON is stored twice with identical bytes: root key `default` and `RuleSets` key `v2`. Each namespace also holds `__converterAction`: a timestamp, "Set through MDCC server domain", and a user ID.
- Write members (Confirmed by reflection of `Interop.MFilesAPI.dll`): `SetNamedValues`, `SetNamedValuesIfUnmodified` (takes the expected current values), `RemoveNamedValues`.
- `MFServer.exe` 26.10 holds a routine `NotifyMetadataCardConfigurationNamespaceUpdated`. Inference: the server reacts to writes in these namespaces. Not verified.

---

## 3. Main Question

Is a direct NVS write a supported input, or are the NVS keys a converted copy that the server rebuilds from another store?

The `__converterAction` marker and the `Resolved` and `Legacy` namespaces suggest that Admin saves through a "MDCC server domain" and the server converts. If the NVS keys are only output, a direct write may be ignored, overwritten, or leave Admin and the metadata card out of step. Step P2-1 answers this before any bridge write.

---

## 4. Scope

### In scope

| ID | Item | Writes to vault | Who writes |
|----|------|-----------------|------------|
| P2-0 | Sample rule: Harry creates one test rule in Admin. The P1-2 probe reads it. | Yes (Admin) | Harry, by hand |
| P2-1 | Observe an Admin save: probe before and after P2-0, compare every key and hash, including `M-Files.Configuration.Domains`. | No (bridge) | Nobody (read-only) |
| P2-2 | Level 3 round trip on Property Groups: read the full key set, write the same bytes, read back. | Yes, same bytes | Spike script |
| P2-3 | Level 4 on Property Groups: add `ZZ_SPIKE_PG`, read back, Admin check, roll back, read back. | Yes | Spike script |
| P2-4 | Level 4 on a rule: change the sample rule (for example, add one property to the group), check the metadata card in the client, roll back. | Yes | Spike script |

### Out of scope (Phase 2)

- Any vault other than `testVault`.
- Bridge MCP tools (`bridge_plan`, `bridge_apply`) for configuration. Phase 2 uses spike scripts. The bridge integration is Phase 3, after Level 4 is proven.
- Writing through Configuration Domains, unless P2-1 shows that this is where Admin writes. That needs a change to this scoping.
- Other configuration namespaces (Search, Web, Co-Authoring, Compliance Kit).
- Vault application configuration (Property Calculator, SQL Query).

---

## 5. Method

### P2-0: Sample rule (Harry)

In Admin, testVault > Configurations > Metadata Card > Rules: add one rule named `ZZ_SPIKE_Rule`. Filter: one test class. Behavior > Groups: the existing group. Behavior > Properties: two properties in that group. Save.

Before the save, run the P1-2 probe once (snapshot A). After the save, run it again (snapshot B).

### P2-1: Observe the Admin save (read-only)

- Compare snapshots A and B, key by key and hash by hash.
- Record which keys changed: root `default`, `RuleSets.v2`, `RuleSets.primary`, the `Primary.*` namespaces, `__converterAction`, and `M-Files.Configuration.Domains`.
- Extend the probe to read `M-Files.Configuration.Domains` values in full, under the same rules as P1-2.
- Outcome: (a) the source is the NVS keys, and Phase 2 goes on; (b) the source is the domain store, so stop and rescope; (c) not clear, so stop and report.

### P2-2: Level 3 round trip

1. Read the full key set of the target namespace. Save it as the before-image in a journal under `local/` with hashes and the vault GUID.
2. Write the same key set with `SetNamedValuesIfUnmodified`, with the before-image as the expected values. Always write every key in the namespace, so the result does not depend on whether `SetNamedValues` merges or replaces.
3. Read back. Compare hashes with the before-image.
4. Harry refreshes Admin. The Configuration and Advanced tabs are unchanged.
5. Read back again after a delay (for example 5 minutes) and after an Admin refresh, to catch a server rebuild.

Pass: byte-identical readback both times, and Admin unchanged.

### P2-3: Level 4 on Property Groups

1. Before-image as in P2-2.
2. Add `ZZ_SPIKE_PG` to the `PropertyGroups` array in every copy that P2-1 marks as a source.
3. Write with `SetNamedValuesIfUnmodified`. Read back.
4. Harry checks that Admin shows two groups.
5. Roll back: write the before-image (expected values = the post-write state). Read back. Admin shows one group.

### P2-4: Level 4 on a rule

As P2-3, on `ZZ_SPIKE_Rule`: add one property to its Behavior > Properties. Harry opens a test object of the filtered class in M-Files Desktop and checks that the card shows the change, then rolls back and checks again. This is the step that answers the goal: a UI layout rule pushed with no Admin step.

---

## 6. Safety Rules

- Target guard: the scripts refuse any vault GUID except `{A7B85B37-4F4F-4047-9D9D-B16EC1A4B9F2}`.
- Dry run is the default. A write needs a `-Apply` switch and a typed `testVault` at the console (same pattern as `bridge-apply.ps1`).
- Every write is `SetNamedValuesIfUnmodified`. A concurrent change makes the write fail, not overwrite.
- Before-image journal before each write. Rollback writes the before-image only.
- NVS writes leave no vault event-log entry (Phase 1 finding F4). The journal is the only audit record.
- P2-2 rewrites a group that Harry created, and P2-3 and P2-4 change a value that the bridge did not create. Under Hard rule 3, each needs Harry's approval before it runs.
- The Admin Configurations editor stays closed during a write and is refreshed after, so that an open editor cannot save stale content back.
- `.ps1` files stay ASCII. Values are never printed to the console or copied into a report.

---

## 7. Risks

| ID | Risk | Mitigation |
|----|------|------------|
| R1 | The NVS keys are converted output; the server rebuilds them and drops the write. | P2-1 before any write. P2-2 step 5 (delayed readback). |
| R2 | The two copies (`default`, `RuleSets.v2`) drift if only one is written. | P2-1 decides which copies to write. Readback hashes both. |
| R3 | `SetNamedValues` replaces the whole namespace. | Always write the full key set. |
| R4 | The client caches the metadata card configuration. | Log out and in, or restart the client, before the P2-4 check. |
| R5 | The server rejects or rewrites malformed JSON. | Writes start from parsed and re-serialized JSON only in P2-3 and P2-4. P2-2 writes the original bytes. |
| R6 | No event log for NVS writes. | Journal under `local/` with before-image, after-image, hashes and UTC times. |

---

## 8. Exit Criteria

Phase 2 succeeds when:

1. P2-1 names the source store.
2. P2-2 passes (Level 3).
3. P2-3 and P2-4 pass, and each rollback restores the before-image byte for byte (Level 4).

Outcomes:

- Level 4 proven: go to Phase 3 (bridge integration: plan, approval, apply, rollback for configuration).
- Level 3 only: the write is accepted but has no effect, or is rebuilt. Document the limit.
- Not proven: Outcome C. A manual Admin step stays the documented boundary.

---

## 9. Decision Points for Harry

1. Approve P2-0 and P2-1 (a manual Admin rule and read-only probes). This needs no PRD change.
2. Approve or amend P2-2 to P2-4 (writes). The bridge PRD has no decision that covers configuration writes. The CLAUDE.md rules say the PRD is not edited unless Harry asks, so a PRD extension (new D number) is needed before P2-2.
3. Confirm the test names `ZZ_SPIKE_Rule` and `ZZ_SPIKE_PG`, and the test class for the rule filter.
4. Confirm that Phase 2 uses spike scripts in `scripts/spikes/`, with the bridge integration left to Phase 3.

---

## 10. Harry's Decisions (2026-11-19 22:24) and Review Notes

| # | Decision point | Result |
|---|---|---|
| 1 | P2-0 and P2-1 (manual Admin rule, read-only probes) | Approved. Harry creates `ZZ_SPIKE_Rule` by hand. |
| 2 | P2-2 to P2-4 (writes) | Approved in principle. No write runs yet. Reasons: no PRD decision covers configuration writes, and P2-3 and P2-4 change values the bridge did not create (Hard rule 3). Before P2-2: PRD extension text below, then Harry's per-run approval. |
| 3 | Test names | `ZZ_SPIKE_Rule` and `ZZ_SPIKE_PG` approved. Test class for the rule filter: Harry names it when he creates the rule. |
| 4 | Spike scripts in `scripts/spikes/`, bridge integration in Phase 3 | Approved. |

Review notes (Claude):
- Order is correct. P2-1 comes first because it decides whether NVS is a source or converted output (risk R1).
- P2-2 writes identical bytes. It is the safest first write. If the server drops or rebuilds the value, we learn it with no layout change.
- The two copies (`default`, `RuleSets.v2`) need a decision from P2-1 before P2-3. Writing only one risks drift (R2).
- Phase 2 must stay on spike scripts. Do not add a configuration action to `bridge_apply` before Level 4.

Draft PRD extension (not in the PRD; the PRD is edited only when Harry asks):

> Narrow extension, draft: demo track Config control Phase 2 may run offline implementation and human-run testVault cycles of spike scripts in `scripts\spikes\` that read and write Metadata Card configuration in named value storage, on testVault only (name, then GUID check). Dry run by default; each write needs a typed `testVault` and Harry's approval. Every write uses `SetNamedValuesIfUnmodified` with a before-image journal under `local\`; rollback writes the before-image. Scope: the property group `ZZ_SPIKE_PG` and the rule `ZZ_SPIKE_Rule`. No other namespace, no other vault, no bridge MCP tool. Values are never printed or copied into a report. This extension changes no other phase gate.

---

## 11. Status (2026-11-20 00:25 local, Claude)

| Step | Date and time (local) | Result |
|---|---|---|
| P2-0 | 2026-11-19 22:07 | Harry created `ZZ_SPIKE_Rule` in Admin. Probes before and after save recorded |
| P2-1 | 2026-11-19 22:07 to 22:27 | Source question answered for the write path: the server save updates the NVS copies (`default`, `RuleSets` `primary` and `v2`) and the markers. See section 3 of the Phase 2B plan |
| W0 | 2026-11-19 23:40 | Offline build of `scripts/spikes/spike-config-mdcard-save.ps1`, tests 48 of 48 pass. D63 added to the PRD on Harry's approval |
| W1 | 2026-11-19 23:35:57 | Identity save. No content change. Readbacks at 23:36, 23:37 and 00:00 match. Admin shows `Account Payable` only |
| Bridge (D50) | 2026-11-19 23:50 | Test class `ZZ_SPIKE_Class_MdcTest` and property `ZZ_SPIKE_Prop_MdcTest` created on `Document`. Readback match |
| W2 | 2026-11-19 23:53:24 | Additive group `ZZ_SPIKE_PG` and rule `ZZ_SPIKE_Rule` applied. Readback at 00:00 matches. Admin shows 2 groups and 1 rule with the expected filter |
| W2 rollback | 2026-11-20 00:07:31 | Readback matches the original before-image. Admin JSON matches |
| W3 | Approved 2026-11-20 00:11 | Not started |

Open: W2 Dashboard warnings check; W3; D50 cleanup of the test class and property; add-in customization (not investigated).
