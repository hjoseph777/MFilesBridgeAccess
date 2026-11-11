# Script-gated transitions: notes

VBScript Reference — gated transitions

8 transitions in workflow “Conformity” are VBScript-gated (TriggerAllowedByVBScript confirmed present via live COM API read). Live pull completed 2026-09-21: all 8 share the identical pattern — read property ID 21 (a date, via PropertyValues.SearchForProperty(21); likely the built-in “Created” timestamp, not independently confirmed by name) and only allow the transition once N minutes have elapsed since creation. Threshold and destination differ per transition (see below) — reported exactly, not averaged. Read-only pull, no vault writes.
