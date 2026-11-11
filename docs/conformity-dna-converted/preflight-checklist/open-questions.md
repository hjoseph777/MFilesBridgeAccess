# Open questions for MM

Open Questions for MM

Answer inline or walk through together — whichever's easier.

- **1**: What specifically was found not clean on this project — which property/setting, and what value was left over from the previous project? (This pins down the checklist's first confirmed row instead of leaving all items as “proposed.”)

- **2**: For each item marked “Per-client setting” on the checklist tab (SQL server/DB name, input/vendor paths): is there really a manual step where someone updates these to the new client's values when Conformity is stood up for a project? If so, where does that step live today (a doc, a script, tribal knowledge), and was it followed this time?

- **3**: For each item marked “Possible bug” (the SQL debug switch, the hardcoded DebugMode literal): should these ever vary by client, or should they always be off/unset outside active debugging? If the latter, finding one “on” is a real defect worth its own investigation, separate from the per-client checklist.

- **4**: Is there already a documented (or informal) setup/verification step run before Conformity is reused for a new project? If so, this checklist should just capture it, not invent a new one.

- **5**: For the three items marked “Unclear” (vendor CP1 table name, vendor list, type doc list reference data) — do these vary by client's schema/reference data, or are they meant to be constant across all projects?

- **6**: Beyond the config-level items here, should this also cover clearing/resetting the actual test/demo OBJECT properties (vendor id, amounts, invoice no, PD.SqlReady, etc.) between test passes — or is a fresh object always created for that?

- **7**: Who owns running the setup checklist today when a new project starts — is it a manual step, or could parts of it be automated/validated (e.g. a startup check that flags if SQL server/db name still matches the previous project)?
