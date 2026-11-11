# Conformity pre-flight reset checklist: overview

CONFORMITY — Pre-Flight Reset Checklist

Draft proposal for discussion with MM  ·  Prepared by Harry Joseph  ·  2026-09-21

- **Vault**: CONFORMITY_3.05 — shared “preflight” vault, reused across every new project

- **Status**: CONFIRMED not clean when reused for the current project

- **Purpose of this workbook**: Separate what needs a manual per-client update from what may be a real bug, and get MM's read on both

🔍  Observation — confirmed

Harry has confirmed the vault was NOT clean when reused for the current project — this is not a hypothetical risk, it actually happened. During the live DNA mapping pass (2026-09-21), several properties surfaced that look like per-project CONFIGURATION rather than per-object transaction data — things like the SQL server/database name, a debug switch, and file paths (see the “Per-Project Config to Verify” tab).

⚖️  Two different problems, not one

Some of these properties (SQL server name, DB name, file paths) are plausibly meant to be updated MANUALLY for every new client — i.e. “minimal adjustment per project” isn't automatic, someone has to go set them. If so, finding an old value isn't a vault defect, it's a missed step in the project-setup process. Others (the debug switch, the hardcoded DebugMode literal) don't obviously belong to “things that vary by client” at all — those look more like a real leftover/bug that should probably never be left set regardless of which client it is. The Type column on the checklist tab splits the list along this line; MM needs to confirm which bucket each item actually belongs in, and which one(s) caused this time's issue.

❓  Why this is being raised

This already caused a real issue on the current project, not just a theoretical one. The goal now is to find out from MM (a) what specifically was left over / not updated, (b) whether that item is supposed to be a manual per-client step or should never change, and (c) whether a setup/verification step already exists today (formally or as tribal knowledge) that simply didn't catch it this time.

📋  Proposal

Two tracks, not one checklist: (1) a “new-project setup” list of values that must be manually updated to the new client's details before Conformity goes live for them — a process fix, not a bug fix; (2) a short “possible bug” list for items that shouldn't vary by client and may be a genuine leftover/defect worth investigating on their own. Draft split is on the “Per-Project Config to Verify” tab; MM should correct/extend it, not just approve it.

🎯  Scope note

This is specific to Conformity because it's the shared preflight vault. Harry has noted other areas/vaults are NOT reused the same way across projects, so this checklist is not proposed for those.
