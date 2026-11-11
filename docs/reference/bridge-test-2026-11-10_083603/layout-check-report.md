# Layout check after Admin Save: workflow 109

- **Vault:** `test` `{A81EA5C5-46E7-43B7-825C-89C658900A74}`. It was confirmed online and the name matched.
- **Workflow:** 109 `Bridge Test - 2026-11-10 08:36`
- **Method:** the existing read-only `snapshot.ps1`, from the earlier session's scratchpad, run unmodified with `-DetailName`. It uses only getters plus login and logout, and calls no Add, Update, Remove, Set, or Save method.
- **Checked:** 2026-11-10

## 1. Summary

**Confirmed:** Admin Save kept the four state positions and `version` / `scale` / `xposition` / `yposition` exactly as the script wrote them. **Confirmed:** Admin added two things. One is a fifth `stateLayout` entry for **(no state)**, keyed by the all-zero GUID, at (103.00, 18.00). The other is five `transitionLayout` entries, one per transition 77–81, each with a 4-point (8-number) `path` and an `isAutomatic` flag. **Confirmed:** only workflow 109's fingerprint changed. The other six workflows are unchanged. **Confirmed:** workflow 109's five transitions, IDs 77–81, are unchanged, with TriggerMode 0, 0, 4, 0, 0.

## 2. Raw LayoutData, after Admin Save

This is the verbatim string as stored (1,474 bytes). It is also saved unformatted, with no BOM and no trailing newline, as `layout-after-admin-save.json`:

```
{"version":"1.8","stateLayout":[{"GUID":"{00000000-0000-0000-0000-000000000000}","x":"103.00","y":"18.00"},{"GUID":"{039449F9-2A6D-462C-830A-DA87C0A6B956}","x":"100.00","y":"100.00"},{"GUID":"{D39785A0-1E8D-475A-9ECB-3123D5FE56AB}","x":"300.00","y":"100.00"},{"GUID":"{38BA3B83-BF27-421E-8897-3AC014346EAC}","x":"500.00","y":"100.00"},{"GUID":"{D95C1DFC-137D-48B9-B645-14AC33CB131A}","x":"300.00","y":"250.00"}],"transitionLayout":[{"id":"77","fromGUID":"{039449F9-2A6D-462C-830A-DA87C0A6B956}","toGUID":"{D39785A0-1E8D-475A-9ECB-3123D5FE56AB}","isAutomatic":false,"path":[179.81,123.57,222.41,118.16,265.01,118.16,307.61,123.16]},{"id":"78","fromGUID":"{D39785A0-1E8D-475A-9ECB-3123D5FE56AB}","toGUID":"{38BA3B83-BF27-421E-8897-3AC014346EAC}","isAutomatic":false,"path":[392.81,125.52,431.08,123.16,469.34,123.16,507.61,125.28]},{"id":"79","fromGUID":"{D39785A0-1E8D-475A-9ECB-3123D5FE56AB}","toGUID":"{38BA3B83-BF27-421E-8897-3AC014346EAC}","isAutomatic":true,"path":[392.81,130.79,431.08,133.16,469.34,133.16,507.61,131.04]},{"id":"80","fromGUID":"{D39785A0-1E8D-475A-9ECB-3123D5FE56AB}","toGUID":"{D95C1DFC-137D-48B9-B645-14AC33CB131A}","isAutomatic":false,"path":[354.60,148.70,362.29,184.64,363.62,220.94,358.55,257.61]},{"id":"81","fromGUID":"{D95C1DFC-137D-48B9-B645-14AC33CB131A}","toGUID":"{039449F9-2A6D-462C-830A-DA87C0A6B956}","isAutomatic":false,"path":[319.79,257.86,269.68,229.54,218.18,193.10,167.08,148.54]}],"scale":"1.00","xposition":"0","yposition":"0"}
```

Pretty-printed copy. The values are exactly as stored. Note that `x`/`y` are **strings** and `path` values are **numbers**.

```json
{
  "version": "1.8",
  "stateLayout": [
    { "GUID": "{00000000-0000-0000-0000-000000000000}", "x": "103.00", "y": "18.00" },
    { "GUID": "{039449F9-2A6D-462C-830A-DA87C0A6B956}", "x": "100.00", "y": "100.00" },
    { "GUID": "{D39785A0-1E8D-475A-9ECB-3123D5FE56AB}", "x": "300.00", "y": "100.00" },
    { "GUID": "{38BA3B83-BF27-421E-8897-3AC014346EAC}", "x": "500.00", "y": "100.00" },
    { "GUID": "{D95C1DFC-137D-48B9-B645-14AC33CB131A}", "x": "300.00", "y": "250.00" }
  ],
  "transitionLayout": [
    {
      "id": "77",
      "fromGUID": "{039449F9-2A6D-462C-830A-DA87C0A6B956}",
      "toGUID": "{D39785A0-1E8D-475A-9ECB-3123D5FE56AB}",
      "isAutomatic": false,
      "path": [179.81, 123.57, 222.41, 118.16, 265.01, 118.16, 307.61, 123.16]
    },
    {
      "id": "78",
      "fromGUID": "{D39785A0-1E8D-475A-9ECB-3123D5FE56AB}",
      "toGUID": "{38BA3B83-BF27-421E-8897-3AC014346EAC}",
      "isAutomatic": false,
      "path": [392.81, 125.52, 431.08, 123.16, 469.34, 123.16, 507.61, 125.28]
    },
    {
      "id": "79",
      "fromGUID": "{D39785A0-1E8D-475A-9ECB-3123D5FE56AB}",
      "toGUID": "{38BA3B83-BF27-421E-8897-3AC014346EAC}",
      "isAutomatic": true,
      "path": [392.81, 130.79, 431.08, 133.16, 469.34, 133.16, 507.61, 131.04]
    },
    {
      "id": "80",
      "fromGUID": "{D39785A0-1E8D-475A-9ECB-3123D5FE56AB}",
      "toGUID": "{D95C1DFC-137D-48B9-B645-14AC33CB131A}",
      "isAutomatic": false,
      "path": [354.60, 148.70, 362.29, 184.64, 363.62, 220.94, 358.55, 257.61]
    },
    {
      "id": "81",
      "fromGUID": "{D95C1DFC-137D-48B9-B645-14AC33CB131A}",
      "toGUID": "{039449F9-2A6D-462C-830A-DA87C0A6B956}",
      "isAutomatic": false,
      "path": [319.79, 257.86, 269.68, 229.54, 218.18, 193.10, 167.08, 148.54]
    }
  ],
  "scale": "1.00",
  "xposition": "0",
  "yposition": "0"
}
```

## 3. Differences from the script's write

The comparison is against `rollback/2026-11-10_083708_create-workflow/layout-readback.json`.

| Item | Script wrote | Now stored | Changed | Label |
|---|---|---|---|---|
| Top-level keys | version, stateLayout, transitionLayout, scale, xposition, yposition | same six, same order | no (no new top-level keys) | Confirmed |
| `version` | `"1.8"` | `"1.8"` | no | Confirmed |
| `stateLayout` entry count | 4 | 5 | **yes** (+1: (no state)) | Confirmed |
| Draft `{039449F9-…}` | (100.00, 100.00) | (100.00, 100.00) | no | Confirmed |
| Review `{D39785A0-…}` | (300.00, 100.00) | (300.00, 100.00) | no | Confirmed |
| Approved `{38BA3B83-…}` | (500.00, 100.00) | (500.00, 100.00) | no | Confirmed |
| Rejected `{D95C1DFC-…}` | (300.00, 250.00) | (300.00, 250.00) | no | Confirmed |
| `stateLayout` entry keys | GUID, x, y | GUID, x, y (no new per-entry keys) | no | Confirmed |
| `transitionLayout` | `[]` (empty) | 5 entries (ids "77"–"81") | **yes** | Confirmed |
| `transitionLayout` entry keys | n/a | id, fromGUID, toGUID, isAutomatic, path | **new** | Confirmed |
| `isAutomatic` values | n/a | 77 false, 78 false, **79 true**, 80 false, 81 false | **new** | Confirmed |
| `path` length | n/a | 8 numbers per transition, on all 5 | **new** | Confirmed |
| `scale` | `"1.00"` | `"1.00"` | no | Confirmed |
| `xposition` | `"0"` | `"0"` | no | Confirmed |
| `yposition` | `"0"` | `"0"` | no | Confirmed |

Observed without interpretation: every `transitionLayout` entry's `fromGUID`/`toGUID` matches the state GUIDs of that transition's From/To states (77: Draft→Review, 78 and 79: Review→Approved, 80: Review→Rejected, 81: Rejected→Draft). The `isAutomatic: true` entry is transition 79, the only one with TriggerMode 4.

## 4. (no state) position and where it is stored

- **Confirmed:** it is stored in the **same `LayoutData` string**, as an ordinary entry in the `stateLayout` array, the first entry in the array.
- **Confirmed:** its key is `"GUID": "{00000000-0000-0000-0000-000000000000}"` (the all-zero GUID). It has the same shape as the real states (GUID, x, y), with no special key or flag.
- **Confirmed:** position **x = "103.00", y = "18.00"**.
- **Not verified:** where Admin drew (no state) before the move, since the script's write held no entry for it, so no "before" position was ever stored.

## 5. Fingerprint comparison (all seven workflows)

This run compares against `workflows-after-apply.txt`. The fingerprint covers states, transitions, and `LayoutData` only, not permissions or descriptions.

| ID | Name | States | Transitions | After apply | Now | Changed | Label |
|---|---|---|---|---|---|---|---|
| 101 | Canvas Sample - Invoice Approval | 7 | 7 | B10FCC5AD709CE7B | B10FCC5AD709CE7B | no | Confirmed |
| 102 | Claude Demo - Supplier Contract Review | 8 | 10 | 96EE625ECF78DCA1 | 96EE625ECF78DCA1 | no | Confirmed |
| 103 | Claude Demo 2 - Contract Revisions | 7 | 10 | 22721BF32575445D | 22721BF32575445D | no | Confirmed |
| 104 | Claude Demo 3 - Contract Routing | 7 | 10 | 54DF6273A2E98FF6 | 54DF6273A2E98FF6 | no | Confirmed |
| 107 | Acme - NDA | 5 | 9 | E688AEE98F2EAE23 | E688AEE98F2EAE23 | no | Confirmed |
| 108 | Acme - Service Agreement | 10 | 16 | A779E31BE78A5D44 | A779E31BE78A5D44 | no | Confirmed |
| 109 | Bridge Test - 2026-11-10 08:36 | 4 | 5 | 2723FA28C0F3E7D3 | **7BD7FC4A9F1CC1DD** | **yes** | Confirmed |

Workflow 109's states and transitions read back identical (section 6, and the STATE lines match `03-readback.txt`). So its fingerprint change matches the `LayoutData` change described in section 3. No other workflow appeared or disappeared.

## 6. Transitions check (workflow 109)

| ID | From → To | Name | TriggerMode now | Expected | Label |
|---|---|---|---|---|---|
| 77 | 162 Draft → 163 Review | Submit | 0 | 0 | Confirmed |
| 78 | 163 Review → 164 Approved | Approve | 0 | 0 | Confirmed |
| 79 | 163 Review → 164 Approved | Auto-approve over 1000 | 4 | 4 | Confirmed |
| 80 | 163 Review → 165 Rejected | Reject | 0 | 0 | Confirmed |
| 81 | 165 Rejected → 162 Draft | Return to draft | 0 | 0 | Confirmed |

- **Confirmed:** there are five transitions, IDs 77–81, with no additions or removals.
- **Confirmed:** transition 79's trigger criterion still reads `PD=1056 CondType=5 Value=1000.00 ValueType=3`, identical to `03-readback.txt`.
- **Confirmed:** the transition descriptions also read back identical, even though the fingerprint doesn't cover them.
- **Confirmed:** the four states (162–165) are unchanged: same names, StateFlag 0, same GUIDs.

## 7. Not verified

- Permissions, state actions, notifications, and anything else outside the fingerprint's coverage on workflow 109. Only names, flags, GUIDs, endpoints, TriggerMode, transition 79's criterion, and descriptions were read.
- What coordinate system the `path` numbers use, and what each of the four points represents. The data only shows 4 (x, y) pairs per transition.
- Whether Admin rewrites `transitionLayout` paths on every save or only when something moves.
- Whether Admin would accept or re-render a `LayoutData` string written with a (no state) entry and/or `transitionLayout` paths by a script. Nothing was written to test it, per this check's read-only limit.
- What Admin did on screen before the move (no "before" position exists for (no state)).

## 8. Questions for Harry

1. Did you move only the **(no state)** box before saving, or did you also touch any transition line? This determines whether the five `transitionLayout` paths are Admin's own auto-generated routing or your edits.
2. Should the canvas → workflow script start writing a (no state) entry (all-zero GUID) and/or `transitionLayout` paths, now that their stored shape is confirmed? Or should it keep writing `stateLayout` only and leave the rest to Admin?
3. Workflow 109 has no entry transition from (no state). Do you want the same check repeated on a workflow that has one (for example, one of the Acme workflows), to see whether that transition gets a `transitionLayout` entry and what its `fromGUID` is?
