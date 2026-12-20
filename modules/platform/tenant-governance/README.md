# Tenant Governance

Optional CAF-aligned governance for an explicitly authorized Azure tenant.
Consumed exclusively by `stacks/governance`; not part of routine CI/CD
deployment selection or the workload permission model.

## Configuration contract

The template is `scopes/tenant/governance/governance.yaml`. Copy it to an
ignored operator-owned YAML file before populating subscription or resource
group IDs. Validate the copy with `python scripts/validate-governance.py PATH`.

| Section | Key contract | Default |
| --- | --- | --- |
| Management groups | Stable logical key, optional Azure ID, parent key and level 1-6 | Disabled |
| Subscription placement | Explicit subscription UUID and group key | Disabled |
| Policy catalog | Stable public built-in definition or initiative ARM ID | Disabled |
| Custom definitions | Management group key, display name, description, mode, rule | Disabled |
| Custom initiatives | Management group key and map of definition references | Disabled |
| Policy targets | Existing subscription or resource group ARM ID | Empty |
| Assignments | Stable name (max 24 characters), target key, policy key, parameters | Disabled |
| Exemptions | Own assignment key, justification, category, future UTC expiry | Empty |
| Remediations | Own assignment key, verified identity RBAC, optional initiative reference | Empty |

Use stable lowercase kebab-case keys and separate display names. An optional
`management_groups.id_prefix` generates the organization ID at level one and
prefixes descendant keys. An explicit `id` overrides the generated ID, for
example when referencing an existing management group. Without a prefix or
override, IDs remain identical to V10 keys. Set IDs before the first deployment;
never rename active Terraform keys or change naming inputs in a live state.

An existing group (`existing: true`) is read by its resolved Azure ID and its
parent is verified. It is not imported, renamed or moved. To create a group,
check the ID is unused and enable its parent first. The module supports six
levels below the existing tenant root; keep the hierarchy shallow unless
additional segregation is needed. No root-scope policy assignment is provided.

## Azure Landing Zone and sovereign segmentation

The disabled template includes Platform (Connectivity, Identity, Management,
Security), Landing Zones (Corp, Online, Local), Sandboxes and Decommissioned.
The optional Sovereign parent and Confidential Corp, Confidential Online and
Public children replicate an organization-specific extension. Microsoft also
documents placing these three archetypes directly under Landing Zones; use
parent=landing-zones and level=3 for that flatter alternative before deployment.

Global sovereignty initiatives are prepared for Corp and Online; confidential
initiatives for Confidential Corp and Confidential Online. Public deliberately
does not inherit these from the Sovereign parent. Review allowed regions,
service-specific effects, supported confidential compute SKUs, key management
and network isolation before enforcement. Group placement alone does not
enforce data residency, encryption or connectivity isolation. Do not use
Sandboxes for connected production-like TEST environments. Decommissioned is a
holding group, not a subscription cancellation or removal operation.

For an existing hierarchy, use a private configuration with the actual group
IDs and existing=true. For example, an organization prefix can resolve
platform and landing-zones IDs while a specific organization ID overrides
the generated root. The screenshot's IDs are not embedded in tracked code.
If V10 governance is already active with key sandbox, keep that key and its
original ID in the private configuration; the new example uses sandboxes.
Subscription moves remain separately authorized and must be reviewed for
inherited policy and RBAC impact. No subscription placement is preset.

Catalog entries reference public policy IDs rather than relying on potentially
ambiguous display names. Built-in IDs do not pin policy versions; review the
current definition, parameters, effects and cloud applicability before
assignment. The included catalog contains location/SKU guardrails, storage
checks and MCSB, CIS, NIST and SOC 2 initiative references. Catalog entries
alone do not create assignments or prove compliance.

Assignments default to evaluation without enforcement. Effects remain policy
specific; evaluate actual resources and inherited assignments before enabling
enforcement. Exemptions are only for assignments owned by this root. An
optional target key selects a more specific scope; Azure must verify ancestry,
especially for subscriptions beneath a management group. Expiration and
justification are mandatory. The State protection policy name prefix is
reserved and cannot be used for new definitions, initiatives or assignments.

System-assigned identities are optional for assignments. Remediation is
separate and must not run until the exact required role grants have been
independently reviewed and verified. The module does not grant RBAC roles.
The `rbac_verified` setting and operator authorization are explicit
assertions, not automated evidence of effective Azure permissions.

Managed groups, subscription associations, custom definitions, custom
initiatives and assignments are protected from accidental destruction using
Terraform lifecycle rules. An intentional retirement requires a separately
reviewed change; simply disabling a previously created object may fail.
Never use a state removal or forced recreation to bypass this safeguard.

See [deployment guide](/docs/deployment-guide.md) for the isolated backend
and privileged operator procedure. See
[Azure Policy built-ins](https://learn.microsoft.com/azure/governance/policy/samples/)
and [CAF management group guidance](https://learn.microsoft.com/azure/cloud-adoption-framework/ready/landing-zone/design-area/resource-org-management-groups)
for policy and hierarchy selection.

References: [Sovereign Landing Zone controls](https://learn.microsoft.com/azure/azure-sovereign-clouds/public/implement-controls-principles) and [Azure management group limits](https://learn.microsoft.com/azure/governance/management-groups/overview).
