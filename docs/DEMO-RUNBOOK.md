# Demo runbook

`testVault` only · Claude desktop · Master Prompt v3.4 · Mode 2: Demo build. Count order: value lists / object types / properties / classes / workflows.

## Run order

1. **Preflight — Harry + Claude.** Before any vault-connected tool, Harry confirms “M-Files Admin tools are online.” Before opening the demo chat, Harry sets `mcpServers.mfiles-bridge.env` in `C:\Users\50594893\AppData\Local\Claude-Data\claude_pzs8sxrjxfjjc\claude_desktop_config.json` to:
   ```json
   { "BRIDGE_WRITES_ENABLED": "1" }
   ```
   Find the right file with Claude desktop, Settings, Developer, Edit Config. Do not keep a second copy of the config in another folder.
   Fully quit and restart Claude desktop, then open a **new** demo chat. Restarting during the demo drops the conversation. Confirm Claude desktop’s connected folders do **not** include `local\`. In the new chat, call `bridge_status` (`ok: true`, `writesEnabled: true`), then—after the Admin-online confirmation—`vault_status` (baseline **18 / 7 / 95 / 7 / 0**; metadata version may rise). Apply still requires an approval file that only Harry can create. From pwsh 7 at repo root:
   ```powershell
   $python = Join-Path $env:LOCALAPPDATA 'MFilesBridge\venv\Scripts\python.exe'
   @(Get-CimInstance Win32_Process -Filter "Name='python.exe'" | Where-Object { $_.ExecutablePath -ieq $python }).Count
   Get-ChildItem .\local\plans,.\local\approvals -File -Filter '*.json' | Select-Object DirectoryName,Name,LastWriteTime
   Get-Content -LiteralPath (Join-Path $env:LOCALAPPDATA 'MFilesBridge\logs\server.log') -Tail 10
   ```
   Pass: one venv Python process, no unused approvals, clean log; use a fresh plan for final blueprint bytes. Historical plans may remain, but never select stale plans or delete plans/approvals/journals by hand. **~2 min (estimate).**
2. **Design — Harry, then Claude.** Harry writes exactly `Design approved`. Claude records supplied name/date, sets `approval.design: true`, and writes the blueprint only to `blueprints\demo-acme\<name>.json`. MCP tools accept `blueprints\` or `local\`, but Claude must write only under `blueprints\` and have no write access to `local\`. Pass that same path to `bridge_check(blueprint_path=...)` and `bridge_plan(blueprint_path=...)`; check must be `ok: true`, zero errors. **<1 min (estimate).**
3. **Plan — Claude.** Use the exact checked path, `blueprints\demo-acme\<name>.json`, in `bridge_plan`; show ID, warnings and create/reuse/implicit/conflict. Last confirmed Acme: **53 / 3 / 10 / 0**. Any blueprint save requires a new check and plan. **10–30 s (estimate).**
4. **Dry run — Claude.** `bridge_apply(plan_id=<planId>)`, no approval file: clean, **53 would-create**, no write. **6–10 s (cycle logs).**
5. **Approval — Harry.** In interactive pwsh 7:
   ```powershell
   pwsh -NoProfile -File .\scripts\bridge-approve.ps1 -PlanId <planId>
   ```
   Review, type `testVault`, and give Claude `local\approvals\<planId>.apply.json` within 15 min. **1–2 min (estimate).**
6. **Apply — Claude.** `bridge_apply(plan_id=<planId>, approval_file=<provided path>)`. Expect **18 / 7 / 95 / 7 / 0 → 25 / 12 / 127 / 15 / 2**. 8bH CLI apply: about **40 s**; Claude path unmeasured.
7. **Readback — Claude.** `bridge_readback(plan_id=<planId>)`: all match; report counts. **10–20 s (estimate).** Separate 8e test expects `Café 26064e60` identical; see `LIVE-RUN-INSTRUCTIONS.md`.
8. **Rollback + disable — Harry + Claude.** Harry runs `pwsh -NoProfile -File .\scripts\bridge-approve.ps1 -PlanId <planId> -Rollback`, reviews, types `testVault`, and supplies `local\approvals\<planId>.rollback.json` within 15 min. Claude calls `bridge_rollback(plan_id, approval_file)`. Expect **18 / 7 / 95 / 7 / 0**; report `W_OBJECTS_NOT_CHECKED`. Harry removes the write-enable entry, restarts Claude, verifies writes off. Metadata version rises, not restored. **Rollback ~40 s (estimate); restart ~1 min.**

Cycle-log CLI totals (pauses and dry runs included): 8bH **127 s**, 8c **86 s**, 8d **100 s**; not Claude-demo totals.

## Recovery

| Issue | Response |
|---|---|
| MCP tools disappear | New Claude chat; call `bridge_status`; restart Claude if needed. Never repeat apply. |
| `E_PLAN_STALE` | Re-plan; use new ID; repeat dry run and approval. |
| Approval expires | If plan is current/unused, rerun approval; otherwise re-plan first. |
| `E_NOT_APPROVED`, "The approval file must not be a link." | OneDrive can mark a normal file `ReparsePoint` with no link type. The check now refuses only real symbolic links and junctions (fixed 2026-11-15, offline-tested; not yet proven on a real OneDrive placeholder). Check with `Get-Item -LiteralPath <file> -Force \| Select-Object Attributes, LinkType, LinkTarget`. If it is refused anyway: pause OneDrive sync, re-run `bridge-approve.ps1`, give Claude the new file. A real link is never accepted. |
| Apply fails partway | Never rerun. Inspect `local\applied\<planId>.json`, read back, preview rollback, get fresh rollback approval, then call `bridge_rollback`. Stop on unexpected preview. |
| Restore baseline | Roll back journal items; verify `vault_status` **18 / 7 / 95 / 7 / 0**. |

## State icon design

See [ACME-FEATURES-DESIGN.md](./ACME-FEATURES-DESIGN.md) for the proposal, reflection findings, and unverified apply/readback/rollback behavior.

## Implicit-class properties spike preparation

[`blueprints/spikes/implicit-class-properties.json`](../blueprints/spikes/implicit-class-properties.json)
is an offline-only, synthetic blueprint for the implicit-class-properties spike.
It is not approved for a live run. Offline validation from the repository root:

```powershell
pwsh -NoProfile -File .\scripts\bridge-check.ps1 -BlueprintPath .\blueprints\spikes\implicit-class-properties.json
pwsh -NoProfile -File .\scripts\spikes\test-plan-matching.ps1
pwsh -NoProfile -File .\scripts\spikes\test-apply.ps1
```

No vault-connected command was run for this preparation. A future live spike
requires Harry's separate authorization, confirmation that M-Files Admin tools
are online before any vault-connected operation, a fresh plan, and a separate
console approval for apply and rollback. Use only a disposable `ZZ_SPIKE_`
object type and property. Read back the association and its `required` flag,
then obtain a separate rollback approval and verify cleanup. Record the M-Files
version and before/after counts. Stop on any unexpected result; never retry an
apply or rollback automatically.

The entry-transition apply guard is separate and remains closed. It can be
lifted only by Harry after a separately approved live entry-transition spike
passes apply, readback, and rollback on the recorded M-Files version. The
evidence and approval must be recorded before Harry authorizes a code change to
the guard; offline fixtures, the observed state marker, or this spike blueprint
do not lift it.

## Entry-transition spike preparation

[`blueprints/spikes/entry-transition.json`](../blueprints/spikes/entry-transition.json)
is an offline-only, synthetic workflow using the optional workflow-level
`entryTransition` object. Ordinary transitions still require a string `from`;
`from: null` remains `E_SCHEMA`. The API no-state value is a single named,
unverified candidate, and the apply guard is closed.

Offline checks from the repository root:

```powershell
pwsh -NoProfile -File .\scripts\bridge-check.ps1 -BlueprintPath .\blueprints\spikes\entry-transition.json
pwsh -NoProfile -File .\scripts\spikes\test-entry-transition.ps1
```

These commands do not connect to a vault. Do not run a live plan, apply,
readback, or rollback from this preparation. A future live spike needs separate
authorization; before each vault-connected operation, first confirm that the
M-Files Admin tools are online. Keep apply disabled until the spike's apply,
readback, and rollback evidence is accepted.

## User-group offline preparation

[`blueprints/spikes/user-groups.json`](../blueprints/spikes/user-groups.json)
uses the PRD section 8 `usersAndGroups` shape. The member is a placeholder for
an existing vault user; replace it only in an explicitly authorized test
blueprint. No user or login creation is included.

Offline checks from the repository root:

```powershell
pwsh -NoProfile -File .\scripts\bridge-check.ps1 -BlueprintPath .\blueprints\spikes\user-groups.json
pwsh -NoProfile -File .\scripts\spikes\test-user-groups.ps1
```

These commands do not connect to a vault. Do not run `bridge-plan`, apply,
readback, or rollback as part of offline preparation. The plan resolver is
tested with mocks; real group/member name semantics remain unverified, and
`bridge-apply` refuses plans containing group or membership items with
`E_USER_GROUP_APPLY_GUARD_CLOSED`. A future live spike requires separate
authorization and confirmation that M-Files Admin tools are online before
each vault-connected operation.
## Demo limits

Manual transitions only. Automatic transitions, criteria/triggers, assignments, state actions other than one send-notification action, permissions, views, named ACLs, and other vaults require scoping. Updated 2026-11-21: one send-notification state action is proven (configuration and readback; delivery is not tested). Workflow and state aliases are proven. Login, vault user, group and membership writes, and deletion of accounts the bridge created, are proven on testVault through the human-run path (PRD D55 to D62); they are not AI tools. Word template and PDF conversion (at the two signing milestones) are manual steps by Harry. Metadata card and SQL add-in configuration writes are proven by human-run spike scripts (PRD D63, D64), not by bridge tools; Acme card sections and tooltips are not built. `W_OBJECTS_NOT_CHECKED`: the bridge cannot query objects by class; the server may refuse removal if a class is in use.

Accepted approval-file limitation: plain JSON, not a signature; any process as Harry with write access to `local\approvals` could forge one. Safeguards: console confirmation, plan/user/time binding, 15-minute expiry, single use. Give no other AI filesystem/shell write access to `local\`; keep writes off outside approved runs. Revisit before production.
