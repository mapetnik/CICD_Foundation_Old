# Platform Governance

Subscription-level Defender for Cloud pricing and the existing management-group
guardrail assignments. Existing state addresses and configuration are retained.

The built-in guardrails resolve the Azure policy definitions for allowed locations
and VM SKUs. Defender pricing is scoped to the provider subscription. All
features remain disabled in the default TEST and PROD templates.

## Configuration

Use `scopes/<scope>/platform/governance.yaml` under `platform_ops.governance`.
The consumer is `stacks/platform`, module `governance`.

- `builtin_guardrails.enabled`: legacy assignments; an explicit management group
  ID and nonempty allowlist are required for an assignment.
- `enforce`: controls enforcement for those assignments.
- `defender_for_cloud.enabled`: enable explicitly reviewed pricing plans.
- `defender_for_cloud.plans`: resource type to Free or Standard tier map.

Management group hierarchy, generic Azure Policy definitions, initiatives,
assignments, exemptions and remediation belong to the separately authorized
tenant-governance root. Do not manage the same policy assignment with both roots.
Existing objects must be imported or migrated only after explicit review.
