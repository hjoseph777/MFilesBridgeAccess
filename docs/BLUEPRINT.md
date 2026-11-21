# Blueprint 1.0

Minimal subset per D52; step 1.6 extends it.

bridge-check requires PowerShell 7.

The checker is offline. `target.vaultName` must be exactly `testVault`; it
does not verify a vault, GUID, or the existence of dependencies.
Every item may specify `mode`: `reuse`, `create`, or `reuse-or-create`
(the default). `reuse` is an assertion to verify during a later guarded
vault operation, not proof that the item exists.
Built-in and existing items can use `mode: reuse` without an alias. For value
lists, object types, properties, and classes, an alias is required when the
mode is `create` or `reuse-or-create`. A supplied reuse alias must match the
existing item; the bridge does not add an alias to it.

`approval.design: false` is a warning for checking, not approval to apply.
When true, `approvedBy` and a date in `YYYY-MM-DD` form are required. The
pattern checks month and day ranges, not calendar validity. A test fixture is not
an approved demo design. Derived and Designed designs require Harry's
approval before producing a demo blueprint.

Names must be unique within a kind, ignoring case and surrounding whitespace.
Ordinary state and transition names must be unique within their workflow,
but may be shared by different workflows. Aliases must be unique within a
kind, ignoring case. State IDs must be unique within a workflow.
Lookup targets must resolve unambiguously
to a declared item of the specified kind. Unsupported data types require
scoping. `required` on a class association defaults to false.
Schema validation runs before dependency checks: a null transition `from` or
`to` returns `E_SCHEMA`; an unknown non-null state returns
`E_MISSING_DEPENDENCY`. An entry transition is represented separately by the
optional workflow-level `entryTransition` object with exactly `name` and `to`
fields. `to` names a state in that workflow; entry-transition names remain
unique against all transition names in the blueprint. Malformed entry objects, duplicate names, or an
unknown target return `E_ENTRY_TRANSITION_INVALID`. The field is manual-only;
it has no alias or automatic-mode property. The API's no-state value is an
unverified candidate, and entry-transition apply remains guarded closed.
Optional `peopleToProvision` entries contain only a person's full name, with at
least a first and last name: `{ "name": "Ada Example" }`. The login identifier
is calculated from the first and last initials in lowercase during planning;
blueprints must not contain login identifiers or credentials. Existing server
logins are reused only. A missing login fails the plan with
`E_LOGIN_NOT_FOUND`; login creation belongs to D58 step 3. Vault users are
planned as `Create` when absent or `Skip` when the exact user/login association
already exists. An existing user associated with a different login requires an
update and fails with `E_USER_UPDATE_DEFERRED`; vault-user `Update` is deferred.
This step does not calculate or display a temporary value.

Detached vault users (D58 steps 9f and 9g) have no login association.
Classification applies only to the login-association read for one user ID.
Any exception-chain level with HRESULT `0x8004000B` identifies this condition.
Step 9g also accepts the exact token `(0x8004000B)` within the first 600 characters of any chain message.
This message-token fallback is a deliberate compromise until diagnostic evidence confirms or removes it.
Provisioning inventory retains the user's display name with `detached: true` and `association: null`.
The planner emits `W_DETACHED_USER_PRESENT` once per user, up to ten warnings.
A detached user cannot satisfy a person or login-association match.
A case-insensitive person-name collision gives `E_VAULT_USER_NAME_CONFLICT` and refuses the whole plan.
A detached display name equal only to the calculated login follows the existing server-login and person-name rules.
The bridge does not adopt, disable, or delete detached users.
Snapshots and readback retain the detached flag.
Other association errors still fail the read.
Planner error messages remove encoded `<bin>` blocks, collapse whitespace to one line, and keep the first 400 characters.
HRESULT tokens outside removed blocks remain readable within that limit.

Optional `usersAndGroups` entries follow the PRD shape
`{ "group": "<group name>", "members": ["<vault-user name>"] }`.
The checker and planner treat an absent, null, or empty `usersAndGroups` as an empty list.
A string or object still returns `E_SCHEMA`.
The checker normalizes null before schema validation.
An absent `peopleToProvision` means no person.
Explicit null `peopleToProvision` remains `E_SCHEMA`.
`membersComplete` is an optional Boolean. When true, `members` is the complete
desired list and the plan includes `Remove` for existing members omitted from
that list. When false or absent, the list is additive: the plan includes only
`Add` and `Retain`, never `Remove`. A group member resolves uniquely to either
a name in `peopleToProvision` or an existing vault-user name; missing or
ambiguous names fail planning with `E_MEMBER_NOT_FOUND`. Ambiguous existing
group names fail with `E_USER_GROUP_AMBIGUOUS`. The plan exposes a
`SECURITY CHANGES` section with login `Reuse`, vault-user `Create`/`Skip`,
group `Skip`/`Create`, and membership `Add`/`Remove`/`Retain` dispositions.
User provisioning and user-group apply, readback, and rollback remain guarded
closed pending a separately approved live spike.

Names and aliases are trimmed and normalized to Unicode NFC for matching,
fingerprints, COM create arguments, and readback. Matching is ordinal and
case-insensitive; a case-only difference is a conflict during planning.
Readback remains case-sensitive after NFC normalization. The blueprint
checksum is over the original file bytes, so adding or removing a UTF-8 BOM
changes that checksum even when the parsed blueprint is the same.

## Read-only planning

`bridge-plan.ps1 -BlueprintPath <file> -Json` checks the blueprint, then
reads the name- and GUID-verified `testVault`. It writes a pending plan under
`local/plans/`, not to the vault. Without `-Json` it prints readable text.
Use `-Verify <planId> -Json` to check a saved plan against its blueprint and
the current vault state. A successful verification does not approve the
design or plan. A later apply command must refuse an unapproved design or
plan, and a plan with refused items.

Workflows and states may have an optional `alias` (for example
`WF.<Workflow>` and `WFS.<Workflow>.<State>`), so an add-in can bind to them
by alias. A state alias must be unique across all workflows, and the plan
refuses a new state whose alias already exists in the vault (`E_DUPLICATE`).
Transitions and values have no blueprint alias. Items in
`reuse` mode without an alias are matched by name only; other items are also
checked for name-as-alias collisions where aliases exist.
Names are matched after trimming and ignoring case; a case-only difference
is a conflict rather than permission to create or reuse.
Value lists and object types share a collision namespace. The 18 value-list
entries observed on `testVault` comprise seven real object types and eleven
built-in system lists. The bridge never reads items from, reuses, or changes
those system lists; a blueprint naming one is refused. Other external value
lists and object types require scoping. The plan reports a conflict as the
Appendix E action `refuse`; its summary counts these under `conflict`, and
items of an object type created implicitly under `implicit`.

Every value list, list value, object type, property definition, workflow,
state, transition, and class has a `source`: `Extracted`, `Derived`, or
`Designed`. `Extracted` requires nonblank `evidence` identifying the
requirements section. Designed list values produce a warning.

## Fields example

The following is illustrative test data, not an approved blueprint.

```json
{
  "version": "1.0",
  "target": { "vaultName": "testVault" },
  "approval": { "design": false, "approvedBy": null, "date": null },
  "valueLists": [{
    "name": "Example List", "alias": "Example.List", "mode": "reuse-or-create",
    "source": "Extracted", "evidence": "Requirements 1",
    "values": [{ "name": "Example", "mode": "create", "source": "Extracted", "evidence": "Requirements 1" }]
  }],
  "objectTypes": [{
    "name": "Document", "plural": "Documents",
    "mode": "reuse", "source": "Derived", "evidence": "Requirements 1"
  }],
  "propertyDefs": [{
    "name": "Example Property", "alias": "Example.Property", "dataType": "Lookup",
    "lookupTarget": { "kind": "valueList", "name": "Example List" }, "mode": "create",
    "source": "Derived", "evidence": "Requirements 1"
  }],
  "workflows": [{
    "name": "Example Workflow", "source": "Designed", "evidence": "Example",
    "states": [
      { "id": "draft", "name": "Example Draft", "x": 0, "y": 0, "description": "Draft", "source": "Designed", "evidence": "Example" },
      { "id": "done", "name": "Example Done", "x": 200, "y": 0, "source": "Designed" }
    ],
    "entryTransition": {
      "name": "Example Start", "to": "Example Draft"
    },
    "transitions": [{
      "from": "draft", "to": "done", "name": "Example Finish",
      "description": "Manual", "automatic": false, "source": "Designed"
    }]
  }],
  "classes": [{
    "name": "Example Class", "alias": "Example.Class", "objectType": "Document",
    "properties": [{ "name": "Example Property", "required": false, "mode": "reuse-or-create" }],
    "workflow": "Example Workflow", "workflowMode": "default",
    "source": "Derived", "evidence": "Requirements 1"
  }],
  "peopleToProvision": [{ "name": "Ada Example" }],
  "usersAndGroups": [{
    "group": "Example Reviewers",
    "members": ["Ada Example"]
  }]
}
```

Both `peopleToProvision` and `usersAndGroups` are optional. Their omission
leaves existing blueprints unchanged. This section is an offline planning
capability only; it does not create users or logins, and apply is refused until
the separate live spike is approved and verified.

An automatic transition may use the legacy `condition` fields: for example,
`"condition": {"property": "Amount", "operator": ">=", "value": 5000}`,
`{"property": "Due", "operator": "<", "value": 30, "function": "daysTo"}`,
or `{"trigger": "allAssignmentsCompleted"}`. Use `"automatic": true`.
These fields describe the legacy spec; this subset does not prove that the
demo bridge supports or has tested the transition.

## Class readback

For comparison, ignore property 0 (Name or Title) and the eleven
system-added properties 20 through 25, 30 through 32, 89, and 101. Do not
count them as extra or mismatched class associations.
Each blueprint association must be present on the existing class with the
same `required` flag; a missing association or a different flag is a
conflict. Any other non-system association on an existing class is the
warning `W_EXTRA_PROPERTY` in every mode, never a conflict (decision G).

## Implicit items of an object type

A new object type implicitly gets (a) a class with the same name and (b) a
MultiSelectLookup property with the same name that points to the object type
(decision F). The blueprint does not declare them.

- A class association may reference an object type's implicit property by
  the object type's name. A lookup property whose name equals an object type
  name is therefore not declared.
- `bridge-plan` lists the implicit class and property as items with action
  `implicit` (reason: created with the object type) when the object type is
  created. For a reused object type it takes the property by the type's
  `DefaultPropertyDef` ID and the class by the same name on that type, and
  reports them as `reuse`. If one is not found, it adds the warning
  `W_IMPLICIT_MISSING`, and a class association that needs it is refused as
  a missing dependency.

### Optional implicit-class properties

An object type may declare `implicitClassProperties`, an optional array of
properties to associate with the implicit class created with that object type:

```json
{
  "name": "ZZ_SPIKE_ImplicitClassType",
  "plural": "ZZ_SPIKE_ImplicitClassTypes",
  "alias": "ZZ_SPIKE.ImplicitClassType",
  "mode": "create",
  "implicitClassProperties": [
    { "name": "ZZ_SPIKE_ImplicitClassProperty", "required": false }
  ],
  "source": "Designed"
}
```

Each entry must name a property definition declared in the same blueprint.
`required` is optional and defaults to `false`. Omitting the entire field
preserves prior blueprint behavior. The bridge plans and applies these
associations only for a newly created object type; it refuses them for a reused
type rather than modifying an existing implicit class. The association does
not declare a class or property definition by itself.

The prepared offline fixture
[`implicit-class-properties.json`](../blueprints/spikes/implicit-class-properties.json)
uses synthetic `ZZ_SPIKE_` names and `approval.design: false`. It is not approval
to plan against, apply to, or otherwise connect to `testVault`.

## Names generated by M-Files (decision H)

When an item is created, M-Files also creates these items:

| Created item | Generated items |
|---|---|
| Value list `<list>` | property `Owner (<list>)` |
| Object type `<type>` | property `Owner (<type>)`, property `<type>`, class `<type>` |

Rules:

- `bridge-check`, for a value list or object type with mode `create` or
  `reuse-or-create`, returns `E_IMPLICIT_DUPLICATE` when the blueprint
  declares an item of the same kind with one of these names. Names are
  compared after trimming, ignoring case. `bridge-check` cannot know offline
  how `reuse-or-create` resolves, so it treats it as `create`.
- `bridge-plan` applies the same rule to items the plan creates.
- For items already in the vault (a reused value list or object type), a
  generated item is identified only by a relationship verified in the vault:
  - the type's `OwnerPropertyDef` ID;
  - the type's `DefaultPropertyDef` ID;
  - the class of the same name on that type.

  A name that matches the pattern is never enough. If a vault item has a
  generated name but is not the verified generated item, it is an ordinary
  name collision: a conflict (`E_DIFFERS`, reason "name collision").

### Design choice: explicit business lookups

This is intentional. The blueprint declares its own business lookups, for
example the `Region` and `Role` lookup property definitions, and binds class
associations to them. The blueprint never binds anything to an automatic
`Owner (...)` property, because its meaning in M-Files is not verified.
Existing metadata is reused where it is suitable; a new element is declared
only when one is needed.

## Workflow apply scope (step 8c)

The apply command creates a workflow, its states and its manual transitions
(`name`, `from`, `to`). Anything more is refused with `E_UNSUPPORTED` before
any write:

- `automatic: true` on a transition, and any other transition field
  (criteria, triggers, notifications, description, condition);
- workflow fields beyond `name`, `alias`, `mode`, `states`, `transitions`,
  `entryTransition`, `source` and `evidence`;
- state fields beyond `id`, `name`, `alias`, `mode`, `x`, `y`, `source`,
  `evidence` and `actions`;
- a state or transition create whose workflow is not created in the same plan.

State `x` and `y` are accepted but not written (layout is out of scope).
A workflow or state `alias` is written at creation and checked by readback.
Transitions get no alias.

## Class apply scope (step 8d)

The apply command creates a class with these fields only: `objectType`,
`name`, `alias`, `properties` (each `name` and `required`), `workflow` and
`workflowMode` (`default` or `forced`). Anything else on a class or on a class
property is refused with `E_UNSUPPORTED` before any write.

- The bridge adds the name property `Name or title` itself, first and
  required. A blueprint must not list it.
- A class is created after its object type, its properties and its workflow.
  The workflow is linked when the class is created; `forced` sets
  `ForceWorkflow`.
- A class property resolves only by ID: a property created or reused by the
  plan, or the implicit property of an object type. For an object type created
  in the same run, that is the type's `DefaultPropertyDef` ID, checked as a
  multi-select lookup to that type and equal to the journaled implicit
  property. A display name alone never binds.
- The implicit class of a new object type is made by M-Files. The bridge never
  creates it or removes it separately; it goes with its object type.
- Rollback removes classes first. No API reports how many objects a class
  has, so rollback warns `W_OBJECTS_NOT_CHECKED` for each class it removes.
