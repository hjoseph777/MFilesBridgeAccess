# Conformity vault investigation: summary (2026-09-21)

Conformity Vault Investigation — Dev Team Walkthrough

Vault: CONFORMITY_3.05. Live COM API investigation completed 2026-09-21. Prepared for Tue Sept 22 AM, Toronto/Eastern.

Headline finding — the hypothesis was wrong, and that's fine

- "Replicator" does not exist anywhere in this vault — checked every state, transition, description, alias, and all 5 config-bearing NVS blobs, twice. It was a plausible naming guess that didn't hold up.

- The real mechanism is different and better-documented than the guess: M-Files Vault Toolbox drives the Conformity -> Approbation handoff via a "Move to Approval" action, not a state called Replicator.

- HTTP Caller — the other leading hypothesis — isn't even installed on this vault. Ruled out cleanly rather than left open.

- This is the story worth telling: two specific hypotheses, both tested directly against the live vault, both resolved (one disproven, the real mechanism found in its place) rather than left as guesses.

Confirmed — the real Conformity -> Approbation mechanism

- Add-on: M-Files Vault Toolbox (Docned.VaultToolbox.VaultApplication), version 3.4.1, publisher Groupe CT.

- Its config targets Approbation vault directly: VaultGuid {D0A1AE54-1AA4-4F17-BCCF-98EDB4D16D80}, Name="Approbation" — appears in SearchLocations (duplicate detection) and MoveObjectSettings (5 actions: Move to Approval, MoveToArchive[1]/[2], MoveOtherDoc, MoveStatement).

- The trigger point: state 101, WFS.Conformity.Rteapproval (RTE_Approval). Its "Move to Approval" binding sends the object to Destination Vault = Approbation, Object Type = Document, Class = Invoice, Destination Workflow = Approbation, Workflow state = RTE-NewDocument.

- Naming inconsistency worth flagging live: the add-on's own config calls it "Approbation"; a hand-written state description calls the same destination "Vision Vault." Same vault, two names in use — not yet explained, worth asking the room.

Confirmed — the SQL Query Vault App mechanism (GET_VENDOR_ID, fully traced)

- State 116 SQL_START_GET_VENDOR_ID fires 3 real SQL calls (not the 2 originally described) — confirmed against raw NVS JSON: a top-level call plus Update_Vendor_info and Update_Vendor_CP1_Learning.

- Real placeholder syntax confirmed: %PROPERTY_{PD.Cp1vendorid}% — a chained property-substitution token, not the {namespace.key} NVS-reference guess from earlier. Connection details (server/db) resolve the same way, dynamically, per call.

- On failure, redirects to state 193 (SQL_ERROR__GET_VENDOR_ID) and sets PD.SqlReady=FAIL. A retry transition loops back after 365 days (TriggerInDays=365) — worth confirming live whether that's intentional or a misconfigured default.

- One dangling reference found and reported, not guessed: an action targets state ID "114", which does not exist anywhere in the 45 states enumerated for this workflow.

Confirmed — full add-on inventory for CONFORMITY_3.05

- 10 add-ons installed, all confirmed via GetCustomApplicationsEx2: SQL Query Vault Application (3.4.2, Groupe CT), ConformityVaultApplication (3.4.3, unpublished), M-Files Vault Toolbox (3.4.1, Groupe CT), AP Extension Refonte (2.0.8, Xerox), AP Extension Configurator (4.0.0, Xerox), plus 5 M-Files-Corporation utility apps (OLE DB Connector, Aino, Custom Agents, Metadata Agent, Metadata Agent at Scale).

- Versions are newer than what's on record for Conformity_CP1 (SQL 3.4.2 vs 3.3.0-era, Conformity 3.4.3 vs 3.2.3-era) — this is a later, independently-updated deployment, not a frozen clone.

- Worth correcting live: HTTP Caller and M-Files Property Calculator are NOT in this vault's installed list at all. Earlier notes assumed a shared add-on set with CP1 — that assumption doesn't hold; V3.05's actual line-up differs, not just its configuration.

Open items — flag these, don't pretend they're closed

- State ID 114 (dangling MoveToState target) — doesn't match any of the 45 enumerated states.

- Transition GUID {5E557377-0F79-4A51-8DFD-EF2AF3FEFF0D} (MF_ST_TRANS_SQL) — not yet resolved to a transition name.

- "Approbation" vs "Vision Vault" — same destination, two names, not explained.

- ReplicationV3 sibling vault ({A1F2138A-...}) — not investigated, stayed in scope per instruction, but is the most plausible explanation for where the "Replicator" name actually came from originally.

- The original technical-findings.md language — crossVaultTransfers / addonDependencies / AddonNamespacesForNvsJoin — does not literally exist anywhere in this vault's live data. Worth saying plainly in the room: those were working names for what turned out to be Vault Toolbox's MoveObjectSettings mechanism. Not the same thing confirmed — a different, real thing found in its place.

Engineering note

- Live data exposed a real schema variance in the mapping script: this vault's SQL Query Vault App entries use "SQLCalls" not "Calls", and one config carries a primary CommandText on the binding root in addition to the nested array. Fixed and validated live (250/250 tests passing, output matches raw NVS data exactly) — worth a 30-second mention since it's the kind of thing that would have silently under-reported results if missed.

Full mapping — completed 2026-09-21

- All 45 states and 68 transitions in workflow “Conformity” are now mapped — see the Workflow & State Machine tab for the full table, including Add-on Name and SQL Call/Query/plain-English detail on every state.

- New pattern confirmed: SET_CREDIT_OR_INVOICE (states 171/192/194) follows the same SQL_START/END chain as GET_VENDOR_ID, including a call with real inline T-SQL (CASE branch, variable declarations) rather than a plain lookup.

- DUPLICATE_SEARCH (113) turned out NOT to be a SQL Query VA call — it's bound to Vault Toolbox's “Control Duplicate[1]”, a cross-vault duplicate check against Approbation.

- Bug worth flagging live: all three SQL_ERROR_* states (193/194/195) set PD.SqlReady = “Success” on failure — an error state writing “Success.” See Action Items & Risk Matrix (ACT-006).

System Layers — front-to-back, for future reference

Correction to a generic implementation guide that had been circulating (answers.md): it described capture/OCR and the Conformity workflow as one bundled “Layer 1 + Layer 2.” They are NOT the same layer — OCR is a separate, upstream system feeding INTO Conformity. Conformity itself is purely the preflight/validation state machine (confirmed: no OCR states anywhere in the 45-state map).

1. Capture / OCR layer (upstream, NOT part of Conformity)

CP1 (Process Fusion PF 360 Capture — cloud OCR) or IrisXtract (local OCR) — same extraction function; which one is used is chosen per customer based on invoice volume/size, not a legacy-vs-current split. IDP is an upcoming third option expected to follow the same shape. This layer reads the raw scanned/emailed invoice and creates the initial M-Files object with its properties populated — before Conformity ever sees it.

2. Conformity vault (preflight / validation layer) — fully mapped this project

45 states, 68 transitions, driven by 3 real add-ons (SQL Query Vault Application, ConformityVaultApplication, M-Files Vault Toolbox) plus native M-Files engine actions. Validates vendor ID, checks duplicates, classifies credit-vs-invoice, runs SQL lookups against MfilesData/MfilesData2 and CloudBIStaging. Purely a gate — nothing here processes payment or gives final approval.

3. Handoff mechanism

M-Files Vault Toolbox's “Move to Approval” action, triggered from state 101 (RTE_Approval), moves the compliant object into the Approbation vault ({D0A1AE54-1AA4-4F17-BCCF-98EDB4D16D80}). This is the boundary this project deliberately stops at.

4. Approbation vault (processing / approval layer) — out of scope so far

Where the object goes after the handoff; presumed to be where actual approval/payment processing happens. Not investigated as part of this project by design.

5. Backend / data layer

SQL Server(s) hosting MfilesData/MfilesData2 (connection details per-project via PD.CP1Sqlservername / PD.CP1Sqldbname — see Action Items) and the separate CloudBIStaging database. Schema confirmed via the uploaded Mfiles-datascript.sql, not inferred.

6. Front-end / UI layer

M-Files Desktop/Web client — what an AP operator actually sees and clicks; M-Files Admin — what an administrator uses to configure states, transitions, and add-ons. CONFIRMED end-user access mechanism (per ClientVaultAccessMSIBuilder, Harry's own tool): which vault(s) a user's client can even connect to — Conformity only, Approbation only, or both — is decided entirely by WHICH CLIENT MSI gets built and installed for them, not by per-state M-Files permissions inside Conformity's own workflow. The builder connects live via COM, pattern-matches attached vaults (“conform”/“approb”), and bakes the resolved vault GUID(s) + server address into that specific MSI. “Which dedicated users get access” is a customer-provided decision, executed by building and distributing the matching MSI — access control lives at the client-install layer, not the workflow layer.
