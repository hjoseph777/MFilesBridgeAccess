# Live run instructions: three cycles, then Claude

Status: written 2026-11-13 by Claude. Target: `testVault` only. Run in pwsh 7, from the repo root. Nothing here edits the PRD.

## Before you start

| Check | How | Expected |
|---|---|---|
| Vault is at the baseline | `pwsh -NoProfile -File .\scripts\bridge-apply.ps1 -Status` | value lists 18, object types 7, properties 95, classes 7, workflows 0 (metadata version 212 or higher) |
| Tests still pass | `pwsh -NoProfile -File .\scripts\spikes\test-apply.ps1` | "All apply tests passed" |
| No leftover journal | `local\applied\` holds only `e8539ed1-...json` (the first 8b run) | |

If the counts differ from the baseline, stop and tell Claude before anything else.

## Items 1 to 3

| Item | What | Plan ID (or tool) | Expected counts after apply |
|---|---|---|---|
| 1a | 8b-H cycle | `2f7bf060-e055-40dd-9ca3-c7f01d7ef065` | 25 / 12 / 127 / 12 / 0 |
| 1b | 8c cycle (workflows) | `a21895c2-c1e2-4e19-94fb-8241209695a9` | 18 / 7 / 95 / 7 / 2 |
| 1c | 8d cycle (full Acme) | `a8070f77-048c-462a-ad1e-6881618d04df` | 25 / 12 / 127 / 15 / 2 |
| 2 | Claude desktop config and restart | `mcp/README.md`, step 9 report | `bridge_status` writesEnabled false |
| 3 | One approved apply through Claude | handshake below | same as 1c |

Order: 1a, then 1b, then 1c. Each ends at the baseline before the next starts.

## One cycle in one call: cycle6.ps1 (recommended)

`cycle6.ps1` (repo root) runs the baseline check and the six commands below for one cycle, with a pause between steps. It stops at the first failure, never rolls back by itself and never types for you. Run it from the repo root in your own pwsh 7 console (not from a pipe, not with `-NonInteractive`).

| # | Command | Expected |
|---|---|---|
| 1 | `pwsh -NoProfile -File .\cycle6.ps1 -Cycle 8bH -DryRunOnly` | Baseline PASS, 1 dry run PASS, `DRY RUN ONLY PASSED. Nothing was written.`, exit 0. No prompt. |
| 2 | `pwsh -NoProfile -File .\cycle6.ps1 -Cycle 8bH` | Seven summary rows PASS, `CYCLE PASSED. Vault is back at the baseline.` |
| 3 | Same two commands with `-Cycle 8c`, then with `-Cycle 8d` | Same results; counts after apply as in the table above |

Options: `-PlanId <guid>` (a newer plan, for example after `E_PLAN_STALE`), `-PauseSeconds <n>` (default 5).

Prompts: at step 2 (apply) and step 5 (rollback) the script prints `bridge-apply.ps1 will ask: Type testVault to confirm...`, then bridge-apply.ps1 shows `Type testVault to confirm:`. Type `testVault` exactly and press Enter. Anything else cancels that step with nothing written, and the cycle stops.

Before anything runs, the script stops (nothing run) if the plan ID is not a GUID, the plan file is missing, a journal already exists for the plan, or the vault is not at 18 / 7 / 95 / 7 / 0.

Log: `local\cycle-logs\cycle-<cycle>-<dryrun|full>-<time>.log`. It holds the read-only steps (dry run, readback, rollback dry runs), the counts and the journal status after steps 2 and 5, and the summary. The text that bridge-apply prints during steps 2 and 5 appears only in the console (the console is handed to bridge-apply so its prompt is visible): copy it from the console if a step fails.

If it stops: send Claude the console text from the `=== <step> ===` header to the end, plus the log file. Follow the `STOP:` line; when it prints a rollback dry run command, run that command and send its output before anything else.

## One cycle (six commands, by hand). Replace `<plan>` with the plan ID

| # | Command | Expected |
|---|---|---|
| 1 | `pwsh -NoProfile -File .\scripts\bridge-apply.ps1 -PlanId <plan>` | Dry run, no error, would-create count, no journal |
| 2 | `pwsh -NoProfile -File .\scripts\bridge-apply.ps1 -PlanId <plan> -Apply` (type `testVault`) | `ok: True`, counts as in the table, readback all `match`, journal complete |
| 3 | `pwsh -NoProfile -File .\scripts\bridge-apply.ps1 -Readback <plan>` | All `match` |
| 4 | `pwsh -NoProfile -File .\scripts\bridge-apply.ps1 -Rollback <plan>` | Dry run, lists what would be removed |
| 5 | `pwsh -NoProfile -File .\scripts\bridge-apply.ps1 -Rollback <plan> -Apply` (type `testVault`) | `countsCheck: match=True`, counts 18 / 7 / 95 / 7 / 0 |
| 6 | `pwsh -NoProfile -File .\scripts\bridge-apply.ps1 -Rollback <plan>` | Nothing to remove, every item under `removed:` |

Save the output of each cycle (copy the console text to a file, or paste it to Claude). Do not delete anything in `local\`.

## What to watch for (first time on the real vault)

| Cycle | First live test of | Look at |
|---|---|---|
| 1a | Reserved-name guard with the real plan | Same result as the first 8b run: 38 creates, readback all match |
| 1b | Workflow, state and transition create; workflow remove | The observation "workflow automatic items" (expect 0 states and 0 transitions added by M-Files); in step 5 the line "workflow children gone" with `stillFound` 0 |
| 1c | Class create with associations, required flags and workflow link | Readback of each class: workflow, ForceWorkflow, associations; `W_OBJECTS_NOT_CHECKED` in rollback is normal |

## If something fails

1. Stop. Do not run the same `-Apply` again.
2. Copy the console output and tell Claude.
3. If a journal file for that plan exists in `local\applied\`, run step 4 (rollback dry run) and show Claude the output before the `-Apply`. The rollback removes only what the journal lists.
4. `E_PLAN_STALE` means the vault changed or the plan was used: plan again (`bridge-plan.ps1 -BlueprintPath <blueprint> -Json`) and use the new plan ID. Any change to planner code or to a fingerprint input invalidates saved plans; re-plan before a live cycle, even if the vault counts are unchanged. Blueprints: `local\apply-8b-blueprint.json`, `local\apply-8c-blueprint.json`, `local\apply-8d-blueprint.json`.
5. Never edit or delete a journal or an approval file by hand.

## Item 2: connect Claude desktop

| Step | Action |
|---|---|
| 1 | Edit `C:\Users\50594893\AppData\Local\Claude-Data\claude_pzs8sxrjxfjjc\claude_desktop_config.json`; add the `mfiles-bridge` entry from the step 9 report (leave `env` empty: writes stay off) |
| 2 | Quit Claude desktop completely (tray, Quit), start it again |
| 3 | Ask Claude to call `bridge_status`: expect `writesEnabled: false`, `serverVersion 0.2.0` |
| 4 | Ask Claude to call `vault_status`: expect `testVault` and the baseline counts |
| 5 | Ask Claude to call `bridge_check` on `blueprints/demo-acme/fixture/blueprint.json`: expect ok, 0 errors, warning W_DESIGN_NOT_APPROVED |

Find the right file with Claude desktop, Settings, Developer, Edit Config. Do not keep a second copy of the config in another folder.

## Item 3: approved apply through Claude

| # | Who | Action | Expected |
|---|---|---|---|
| 1 | You | Paste Master Prompt v3.4 Part A into the Claude desktop chat, fill Part B (B1 from `bridge_status` and `vault_status`) | |
| 2 | Claude | `bridge_plan` on `local/apply-8d-blueprint.json` | New plan ID, create 53, reuse 3, implicit 10, conflict 0 |
| 3 | Claude | `bridge_apply` with that plan ID, no approval file | Dry run, 53 would-create |
| 4 | You | In your pwsh console: `pwsh -NoProfile -File .\scripts\bridge-approve.ps1 -PlanId <planId>`; read the summary; type `testVault` | Approval file path printed |
| 5 | You | Add `"env": { "BRIDGE_WRITES_ENABLED": "1" }` to the config, restart Claude desktop, ask for `bridge_status` | `writesEnabled: true` |
| 6 | You | Tell Claude the approval file path (within 15 minutes) | |
| 7 | Claude | `bridge_apply` with plan ID and the path | ok, readback all match, counts 25 / 12 / 127 / 15 / 2 |
| 8 | Claude | `bridge_readback` | All match |
| 9 | You | `bridge-approve.ps1 -PlanId <planId> -Rollback`, type `testVault` | Rollback approval path |
| 10 | Claude | `bridge_rollback` with plan ID and the rollback approval path | countsCheck match=True, 18 / 7 / 95 / 7 / 0 |
| 11 | You | Remove the `BRIDGE_WRITES_ENABLED` entry and restart Claude desktop | writes off again |

Safety: do not give any other AI tool (filesystem or shell) write access to `local\`. Claude never approves; it only passes the path you give.

## Step 8e: small readback test

This section is separate from the three earlier cycles. Use the test blueprint
`local/apply-8e-blueprint.json`, whose target is exactly `testVault`. PowerShell
7 only. Before any vault-connected command, Harry must confirm that the
M-Files Admin tools are online. Do not start `testVault` separately. No
Conformity vault is in scope.

The blueprint has one value list with two values, one real object type, one
Text property, and one class associating that property as required. Its
synthetic names end in `26064e60`; the second value is written in JSON as
`Caf\u00e9 26064e60`. The item modes are `create`; the plan must report only
creates for declared items and no conflicts. Stop if any name or alias is
matched or refused.

### Offline check

```powershell
pwsh -NoProfile -File .\scripts\bridge-check.ps1 -BlueprintPath .\local\apply-8e-blueprint.json
```

Expected: exit code 0, `ok: true`, `W_DESIGN_NOT_APPROVED`, and
`W_DESIGNED_VALUE` for both synthetic values.

### Read-only plan

After confirming the Admin tools are online, run the plan twice:

```powershell
pwsh -NoProfile -File .\scripts\bridge-plan.ps1 -BlueprintPath .\local\apply-8e-blueprint.json -Json
pwsh -NoProfile -File .\scripts\bridge-plan.ps1 -BlueprintPath .\local\apply-8e-blueprint.json -Json
```

Confirmed read-only results for this blueprint:

| Run | Plan ID | Fingerprint | Create | Reuse | Implicit | Conflict |
|---|---|---|---:|---:|---:|---:|
| 1 | `6f00f641-af48-414b-b988-baa622101069` | `153efc97f7a731cf473a2b79597397ce0ee8f2ddd985d51f92e89f9312b20f26` | 6 | 0 | 2 | 0 |
| 2 | `363bfd73-8f42-4c44-b0e2-c8268800bc79` | `153efc97f7a731cf473a2b79597397ce0ee8f2ddd985d51f92e89f9312b20f26` | 6 | 0 | 2 | 0 |

Both plans found every declared item as `create`; no name or alias matched an
existing item. The two implicit plan items are the object type's default
property and same-named class. Automatic owner properties are reflected in
the expected property counts, not separate plan items. The second plan ID is
for this exact blueprint byte sequence. Do not run any other command against
the vault in this planning step.

The blueprint checksum hashes the file's raw bytes. If the blueprint is
re-saved (for example, an editor adds or removes a UTF-8 BOM), the saved plan
goes stale. Run `bridge-plan` again and use its new plan ID before apply.

### Apply and readback (blocked until design approval)

This test blueprint deliberately has `approval.design: false`. `bridge-apply`
requires that field to be true and will return `E_NOT_APPROVED` while it is
false; it cannot complete the apply/readback test as-is. Do not change the
approval fields without Harry's approval. After Harry approves the design,
updates the blueprint accordingly, and the checker and plan pass again, use
the new plan ID. The current unapproved plan ID is
`363bfd73-8f42-4c44-b0e2-c8268800bc79`; do not use it after that edit:

```powershell
pwsh -NoProfile -File .\scripts\bridge-apply.ps1 -PlanId 363bfd73-8f42-4c44-b0e2-c8268800bc79 -Json
```

Expected for that command: `E_NOT_APPROVED`; no write is allowed. Only after
Harry approves the design and updates the blueprint, run the checker and
create a new plan:

```powershell
pwsh -NoProfile -File .\scripts\bridge-check.ps1 -BlueprintPath .\local\apply-8e-blueprint.json
pwsh -NoProfile -File .\scripts\bridge-plan.ps1 -BlueprintPath .\local\apply-8e-blueprint.json -Json
pwsh -NoProfile -File .\scripts\bridge-plan.ps1 -BlueprintPath .\local\apply-8e-blueprint.json -Json
pwsh -NoProfile -File .\scripts\bridge-apply.ps1 -PlanId <NEW_APPROVED_PLAN_ID> -Json
pwsh -NoProfile -File .\scripts\bridge-apply.ps1 -PlanId <NEW_APPROVED_PLAN_ID> -Apply
```

Apply requires typed confirmation `testVault`. Immediately after a successful
apply and before any manual change, run:

```powershell
pwsh -NoProfile -File .\scripts\bridge-apply.ps1 -Readback <NEW_APPROVED_PLAN_ID> -Json
```

Expected: `ok: true`; the required class association is present, and the
readback key `Café 26064e60` is identical to the JSON value
`Caf\u00e9 26064e60`.

In M-Files Admin, make exactly one change to the bridge-created class
`Bridge 8e Record Entry 26064e60`: remove its association to
`Bridge 8e Note 26064e60` and save. Change nothing else. Then run readback
again:

```powershell
pwsh -NoProfile -File .\scripts\bridge-apply.ps1 -Readback <NEW_APPROVED_PLAN_ID> -Json
```

Expected: `ok: false`, `E_READBACK`, with a detail naming
`Bridge 8e Note 26064e60` as no longer associated.

### Rollback

Preview first, inspect the result, then run rollback only on purpose. The
rollback apply command requires typed confirmation `testVault`.

```powershell
pwsh -NoProfile -File .\scripts\bridge-apply.ps1 -Rollback <NEW_APPROVED_PLAN_ID> -Json
pwsh -NoProfile -File .\scripts\bridge-apply.ps1 -Rollback <NEW_APPROVED_PLAN_ID> -Apply
```

Expected counts after a successful rollback, assuming the baseline has not
otherwise changed: value lists 18, object types 7, properties 95, classes 7,
workflows 0. Apply counts are expected to be value lists 20 (18 + one user
list + one real object type), object types 8 (7 + one), properties 99 (95 +
the value-list owner, object-type owner, object-type default, and declared
Text property), classes 9 (7 + the implicit object-type class + declared
class), and workflows 0. The two list values do not change the list count.
The metadata version is expected to rise during apply and is not restored by
rollback; record the actual value at each stage.
