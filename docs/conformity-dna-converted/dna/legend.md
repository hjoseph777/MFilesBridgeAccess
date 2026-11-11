# Legend and conventions

Conformity Vault DNA Mapping

Legend, conventions, and priorities for the Sept 21 manual build + COM API session

Confidence tags used on every sheet

- **Tag**: Meaning | Description

- **🟢 Confirmed**: Confirmed | Verified directly against the running vault (COM API, M-Files Admin) or stated by Harry in chat.

- **🟡 Seed/Gap**: Seed/Gap | Pulled from local docs / RAG answers.md — plausible but NOT yet vault-verified. Priority to confirm during the manual build.

- **🔵 Assumption**: Assumption | Generic M-Files best practice / external knowledge. Not specific to Conformity — treat as a placeholder only.

Known data-quality issue already caught

The first RAG-generated answers.md (2026-09-20) mislabeled CP1 as "CapturePoint Cloud" — wrong. Per Harry directly: CP1 = Process Fusion's PF 360 Capture (cloud OCR); IrisXtract = local OCR. Both perform the same extraction function; which one is used is a per-customer choice driven by monthly invoice volume/size, not a legacy-vs-current distinction. Do NOT re-ingest the uncorrected line into rag_db.json — fix it first. This workbook uses the corrected definition throughout.

Vault versions tracked in this workbook

- **Vault**: Status | Notes

- **Conformity_CP1**: Confirmed | Customized for Process Fusion / CP1 OCR integration. Not a vendor-agnostic template.

- **Conformity_V3.03_27_Juin_2026.mfb**: Confirmed | Later, improved build by a different integrator. Same add-ons installed, config instances differ from CP1.

- **Conformity_V3.05 (new)**: Confirmed | CONFIRMED DIFFERENT from V3.03/CP1 (2026-09-21): later add-on versions (SQL 3.4.2, Conformity 3.4.3, Vault Toolbox 3.4.1), and a different installed add-on SET, not just different config — HTTP Caller and Property Calculator are not installed here at all. See Add-ons & Modules sheet.

Priority order for the Sept 21 session (per Harry: add-ons have been under-explored)

- **Priority**: Sheet | Why

- **1**: Workflow & State Machine | RESOLVED 2026-09-21: real trigger found (state 101 RTE_Approval, Vault Toolbox "Move to Approval"). "Replicator" hypothesis was tested and disproven — see Presentation Summary sheet.

- **2**: Backend, API & COM Integration | RESOLVED 2026-09-21: crossVaultTransfers/addonDependencies/AddonNamespacesForNvsJoin do not exist as literal names in the live vault. The real mechanism is Vault Toolbox's MoveObjectSettings — see Backend/API/COM sheet.

- **3**: Add-ons & Modules | RESOLVED 2026-09-21: full confirmed add-on inventory captured via GetCustomApplicationsEx2 — see Add-ons & Modules sheet. HTTP Caller ruled out (not installed).

- **4**: Validation & Business Rules | Needed to confirm what must pass before the handoff is allowed to fire.

- **5**: Data Model (pointer only) | Do not rebuild — cross-link to the existing MFilesPropertiesMap.xlsx instead of duplicating it.

- **6**: UI & Frontend / Troubleshooting | Useful but lower priority for closing the open technical gap; fill opportunistically.

Workflow Diagram Notation (M-Files Admin) — CONFIRMED, live COM pull on CONFORMITY_3.05 itself, 2026-09-22

🟢 Confirmed — state icons do NOT follow the state's action flags (theory tested and falsified)

39/45 states carry a real per-item icon (GetIconAsPNG): #0072C6 blue x25, #767676 gray x12, #08A14E green x1, #D54554 red x1, 6 blank. A state-by-state cross-check against the live Action* flags (AssignToUser/RunVBScript/SetProperties/etc.) falsifies the “icon = action flag” theory an outside source proposed: only 3 of 45 states match it. Bigger finding: ActionRunVBScript is False on all 45 states, vault-wide, no exceptions — this workflow never uses M-Files' native per-state VBScript action at all. Real driver of the grey icon instead: it clusters almost perfectly on the SQL-Query-Vault-Application-bound states (all SQL_START_*/SQL_END_*/SQL_ERROR_* names) plus 3 testing/duplicate-out states (125, 180, 186) — correlates with add-on binding, most plausibly a manually-assigned icon in Admin, not a computed/derived value. 6 states (196, 197, 198, 200, 201, 209) carry no icon at all.

🟢 Confirmed — transition line style, reconfirmed live on THIS vault (not just inferred from Conformity_CP1)

Solid = Manual (TriggerMode 0, 21 of 68 transitions — a person picks it). Dashed = Automatic — TriggerMode 4 CriteriaFulfilled (42 transitions) or 5 AllowedByScript (5 transitions: IDs 32, 33, 34, 160, 166). Full real enum for reference: 0 None, 1 RelativeTime, 2 AssignmentCompleteOne, 3 AssignmentCompleteAll, 4 CriteriaFulfilled, 5 AllowedByScript, 6/7 also automatic — only 0, 4 and 5 are actually used anywhere in this workflow.

🟢 Confirmed — no separate badge/circle exists anywhere; real distinguishing pattern found for script-gated transitions instead

No <circle>/badge overlay concept exists on a state beyond its one icon — consistent with the earlier full SDK sweep (IState/IStateAdmin/IStateTransition/IWorkflow/IWorkflowAdmin) that found no such field. For the specific “do the 8 script-gated transitions carry any marker” question: a real, 100%-clean data pattern was found. All 5 true script-primary transitions (Mode 5: IDs 32, 33, 34, 160, 166) carry ZERO icon on the transition itself (VL17), while Mode 4 (criteria, 42 transitions) is a real mix including colored icons, and Mode 0 (manual, 21) is also a mix. So “no icon” is a genuine, data-level marker for Mode-5 transitions — not yet confirmed as a visually distinct badge on screen versus just a blank default look, which still needs one screenshot of the actual diagram to settle for good.

🟢 Confirmed — the 3 “dual-trigger” transitions (IDs 8, 9, 129) are correct as recorded, not a labeling error

TriggerMode and TriggerAllowedByVBScript are independent fields, not one derived from the other. For IDs 32/33/34/160/166 the script IS the primary trigger (Mode 5). For IDs 8/9/129, criteria-based Mode 4 is the primary trigger and the identical VBScript sits as an additional allow-gate on top — a real, intentional structural coexistence, re-verified live and matching the workbook's existing Trigger column exactly (8:4, 9:4, 32:5, 33:5, 34:5, 129:4, 160:5, 166:5 — zero mismatches).

🟢 Confirmed — SQL Query Vault Application binds via its own add-on config, never M-Files' native VBScript state action

All 13 SQL-related states checked (109, 111, 173, 175, 176, plus the SQL_START_*/SQL_END_*/SQL_ERROR_* named states) show ActionRunVBScript=False — a clean, uniform negative result, zero exceptions. SQL binding on these states runs entirely through the SQL Query Vault Application add-on's own NVS configuration, never through a native per-state VBScript action. Also confirmed: SignatureSettings.IsRequired is False on every one of the 68 transitions — no e-signature requirement is used anywhere in this workflow.

Workflow Diagram — CLOSED, real screenshot obtained and reviewed, 2026-09-22

🟢 Confirmed — visually verified directly against the actual diagram (not just COM data)

No separate badge/circle exists on any state beyond its one icon — visually confirmed. The blue dots scattered across the diagram are connector waypoints on the lines, not state decorations. Dashed vs. solid line style is exactly as documented. “No icon assigned” (data-level, GetIconAsPNG returns nothing) renders visually as a generic default orange/yellow Set-Properties-style square glyph in Admin, not as literally blank — reconciles the earlier “6 states with no icon” finding with what's actually on screen.

🟢 Confirmed — the real icon rule is a name-PREFIX convention, specific to THIS vault

SQL_START_*/SQL_END_*/SQL_ERROR_* → grey (9/9, perfect). RTE_*/Rte_* (any casing) → blue (10/10, perfect). UPD_* → blue (5/6 — the one exception, UPD_Learn = no, has no assigned icon). OUT_TO_* → grey (2/2). Trash → red, matching its own ActionDelete=True (the one case where color and native action line up). IN_TO_UPD_CP1 → green, but only one example exists — noted, not treated as a general rule.

🔴 IMPORTANT — this convention does NOT carry over from the sibling Conformity_CP1 vault; not a portable rule

Conformity_CP1's recorded convention (already on file in this project's own tooling) has RTE_ → green and UPD_ → gray — the OPPOSITE of what CONFORMITY_3.05 actually shows (RTE_=blue, UPD_=blue). This confirms icons are manually assigned per state, per vault, in Admin — not computed from name, action flags, or TriggerMode (RunVBScript never once matches the grey icon; no state has RunVBScript=True at all). Anything in Harry's own tooling that encodes a name-prefix-to-icon-color rule (e.g. the frontend's STATE_ICON_RULES) should NOT be assumed to carry over to CONFORMITY_3.05 or any future vault without re-verification — see ACT-013.

🔵 Inferred, not proven — transition icons cluster by build history, not by TriggerMode or naming

Only 15 of 68 transitions carry any icon at all. They cluster in two groups: the 7 original manual routing options on state “1- Contrôle facture” (IDs 10, 11, 13, 29, 30, 130, 165), and the 3 SQL retry transitions (191, 192, 193) — plus 5 standalone ones (2, 17, 18, 162, 181). Conspicuously icon-less: the near-duplicate archive/trash options on state 126 (194, 195), the learning/apprentissage branch (202, 204), “DUPLICATE NOT FOUND” (216, whose sibling “DUPLICATE FOUND”/ID 2 does have one), and the corrected-PO/CP1-learning branches (217, 218, 219, 222). Working theory, stated as inference: these are later additions that never got icons retrofitted after whoever last did a manual icon-assignment pass in Admin. No creation-date field exists to prove this from the data alone.

FINAL CORRECTION (2026-09-22, closing pass) — icon-glyph mechanism resolved, no open mystery

🟢 Confirmed — every icon-less state renders one universal generic-default glyph (orange square)

Direct re-inspection of the actual CONFORMITY_3.05 workflow diagram screenshot, 2026-09-22, settles this cleanly: states 197 (RTE_To Trash_Ctrl[2]) and 198 (Rte_Archive_Ctrl[2]) render as plain ORANGE squares — the identical generic default shown by every other icon-less state (Clear State, (no state), UPD_Learn = no, Set RequireSplit = Y). They do NOT render a blue up-arrow. A prior pass in this workbook accepted an unverified secondhand claim that they did, logged it as ACT-014 (Open), and treated it as an unresolved mystery. That claim was wrong at the premise, not just the analysis. The likely source of the misread: the un-suffixed originals Rte_Archive_Ctrl and RTE_To Trash_Ctrl (without the [2] suffix) sit nearby in the diagram layout and genuinely ARE blue — easy to conflate with their [2]-suffixed duplicates at a glance. Net result: the original, simpler rule this workbook stated before that detour — an icon-less state falls back to one generic default glyph, full stop — was correct all along. No client-side name-prefix fallback, no copy-artifact inheritance, no unexplained mechanism. Closed.

🟢 Kept, still valid — state 178's icon hash matches 126/130 despite differing action flags

This finding from the same investigation stands on its own and isn't affected by the premise error above: state 178 carries a manually-assigned icon whose hash matches states 126 and 130's icons, even though the three states don't share the same action-flag combination. This proves icon assignment on icon-BEARING states is a manual/independent choice, not derived from action flags — a separate, correct conclusion from the same pass.

🟢 Kept, still valid — the 3 RETRY transitions render a real third line style

Also unaffected by the premise error: the 3 SQL retry transitions (SQL_ERROR__GET_VENDOR_ID → SQL_START_GET_VENDOR_ID and its two siblings) are confirmed live as Manual (TriggerMode=0) yet render DASHED with a hollow/open circle instead of the usual solid line + filled dot used by other manual transitions. Corrected rule: solid = manual, EXCEPT retry loops, which get dashed + hollow circle of their own.

🔵 SDK gotchas worth keeping for Approbation — not findings about Conformity itself

Two implementation details surfaced during this investigation that will matter again on the next vault: (1) a bare call to IValueListItem.GetIconAsPNG() fails in this SDK build — it needs explicit width/height arguments to return data. (2) Despite the method's name, the bytes it returns are ICO format (confirmed via magic bytes 00 00 01 00), not actual PNG — don't assume the format from the method name.

ADDENDUM (2026-09-22) — blind icon-consistency QA scan confirms and extends the ACT-014 closure

A blind, mechanical, hash-based scan across all 45 states (grouped by data-derived name prefix, not a hand-picked list) confirms ACT-014's closure and adds a genuinely new data point. Result: 0 hash-mismatch flags anywhere — every state that has an icon matches its own naming family's icon exactly (RTE_/Rte_/RTE_To Trash_/Rte_Archive_ all share one icon; SQL_START_/SQL_END_/SQL_ERROR_ all share one icon; UPD_ shares one icon; OUT_TO_ shares one icon). Exactly 4 no-icon flags: states 197, 198, 200 (UPD_Learn = no), 201 (UPD_Retraiter) — each sits in a naming family where every other member carries the shared family icon, and only these 4 render the generic default instead. Independently cross-checked against the real screenshot, not just taken on the scan's word: visually confirmed, these 4 are plain orange squares while their siblings are blue/grey as expected. States 196 (Clear State) and 209 (Set RequireSplit = Y) are correctly NOT flagged — neither belongs to any 2+-member naming family, so there's no sibling icon for them to be missing. Logged as ACT-015 — a confirmed content/QA finding distinct from ACT-014's (closed) rendering-mechanism question.
