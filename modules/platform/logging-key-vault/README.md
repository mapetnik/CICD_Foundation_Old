# Logging and Key Vault

Creates the central Log Analytics workspace and shared Key Vault when platform
logging is explicitly enabled. The calling stack owns the resource group.

## Configuration

Use `scopes/<scope>/platform/monitoring.yaml` under `platform_ops.logging`.
The default templates leave logging disabled. The workspace retention, workspace
name and Key Vault name can be configured independently.

## Inputs and outputs

See [variables.tf](./variables.tf) and [outputs.tf](./outputs.tf). Names are
resolved by the calling stack using the existing naming contract.

## Consumer

`stacks/platform` calls this module and exposes IDs for the consumers that
explicitly read platform State. No resource names or arguments are changed by
this documentation update.
