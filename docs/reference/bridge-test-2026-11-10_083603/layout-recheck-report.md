# Layout re-check: workflow 109 (read-only)

- **Vault:** `test` `{A81EA5C5-46E7-43B7-825C-89C658900A74}`. It was confirmed online and the name matched.
- **Workflow:** 109 `Bridge Test - 2026-11-10 08:36`
- **Method:** the existing read-only `snapshot.ps1`, from the earlier session's scratchpad, run unmodified with `-DetailName`. It uses getters plus login and logout only.
- **Read at:** 2026-11-10 09:23:13 (local)
- **Baseline:** `layout-after-admin-save.json` (fingerprint `7BD7FC4A9F1CC1DD`)
- **Raw output:** `layout-recheck-2026-11-10_092313.json`

> This check can only read the `LayoutData` **stored in the vault**. Any moves made on the M-Files Admin canvas but not saved are invisible to it.

## 1. Summary

**Confirmed:** the stored layout of workflow 109 **changed** since the baseline, so a save of new positions reached the vault. **Confirmed:**
- Three state positions changed: Draft, Approved and Rejected.
- Review and (no state) did not move.
- All five transition `path` arrays changed.
- `xposition`/`yposition` changed from 0/0 to 45/-31.

**Confirmed:** `version`, `scale`, every `fromGUID`/`toGUID`/`isAutomatic`, and the key structure are unchanged, and no new keys appeared. **Confirmed:** the fingerprint is now `8A37D0DCD73E357B` instead of `7BD7FC4A9F1CC1DD`. The states (162–165) and transitions (77–81, TriggerMode 0, 0, 4, 0, 0) are unchanged. **Confirmed:** the other six workflows' fingerprints are unchanged.

## 2. Raw stored LayoutData

This is the verbatim string as stored (1,468 bytes, saved with no BOM and no trailing newline):

```
{"version":"1.8","stateLayout":[{"GUID":"{00000000-0000-0000-0000-000000000000}","x":"103.00","y":"18.00"},{"GUID":"{039449F9-2A6D-462C-830A-DA87C0A6B956}","x":"50.00","y":"229.00"},{"GUID":"{D39785A0-1E8D-475A-9ECB-3123D5FE56AB}","x":"300.00","y":"100.00"},{"GUID":"{38BA3B83-BF27-421E-8897-3AC014346EAC}","x":"557.00","y":"-7.00"},{"GUID":"{D95C1DFC-137D-48B9-B645-14AC33CB131A}","x":"461.00","y":"494.00"}],"transitionLayout":[{"id":"77","fromGUID":"{039449F9-2A6D-462C-830A-DA87C0A6B956}","toGUID":"{D39785A0-1E8D-475A-9ECB-3123D5FE56AB}","isAutomatic":false,"path":[95.83,236.61,108.00,119.00,245.25,171.52,307.64,145.76]},{"id":"78","fromGUID":"{D39785A0-1E8D-475A-9ECB-3123D5FE56AB}","toGUID":"{38BA3B83-BF27-421E-8897-3AC014346EAC}","isAutomatic":false,"path":[351.31,107.61,356.92,1.76,504.81,61.14,564.63,39.23]},{"id":"79","fromGUID":"{D39785A0-1E8D-475A-9ECB-3123D5FE56AB}","toGUID":"{38BA3B83-BF27-421E-8897-3AC014346EAC}","isAutomatic":true,"path":[392.78,112.17,455.33,89.43,823.96,321.27,631.75,41.62]},{"id":"80","fromGUID":"{D39785A0-1E8D-475A-9ECB-3123D5FE56AB}","toGUID":"{D95C1DFC-137D-48B9-B645-14AC33CB131A}","isAutomatic":false,"path":[385.16,148.46,572.00,257.00,465.15,381.05,509.13,501.64]},{"id":"81","fromGUID":"{D95C1DFC-137D-48B9-B645-14AC33CB131A}","toGUID":"{039449F9-2A6D-462C-830A-DA87C0A6B956}","isAutomatic":false,"path":[480.83,501.86,368.65,438.69,187.00,449.00,103.68,277.66]}],"scale":"1.00","xposition":"45","yposition":"-31"}
```

Pretty-printed copy, with values exactly as stored:

```json
{
  "version": "1.8",
  "stateLayout": [
    { "GUID": "{00000000-0000-0000-0000-000000000000}", "x": "103.00", "y": "18.00" },
    { "GUID": "{039449F9-2A6D-462C-830A-DA87C0A6B956}", "x": "50.00",  "y": "229.00" },
    { "GUID": "{D39785A0-1E8D-475A-9ECB-3123D5FE56AB}", "x": "300.00", "y": "100.00" },
    { "GUID": "{38BA3B83-BF27-421E-8897-3AC014346EAC}", "x": "557.00", "y": "-7.00" },
    { "GUID": "{D95C1DFC-137D-48B9-B645-14AC33CB131A}", "x": "461.00", "y": "494.00" }
  ],
  "transitionLayout": [
    { "id": "77", "fromGUID": "{039449F9-2A6D-462C-830A-DA87C0A6B956}", "toGUID": "{D39785A0-1E8D-475A-9ECB-3123D5FE56AB}", "isAutomatic": false,
      "path": [95.83, 236.61, 108.00, 119.00, 245.25, 171.52, 307.64, 145.76] },
    { "id": "78", "fromGUID": "{D39785A0-1E8D-475A-9ECB-3123D5FE56AB}", "toGUID": "{38BA3B83-BF27-421E-8897-3AC014346EAC}", "isAutomatic": false,
      "path": [351.31, 107.61, 356.92, 1.76, 504.81, 61.14, 564.63, 39.23] },
    { "id": "79", "fromGUID": "{D39785A0-1E8D-475A-9ECB-3123D5FE56AB}", "toGUID": "{38BA3B83-BF27-421E-8897-3AC014346EAC}", "isAutomatic": true,
      "path": [392.78, 112.17, 455.33, 89.43, 823.96, 321.27, 631.75, 41.62] },
    { "id": "80", "fromGUID": "{D39785A0-1E8D-475A-9ECB-3123D5FE56AB}", "toGUID": "{D95C1DFC-137D-48B9-B645-14AC33CB131A}", "isAutomatic": false,
      "path": [385.16, 148.46, 572.00, 257.00, 465.15, 381.05, 509.13, 501.64] },
    { "id": "81", "fromGUID": "{D95C1DFC-137D-48B9-B645-14AC33CB131A}", "toGUID": "{039449F9-2A6D-462C-830A-DA87C0A6B956}", "isAutomatic": false,
      "path": [480.83, 501.86, 368.65, 438.69, 187.00, 449.00, 103.68, 277.66] }
  ],
  "scale": "1.00",
  "xposition": "45",
  "yposition": "-31"
}
```

## 3. Comparison with baseline

### Top level and states

| Item | Baseline | Now | Changed | Label |
|---|---|---|---|---|
| Top-level keys (and order) | version, stateLayout, transitionLayout, scale, xposition, yposition | same | no (no new keys) | Confirmed |
| `version` | "1.8" | "1.8" | no | Confirmed |
| `scale` | "1.00" | "1.00" | no | Confirmed |
| `xposition` | "0" | "45" | **yes** | Confirmed |
| `yposition` | "0" | "-31" | **yes** | Confirmed |
| `stateLayout` count / GUID order | 5, (no state) first | 5, same order | no | Confirmed |
| `stateLayout` entry keys | GUID, x, y | GUID, x, y | no | Confirmed |
| (no state) `{00000000-…}` | (103.00, 18.00) | (103.00, 18.00) | no | Confirmed |
| Draft `{039449F9-…}` | (100.00, 100.00) | (50.00, 229.00) | **yes** | Confirmed |
| Review `{D39785A0-…}` | (300.00, 100.00) | (300.00, 100.00) | no | Confirmed |
| Approved `{38BA3B83-…}` | (500.00, 100.00) | (557.00, -7.00) | **yes** | Confirmed |
| Rejected `{D95C1DFC-…}` | (300.00, 250.00) | (461.00, 494.00) | **yes** | Confirmed |

Approved's y is now negative (-7.00). That is recorded as stored.

### Transitions

`transitionLayout` count is 5 (ids 77–81) both before and now, with entry keys `id, fromGUID, toGUID, isAutomatic, path` in both. All Confirmed.

| ID | fromGUID same | toGUID same | isAutomatic (baseline → now) | Path changed | Label |
|---|---|---|---|---|---|
| 77 Draft→Review | yes | yes | false → false | **yes** | Confirmed |
| 78 Review→Approved | yes | yes | false → false | **yes** | Confirmed |
| 79 Review→Approved | yes | yes | true → true | **yes** | Confirmed |
| 80 Review→Rejected | yes | yes | false → false | **yes** | Confirmed |
| 81 Rejected→Draft | yes | yes | false → false | **yes** | Confirmed |

All 8 path numbers per transition:

| ID | Baseline path | Now path |
|---|---|---|
| 77 | 179.81, 123.57, 222.41, 118.16, 265.01, 118.16, 307.61, 123.16 | 95.83, 236.61, 108.00, 119.00, 245.25, 171.52, 307.64, 145.76 |
| 78 | 392.81, 125.52, 431.08, 123.16, 469.34, 123.16, 507.61, 125.28 | 351.31, 107.61, 356.92, 1.76, 504.81, 61.14, 564.63, 39.23 |
| 79 | 392.81, 130.79, 431.08, 133.16, 469.34, 133.16, 507.61, 131.04 | 392.78, 112.17, 455.33, 89.43, 823.96, 321.27, 631.75, 41.62 |
| 80 | 354.60, 148.70, 362.29, 184.64, 363.62, 220.94, 358.55, 257.61 | 385.16, 148.46, 572.00, 257.00, 465.15, 381.05, 509.13, 501.64 |
| 81 | 319.79, 257.86, 269.68, 229.54, 218.18, 193.10, 167.08, 148.54 | 480.83, 501.86, 368.65, 438.69, 187.00, 449.00, 103.68, 277.66 |

Every one of the 40 path numbers differs from its baseline value. Some values are whole numbers (for example `108.00, 119.00` in 77, `572.00, 257.00` in 80, and `187.00, 449.00` in 81), and the rest have two-decimal fractions. That is recorded as stored, with no interpretation.

## 4. Fingerprint comparison (all seven workflows)

The fingerprint covers states, transitions and `LayoutData` only. The baseline for 101–108 is `workflows-after-apply.txt`, and for 109 it is `7BD7FC4A9F1CC1DD`.

| ID | Name | States | Transitions | Baseline | Now | Changed | Label |
|---|---|---|---|---|---|---|---|
| 101 | Canvas Sample - Invoice Approval | 7 | 7 | B10FCC5AD709CE7B | B10FCC5AD709CE7B | no | Confirmed |
| 102 | Claude Demo - Supplier Contract Review | 8 | 10 | 96EE625ECF78DCA1 | 96EE625ECF78DCA1 | no | Confirmed |
| 103 | Claude Demo 2 - Contract Revisions | 7 | 10 | 22721BF32575445D | 22721BF32575445D | no | Confirmed |
| 104 | Claude Demo 3 - Contract Routing | 7 | 10 | 54DF6273A2E98FF6 | 54DF6273A2E98FF6 | no | Confirmed |
| 107 | Acme - NDA | 5 | 9 | E688AEE98F2EAE23 | E688AEE98F2EAE23 | no | Confirmed |
| 108 | Acme - Service Agreement | 10 | 16 | A779E31BE78A5D44 | A779E31BE78A5D44 | no | Confirmed |
| 109 | Bridge Test - 2026-11-10 08:36 | 4 | 5 | 7BD7FC4A9F1CC1DD | **8A37D0DCD73E357B** | **yes** | Confirmed |

Workflow 109's states and transitions read back unchanged (section 5), so its fingerprint change matches the `LayoutData` change in section 3. No workflow was added or removed.

## 5. Transitions check (workflow 109)

| ID | From → To | Name | TriggerMode | Expected | Label |
|---|---|---|---|---|---|
| 77 | 162 Draft → 163 Review | Submit | 0 | 0 | Confirmed |
| 78 | 163 Review → 164 Approved | Approve | 0 | 0 | Confirmed |
| 79 | 163 Review → 164 Approved | Auto-approve over 1000 | 4 | 4 | Confirmed |
| 80 | 163 Review → 165 Rejected | Reject | 0 | 0 | Confirmed |
| 81 | 165 Rejected → 162 Draft | Return to draft | 0 | 0 | Confirmed |

- **Confirmed:** the four states 162–165 are unchanged in name, StateFlag 0 and GUID.
- **Confirmed:** transition 79's criterion still reads `PD=1056 CondType=5 Value=1000.00 ValueType=3`.
- **Confirmed:** the transition descriptions are unchanged.

## 6. Optional: workflow 108 entry-transition check

**Not run.** Harry has not confirmed it yet.

## 7. Not verified

- **Unsaved canvas changes.** Any move made in M-Files Admin after the most recent save is not in the stored `LayoutData` and cannot be read by this check.
- Whether the stored layout matches what Harry currently sees on screen.
- How many saves happened between the baseline and this read. Only the end state is visible.
- What the 4 points of each `path` represent, and the coordinate meaning of `xposition`/`yposition`.
- Permissions, state actions and anything else outside the fingerprint's coverage.

## 8. Questions for Harry

1. Did you move Review, or leave it in place? It is stored unchanged at (300, 100).
2. Is the canvas in Admin currently showing the same positions as section 2, or have you made further moves since your last save?
3. Do you want the optional workflow 108 entry-transition check run now?

---

# Re-check 2 (read at 2026-11-10 09:25:24)

Same method: the unmodified, read-only `snapshot.ps1`. The vault `test` `{A81EA5C5-…}` matched by name and GUID. Raw output: `layout-recheck-2026-11-10_092524.json` (1,468 bytes, verbatim). The comparison is against re-check 1 (09:23:13) above. As before, only the **stored** layout is visible, not unsaved canvas moves.

## Summary

**Confirmed:** the stored layout changed again, so another save reached the vault between 09:23 and 09:25. Workflow 109's fingerprint is now `636A15D182BE1F7A`, no longer `8A37D0DCD73E357B`. **Confirmed:** all five state positions, `version`, `scale`, `xposition`/`yposition`, every `fromGUID`/`toGUID`/`isAutomatic`, and the key structure are identical to re-check 1. **Confirmed:** the only changes are small shifts in transition `path` numbers, at most 0.91 units, on all five transitions. **Confirmed:** the states (162–165), the transitions (77–81, TriggerMode 0, 0, 4, 0, 0), transition 79's criterion, and the other six workflows' fingerprints are unchanged.

## Path differences from re-check 1

These are the path values (index 0–7) that changed. Every other value is identical.

| ID | Index: 09:23 → 09:25 (delta) |
|---|---|
| 77 | 5: 171.52 → 171.51 (-0.01); 7: 145.76 → 145.74 (-0.02) |
| 78 | 0: 351.31 → 351.30 (-0.01); 2: 356.92 → 357.16 (+0.24); 3: 1.76 → 1.77 (+0.01); 4: 504.81 → 504.92 (+0.11); 5: 61.14 → 61.48 (+0.34); 6: 564.63 → 564.80 (+0.17); 7: 39.23 → 39.71 (+0.48) |
| 79 | 1: 112.17 → 112.47 (+0.30); 2: 455.33 → 455.08 (-0.25); 3: 89.43 → 89.66 (+0.23); 4: 823.96 → 823.35 (-0.61); 5: 321.27 → 320.95 (-0.32); 6: 631.75 → 630.84 (-0.91); 7: 41.62 → 41.63 (+0.01) |
| 80 | 2: 572.00 → 572.03 (+0.03); 3: 257.00 → 256.97 (-0.03); 4: 465.15 → 465.20 (+0.05); 6: 509.13 → 509.21 (+0.08); 7: 501.64 → 501.63 (-0.01) |
| 81 | 0: 480.83 → 480.70 (-0.13); 2: 368.65 → 368.56 (-0.09); 4: 187.00 → 186.94 (-0.06); 5: 449.00 → 448.99 (-0.01) |

Full 09:25 path arrays, as stored:
- 77: 95.83, 236.61, 108.00, 119.00, 245.25, 171.51, 307.64, 145.74
- 78: 351.30, 107.61, 357.16, 1.77, 504.92, 61.48, 564.80, 39.71
- 79: 392.78, 112.47, 455.08, 89.66, 823.35, 320.95, 630.84, 41.63
- 80: 385.16, 148.46, 572.03, 256.97, 465.20, 381.05, 509.21, 501.63
- 81: 480.70, 501.86, 368.56, 438.69, 186.94, 448.99, 103.68, 277.66

## Fingerprints

| ID | 09:23 | 09:25 | Changed |
|---|---|---|---|
| 101 | B10FCC5AD709CE7B | B10FCC5AD709CE7B | no |
| 102 | 96EE625ECF78DCA1 | 96EE625ECF78DCA1 | no |
| 103 | 22721BF32575445D | 22721BF32575445D | no |
| 104 | 54DF6273A2E98FF6 | 54DF6273A2E98FF6 | no |
| 107 | E688AEE98F2EAE23 | E688AEE98F2EAE23 | no |
| 108 | A779E31BE78A5D44 | A779E31BE78A5D44 | no |
| 109 | 8A37D0DCD73E357B | **636A15D182BE1F7A** | **yes** (path values only) |

## Not verified

- Unsaved canvas moves.
- Whether these sub-unit path shifts came from a manual edit or from Admin recomputing lines on save. The data shows only the values.

## Questions for Harry

1. Between 09:23 and 09:25, did you save again without moving anything, or did you nudge any transition lines?
2. Is there still an unsaved move on the canvas that you expected to see here?

---

# Re-check 3 (read at 2026-11-10 09:30:24)

Same unmodified, read-only `snapshot.ps1`. The vault `test` `{A81EA5C5-…}` matched by name and GUID. Raw output: `layout-recheck-2026-11-10_093024.json` (1,469 bytes, verbatim). Compared against re-check 2 (09:25:24). Only the **stored** state is visible.

## Summary

**Confirmed:** the state renames and new transition lines were saved. Workflow 109's fingerprint is now `0773159D3AFFACA2`, where re-check 2 gave `636A15D182BE1F7A`. **Confirmed:** all four states were renamed, with IDs, GUIDs and StateFlag unchanged. **Confirmed:** Rejected12 moved, and all five transition paths changed. **Confirmed:** the transitions' names, endpoints, TriggerMode (0, 0, 4, 0, 0), descriptions and transition 79's criterion are unchanged, as are the other six workflows' fingerprints.

## State names (stored outside LayoutData)

| ID | GUID | 09:25 name | 09:30 name | Label |
|---|---|---|---|---|
| 162 | {039449F9-…} | Draft | Draft12 | Confirmed |
| 163 | {D39785A0-…} | Review | Review12 | Confirmed |
| 164 | {38BA3B83-…} | Approved | Approved12 | Confirmed |
| 165 | {D95C1DFC-…} | Rejected | Rejected12 | Confirmed |

**Confirmed:** `LayoutData` keys states by GUID only and holds no names. The renames show up in the state list, not in the layout string.

## Layout comparison with re-check 2

| Item | 09:25 | 09:30 | Changed |
|---|---|---|---|
| Keys, `version`, `scale` | same, "1.8", "1.00" | same | no |
| `xposition` / `yposition` | 45 / -31 | 45 / -31 | no |
| (no state) | (103.00, 18.00) | (103.00, 18.00) | no |
| Draft12 | (50.00, 229.00) | (50.00, 229.00) | no |
| Review12 | (300.00, 100.00) | (300.00, 100.00) | no |
| Approved12 | (557.00, -7.00) | (557.00, -7.00) | no |
| Rejected12 | (461.00, 494.00) | **(859.00, 538.00)** | **yes** |

| ID | from/to/isAutomatic same | Path values changed | 09:30 path |
|---|---|---|---|
| 77 | yes | 7 of 8 | 103.54, 236.61, 114.15, 119.63, 248.67, 173.26, 309.28, 148.22 |
| 78 | yes | 7 of 8 | 359.07, 107.61, 364.17, 2.03, 509.25, 62.68, 567.76, 41.38 |
| 79 | yes | 7 of 8 | 408.51, 109.38, 468.62, 87.39, 826.58, 322.48, 638.33, 41.63 |
| 80 | yes | 8 of 8 | 408.80, 139.87, 713.06, 210.08, 729.06, 407.81, 897.71, 545.79 |
| 81 | yes | 8 of 8 | 867.17, 546.86, 648.69, 470.70, 359.05, 473.64, 125.89, 277.54 |

## Fingerprints

101 `B10FCC5AD709CE7B`, 102 `96EE625ECF78DCA1`, 103 `22721BF32575445D`, 104 `54DF6273A2E98FF6`, 107 `E688AEE98F2EAE23` and 108 `A779E31BE78A5D44` are all unchanged. 109 changed from `636A15D182BE1F7A` to **`0773159D3AFFACA2`**, which covers both the state names and the `LayoutData` change.

## Not verified

- Unsaved canvas moves.
- Whether the renames were intended to be kept. The vault now stores them.

## Questions for Harry

1. Do you want the original state names (Draft, Review, Approved, Rejected) restored later? I won't change anything unless you ask, and any rename back would be a write.
2. Is Rejected12 at (859, 538) where you put it?
