# Architecture

This document describes the validated `v1.0.4-predeployment` implementation.
It is the canonical reference for configuration and State architecture.

## Registry and configuration resolution

`scopes/registry.yml` is the deployment contract. It lists the canonical
domains, their dependency graph, enabled workload scopes, configuration and
values scopes, GitHub environments, State-writer queue policy, and immutable
State bindings. The current domains are:

```
tenant:     identity  security  endpoint
workloads:  network   platform  services  avd  w365
```

The dependency waves are derived from the registry, not from file names:

```
wave 1: identity       network, platform
wave 2: security, endpoint
                         services, avd, w365
```

`services`, `avd`, and `w365` each depend on `network` and `platform`.
`security` and `endpoint` each depend on `identity`. Roots in the same wave
can be planned concurrently, subject to their per-scope State-writer queue.

For a target domain, the resolver builds one document in this order:

```
scopes/global.yaml
        + scopes/<configuration_scope>/env.yaml
        + required shared fragments
        + scopes/<configuration_scope>/<domain>/**/*.yaml
        + values/<values_scope>.yaml or protected CI values
        = resolved domain configuration
```

Tenant targets use `scopes/tenant`; workload targets use a registered scope
such as `test` or `prod`. The registry can map a workload name to a different
configuration or values scope. YAML mappings merge recursively. A repeated
leaf path, duplicate YAML key, symbolic link, invalid scope/domain pairing,
or unresolved placeholder in an enabled object is rejected. Domain fragments
are ordered deterministically: `<domain>.yaml` first when present, then the
remaining files in lexical relative-path order.

`services` also receives `platform/platform.yaml` and `platform/budgets.yaml`.
`platform` and `avd` receive the shared-image fragments under
`services/shared-images` when present. This is a resolver rule, not a general
cross-domain import mechanism.

## V6 implementation boundaries

The registry selects deployment targets and dependency waves. Profiles select
eligible domains, not license entitlements or resource activation. YAML owns
configuration and defaults; Python resolves and validates the ordered fragments
and injects the resolved JSON into Terraform through the existing runtime.
Terraform owns resource graphs, module interfaces, provider configuration and
State addresses. Shell handles CLI integration; GitHub Actions owns orchestration
and authorization. No additional configuration layer is required.

Direct Terraform fixture and fallback YAML loading remains supported. Its
behavior must be compared with the resolved JSON path before removing it.
Do not change module ownership, resource addresses or State bindings merely
to reduce line count. Keep global, scope and runner instance defaults in their
existing precedence order. New instances of supported types use configuration
only; new resource types require an explicit module implementation.

## V8 naming and execution conventions

Use the Microsoft Cloud Adoption Framework naming components as the target
convention for new designs: resource type, workload or purpose, environment,
region and instance. Use the existing company code where required by the
organization. The canonical source of naming prefixes and region codes
remains `tenant.naming_standards` in `scopes/global.yaml`.

| Object class | Convention | Example |
|---|---|---|
| Workload resource group | rg-<company>-<domain>-<scope>-<region>-<instance> | rg-mapetnik-network-test-weu-001 |
| Framework backend group | Existing bootstrap-derived backend name | rg-mapetnik-tfstate-test-399d209b |
| State storage | Existing globally unique alphanumeric name | stmapetniktest399d209b |
| GitHub OIDC identity | gh-oidc-<framework>-<scope>-<role> | gh-oidc-cicd-foundation-test-plan |
| Workflow | CI / CD / Ops / Terraform + short purpose | CD / Infrastructure |
| Deployment request | <scope>/<domain> | test/network |

Examples document existing conventions or the target for new designs, not
new default resource names. Preserve existing naming algorithms, provider
constraints, State keys, OIDC subjects, runner groups, and Terraform resource
addresses. Storage accounts and other constrained names retain their
resource-specific conventions. Do not normalize deployed names by replacing
resources; any future naming migration requires an explicit reviewed plan.
Framework administration identities and State resources are distinct from
domain workload infrastructure.

Deployment preparation resolves all selected requests and runner targets
once from the registry and YAML. Each matrix contains compact scope/domain
keys, not complete request objects. PLAN and APPLY consume the same routing
record, execute as separate reusable jobs and retain the original dependency
waves and per-scope State writer interlocks. A private target without an
active configured pool fails closed; no public fallback is added. A
configured target is not a guarantee of runner availability or the exact
GitHub-hosted image build scheduled by GitHub.

## V9 CI quality architecture

CI remains credential-free for Azure and independent of deployment. The
existing selection resolver installs Python dependencies and discovers tracked
modules; the same job validates configuration, versions, State-writer policy
and the offline runtime. Formatting/lint and secret scanning run independently
of discovery. Heavy Python, Terraform root, module and infrastructure tests
still wait for all mandatory preflight checks.

The matrix is derived from repository changes on pull requests and pushes;
scheduled/manual runs request the full tracked-module inventory. All locked
Terraform roots, both Python suites, scanners and native saved-plan rejection
remain required. Python dependencies use the existing requirements file and
GitHub package caching; no protected configuration, State, plan or Terraform
plugin directories are cached by this change. Python test output is buffered
on success and replayed on failure. Live deployment logs are not filtered.

The summary lists actual job results and selected module paths. Empty module
selection may skip only on push/pull_request. A skipped mandatory phase,
invalid inventory, or missing/failed/cancelled selected module result fails
the gate. Keep the existing required check context `CI Summary / Quality Gate`
and job ID `ci-success`. The governance bootstrap now references the displayed
context; existing incompatible rulesets require separately authorized review.
This update never invokes the governance bootstrap or changes live protection.

## Dynamic scopes, regions, instances, and dependencies

The resolver discovers fragments recursively. A resource is identified by its
configuration key, not by a fixed list in a workflow. Region and instance
directory names therefore add independent objects without source changes.
Examples in the checked-in shape include:

```
scopes/test/network/hubs/we/vnet.yaml
scopes/test/network/spokes/we/spoke-01/vnet.yaml
scopes/test/services/ai-services/we/openai-01/openai.yaml
scopes/test/services/runners/we/runner-01/runner.yaml
scopes/test/avd/we/hp-01/hostpool.yaml
scopes/test/w365/provisioning/we/policy-01.yaml
```

The configuration schema uses keys such as `we/openai-01`, region plus
instance mappings, and named references. The exact key shape is owned by the
target stack. `enabled: false` keeps a declared object out of the applicable
resource graph; it is not an instruction to delete an existing resource.

Supported types are extended by adding a valid fragment for an already
implemented stack/module type. New regions, VMs, hubs, spokes, AI instances,
runner pools, AVD host pools, Cloud PC policies, gallery definitions, and
similar existing types are configuration-only changes. A new Terraform
resource type, new schema field, provider behavior, or new State boundary
requires implementation work and is not created by YAML alone.

## Roots, State, references, and outputs

Each root has an independent remote State binding. Tenant State is stored in
the registry's `tenant_backend` scope. Workload State is separate per enabled
scope. The current 13 bindings are three tenant roots plus five roots in each
of `test` and `prod`.

```
tenant State:    identity | security | endpoint
test State:      network | platform | services | avd | w365
prod State:      network | platform | services | avd | w365
```

State keys in `registry.yml` are baseline bindings validated by
`deployment_contract.py`; normal documentation or configuration changes must
not rename, move, merge, or recreate them. State transfer is a separately
approved migration with backups and plan review.

Roots consume only documented remote-State outputs, never another root's
State file or resource address. Typical boundaries are:

```
network  -> subnet, network, route, and DNS outputs -> services, avd, w365
platform -> gallery and platform outputs             -> services, avd, w365
```

Use a stack's configured reference fields, for example subnet, spoke, image,
or private-DNS references. A same-scope key is preferred. Cross-region use
must be explicit in the reference value. Keep producers enabled and applied
before applying consumers; removing a producer before its consumers is a
dependency and State safety error.

## Deployment shape

```
PR or protected-main change
          |
          v
registry + resolver + validation
          |
          v
affected-domain matrix
          |
          +--> wave 1 PLAN -> approved APPLY
          |
          +--> wave 2 PLAN -> approved APPLY
          |
          v
encrypted plan artifact and deployment summary
```

The controller selects affected roots from changed configuration, stacks, and
modules, then applies registry dependencies. A manual dispatch can scope a
request to tenant, one registered workload scope, or all, and can filter by
domain, region, and component. Selection does not override the registry or
make a disabled resource eligible.


## V10 enterprise governance and execution architecture

The existing tenant and workload domains retain their registry bindings.
Tenant-wide Azure Resource Manager governance uses the isolated
`stacks/governance` root and `modules/platform/tenant-governance`. It is not
a workload domain and must not be added to the routine selection registry.
Management group policy and role inheritance, existing subscription
placement, and the State backend exceptions must be reviewed before a
privileged operator changes that hierarchy. The existing `platform` module
retains its legacy assignments and subscription Defender pricing addresses.

The template describes an optional CAF-aligned hierarchy with stable lowercase
group keys, configurable friendly display names, explicit parent keys and
up to six hierarchy levels below the tenant root. No subscription is moved by
default. Built-in policy and initiative IDs are catalog references; custom
definitions and initiatives are native Terraform resources. Assignments,
exemptions and remediations are independently configurable. New private
configuration is validated before privileged use. Never place tenant or
subscription IDs in the tracked template.

Routine CD uses one dynamic route map and three dependency wave calls:
Foundation, Tenant Services and Workloads. Each wave creates a PLAN matrix;
all selected Plans must succeed before its APPLY matrix. A later wave
requires success of every selected predecessor. The existing leaf workflows
retain their job workflow references, environment approvals, permissions,
State queues, plan/attestation checks and runner routing. The controller
checks both wave outcomes and actual selected leaf executions. GitHub may
still display skipped wave entries or nested matrices; execution security
takes precedence over hiding steps. Bootstrap remains an alternate operation
of the existing CD entry point. Governance is deliberately not a routine
deployment operation.

Naming remains semantic and ASCII English: scope/domain names come from the
registry; stable resource keys use lowercase kebab-case; workflow names use
CI, CD, Ops and Terraform prefixes. Use display names rather than renaming
existing instances or State keys. Each YAML header identifies its owning
domain. Shared fragments may be read by additional roots without duplicating
ownership. New optional services require a disabled-by-default configuration,
clear description of effects and cost, and validation of references.

### V10.1 Landing Zone segmentation

The optional Governance template includes CAF Platform, Landing Zones (Corp,
Online, Local), Sandboxes, Decommissioned and the configurable Sovereign
branch (Confidential Corp, Confidential Online, Public). The module supports
organization prefixes and explicit Azure IDs, retaining logical instance keys.
Sovereignty initiatives are opt-in and assigned by workload classification,
not indiscriminately to a shared parent. See the tenant-governance module README.
