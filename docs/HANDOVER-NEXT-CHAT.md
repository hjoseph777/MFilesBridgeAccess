# Handover to the next Claude chat

Written 2026-11-16 06:55 (America/New_York) by Claude, at Harry's request. Read this first, then `docs/stepsTodemo.md` (section "Bridge coverage tracker" and the last status blocks), then `CLAUDE.md`.

## 1. What this project is

MFilesBridgeAccess. The AI writes only a JSON blueprint. Deterministic PowerShell scripts check it, plan against the vault (read-only), and write only after a human approves in the console. Readback verifies. Rollback works from the journal.

```
blueprint -> bridge_check (offline) -> bridge_plan (read-only) -> dry run
-> Harry runs bridge-approve.ps1 in the console -> bridge_apply -> bridge_readback
-> Harry approves rollback in the console -> bridge_rollback
```

- Owner: Harry Joseph (System Integrator/Developer, Xerox Canada; M-Files certified).
- Goal now: demo to his manager Michel on Thursday 2026-11-19 (Friday is the buffer). Freeze Wednesday.
- Repo (Windows): `C:\Users\50594893\OneDrive - Xerox\Documents\Xerox\MFilesBridgeAccess`. M-Files 26.10.16562.7, pwsh 7.7.0, Python 3.13.
- Write target: the vault named `testVault` only (case-sensitive).
- MCP server `mfiles-bridge` 0.3.0 with 7 tools: bridge_status, vault_status, bridge_check, bridge_plan, bridge_apply, bridge_readback, bridge_rollback. Writes need `BRIDGE_WRITES_ENABLED=1` in the Claude desktop config; it was `true` at 06:45 today.

## 2. Who does what

| Who | Role |
|---|---|
| VS Code AI (Copilot) | Builds: code, schema, tests, reflection. Writes `### Report:` entries in `docs/PROGRESS.md`. Never touches a vault. |
| Claude (you) | Writes the prompts for Copilot, reviews its reports, checks evidence independently, keeps `docs/stepsTodemo.md` and `docs/skills.md`. |
| Harry | Decides. Runs or approves anything that touches the vault. Runs commits. |
| Sana (M-Files tutor AI), Copilot 365 | Second opinions. Not truth. |

Harry pastes Copilot's replies to you, or says "check progress.md"; then read the newest reports in `docs/PROGRESS.md` (they are not always in time order; search for the latest time stamp).

## 3. Rules that must not be broken

1. Never write or edit a PRD (`docs/PRD.md`, the v2.1 copy) unless Harry explicitly instructs it. Recommend, do not edit.
2. No commit, push or `git add` by an AI. Give Harry the commands for his Windows terminal. Commit messages end with the attribution lines from the session reminder.
3. Before ANY command or MCP tool that connects to a vault (including read-only status, plan, readback), ask Harry to confirm M-Files Admin is online, and wait. `bridge_status` and `bridge_check` do not connect.
4. Approval is only `bridge-approve.ps1` in the console with the typed vault name. Never create, read or edit an approval file. A "yes" in chat is never an approval. Keep AI tools out of `local\`.
5. `testVault` only. Never print secrets. No passwords or example credentials anywhere.
6. Never run `build-acme-solution.ps1`, `test-acme-solution.ps1`, `push-to-vault.ps1`. ProvisioningAI is frozen.
7. Bridge `.ps1` files are pure ASCII; `scripts\check-ascii.ps1`; pwsh 7 only; no ExecutionPolicy bypass.
8. Deleting anything the bridge did not create needs Harry's approval.
9. Report honestly: separate "code written", "tested offline" and "verified in the live vault". Never claim ahead of proof.
10. Harry's preferences: Markdown, plain language, visual tables, mobile-friendly, direct honest assessments, no cheerleading.

## 4. Where we are (2026-11-16 morning)

Maturity levels: 0 discovered; 1 blueprint and check; 2 plan (offline fixtures); 3 applied once on testVault in a ZZ_SPIKE_ run; 4 readback and rollback proven.

| Colour | Capability | Level | Note |
|---|---|---|---|
| Green | Pipeline through Claude desktop; value lists, object types, properties, classes, workflows, states, manual transitions | 4 | Rehearsal 1, plan 9578a9da, 2026-11-15; readback 56 of 56; rollback to baseline 18/7/95/7/0 |
| Yellow | Properties on an implicit class (`objectTypes[].implicitClassProperties[]`) | 2 | Full code path (check to rollback), mock-tested. Only new capability that can reach level 4 without more code |
| Yellow | Entry transition (`workflows[].entryTransition { name, to }`) | 2 | Check and plan only. Apply guard closed. The "no state" value (0) is unproven. `from: null` stays `E_SCHEMA` (Harry's decision) |
| Yellow | User groups with existing members (`usersAndGroups`) | 2 | Check and plan with SECURITY CHANGES. Apply guard closed; group write, journal, readback, rollback NOT implemented |
| Yellow | EUR 50,000 signing rule, state icons | 0 | Design only. Platform questions open |
| Red | Login and vault user creation (PRD D55, demo track only) | 0 | Design only; credential method undecided (WP5) |

- Commits: `054f859`, `09d30c0` (PRD D55), `d21e289`, `ca787fa` (WP3, WP4). Working tree clean at 06:45 except this file and `docs/stepsTodemo.md`.
- Yesterday about 900 lines were added to the bridge scripts. The offline baseline (22 checker and 20 planner outputs in `scripts\spikes\baselines\wp0-run-2`) is byte-identical. The LIVE plan of the Acme blueprint has NOT been rerun since. Do that first.
- `bridge_check` on `blueprints\demo-acme\acme-demo-1.0.json` through the MCP server at 06:42 today: ok, 47 items, no errors.

## 5. Today's plan, in order

1. Regression: read-only `bridge_plan` on `blueprints\demo-acme\acme-demo-1.0.json` (Admin online first). Must match yesterday's plan in items, counts and warnings. Nothing else before this passes.
2. Rehearsal 2 of the green path in a new Claude desktop chat: paste `docs/Master_Prompt_v3.5.md`, then `docs/ACME-REQUIREMENTS.md`. Watch section A0 (session start) and the rollback question. Log times in `docs/REHEARSAL-LOG.md` (still blank).
3. Spike 1, implicit-class properties, full cycle on `blueprints\spikes\implicit-class-properties.json`. Needs: Harry's approval of the spike (D50 to D53 do not cover it); `approval.design` set to true in that blueprint on Harry's word; Admin online. Level 3 after a clean readback; level 4 after rollback returns the counts.
4. Read-only checks: (a) a script `scripts\spikes\read-entry-transitions.ps1` written by Copilot and run by Harry, to learn the real "no state" value; (b) a live plan of `blueprints\spikes\user-groups.json` after replacing the placeholder `{{EXISTING_VAULT_USER_1}}` with a real vault user name from Harry.
5. Copilot: WP5 (credential method for D55, design only). Then, only if Harry wants groups in the demo, the group apply, readback and rollback code.

The full prompts for these steps were given to Harry in the previous chat; rewrite them from this file if he asks.

## 6. How to prompt Copilot (what worked)

- State hard limits first: no vault connection, no PRD or CLAUDE.md edit, no commit, no approval file.
- Require a gate after every code change: `pwsh -NoProfile -File scripts\spikes\run-gate.ps1 -Package <name>` (ASCII, parse check, baseline 22 of 22 and 20 of 20 identical to `wp0-run-2`, 7 PowerShell suites, MCP suite "Ran 21 tests", "OK (skipped=1)" with the venv interpreter `%LOCALAPPDATA%\MFilesBridge\venv\Scripts\python.exe`).
- Standing authorization in force since 2026-11-15: Copilot may fix its own test-support scripts and its own new code (three attempts) without waiting. Hard stops: vault or approval, baseline difference that will not go away, editing an existing test, PRD or CLAUDE.md, commits, deletes, scope creep.
- New fields are optional; an absent field must mean identical behaviour. Never iterate an optional field without checking it exists (the `@($null)` bug of 2026-11-15).
- Never a variable followed by a colon in a double-quoted PowerShell string; use `${name}`. Multi-statement checks go in script files, parse-checked first.
- Reports go at the END of `docs/PROGRESS.md`. Maximum level from offline work is 2.
- Verify Copilot's baseline claim yourself with a byte comparison of the gate folder against `wp0-run-2`.

## 7. Open decisions and loose ends (Harry)

- Do the eight Acme users exist in `testVault`? Decides whether groups can be shown.
- Groups in Thursday's demo or not (needs the apply code and a spike).
- PRD D56 to record today's spikes, if Harry wants it (explicit instruction needed).
- Credential method, server ownership, license seats (D55 conditions d and g).
- `docs/REHEARSAL-LOG.md` needs the times for rehearsal 1.
- A stale PRD copy in Downloads; `docs/PRD_MFiles_Workflow_Bridge_v2.2.md` (renamed from v2.1 on 2026-11-16) is a stale duplicate; a wrong config file under `Roaming\claude` to delete.
- Turn writes off at the end of the day (edit the Claude desktop config, quit from the tray, check Task Manager, restart, confirm `writesEnabled: false`).

## 8. Key files

| File | Purpose |
|---|---|
| `docs/stepsTodemo.md` | Status blocks, coverage tracker, scope-change log (Claude maintains) |
| `docs/PROGRESS.md` | Copilot's reports (evidence) |
| `docs/ACME-FEATURES-DESIGN.md` | Design and API signatures per capability |
| `docs/VISION-FULL-COVERAGE.md` | Long-term goal; not approved scope |
| `docs/PRD.md` | Approved scope; section 10 rules; D55 |
| `docs/skills.md` | Lessons learned (section 11: expansion principles) |
| `docs/DEMO-RUNBOOK.md`, `docs/DEMO-PROMPTS.md`, `docs/Master_Prompt_v3.5.md` | Demo material |
| `docs/ACME-REQUIREMENTS.md` | The requirements (Acme is Harry's certification exercise, contracts and NDAs, not a customer, not invoices) |
| `blueprints\demo-acme\acme-demo-1.0.json` | The approved demo blueprint |
| `blueprints\spikes\*.json` | Three spike blueprints, design not approved |
