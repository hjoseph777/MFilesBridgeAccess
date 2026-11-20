# CLAUDE.md: MFilesBridgeAccess

Shared rules for every AI assistant in this repo (Claude Code, Copilot, others). `.github/copilot-instructions.md` points here, so there is one copy to maintain.

Source of truth: `docs/PRD.md`. Read section 4 (facts and decisions), section 10 (safety rules) and section 13 (working method) before any step. This file is a short summary. If it conflicts with the PRD, the PRD wins and you stop and report.

## How to work
- One step at a time, in phase order (`docs/PHASES-CHECKLIST.md`). Do not start a step whose entry condition is not met.
- Before any write, state the step it belongs to.
- After every step, update docs/PROGRESS.md with the result before reporting. If nothing changed, say so in the report.
- After every step, write the FULL report into docs/PROGRESS.md under "### Report: <step>, <date and time>", including every table, the exact commands Harry must run, and anything not done. The chat reply may be one line. No secrets and no encoded error blobs (one-line summary instead).
- When a step is done, report using the Appendix D template (`Step <phase.step>: <title>`) and stop. Harry starts the next step.
- On any unexpected result, or if a fact in the PRD looks wrong, stop, report and wait. Do not guess vault names, user names, API members or paths.
- Label claims "Confirmed" only if you ran the check. Otherwise write "Not verified".
- Reflection first: check every COM API member against `Interop.MFilesAPI.dll` before using it.
- Keep new findings in the step report, not in the PRD.
- Keep Harry's involvement to a minimum. Send work to the VS Code AI with a prompt, or do it yourself. Ask Harry only when the work needs a human act or a real choice: a typed console answer (approval, guard, D55(h), Admin-online), a live command, or two or more valid options with a real cost difference. These Hard rules do not change.
- When Harry must act, send the full prompt to the VS Code AI with these interaction rules: (1) work alone and decide small points; (2) stop and ask Harry only for a real choice, in one short question with the recommended option first; (3) never ask Harry about what the repository can answer; (4) the report starts with a section "Harry action needed" (NONE, or Step N: exact command, what Harry types, what to paste back); (5) the chat reply is one line: "Done. Harry action needed: <none | see PROGRESS.md>."

## Hard rules
1. Write only to the vault `testVault`. Reference vaults (for example CONFORMITY_3.05) are read-only. Record its GUID in `docs/PROGRESS.md` before any write.
2. Dry run is the default. A write happens only through the apply or rollback command, run on purpose.
3. Changing or deleting anything the bridge did not create needs Harry's approval first.
4. Never run `build-acme-solution.ps1`, `test-acme-solution.ps1` or `push-to-vault.ps1`.
5. ProvisioningAI is frozen: read it, never change it, never delete it.
6. Never print, log or store a password, key, token or connection string. Use placeholders such as `{{SQL_CONNECTION}}`. `local/` is git-ignored: never copy its contents into a report, blueprint or audit folder. One exception (PRD D60, demo only): the calculated temporary password of a demo login (first initial plus last initial) may appear in a plan, in a test fixture and in the conversation.
7. Do not enable or change server logins except the journal-owned rollback in PRD D62. Never delete a vault user or login except a journal-owned `ZZ_SPIKE_` account under PRD D62; disable is the default and the fallback. Creating a login or vault user is allowed only under PRD D55 (demo track, `testVault` server, by plan and Harry's approval, never unattended). Do not install, remove, enable, disable or reconfigure add-ins before Phase 9 part B.
8. No commit, push or `git add` unless Harry asks.
9. Do not edit `docs/PRD.md` or `docs/ARCHITECTURE.md` unless Harry asks.
10. `.ps1` files stay pure ASCII with no BOM. Run `scripts/check-ascii.ps1` after every edit.
11. Look up objects by alias or name, never by ID.
12. No customer blueprint, customer name or customer rule in this repo.
13. Before any command or MCP tool that connects to a vault (including read-only status, plan and readback), ask Harry to confirm the M-Files Admin tools are online, and wait for the answer. Do not assume it. A separate start of `testVault` is not required. If Harry says M-Files Admin is not online, stop.

## Report style
Professional report tone. No conversational narration. Use these headings: Changes made, Reflection results, Blockers, Not verified, Needs approval.

## Files to know
- `docs/PRD.md`: requirements, phases, decisions.
- `docs/PHASES-CHECKLIST.md`: step status. Harry ticks it, not the AI.
- `docs/PROGRESS.md`: open items and environment decisions (vault GUIDs).
- `docs/Master_Prompt_v3.2.md`: rules for the AI that uses the bridge. Not the same as these build rules.
