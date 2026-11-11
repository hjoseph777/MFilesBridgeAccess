# Workflow and state machine: notes

Workflow & State Machine  —  PRIORITY 1

Workflow & State Machine — FULL LIVE MAPPING (2026-09-21)

Vault: CONFORMITY_3.05 ({BFCA1587-9C29-4979-AE48-CA5D52866F38}). Workflow “Conformity” (WF.Conformity, MFilesId=101), the only live workflow per GetWorkflowsAdmin(). 45 states, 68 transitions — sourced directly from live GetWorkflowsAdmin()/GetPropertyDefs()/WorkflowSqlMappingService output, not hand-transcribed. Scope stops at state 101 (RTE_Approval) — no Approbation-side data. AP Extension Refonte/Configurator untouched, per exclusion. Licensing not a constraint — Groupe CT owned.

Total States | 45 | Total Transitions | 68 | Cross-Vault Exits | 7 | SQL-firing States | 6 | Native (no add-on) States | 21

Transitions — full live map (68)

Architecture Notes — flagged by the live pass (2026-09-21), reported not explained

- SQL_START/END pattern generalizes to SET_CREDIT_OR_INVOICE (states 171/192/194) exactly like GET_VENDOR_ID — full chain captured, including a call with real inline T-SQL (variable declarations, a CASE branch for credit-vs-invoice detection, and a separate invoice-number cleanup script).

- DUPLICATE_SEARCH (113) and RTE_Missing Value (106) do NOT follow the SQL_START/END pattern: DUPLICATE_SEARCH is bound to M-Files Vault Toolbox's “Control Duplicate[1]” (a cross-vault duplicate check against Approbation, not a SQL Query VA call); RTE_Missing Value has no add-on binding at all — it's a plain native state.

- ODDITY, reported not explained: all three SQL_ERROR_* states (193, 194, 195) carry a native ActionSetProperties that sets PD.SqlReady = “Success” — an error state whose own action writes “Success.” Verbatim from the live API call; not resolved.

- Alias/workflow naming split persists across more states than previously flagged: 102, 106, 112, 113, 119, 126, 130 all carry WFS.Duplicate.* aliases despite living in the single “Conformity” workflow. Worth asking whoever built this vault whether “Duplicate” was an earlier workflow name.

- 7 states cross into Approbation via M-Files Vault Toolbox: 101, 103, 108, 109, 113, 127, 198 — all correctly stopped at the scope boundary, flagged inline in the Add-on Name column as [CROSS-VAULT to Approbation — not followed past this boundary] rather than chased further.

- Preconditions on states 104/105 are real (PreconditionsPropertyEnabled=true) but the exported condition string is M-Files' own opaque binary-ish search-condition export — reported verbatim, not decoded, since no confirmed decode mechanism exists in this project for that field.

- AP Extension Refonte / AP Extension Configurator — not touched anywhere in this pass, per the standing exclusion.

- Still unresolved, untouched by this pass: state ID 114 (MoveToState target) and transition GUID {5E557377-0F79-4A51-8DFD-EF2AF3FEFF0D} (MF_ST_TRANS_SQL) — neither resolves against this workflow's 45 states/68 transitions.

- Evaluation-priority field confirmed: IStateTransition.EvaluationOrderNumber (Int32), verified by static reflection before any live call, read via getter only — no setter/save ever invoked (read-only rescan, per standing instruction). All 68 transitions carry a value; M-Files defaults unset transitions to 100, so “not set” and “priority 100” are not distinguishable from this field alone.

- Only place this field does real, load-bearing work: state 111 (RTE_CP1) has three competing automatic outgoing transitions — 175 (priority 300), 222 “CP1-Learning = Oui” (priority 200), and 223 (priority 100, unnamed). Every other non-default value (35=50, 131=120, 162=1, 182=50, 215=50, 216=50) sits on a transition without competing automatic siblings, so it doesn't change observed behavior. NOT confirmed: whether a lower or higher EvaluationOrderNumber evaluates first — this session deliberately did not infer that semantic; verify directly in M-Files Admin (or with M-Files support/docs) before relying on it to explain state 111's behavior.
