# Conformity DNA reference (converted from Excel)
# Path
docs\conformity-dna-converted
Converted on 2026-11-11 from two workbooks, without changing any content:

- `Conformity_Vault_DNA_MappingPrefinal.xlsx` (live investigation of CONFORMITY_3.05, 2026-09-21) -> `dna/`
- `Conformity_Preflight_Reset_Checklist.xlsx` -> `preflight-checklist/`

## How to use these files

- They are a **dated snapshot**, for cross-checking. Where they disagree with a live export from the bridge, the export wins.
- Every table keeps its **Confidence** column. Rows marked Assumption, Seed/Gap, or Ruled Out are not facts about the vault.
- No password or key values are in these files. They do contain SQL table names, property names, and verbatim queries. Review before committing.

## Formats

| Content | Format |
|---|---|
| Tables | CSV (UTF-8), one per sheet or table |
| Narrative sheets | Markdown |
| SQL queries | one `.sql` file each, listed in `dna/sql-calls.csv` |
| Scripts on gated transitions | one `.vbs` file each, listed in `dna/script-gates.csv` |

## Files

| File | Rows | What it holds |
|---|---|---|
| `dna/states.csv` | 45 | Each state: alias, precondition, what happens, add-in firing it, SQL call, properties read and set |
| `dna/transitions.csv` | 68 | Each transition: source and target, trigger mode, priority, criteria |
| `dna/workflow-notes.md` | - | Totals and architecture notes from the live pass |
| `dna/script-gates.csv` + `dna/scripts/` | 8 | Transitions that carry a script, with the script text |
| `dna/sql-calls.csv` + `dna/sql/` | 7 | SQL Query add-in calls, with the query text and the states that use them |
| `dna/addins.csv` | 18 | Add-in inventory, with versions and roles |
| `dna/backend-integration.csv` | 15 | Integration points, including the hand-off to Approbation |
| `dna/data-model.csv` | 6 | SQL tables and views behind the vault |
| `dna/action-items.csv` | 15 | Anomalies and risks found |
| `dna/master-index.csv` | 170 | Index of everything in the workbook |
| `dna/validation-rules.csv`, `dna/ui-frontend.csv`, `dna/troubleshooting.csv` | 2, 2, 1 | Mostly examples and assumptions |
| `dna/summary.md`, `dna/legend.md` | - | Narrative summary and the confidence legend |
| `preflight-checklist/per-project-config.csv` | 9 | Settings to verify when the vault is reused: per-client settings, possible bugs, unclear items |
| `preflight-checklist/overview.md`, `open-questions.md`, `legend.md` | - | Context and open questions |

## Known differences from the November 2026 live read (PRD)

| Item | This snapshot (Sept) | PRD (Nov) | To settle in |
|---|---|---|---|
| Transitions | 68 | 70 | Step 1.3 |
| Transitions carrying a script | 8 (5 are trigger mode 5; 3 are listed as mode 4) | 5 script-gated (mode 5) | Step 1.3 |
| Property Calculator | Not installed | Installed, switched off | Already recorded in PRD F29 |
